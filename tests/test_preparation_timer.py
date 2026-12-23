"""Verify the daily publication timer without installing a service on the host."""
import contextlib
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import call, patch

from scripts import preparation_timer as timer


class PreparationTimerTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name)
        self.project = self.base / 'Research 100% "project" $USER'
        self.publisher = self.project / 'scripts/preparation_publish.py'
        self.publisher.parent.mkdir(parents=True)
        self.publisher.touch()
        self.units = self.base / 'units'
        self.timer_path = self.units / (timer.UNIT + '.timer')
        self.service_path = self.units / (timer.UNIT + '.service')

    def documents(self, **values):
        options = dict(hour=0, minute=0, timezone='Asia/Singapore')
        options.update(values)
        return timer.render(self.project, Path(sys.executable), **options)

    def install(self, **options):
        with contextlib.redirect_stdout(io.StringIO()):
            timer.install(self.project, self.units, self.documents(), **options)

    def test_cli_defaults_and_dry_run(self):
        stream = io.StringIO()
        with patch.object(timer, 'PROJECT', self.project), patch.object(
                sys, 'argv', ['timer', '--unit-dir', str(self.units), '--dry-run']), patch.object(
                timer.subprocess, 'run') as command, contextlib.redirect_stdout(stream):
            timer.main()
        text = stream.getvalue()
        self.assertIn('OnCalendar=*-*-* 00:00:00 Asia/Singapore', text)
        self.assertIn('Persistent=true', text)
        self.assertIn('WantedBy=timers.target', text)
        self.assertIn('UMask=0077', text)
        self.assertIn('ExecStart=":' + sys.executable + '"', text)
        self.assertIn(r'100%% \"project\" $USER/scripts/preparation_publish.py" "preview"', text)
        self.assertNotIn('approve', text)
        self.assertNotIn('--publish-timestamp-only', text)
        self.assertFalse(self.units.exists())
        command.assert_not_called()

    def test_timestamp_publication_opt_in_changes_only_the_service_command(self):
        with (patch.object(timer, 'PROJECT', self.project),
              patch.object(sys, 'argv', ['timer', '--unit-dir', str(self.units), '--no-enable', '--publish-timestamp-only']),
              contextlib.redirect_stdout(io.StringIO())):
            timer.main()
        docs = self.documents()
        self.assertEqual(self.timer_path.read_text(), timer.marked(self.project, docs[timer.UNIT + '.timer']))
        service = docs[timer.UNIT + '.service'].replace('"--notify"', '"--publish-timestamp-only" "--notify"')
        self.assertEqual(self.service_path.read_text(), timer.marked(self.project, service))

    def test_full_sha_passed_and_invalid_schedule_fails(self):
        sha = 'abc12345' * 5
        docs = self.documents(include_commit=sha, timezone='UTC', hour=14, minute=2)
        self.assertIn('"preview" "--include-commit" "' + sha + '"', docs[timer.UNIT + '.service'])
        self.assertIn('14:02:00 UTC', docs[timer.UNIT + '.timer'])
        for opts in (dict(hour=24), dict(minute=-1), dict(timezone='UTC\n'), dict(timezone='Missing/Timezone'),
                     dict(include_commit='HEAD'), dict(include_commit='a' * 41)):
            with self.subTest(opts=opts), self.assertRaises(ValueError):
                self.documents(**opts)
        with self.assertRaises(ValueError):
            timer.unit_arg('path\nExecStartPost=echo')

    def test_optional_ssh_path_is_quoted_and_does_not_require_reading_the_key(self):
        missing = self.base / 'private % "key"'
        text = self.documents(ssh_identity=missing)[timer.UNIT + '.service']
        self.assertIn('Environment=' + timer.unit_arg(f'ACCTREPL_SSH_IDENTITY={missing}'), text)
        self.assertFalse(missing.exists())
        with self.assertRaisesRegex(ValueError, 'absolute'):
            self.documents(ssh_identity='relative/key')

    def test_repeat_preserves_units_and_updates_a_managed_schedule(self):
        with patch.object(timer.subprocess, 'run') as command:
            self.install(enable=False)
            old = self.timer_path.stat()
            self.install(enable=False)
            self.assertEqual((old.st_ino, old.st_mtime_ns),
                             (self.timer_path.stat().st_ino, self.timer_path.stat().st_mtime_ns))
            with contextlib.redirect_stdout(io.StringIO()):
                timer.install(self.project, self.units, self.documents(hour=12), enable=False)
            self.assertIn('12:00:00 Asia/Singapore', self.timer_path.read_text())
            command.assert_not_called()

    def test_unmanaged_or_edited_file_blocks_entire_install(self):
        self.units.mkdir()
        for text in ('owned by another application', timer.marked(self.project, 'a') + 'b',
                     timer.marked(self.base, 'a')):
            self.timer_path.write_text(text)
            with self.subTest(text=text), self.assertRaisesRegex(ValueError, 'independently'):
                self.install(enable=False)
            self.assertEqual(self.timer_path.read_text(), text)
            self.assertFalse(self.service_path.exists())

    def test_symlink_rejected_before_writing(self):
        other = self.base / 'elsewhere'
        other.mkdir()
        self.units.symlink_to(other, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'symlinks'):
            self.install(enable=False)
        self.units.unlink()
        self.units.mkdir()
        self.timer_path.symlink_to(other / 'unrelated')
        with self.assertRaisesRegex(ValueError, 'regular unit'):
            self.install(enable=False)
        self.assertFalse(self.service_path.exists())
        self.assertFalse((other / 'unrelated').exists())
        self.publisher.unlink()
        stub = other / 'elsewhere.py'
        stub.touch()
        self.publisher.symlink_to(stub)
        with self.assertRaisesRegex(ValueError, 'regular preview publisher'):
            self.documents()

    def test_systemctl_targets_only_managed_timer(self):
        with patch.object(timer.subprocess, 'run') as command:
            with self.assertRaisesRegex(ValueError, 'custom unit directory'):
                self.install()
            command.assert_not_called()
            with patch.object(timer, 'unit_directory', return_value=self.units):
                self.install()
            self.assertEqual(command.call_args_list, [
                call(['systemctl', '--user', 'daemon-reload'], check=True),
                call(['systemctl', '--user', 'enable', '--now', timer.UNIT + '.timer'], check=True),
            ])


if __name__ == '__main__':
    unittest.main()
