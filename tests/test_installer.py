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

config_spec = importlib.util.spec_from_file_location('config_merge', ROOT / 'lib/config-merge.py')
config = importlib.util.module_from_spec(config_spec)
config_spec.loader.exec_module(config)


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


class ConfigTests(unittest.TestCase):
    setUp = JournalTests.setUp
    tearDown = JournalTests.tearDown

    def shell(self, code, check=True):
        prefix = f'REPO="{ROOT}"; source "$REPO/lib/components.sh"; STATE="{self.directory}/journal"; component=test; mkdir -p "$STATE/$component"; '
        return subprocess.run(['bash', '-c', prefix + code], cwd=self.directory, capture_output=True, text=True, check=check)

    def install_merge(self, kind):
        return self.shell(f'WORK="{self.directory}"; merge_config {kind} "{self.target}"')

    def test_pam_idempotent_restore_and_drift(self):
        original = '# custom SDDM\nauth requisite pam_nologin.so\nauth required pam_succeed_if.so user != root quiet_success\n@include common-auth\n@include common-account\n'
        self.target.write_text(original)
        self.target.chmod(0o640)
        self.install_merge('pam')
        expected = original.replace('@include common-auth', config.PAM_LINE + '\n@include common-auth')
        self.assertEqual(expected, self.target.read_text())
        self.assertEqual(0o640, self.target.stat().st_mode & 0o777)
        first = self.target.stat().st_mtime_ns
        self.install_merge('pam')
        self.assertEqual(first, self.target.stat().st_mtime_ns)
        self.shell('rollback_files_check; rollback_files')
        self.assertEqual(original, self.target.read_text())
        self.shell('rm -- "$STATE/$component/files.tsv"')
        self.install_merge('pam')
        self.target.write_text(expected + '# user edit\n')
        self.assertNotEqual(0, self.shell('rollback_files_check', check=False).returncode)
        result = self.shell(f'WORK="{self.directory}"; merge_config pam "{self.target}"', check=False)
        self.assertNotEqual(0, result.returncode)
        self.assertTrue(self.target.read_text().endswith('# user edit\n'))

    def test_quirks_idempotent_restore_and_drift(self):
        original = '# custom\n[another device]\nMatchName=Other device\nAttrKeyboardIntegration=external\n'
        self.target.write_text(original)
        self.install_merge('quirks')
        self.assertTrue(self.target.read_text().startswith(original))
        first = self.target.stat().st_mtime_ns
        self.install_merge('quirks')
        self.assertEqual(first, self.target.stat().st_mtime_ns)
        self.shell('rollback_files_check; rollback_files')
        self.assertEqual(original, self.target.read_text())
        self.shell('rm -- "$STATE/$component/files.tsv"')
        self.install_merge('quirks')
        self.target.write_text(self.target.read_text() + '# user edit\n')
        self.assertNotEqual(0, self.shell('rollback_files_check', check=False).returncode)
        result = self.shell(f'WORK="{self.directory}"; merge_config quirks "{self.target}"', check=False)
        self.assertNotEqual(0, result.returncode)

    def test_new_quirks_removed(self):
        self.install_merge('quirks')
        self.shell('rollback_files_check; rollback_files')
        self.assertFalse(self.target.exists())

    def test_merge_conflicts_and_pam_order(self):
        with self.assertRaises(ValueError):
            config.merge_pam('@include common-auth\nauth required pam_nologin.so\n')
        self.assertIn(config.PAM_LINE, config.merge_pam(
            'auth required pam_succeed_if.so user != root quiet_success\n'
            '@include common-auth\n-auth optional pam_kwallet5.so\n'))
        with self.assertRaises(ValueError):
            config.merge_pam('@include common-auth\nauth sufficient pam_fprintd.so\n')
        with self.assertRaises(ValueError):
            config.merge_pam('@include common-auth\n@include common-auth\n')
        with self.assertRaises(ValueError):
            config.merge_pam('')
        with self.assertRaises(ValueError):
            config.merge_quirks('[keyd internal keyboard]\nMatchName=Other\n')
        with self.assertRaises(ValueError):
            config.merge_quirks(config.QUIRK + config.QUIRK)
        self.assertEqual(config.QUIRK, config.merge_quirks(config.QUIRK))

    def test_merge_dry_run_no_writes(self):
        self.target.write_text('@include common-auth\n')
        self.shell(f'DRY_RUN=1; merge_config pam "{self.target}"')
        self.assertEqual('@include common-auth\n', self.target.read_text())
        self.assertFalse((self.directory / 'journal/test/files.tsv').exists())

    def test_fingerprint_pam_dispatch_is_opt_in(self):
        # Exercise the real component dispatch without packages, system paths or services.
        code = ('DRY_RUN=1; WORK=/nonexistent/dry-run; component=fingerprint; '
                'packages() { :; }; rollback_files_check() { :; }; '
                'file_text() { :; }; merge_config() { echo "MERGE:$1:$2"; }; '
                'install_fingerprint')
        self.assertNotIn('MERGE:pam', self.shell(code).stdout)
        self.assertIn('MERGE:pam:/etc/pam.d/sddm', self.shell('FINGERPRINT_SDDM=1; ' + code).stdout)

    def test_managed_link_created_restored_and_drift(self):
        path = str(self.target)
        self.shell(f'link_put library "{path}"')
        first = self.target.lstat().st_mtime_ns
        self.shell(f'link_put library "{path}"; rollback_files_check')
        self.assertEqual(first, self.target.lstat().st_mtime_ns)
        self.target.unlink()
        self.target.symlink_to('edited')
        self.assertNotEqual(0, self.shell('rollback_files_check', check=False).returncode)
        self.assertNotEqual(0, self.shell(f'link_put library "{path}"', check=False).returncode)
        self.target.unlink()
        self.target.symlink_to('library')
        self.shell('rollback_files_check; rollback_files')
        self.assertFalse(self.target.is_symlink())

    def test_managed_link_restores_original_file_or_link(self):
        self.target.write_text('original\n')
        self.shell(f'link_put library "{self.target}"; rollback_files_check; rollback_files')
        self.assertEqual('original\n', self.target.read_text())
        # A fresh journal preserves even an inherited dangling SONAME link.
        self.target.unlink()
        self.target.symlink_to('original-library')
        self.shell(f'component=other; mkdir -p "$STATE/$component"; link_put library "{self.target}"; rollback_files_check; rollback_files')
        self.assertEqual('original-library', str(self.target.readlink()))


class FlagTests(unittest.TestCase):
    def parse(self, args):
        code = f'source "{ROOT}/lib/common.sh"; parse_args "$@"; printf "%s\\n" "${{SELECTED[@]}}"'
        return subprocess.run(['bash', '-c', code, 'test', *args], capture_output=True, text=True)

    def test_selection_order_and_skip(self):
        result = self.parse(['--only', 'fnkeys,camera', '--only', 'speakers', '--skip', 'speakers'])
        self.assertEqual(0, result.returncode)
        self.assertEqual(['camera', 'fnkeys'], result.stdout.splitlines())

    def test_new_components_and_pam_opt_in(self):
        result = self.parse(['--only', 'touchpad,fingerprint'])
        self.assertEqual(['fingerprint', 'touchpad'], result.stdout.splitlines())
        result = self.parse(['--only', 'wifi'])
        self.assertEqual(['wifi'], result.stdout.splitlines())
        result = self.parse(['--only', 'fingerprint', '--fingerprint-sddm'])
        self.assertEqual(0, result.returncode)
        self.assertNotEqual(0, self.parse(['--only', 'touchpad', '--fingerprint-sddm']).returncode)
        result = subprocess.run(['bash', '-c', f'source "{ROOT}/lib/common.sh"; parse_args; echo "$FINGERPRINT_SDDM"'], capture_output=True, text=True)
        self.assertEqual('0', result.stdout.strip())

    def test_unknown_or_empty_selection_rejected(self):
        self.assertNotEqual(0, self.parse(['--only', 'unknown']).returncode)
        self.assertNotEqual(0, self.parse(['--only', 'camera', '--skip', 'camera']).returncode)


if __name__ == '__main__':
    unittest.main()
