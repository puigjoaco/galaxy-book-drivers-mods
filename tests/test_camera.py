#!/usr/bin/python3
# SPDX-License-Identifier: GPL-2.0-only
"""Exercise the privacy toggle without changing host services or /run."""
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


class CameraToggleTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = pathlib.Path(self.temp.name)
        self.marker = self.directory / 'galaxybook-camera-blocked'
        self.calls = self.directory / 'calls'
        policy = self.directory / 'policy'
        policy.touch()
        session = self.directory / 'session.sh'
        session.write_text('graphical_session() { user=test; uid=1000; }\n')
        script = (ROOT / 'bin/galaxybook-camera-toggle').read_text()
        script = script.replace('/run/galaxybook-camera-', str(self.directory / 'galaxybook-camera-'))
        script = script.replace('/etc/wireplumber/wireplumber.conf.d/80-galaxybook-intel-camera.conf', str(policy))
        script = script.replace('/usr/local/lib/galaxybook-linux/session.sh', str(session))
        # Record marker state at each service operation; leave real flock/date intact.
        mocks = f'''
systemctl() {{
    if [[ $1 == is-enabled ]]; then return 0; fi
    if [[ -f '{self.marker}' ]]; then state=blocked; else state=unblocked; fi
    printf '%s %s\\n' "$1" "$state" >> '{self.calls}'
}}
runuser() {{ :; }}
'''
        self.script = self.directory / 'toggle'
        self.script.write_text(script.replace('set -u\n', 'set -u\n' + mocks))

    def toggle(self):
        subprocess.run(['bash', str(self.script)], check=True, capture_output=True, timeout=5)

    def test_block_marker_precedes_stop_and_unblock_precedes_start(self):
        self.toggle()
        self.assertTrue(self.marker.exists())
        self.assertEqual('stop blocked\n', self.calls.read_text())
        (self.directory / 'galaxybook-camera-toggle.last').write_text('0\n')
        self.toggle()
        self.assertFalse(self.marker.exists())
        self.assertEqual('stop blocked\nstart unblocked\n', self.calls.read_text())

    def test_duplicate_key_event_does_not_unblock(self):
        self.toggle()
        self.toggle()
        self.assertTrue(self.marker.exists())
        self.assertEqual('stop blocked\n', self.calls.read_text())
