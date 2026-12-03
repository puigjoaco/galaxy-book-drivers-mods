#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# shellcheck source=lib/common.sh
source "$REPO/lib/common.sh"
install_camera() {
    local ppa_key=23CBDB455F3792D18EF17E63A630CA96910990FF
    local aiqb_sha=fd7360c108ca668434526c2d91a342efd496ef3bcc69e8a5ff7efa42e8dd0965
    local target=/etc/camera/galaxybook-intel key_fingerprint
    local -a intel_packages=()
    packages ca-certificates curl gnupg dkms build-essential "linux-headers-$(uname -r)" shim-signed mokutil python3 v4l-utils psmisc
    secure_boot
    if ((DRY_RUN)); then
        log "Would fetch OEM PPA public key from keyserver.ubuntu.com and verify fingerprint $ppa_key"
    else
        curl --fail --silent --show-error --proto '=https' --max-time 60 "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x$ppa_key" -o "$WORK/oem.asc"
        install -d -m700 "$WORK/gnupg"
        [[ $(gpg --no-options --homedir "$WORK/gnupg" --batch --show-keys --with-colons "$WORK/oem.asc" | grep -c '^pub:') == 1 ]] || die 'OEM PPA key response must contain exactly one primary key'
        key_fingerprint=$(gpg --no-options --homedir "$WORK/gnupg" --batch --show-keys --with-colons "$WORK/oem.asc" | awk -F: '$1 == "fpr" {print $10; exit}')
        [[ $key_fingerprint == "$ppa_key" ]] || die 'Unexpected OEM PPA key fingerprint'
        gpg --no-options --homedir "$WORK/gnupg" --batch --yes --dearmor -o "$WORK/oem.gpg" "$WORK/oem.asc"
        file_put "$WORK/oem.gpg" /usr/share/keyrings/galaxybook-oem.gpg
    fi
    file_put "$REPO/config/camera/galaxybook-camera.sources" /etc/apt/sources.list.d/galaxybook-camera.sources
    file_put "$REPO/config/camera/oem-preferences" /etc/apt/preferences.d/galaxybook-camera
    file_put "$REPO/config/camera/tested-versions" /etc/apt/preferences.d/00-galaxybook-camera-tested-versions
    mapfile -t intel_packages < <(awk '/^Package:/ {name=$2} /^Pin: version/ {print name "=" $3}' "$REPO/config/camera/tested-versions")
    # Mask before package installation: only our on-demand relay may own the sensor.
    mask_service v4l2-relayd.service
    mask_service v4l2-relayd@.service
    packages "${intel_packages[@]}" linux-modules-ipu7-generic linux-modules-v4l2loopback-generic "linux-main-modules-ipu7-$(uname -r)" "linux-main-modules-v4l2loopback-$(uname -r)" gstreamer1.0-plugins-good gstreamer1.0-plugins-base
    install_dkms galaxybook-ov02e10 0.1.0 "$REPO/dkms/galaxybook-ov02e10-0.1.0"
    if ((DRY_RUN)); then
        log 'Would verify/download Microsoft Catalog sensor-driver 70.26100.0.13 CAB and extract only Samsung AIQB'
        log "AIQB required SHA256: $aiqb_sha"
        log 'Would copy packaged /etc/camera/ipu7x into separate custom config (no packaged config edits)'
    else
        [[ -d /etc/camera/ipu7x ]] || die 'IPU7x HAL configuration missing'
        # Do not import *.aiqb blindly from an old custom configuration.
        cp -a /etc/camera/ipu7x "$WORK/camera-config"
        cp "$REPO/config/camera/ov02e10-uf.json" "$WORK/camera-config/sensors/ov02e10-uf.json"
        if [[ -f $target/OV02E10_KADC832_LNL.aiqb && $(sha256sum "$target/OV02E10_KADC832_LNL.aiqb" | cut -d ' ' -f1) == "$aiqb_sha" ]]; then
            cp "$target/OV02E10_KADC832_LNL.aiqb" "$WORK/camera-config/OV02E10_KADC832_LNL.aiqb"
        else
            packages cabextract
            fetch 'https://catalog.s.download.windowsupdate.com/c/msdownload/update/driver/drvs/2024/11/14a4d428-f6bf-4280-830a-6f7b6e739f05_7b3808b5855317f990f10189a9602454e8ad54d5.cab' 957ae7cc929073023e69a267eafa27dfd982f9c374deca98bfb46646e50cf371 "$WORK/camera.cab"
            mkdir "$WORK/aiqb"
            cabextract -q -F OV02E10_KADC832_LNL.aiqb -d "$WORK/aiqb" "$WORK/camera.cab"
            printf '%s  %s\n' "$aiqb_sha" "$WORK/aiqb/OV02E10_KADC832_LNL.aiqb" | sha256sum -c - >/dev/null
            cp "$WORK/aiqb/OV02E10_KADC832_LNL.aiqb" "$WORK/camera-config/OV02E10_KADC832_LNL.aiqb"
        fi
        copy_tree "$WORK/camera-config" "$target"
    fi
    if ((DRY_RUN)); then file_put "$REPO/config/camera/ov02e10-uf.json" "$target/sensors/ov02e10-uf.json"; fi
    file_put "$REPO/config/camera/intel-wireplumber.conf" /etc/galaxybook-camera/intel-wireplumber.conf
    # Preserve an explicit mode selection on repeated installs.
    if [[ ! -f $STATE/camera/mode || $(cat "$STATE/camera/mode") == intel ]]; then
        file_put "$REPO/config/camera/intel-wireplumber.conf" /etc/wireplumber/wireplumber.conf.d/80-galaxybook-intel-camera.conf
    fi
    file_put "$REPO/bin/normalize-loopback-rate" /etc/galaxybook-camera/normalize-loopback-rate 755
    file_put "$REPO/bin/galaxybook-camera-mode" /usr/local/bin/galaxybook-camera-mode 755
    file_put "$REPO/bin/galaxybook-camera-rollback" /usr/local/bin/galaxybook-camera-rollback 755
    file_put "$REPO/bin/galaxybook-camera-sensor-rollback" /usr/local/bin/galaxybook-camera-sensor-rollback 755
    # Use the packaged options path, with its exact original saved for uninstall.
    file_text /etc/modprobe.d/v4l2loopback.conf 'options v4l2loopback devices=1 video_nr=50 exclusive_caps=1 card_label="Samsung Intel Camera"'
    file_text /etc/modules-load.d/v4l2-relayd.conf ''
    file_put "$REPO/config/camera/galaxybook-intel-camera.service" /etc/systemd/system/galaxybook-intel-camera.service
    run systemctl daemon-reload
    if [[ ! -f $STATE/camera/mode || $(cat "$STATE/camera/mode") == intel ]]; then enable_service galaxybook-intel-camera.service; fi
    log 'Camera is configured for the next boot. No running camera/audio services were restarted.'
}
install_speakers() {
    local source="$WORK/speaker-source"
    # Firmware-bearing source is fetched outside the public tree.
    packages dkms build-essential "linux-headers-$(uname -r)" shim-signed mokutil curl ca-certificates i2c-tools firmware-sof-signed alsa-ucm-conf
    secure_boot
    if ((DRY_RUN)); then
        log 'Would fetch the excluded Redrix DSP tables C file from pinned Andycodeman upstream and verify SHA256'
    else
        cp -a "$REPO/dkms/max98390-hda-1.0" "$source"
        fetch 'https://raw.githubusercontent.com/Andycodeman/samsung-galaxy-book-linux-fixes/4f3f39b036cca18bdab3c41da2160fdb3269e3ac/speaker-fix/src/max98390_hda_filters.c' 0171ee0f45f6bb338ad1f55603aa414bac7f82f65686e6a7b192f862d7d505b8 "$source/src/max98390_hda_filters.c"
    fi
    install_dkms max98390-hda 1.0 "$source"
    file_put "$REPO/bin/max98390-hda-i2c-setup.sh" /usr/local/sbin/max98390-hda-i2c-setup.sh 755
    file_put "$REPO/config/max98390-hda-i2c-setup.service" /etc/systemd/system/max98390-hda-i2c-setup.service
    run systemctl daemon-reload
    enable_service max98390-hda-i2c-setup.service
    file_put "$REPO/bin/max98390-hda-check-upstream.sh" /usr/local/sbin/max98390-hda-check-upstream.sh 755
    file_put "$REPO/config/max98390-hda-check-upstream.service" /etc/systemd/system/max98390-hda-check-upstream.service
    run systemctl daemon-reload
    enable_service max98390-hda-check-upstream.service
    log 'Speakers will use the signed DKMS modules and I2C setup service after boot.'
}
install_microphone() {
    packages firmware-sof-signed alsa-ucm-conf pipewire pipewire-bin pipewire-pulse wireplumber alsa-utils libspa-0.2-modules libpulse0 pulseaudio-utils python3
    file_put "$REPO/config/microphone/echo-cancel.args" /etc/galaxybook-microphone/echo-cancel.args
    file_put "$REPO/bin/galaxybook-microphone" /usr/local/bin/galaxybook-microphone 755
    file_put "$REPO/config/microphone/galaxybook-microphone.service" /etc/systemd/user/galaxybook-microphone.service
    link_put ../galaxybook-microphone.service /etc/systemd/user/pipewire.service.wants/galaxybook-microphone.service
    log 'Microphone: Galaxy Book Voice (WebRTC echo cancellation, noise suppression and high-pass; no extra automatic gain).'
    log 'Starts with PipeWire at login. To activate now: systemctl --user daemon-reload && systemctl --user start galaxybook-microphone.service'
    log 'No audio server is restarted. Headset/USB/Bluetooth inputs remain selectable.'
}
# Only this filter is stopped; PipeWire, WirePlumber and applications keep running.
microphone_user_units() {
    local action=$1 runtime account mic_uid
    for runtime in /run/user/[0-9]*; do
        [[ -S $runtime/bus ]] || continue
        mic_uid=${runtime##*/}
        account=$(getent passwd "$mic_uid" | cut -d: -f1)
        [[ -n $account ]] || continue
        if [[ $action == daemon-reload ]]; then
            run runuser -u "$account" -- env XDG_RUNTIME_DIR="$runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/bus" systemctl --user daemon-reload
        else
            run runuser -u "$account" -- env XDG_RUNTIME_DIR="$runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/bus" systemctl --user "$action" galaxybook-microphone.service
        fi
    done
}
install_fnkeys() {
    local file
    packages acpid keyd libnotify-bin v4l-utils qdbus-qt6 python3
    for file in galaxybook-fnkey galaxybook-camera-toggle galaxybook-touchpad-toggle; do
        file_put "$REPO/bin/$file" "/usr/local/bin/$file" 755
    done
    for file in "$REPO/config/fnkeys/galaxybook-"*; do file_put "$file" "/etc/acpi/events/${file##*/}"; done
    file_put "$REPO/config/fnkeys/61-galaxybook-touchpad-key.hwdb" /etc/udev/hwdb.d/61-galaxybook-touchpad-key.hwdb
    if ((DRY_RUN)); then
        python3 "$REPO/lib/keyd-merge.py" /etc/keyd/default.conf --check
    else
        python3 "$REPO/lib/keyd-merge.py" /etc/keyd/default.conf "$WORK/keyd.conf"
        file_put "$WORK/keyd.conf" /etc/keyd/default.conf
    fi
    if [[ $CHANGED == 1 ]]; then
        run systemd-hwdb update
        run udevadm trigger --subsystem-match=input
    fi
    enable_service acpid.service
    enable_service keyd.service
    log 'Fn keys: active local graphical session on seat0 is detected via loginctl at every keypress.'
}
install_libcamera() {
    local current package name build="$WORK/libcamera" version=0.7.0-1ubuntu2+galaxybook1
    local -a names=(libcamera0.7 libcamera-ipa libcamera-tools libcamera-v4l2 gstreamer1.0-libcamera) debs=()
    current=$(dpkg-query -W -f='${Version}' libcamera0.7 2>/dev/null || true)
    if [[ $current == "$version" ]]; then
        for name in "${names[@]}"; do
            [[ $(dpkg-query -W -f='${Version}' "$name" 2>/dev/null || true) == "$version" ]] || die 'Partial patched libcamera installation; restore a consistent package set first'
        done
        log 'Patched libcamera already installed; preserving package versions'
    elif ((DRY_RUN)); then
        log 'Would fetch checksum-verified Ubuntu libcamera 0.7.0 source + Debian packaging, apply complete patch, build local .debs and install five packages'
    else
        [[ -z $current || $current == 0.7.0-1ubuntu2 ]] || die 'libcamera has a different version; refusing to overwrite it with the tested ABI'
        packages curl ca-certificates build-essential devscripts dpkg-dev patch
        mkdir -p "$build"
        fetch https://archive.ubuntu.com/ubuntu/pool/main/libc/libcamera/libcamera_0.7.0.orig.tar.gz ebd90a3aa2ca87a39323ffb7a4f5bbf72090b43a2431133759620b63e982db87 "$WORK/libcamera.tar.gz"
        fetch https://archive.ubuntu.com/ubuntu/pool/main/libc/libcamera/libcamera_0.7.0-1ubuntu2.debian.tar.xz 0ee3195d74ad85b089c62eb7b2904023f8556544b2d9dbcc67aa834ddde5a09e "$WORK/debian.tar.xz"
        tar --extract --gzip --file "$WORK/libcamera.tar.gz" --directory "$build" --strip-components=1 --no-same-owner
        tar --extract --xz --file "$WORK/debian.tar.xz" --directory "$build" --no-same-owner
        # Apply Ubuntu's existing quilt series before the local diff.
        (cd "$build" && dpkg-source --before-build .)
        patch -d "$build" -p1 < "$REPO/patches/libcamera-0.7.0-galaxybook.patch"
        patch -d "$build" -p1 < "$REPO/patches/libcamera-debian-nodoc.patch"
        # dch preserves Ubuntu's package-maintainer identity; no local user/email enters output.
        (cd "$build" && dch --newversion "$version" --distribution resolute --maintmaint 'Galaxy Book OV02E10 orientation, Bayer format and EGL demosaic fixes.')
        apt-get -y --no-remove --no-install-recommends build-dep --build-profiles=nodoc "$build"
        local heavy_bin user_home
        heavy_bin=$(command -v heavy || true)
        if [[ -z $heavy_bin && -n ${SUDO_USER:-} ]]; then
            user_home=$(getent passwd "$SUDO_USER" | cut -d: -f6)
            [[ ! -x $user_home/.local/bin/heavy ]] || heavy_bin="$user_home/.local/bin/heavy"
        fi
        if [[ -n $heavy_bin ]]; then
            (cd "$build" && "$heavy_bin" env DEB_BUILD_PROFILES=nodoc dpkg-buildpackage -b -us -uc)
        else
            (cd "$build" && DEB_BUILD_PROFILES=nodoc dpkg-buildpackage -b -us -uc)
        fi
        install -d "$STATE/libcamera"
        if [[ ! -f $STATE/libcamera/packages.tsv ]]; then
            for name in "${names[@]}"; do
                current=$(dpkg-query -W -f='${Version}' "$name" 2>/dev/null || true)
                printf '%s\t%s\n' "$name" "${current:-0.7.0-1ubuntu2}" >> "$STATE/libcamera/packages.tsv"
            done
        fi
        for name in "${names[@]}"; do
            package="$WORK/${name}_${version}_amd64.deb"
            [[ -f $package ]] || die "Expected build output absent: $name"
            debs+=("$package")
        done
        apt-get -y --no-remove --allow-change-held-packages install "${debs[@]}"
    fi
    if ((!DRY_RUN)); then
        install -d "$STATE/libcamera"
        if [[ ! -f $STATE/libcamera/new-holds ]]; then
            apt-mark showhold > "$WORK/prior-holds"
            for name in "${names[@]}"; do grep -qx "$name" "$WORK/prior-holds" || echo "$name"; done > "$STATE/libcamera/new-holds"
        fi
    fi
    run apt-mark hold "${names[@]}"
    file_put "$REPO/config/camera/ov02e10.yaml" /etc/libcamera/ipa/simple/ov02e10.yaml
    log 'Alternative libcamera mode: local packages held. Review upstream security updates manually.'
}
rollback_libcamera() {
    local name version
    local -a versions=() holds=()
    if [[ -f $STATE/libcamera/packages.tsv ]]; then
        while IFS=$'\t' read -r name version; do
            if [[ $(dpkg-query -W -f='${Version}' "$name" 2>/dev/null || true) != "$version" ]]; then versions+=("$name=$version"); fi
        done < "$STATE/libcamera/packages.tsv"
        # Simulate first; retain the complete rollback journal if versions disappeared.
        if ((${#versions[@]})); then
            run apt-get --simulate --no-remove --allow-downgrades --allow-change-held-packages install "${versions[@]}"
            run apt-get -y --no-remove --allow-downgrades --allow-change-held-packages install "${versions[@]}"
        fi
    fi
    if [[ -f $STATE/libcamera/new-holds ]]; then
        mapfile -t holds < "$STATE/libcamera/new-holds"
        ((${#holds[@]} == 0)) || run apt-mark unhold "${holds[@]}"
    fi
}

install_runtime() {
    local file
    component=runtime
    CHANGED=0
    for file in uninstall.sh lib/common.sh lib/components.sh lib/session.sh; do
        file_put "$REPO/$file" "/usr/local/lib/galaxybook-linux/$file" "$([[ $file == uninstall.sh ]] && echo 755 || echo 644)"
    done
    # session.sh has a stable path for ACPI/keyd helpers.
    file_put "$REPO/lib/session.sh" /usr/local/lib/galaxybook-linux/session.sh
}

install_touchpad() {
    packages python3
    merge_config quirks /etc/libinput/local-overrides.quirks
    log 'Touchpad: keyd virtual keyboard marked internal. Log out and in to activate disable-while-typing.'
}
merge_config() {
    local kind=$1 path=$2 mode=644
    if ((DRY_RUN)); then
        python3 "$REPO/lib/config-merge.py" "$kind" "$path" --check
    else
        python3 "$REPO/lib/config-merge.py" "$kind" "$path" "$WORK/merged.conf"
        if [[ -f $path ]]; then mode=$(stat -c %a "$path"); fi
        file_put "$WORK/merged.conf" "$path" "$mode"
    fi
}
install_wifi() {
    # Intel BE201 Wi-Fi 7 multi-link (MLO) on kernel 7.0.0-44 repeatedly hits
    # iwlmld's link-selection WARNING and reconnects across mesh access points,
    # freezing real-time streams. Wi-Fi 6 at 160 MHz keeps ample bandwidth.
    file_text /etc/modprobe.d/galaxybook-wifi.conf '# galaxybook-linux: avoid unstable Wi-Fi 7 multi-link operation
options iwlwifi disable_11be=1'
    log 'Wi-Fi: Wi-Fi 7 multi-link disabled for iwlwifi. Takes effect after the next boot or Wi-Fi driver reload.'
}
install_fingerprint() {
    local revision=f0234b3d81c6f90e1808f2854c2e6a3e63836a3b
    local prefix=/opt/galaxybook-fprint/f0234b3/lib source="$WORK/libfprint" pid listing
    packages fprintd libpam-fprintd python3
    # Refuse drift before activating an existing isolated library.
    rollback_files_check
    if [[ -f $STATE/fingerprint/library-built && -f $prefix/libfprint-2.so.2.0.0 && -L $prefix/libfprint-2.so.2 ]]; then
        file_put "$prefix/libfprint-2.so.2.0.0" "$prefix/libfprint-2.so.2.0.0"
        link_put libfprint-2.so.2.0.0 "$prefix/libfprint-2.so.2"
        log 'Pinned egismoc library already installed'
    elif ((DRY_RUN)); then
        log "Would fetch libfprint-egismoc-sdcp branch egismoc-sdcp, verify commit $revision and build only egismoc (TOD disabled)"
        log "Would install only $prefix/libfprint-2.so.2.0.0 and its SONAME symlink (journaled)"
    else
        packages git ca-certificates build-essential meson ninja-build pkg-config libglib2.0-dev libgusb-dev libssl-dev libjson-glib-dev libusb-1.0-0-dev
        git init -q "$source"
        git -C "$source" remote add origin https://github.com/david-bartlett/libfprint-egismoc-sdcp
        git -C "$source" fetch --depth=1 origin "$revision"
        git -C "$source" checkout --detach FETCH_HEAD
        [[ $(git -C "$source" rev-parse HEAD) == "$revision" ]] || die 'Unexpected libfprint source revision'
        meson setup "$source/build" "$source" --buildtype=release -Ddrivers=egismoc -Dtod=false -Ddoc=false -Dintrospection=false -Dgtk-examples=false -Dinstalled-tests=false -Dudev_rules=disabled -Dudev_hwdb=disabled
        meson compile -C "$source/build"
        file_put "$source/build/libfprint/libfprint-2.so.2.0.0" "$prefix/libfprint-2.so.2.0.0"
        link_put libfprint-2.so.2.0.0 "$prefix/libfprint-2.so.2"
        touch "$STATE/fingerprint/library-built"
    fi
    file_text /etc/systemd/system/fprintd.service.d/galaxybook-sdcp.conf "[Service]
Environment=LD_LIBRARY_PATH=$prefix"
    if ((FINGERPRINT_SDDM)); then merge_config pam /etc/pam.d/sddm; fi
    # Always reactivate so a retry after a partial install loads the isolated library.
    run systemctl daemon-reload
    run systemctl restart fprintd.service
    if ((DRY_RUN)); then
        log 'Would verify fprintd-list detects Egis Technology (LighTuning) Match-on-Chip and fprintd maps the isolated library'
    else
        # Listing is read-only; no enrollment or template deletion is automated.
        listing=$(fprintd-list "${SUDO_USER:-root}" 2>&1) || die "fprintd listing failed: $listing"
        log "$listing"
        [[ $listing == *'Egis Technology (LighTuning) Match-on-Chip'* ]] || die 'Expected Egis fingerprint sensor not detected'
        pid=$(systemctl show fprintd.service -p MainPID --value)
        [[ $pid =~ ^[1-9][0-9]*$ ]] || die 'fprintd exited before library verification; inspect its journal'
        grep -Fq "$prefix/libfprint-2.so.2.0.0" "/proc/$pid/maps" || die 'fprintd did not load the isolated library'
    fi
    log 'Fingerprint: community experimental driver. Enrollment is manual; see README for authentication and Windows Hello limitations.'
}
