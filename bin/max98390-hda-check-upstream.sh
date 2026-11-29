#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Diagnostic derived from the upstream check, without automatic removal.
set -euo pipefail
base="/lib/modules/$(uname -r)/kernel"
ready=true
smi=$(find "$base/drivers/platform/x86" -name 'serial-multi-instantiate.ko*' -print -quit)
if [[ -z $smi ]] || ! modinfo -F alias "$smi" | grep -q MAX98390; then
    echo 'Native MAX98390 multi-instance enumeration is missing.'
    ready=false
fi
native=$(find "$base/sound" -name 'snd-hda-scodec-max98390.ko*' -print -quit)
if [[ -z $native ]]; then echo 'Native MAX98390 HDA driver is missing.'; ready=false; fi
if $ready; then
    echo 'Native support may be available. Verify the ALC298 Samsung quirk and all four speakers before uninstalling DKMS.'
else
    echo 'Retain the DKMS workaround for this kernel.'
fi
