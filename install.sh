#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/components.sh
source "$REPO/lib/components.sh"
parse_args "$@"
preflight
install_runtime
for component in "${SELECTED[@]}"; do
    log "== $component =="
    CHANGED=0
    if ((!DRY_RUN)); then install -d "$STATE/$component"; fi
    # Placeholder only for dry-run, which never writes or downloads.
    WORK=${WORK:-/nonexistent/dry-run}
    "install_$component"
    if ((!DRY_RUN)); then touch "$STATE/$component/installed"; fi
done
log 'Done. No reboot was performed. Reboot when convenient to activate modules and services.'
log 'If MOK enrollment was requested, confirm it on the blue screen before testing hardware.'
