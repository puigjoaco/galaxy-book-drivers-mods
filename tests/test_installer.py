#!/usr/bin/python3
# SPDX-License-Identifier: GPL-2.0-only
import importlib.util
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('keyd_merge', ROOT / 'lib/keyd-merge.py')
keyd = importlib.util.module_from_spec(spec)
spec.loader.exec_module(keyd)


class KeydTests(unittest.TestCase):
    def test_create_and_repeat(self):
        text = keyd.merge('')
        self.assertEqual(text, keyd.merge(text))
        self.assertIn('0001:0001', text)

    def test_preserve_existing_settings(self):
        original = '[ids]\n0001:0001\n\n[main]\ncapslock = macro(capslock)\n\n[control+meta]\nx = y\n'
        result = keyd.merge(original)
        self.assertEqual(result.replace(keyd.BINDING + '\n', ''), original)
        self.assertEqual(result, keyd.merge(result))

    def test_refuse_conflict(self):
        with self.assertRaises(ValueError):
            keyd.merge('[ids]\n*\n[control+meta]\nf24 = esc\n')

    def test_refuse_other_keyboard(self):
        with self.assertRaises(ValueError):
            keyd.merge('[ids]\n1234:5678\n[main]\n')

    def test_refuse_duplicate(self):
        with self.assertRaises(ValueError):
            keyd.merge('[ids]\n*\n[control+meta]\n[control+meta]\n')


class JournalTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.directory = pathlib.Path(self.temp.name)
        self.source = self.directory / 'source'
        self.target = self.directory / 'target'
        self.source.write_text('new\n')

    def tearDown(self):
        self.temp.cleanup()

    def shell(self, code, check=True):
        prefix = f'source "{ROOT}/lib/common.sh"; STATE="{self.directory}/journal"; component=test; mkdir -p "$STATE/$component"; '
        return subprocess.run(['bash', '-c', prefix + code], cwd=self.directory, capture_output=True, text=True, check=check)

    def test_repeated_install_and_restore(self):
        self.target.write_text('original\n')
        self.shell('file_put source target')
        first = self.target.stat().st_mtime_ns
        self.shell('file_put source target')
        self.assertEqual(first, self.target.stat().st_mtime_ns)
        self.shell('rollback_files_check; rollback_files')
        self.assertEqual('original\n', self.target.read_text())

    def test_created_file_removed(self):
        self.shell('file_put source target; rollback_files_check; rollback_files')
        self.assertFalse(self.target.exists())

    def test_drift_blocks_both_directions(self):
        self.shell('file_put source target')
        self.target.write_text('user edit\n')
        self.assertNotEqual(0, self.shell('rollback_files_check', check=False).returncode)
        self.assertNotEqual(0, self.shell('file_put source target', check=False).returncode)
        self.assertEqual('user edit\n', self.target.read_text())

    def test_interrupted_write_restores_original(self):
        self.target.write_text('original\n')
        self.shell('snapshot target; record_file target deadbeef; rollback_files_check; rollback_files')
        self.assertEqual('original\n', self.target.read_text())

    def test_dry_run_writes_nothing(self):
        self.shell('DRY_RUN=1; file_put source target')
        self.assertFalse(self.target.exists())
        self.assertFalse((self.directory / 'journal/test/files.tsv').exists())

    def test_symlink_refused(self):
        self.target.symlink_to(self.source)
        self.assertNotEqual(0, self.shell('file_put source target', check=False).returncode)


class FlagTests(unittest.TestCase):
    def parse(self, args):
        code = f'source "{ROOT}/lib/common.sh"; parse_args "$@"; printf "%s\\n" "${{SELECTED[@]}}"'
        return subprocess.run(['bash', '-c', code, 'test', *args], capture_output=True, text=True)

    def test_selection_order_and_skip(self):
        result = self.parse(['--only', 'fnkeys,camera', '--only', 'speakers', '--skip', 'speakers'])
        self.assertEqual(0, result.returncode)
        self.assertEqual(['camera', 'fnkeys'], result.stdout.splitlines())

    def test_unknown_or_empty_selection_rejected(self):
        self.assertNotEqual(0, self.parse(['--only', 'unknown']).returncode)
        self.assertNotEqual(0, self.parse(['--only', 'camera', '--skip', 'camera']).returncode)


if __name__ == '__main__':
    unittest.main()
