#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Shared installer primitives. All target paths are repository-controlled.
set -euo pipefail
STATE=/var/lib/galaxybook-linux
component=
CHANGED=0
DRY_RUN=0
FORCE=0
FINGERPRINT_SDDM=0
COMPONENTS=(camera libcamera speakers microphone fnkeys fingerprint touchpad wifi)
SELECTED=("${COMPONENTS[@]}")
log() { printf '%s\n' "$*"; }
die() { log "ERROR: $*" >&2; exit 1; }
run() {
    if ((DRY_RUN)); then printf 'Would run:'; printf ' %q' "$@"; printf '\n'; else "$@"; fi
}
usage() {
    cat <<'HELP'
Usage: sudo ./install.sh [--only COMPONENT] [--skip COMPONENT] [--dry-run] [--force]
       sudo ./uninstall.sh [same options]
Components: camera, libcamera, speakers, microphone, fnkeys, fingerprint, touchpad, wifi
--fingerprint-sddm explicitly opts into SDDM fingerprint authentication (requires fingerprint).
Repeat --only or --skip, or give comma-separated names. --force bypasses only DMI.
--dry-run performs read-only probes and prints actions; it downloads/writes nothing.
HELP
}
parse_args() {
    local arg value item only=0
    local -a requested=() skipped=()
    while (($#)); do
        arg=$1; shift
        case "$arg" in
            --dry-run) DRY_RUN=1;;
            --force) FORCE=1;;
            --fingerprint-sddm) FINGERPRINT_SDDM=1;;
            --only|--skip)
                (($#)) || die "$arg needs a component"
                value=$1; shift
                IFS=, read -ra values <<< "$value"
                for item in "${values[@]}"; do
                    [[ " ${COMPONENTS[*]} " == *" $item "* ]] || die "Unknown component: $item"
                    if [[ $arg == --only ]]; then requested+=("$item"); only=1; else skipped+=("$item"); fi
                done;;
            -h|--help) usage; exit 0;;
            *) die "Unknown option: $arg";;
        esac
    done
    ((only == 0)) || SELECTED=("${requested[@]}")
    local -a final=()
    for item in "${COMPONENTS[@]}"; do
        [[ " ${SELECTED[*]} " == *" $item "* ]] || continue
        [[ " ${skipped[*]} " != *" $item "* ]] || continue
        final+=("$item")
    done
    SELECTED=("${final[@]}")
    ((${#SELECTED[@]})) || die 'No components selected'
    if ((FINGERPRINT_SDDM)); then
        [[ " ${SELECTED[*]} " == *' fingerprint '* ]] || die '--fingerprint-sddm requires the fingerprint component'
    fi
}
preflight() {
    [[ $EUID == 0 || $DRY_RUN == 1 ]] || die 'Run with sudo (or use --dry-run)'
    local vendor product
    vendor=$(cat /sys/class/dmi/id/sys_vendor)
    product=$(cat /sys/class/dmi/id/product_name)
    if ((!FORCE)); then
        [[ $vendor == 'SAMSUNG ELECTRONICS CO., LTD.' ]] || die 'Not Samsung hardware; use --force to override DMI'
        [[ $product == 960XHA ]] || die 'Not DMI product 960XHA; use --force to override DMI'
    fi
    # shellcheck source=/dev/null
    source /etc/os-release
    [[ $ID == ubuntu && $VERSION_ID == 26.04 ]] || die 'Only Ubuntu 26.04 amd64 is supported'
    [[ $(dpkg --print-architecture) == amd64 ]] || die 'Only amd64 is supported'
    if ((!DRY_RUN)); then
        install -d -m700 "$STATE"
        exec 9>"$STATE/lock"
        flock -n 9 || die 'Another installer/rollback is running'
        WORK=$(mktemp -d "$STATE/work.XXXXXX")
        trap 'rm -rf -- "$WORK"' EXIT
    fi
}
# Save the original exactly once. First-write records survive partial installs.
snapshot() {
    local path=$1 base="$STATE/$component"
    [[ ! -L $path ]] || die "Refusing a symlink at managed file $path"
    if [[ ! -e $base/original$path && ! -f $base/absent$path ]]; then
        if [[ -e $path ]]; then
            [[ -f $path ]] || die "Not a regular file: $path"
            install -d "$(dirname "$base/original$path")"
            cp -a -- "$path" "$base/original$path"
        else
            install -d "$(dirname "$base/absent$path")"
            touch "$base/absent$path"
        fi
    fi
}
record_file() {
    local path=$1 hash=$2 manifest="$STATE/$component/files.tsv"
    touch "$manifest"
    awk -F '\t' -v p="$path" '$2 != p' "$manifest" > "$manifest.tmp"
    printf '%s\t%s\n' "$hash" "$path" >> "$manifest.tmp"
    mv "$manifest.tmp" "$manifest"
}
file_put() {
    local source=$1 path=$2 mode=${3:-644} old hash
    hash=$(sha256sum "$source" | cut -d ' ' -f1)
    # Check drift first: merged files (keyd) can equal the new source after unrelated user edits.
    if [[ -f $STATE/$component/files.tsv && -f $path ]]; then
        old=$(awk -F '\t' -v p="$path" '$2 == p { print $1 }' "$STATE/$component/files.tsv")
        [[ -z $old || $(sha256sum "$path" | cut -d ' ' -f1) == "$old" ]] || die "Locally modified: $path; preserve/resolve it before retrying"
    fi
    if [[ -f $path ]] && cmp -s "$source" "$path" && [[ $(stat -c %a "$path") == "$mode" ]]; then
        log "Unchanged: $path"
        if ((!DRY_RUN)); then snapshot "$path"; record_file "$path" "$hash"; fi
        return
    fi
    if ((DRY_RUN)); then log "Would install ($mode): $path"; CHANGED=1; return; fi
    snapshot "$path"
    # Journal before replacing so interrupted installs always have a rollback record.
    record_file "$path" "$hash"
    install -D -m "$mode" -- "$source" "$path"
    # Read by component setup after all writes.
    # shellcheck disable=SC2034
    CHANGED=1
}
# Managed library SONAME link: hash the link text, never its referent.
link_signature() { printf 'link:%s' "$(readlink -- "$1" | sha256sum | cut -d ' ' -f1)"; }
link_put() {
    local target=$1 path=$2 old hash base="$STATE/$component"
    hash="link:$(printf '%s\n' "$target" | sha256sum | cut -d ' ' -f1)"
    if [[ -f $base/files.tsv ]]; then
        old=$(awk -F '\t' -v p="$path" '$2 == p { print $1 }' "$base/files.tsv")
        if [[ -n $old && ( -e $path || -L $path ) ]]; then
            [[ -L $path && $(link_signature "$path") == "$old" ]] || die "Locally modified: $path"
        fi
    fi
    if ((DRY_RUN)); then log "Would ensure symlink: $path -> $target"; return; fi
    if [[ ! -e $base/original$path && ! -L $base/original$path && ! -f $base/absent$path ]]; then
        if [[ -e $path || -L $path ]]; then
            [[ -f $path || -L $path ]] || die "Not a file or symlink: $path"
            install -d "$(dirname "$base/original$path")"
            cp -a -- "$path" "$base/original$path"
        else
            install -d "$(dirname "$base/absent$path")"
            touch "$base/absent$path"
        fi
    fi
    record_file "$path" "$hash"
    if [[ -L $path && $(readlink -- "$path") == "$target" ]]; then return; fi
    install -d "$(dirname "$path")"
    ln -sfn -- "$target" "$path"
    CHANGED=1
}
file_text() {
    local path=$1 text=$2 hash
    if ((DRY_RUN)); then
        hash=$(printf '%s\n' "$text" | sha256sum | cut -d ' ' -f1)
        if [[ -f $path && $(sha256sum "$path" | cut -d ' ' -f1) == "$hash" ]]; then
            log "Unchanged: $path"
        else
            log "Would ensure generated file: $path"
            # shellcheck disable=SC2034
            CHANGED=1
        fi
        return
    fi
    printf '%s\n' "$text" > "$WORK/text"
    file_put "$WORK/text" "$path"
}
copy_tree() {
    local source=$1 dest=$2 file
    if ((DRY_RUN)); then log "Would merge files: $source -> $dest (with per-file backups)"; return; fi
    while IFS= read -r -d '' file; do file_put "$file" "$dest/${file#"$source"/}"; done < <(find "$source" -type f -print0)
}
packages() {
    local package
    local -a missing=()
    for package in "$@"; do
        if ! dpkg-query -W -f='${db:Status-Status}' "${package%%=*}" 2>/dev/null | grep -qx installed; then
            missing+=("$package")
        elif [[ $package == *=* && $(dpkg-query -W -f='${Version}' "${package%%=*}") != "${package#*=}" ]]; then
            if ((DRY_RUN)); then
                log "Version mismatch: $package (real install will refuse to replace an untested installed version)"
            else
                die "Installed version differs from tested $package; resolve it explicitly before retrying"
            fi
        fi
    done
    ((${#missing[@]})) || { log 'Packages already installed'; return; }
    if ((DRY_RUN)); then run apt-get install --no-remove --no-install-recommends "${missing[@]}"; return; fi
    apt-get update
    apt-get -y --no-remove --no-install-recommends install "${missing[@]}"
}
fetch() {
    local url=$1 sha=$2 dest=$3
    curl --fail --location --silent --show-error --proto '=https' --proto-redir '=https' --connect-timeout 20 --max-time 300 "$url" -o "$dest"
    printf '%s  %s\n' "$sha" "$dest" | sha256sum -c - >/dev/null
}
remember_service() {
    local unit=$1 dir="$STATE/$component/services"
    ((DRY_RUN)) && return 0
    install -d "$dir"
    if [[ ! -f $dir/$unit ]]; then
        { systemctl is-enabled "$unit" 2>/dev/null || true; systemctl is-active "$unit" 2>/dev/null || true; } > "$dir/$unit"
    fi
}
enable_service() {
    remember_service "$1"
    if systemctl is-enabled --quiet "$1" 2>/dev/null; then log "Enabled: $1"; else run systemctl enable "$1"; fi
}
mask_service() {
    local unit=$1
    remember_service "$unit"
    # A running packaged relay would contend with our sensor and loopback.
    if [[ $unit != *@.service ]] && systemctl is-active --quiet "$unit"; then die "Close camera users and stop $unit before installing camera"; fi
    if [[ $(systemctl is-enabled "$unit" 2>/dev/null || true) != masked ]]; then run systemctl mask "$unit"; fi
}
secure_boot() {
    if ((DRY_RUN)); then
        log 'Would reuse the configured distro DKMS MOK, generate if absent, and request enrollment only if needed'
        return
    fi
    dkms generate_mok
    if ! mokutil --sb-state 2>/dev/null | grep -q 'SecureBoot enabled'; then return; fi
    # Ubuntu DKMS uses shim-signed by default. Respect administrator overrides.
    local mok_certificate=/var/lib/shim-signed/mok/MOK.der conf
    for conf in /etc/dkms/framework.conf /etc/dkms/framework.conf.d/*.conf; do
        [[ -f $conf ]] || continue
        # These are trusted root-owned files also sourced by DKMS itself.
        # shellcheck source=/dev/null
        source "$conf"
    done
    [[ -f $mok_certificate ]] || die 'DKMS certificate not found; check /etc/dkms/framework.conf'
    if mokutil --test-key "$mok_certificate" >/dev/null 2>&1; then log 'DKMS signing certificate already enrolled'; return; fi
    log 'Secure Boot needs MOK enrollment. Choose a one-time password at the next prompt.'
    log 'At the next boot: blue MOK Manager -> Enroll MOK -> Continue -> Yes -> enter that password.'
    log 'Modules will be installed now, but will not load until you confirm enrollment and boot again.'
    # Import directly: update-secureboot-policy skips enrollment before any DKMS module is registered.
    mokutil --import "$mok_certificate"
}
install_dkms() {
    local name=$1 version=$2 source=$3
    if dkms status "$name/$version" 2>/dev/null | grep -q "$name/"; then
        # Refuse to silently replace the source of any registered DKMS version,
        # including a previous build that is not installed for this kernel yet.
        if ((!DRY_RUN)); then diff -qr "$source" "/usr/src/$name-$version" >/dev/null || die "Different source already registered for $name/$version"; fi
    fi
    if dkms status "$name/$version" -k "$(uname -r)" 2>/dev/null | grep -q ': installed'; then
        log "DKMS installed: $name/$version for running kernel"
        return
    fi
    if ((DRY_RUN)); then log "Would install and sign DKMS $name/$version, AUTOINSTALL=yes"; return; fi
    install -d "$STATE/$component"
    if ! dkms status "$name/$version" 2>/dev/null | grep -q "$name/"; then
        printf '%s/%s\n' "$name" "$version" > "$STATE/$component/dkms-owned"
    fi
    copy_tree "$source" "/usr/src/$name-$version"
    if ! dkms status "$name/$version" 2>/dev/null | grep -q "$name/"; then dkms add "$name/$version"; fi
    dkms install "$name/$version" -k "$(uname -r)"
    update-initramfs -u -k "$(uname -r)"
}
rollback_files_check() {
    local hash path
    [[ -f $STATE/$component/files.tsv ]] || return 0
    while IFS=$'\t' read -r hash path; do
        [[ ! -e $path && ! -L $path ]] && continue
        if [[ $hash == link:* && -L $path && $(link_signature "$path") == "$hash" ]]; then continue; fi
        if [[ -f $path && ! -L $path && $(sha256sum "$path" | cut -d ' ' -f1) == "$hash" ]]; then continue; fi
        if [[ -L $STATE/$component/original$path && -L $path && $(readlink -- "$path") == "$(readlink -- "$STATE/$component/original$path")" ]]; then continue; fi
        if [[ -f $STATE/$component/original$path && ! -L $path ]] && cmp -s "$path" "$STATE/$component/original$path"; then continue; fi
        die "Rollback stopped: $path was edited; preserve it and resolve the difference first"
    done < "$STATE/$component/files.tsv"
}
rollback_files() {
    local hash path original="$STATE/$component/original"
    [[ -f $STATE/$component/files.tsv ]] || return 0
    while IFS=$'\t' read -r hash path; do
        if [[ -f $original$path || -L $original$path ]]; then
            # Remove a managed link before restoring a regular original (and vice versa).
            if [[ -L $path || -L $original$path ]]; then run rm -f -- "$path"; fi
            run cp -a -- "$original$path" "$path"
        else run rm -f -- "$path"; fi
    done < "$STATE/$component/files.tsv"
}
restore_services() {
    local record old unit active
    for record in "$STATE/$component/services/"*; do
        [[ -f $record ]] || continue
        old=$(head -1 "$record"); active=$(sed -n '2p' "$record"); unit=${record##*/}
        if [[ $old != masked && $old != masked-runtime ]]; then run systemctl unmask "$unit"; fi
        case "$old" in
            enabled|linked) run systemctl enable "$unit";;
            enabled-runtime|linked-runtime) run systemctl enable --runtime "$unit";;
            masked) run systemctl mask "$unit";;
            masked-runtime) run systemctl unmask "$unit"; run systemctl mask --runtime "$unit";;
            *) if [[ $(systemctl show "$unit" -p LoadState --value) != not-found ]]; then run systemctl disable "$unit"; fi;;
        esac
        if [[ $active == active ]]; then run systemctl start "$unit"; fi
    done
}
