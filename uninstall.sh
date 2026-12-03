#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/components.sh
source "$REPO/lib/components.sh"
parse_args "$@"
preflight
# Check every selected managed file before mutating any component.
component=runtime
rollback_files_check
for component in "${SELECTED[@]}"; do rollback_files_check; done
for ((i=${#SELECTED[@]}-1; i>=0; i--)); do
    component=${SELECTED[$i]}
    log "== rollback $component =="
    [[ -d $STATE/$component ]] || { log 'No installer journal; leaving existing setup untouched'; continue; }
    case "$component" in
        camera)
            if [[ -f $STATE/camera/services/galaxybook-intel-camera.service ]]; then run systemctl stop galaxybook-intel-camera.service; fi;;
        speakers)
            if [[ -f $STATE/speakers/services/max98390-hda-i2c-setup.service ]]; then run systemctl stop max98390-hda-i2c-setup.service; fi;;
        microphone)
            if [[ -f /etc/systemd/user/galaxybook-microphone.service ]]; then microphone_user_units stop; fi;;
        libcamera) rollback_libcamera;;
    esac
    if [[ -f $STATE/$component/dkms-owned ]]; then
        read -r dkms_module < "$STATE/$component/dkms-owned"
        if dkms status "$dkms_module" 2>/dev/null | grep -q "${dkms_module%/*}/"; then
            run dkms remove "$dkms_module" --all
            run update-initramfs -u -k all
        fi
    fi
    # Disable only an installer-created unit; pre-existing enablement is restored below.
    case "$component" in
        camera)
            if [[ -f $STATE/camera/services/galaxybook-intel-camera.service ]]; then run systemctl disable galaxybook-intel-camera.service; fi;;
        speakers)
            for unit in max98390-hda-i2c-setup.service max98390-hda-check-upstream.service; do
                if [[ -f $STATE/speakers/services/$unit ]]; then run systemctl disable "$unit"; fi
            done;;
    esac
    rollback_files
    run systemctl daemon-reload
    restore_services
    if [[ $component == microphone ]]; then microphone_user_units daemon-reload; fi
    if [[ $component == fingerprint ]]; then run systemctl restart fprintd.service; fi
    if [[ $component == fnkeys ]]; then run systemd-hwdb update; run udevadm trigger --subsystem-match=input; fi
    if ((!DRY_RUN)); then rm -rf -- "${STATE:?}/${component:?}"; fi
done
# Remove the shared runtime only after the last component journal is gone.
remaining=0
for component in "${COMPONENTS[@]}"; do
    if [[ -d $STATE/$component && " ${SELECTED[*]} " != *" $component "* ]]; then remaining=1; fi
done
if ((remaining == 0)); then
    component=runtime
    rollback_files_check
    rollback_files
    if ((!DRY_RUN)); then rm -rf -- "${STATE:?}/runtime"; fi
fi
run systemctl daemon-reload
log 'Rollback complete. Installed APT dependencies and MOK keys are retained; no autoremove was run.'
log 'No modules were forcibly unloaded and no desktop/session was restarted. Reboot when convenient.'
