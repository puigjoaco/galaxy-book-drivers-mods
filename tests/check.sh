#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
shellcheck -x install.sh uninstall.sh lib/*.sh bin/max98390*.sh tests/check.sh
for helper in bin/galaxybook-*; do
    if [[ $(head -n1 "$helper") == '#!/bin/bash' ]]; then shellcheck -x "$helper"; fi
done
# DKMS provides these variables when loading its configuration fragments.
shellcheck -s bash -e SC2154,SC2034 dkms/*/dkms.conf
python3 -B -m unittest discover -s tests -p 'test_*.py' -v
python3 - <<'PY'
import ast
from pathlib import Path
for file in [Path('bin/normalize-loopback-rate'), Path('lib/keyd-merge.py'), Path('lib/config-merge.py'), Path('bin/galaxybook-microphone')]:
    ast.parse(file.read_text())
PY
