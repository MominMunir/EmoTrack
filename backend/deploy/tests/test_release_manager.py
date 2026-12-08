"""No SSH, sudo, pip installs, models, or real services are used by these tests."""
import io
from contextlib import nullcontext
from pathlib import Path
import tarfile
import tempfile
import unittest
from types import SimpleNamespace
from unittest.mock import patch

from backend.deploy import release_manager as manager


class ArchiveTests(unittest.TestCase):
    def test_source_allowlist(self):
        for name in ('backend/app.py', 'backend/tests/test_auth.py', 'backend/requirements.txt'):
            manager.validate_member(tarfile.TarInfo(name))

    def test_secrets_assets_and_traversal_rejected(self):
        for name in ('backend/.env', 'backend/key.pem', 'assets/model.tflite',
                     '../backend/app.py', '/backend/app.py', 'backend/../app.py',
                     'backend/deploy/emotrack.service'):
            with self.subTest(name=name), self.assertRaises(RuntimeError):
                manager.validate_member(tarfile.TarInfo(name))

    def test_links_rejected(self):
        for kind in (tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.DIRTYPE):
            member = tarfile.TarInfo('backend/app.py')
            member.type = kind
            with self.assertRaises(RuntimeError):
                manager.validate_member(member)

    def test_valid_archive_extracts_only_required_sources(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root / 'upload.tar.gz'
            release = root / 'release'
            release.mkdir()
            with tarfile.open(archive, 'w:gz') as bundle:
                for name in ('app.py', 'gunicorn_config.py', 'firebase_auth_guard.py',
                             'requirements.txt', 'requirements-server.txt', 'tests/test_auth.py'):
                    data = b'# test fixture\n'
                    member = tarfile.TarInfo('backend/' + name)
                    member.size = len(data)
                    bundle.addfile(member, io.BytesIO(data))
            manager.extract_release(archive, release)
            self.assertTrue((release / 'backend/app.py').is_file())
            self.assertFalse((release / 'backend/.env').exists())

    def test_duplicate_entries_rejected_before_extraction(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root / 'upload.tar.gz'
            with tarfile.open(archive, 'w:gz') as bundle:
                bundle.addfile(tarfile.TarInfo('backend/app.py'), io.BytesIO())
                bundle.addfile(tarfile.TarInfo('backend/app.py'), io.BytesIO())
            with self.assertRaisesRegex(RuntimeError, 'Duplicate'):
                manager.extract_release(archive, root / 'release')
            self.assertFalse((root / 'release').exists())


class DeploymentTests(unittest.TestCase):
    def test_requirement_change_detected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            old, new = root / 'old', root / 'new'
            for release in (old, new):
                (release / 'backend').mkdir(parents=True)
                for name in ('requirements.txt', 'requirements-server.txt'):
                    (release / 'backend' / name).write_text('flask==3.0.3\n')
            self.assertTrue(manager.requirements_match(old, new))
            (new / 'backend/requirements.txt').write_text('flask==3.1.0\n')
            self.assertFalse(manager.requirements_match(old, new))

    def test_activation_success_records_previous(self):
        state = {'history': [], 'pending': None}
        old = {'directory': '/old', 'dropin': None}
        new = {'directory': '/new', 'dropin': 'new config'}
        with patch.object(manager, 'snapshot', return_value=old), \
             patch.object(manager, 'save_state') as save, \
             patch.object(manager, 'set_dropin') as configure, \
             patch.object(manager, 'restart_and_check') as restart:
            manager.activate(state, new, [old])
        self.assertEqual(state, {'history': [old], 'pending': None})
        configure.assert_called_once_with('new config')
        restart.assert_called_once_with('/new')
        self.assertEqual(save.call_count, 2)

    def test_failed_activation_restores_previous_environment(self):
        state = {'history': [], 'pending': None}
        old = {'directory': '/old', 'dropin': 'old config'}
        new = {'directory': '/new', 'dropin': 'new config'}
        with patch.object(manager, 'snapshot', return_value=old), \
             patch.object(manager, 'save_state'), \
             patch.object(manager, 'set_dropin') as configure, \
             patch.object(manager, 'restart_and_check', side_effect=[RuntimeError('bad model'), None]) as restart:
            with self.assertRaisesRegex(RuntimeError, 'bad model'):
                manager.activate(state, new, [old])
        self.assertEqual([call.args[0] for call in configure.call_args_list], ['new config', 'old config'])
        self.assertEqual([call.args[0] for call in restart.call_args_list], ['/new', '/old'])
        self.assertEqual(state, {'history': [], 'pending': None})

    def test_failed_recovery_keeps_recovery_journal(self):
        state = {'history': [], 'pending': None}
        old = {'directory': '/old', 'dropin': None}
        with patch.object(manager, 'snapshot', return_value=old), \
             patch.object(manager, 'save_state'), patch.object(manager, 'set_dropin'), \
             patch.object(manager, 'restart_and_check', side_effect=RuntimeError('server unavailable')):
            with self.assertRaises(RuntimeError):
                manager.activate(state, {'directory': '/new', 'dropin': 'new'}, [old])
        self.assertEqual(state['pending'], old)

    def test_health_without_auth_is_rejected(self):
        with patch.object(manager, 'http_response', side_effect=[(200, b'{"status":"ok"}'), (400, b'')]):
            with self.assertRaisesRegex(RuntimeError, 'Authentication'):
                manager.wait_ready(1)

    def test_all_analysis_routes_checked(self):
        with patch.object(manager, 'http_response', side_effect=[(200, b'{"status":"ok"}')] + [(401, b'')] * 3) as http, \
             patch.object(manager, 'run', return_value='active\n'):
            manager.wait_ready(1)
        self.assertEqual([call.args[0] for call in http.call_args_list],
                         ['/health', '/voice/emotion', '/explain', '/cbt/intervention'])

    def test_state_atomic_round_trip(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(manager, 'CONTROL', Path(directory)):
            state = {'history': [{'directory': '/old', 'dropin': None}], 'pending': None}
            manager.save_state(state)
            self.assertEqual(manager.load_state(), state)

    def test_restore_without_backup_does_not_restart(self):
        with patch.object(manager, 'run'), \
             patch.object(manager, 'deployment_lock', return_value=nullcontext()), \
             patch.object(manager, 'load_state', return_value={'history': [], 'pending': None}), \
             patch.object(manager, 'set_dropin') as configure:
            with self.assertRaisesRegex(RuntimeError, 'No previous'):
                manager.deploy(SimpleNamespace(action='restore'))
        configure.assert_not_called()

    def test_interrupted_update_can_be_restored(self):
        old = {'directory': '/old', 'dropin': 'old config'}
        state = {'history': [], 'pending': old}
        with patch.object(manager, 'run'), \
             patch.object(manager, 'deployment_lock', return_value=nullcontext()), \
             patch.object(manager, 'load_state', return_value=state), \
             patch.object(manager, 'set_dropin') as configure, \
             patch.object(manager, 'restart_and_check') as restart, \
             patch.object(manager, 'save_state'):
            manager.deploy(SimpleNamespace(action='restore'))
        configure.assert_called_once_with('old config')
        restart.assert_called_once_with('/old')
        self.assertIsNone(state['pending'])

    def test_failed_staging_never_activates(self):
        state = {'history': [], 'pending': None}
        args = SimpleNamespace(action='update', release='20261007T120000Z-012345abcdef',
                               archive=Path('/upload'), install_dependencies=False)
        with patch.object(manager, 'run'), \
             patch.object(manager, 'deployment_lock', return_value=nullcontext()), \
             patch.object(manager, 'load_state', return_value=state), \
             patch.object(manager, 'snapshot', return_value={'directory': '/old', 'dropin': None}), \
             patch.object(manager, 'wait_ready'), \
             patch.object(manager, 'stage_release', side_effect=RuntimeError('test failure')), \
             patch.object(manager, 'activate') as activate:
            with self.assertRaisesRegex(RuntimeError, 'test failure'):
                manager.deploy(args)
        activate.assert_not_called()

    def test_pending_recovery_blocks_new_update(self):
        with patch.object(manager, 'run'), \
             patch.object(manager, 'deployment_lock', return_value=nullcontext()), \
             patch.object(manager, 'load_state', return_value={'history': [], 'pending': {'directory': '/old'}}), \
             patch.object(manager, 'stage_release') as stage:
            with self.assertRaisesRegex(RuntimeError, 'interrupted'):
                manager.deploy(SimpleNamespace(action='update'))
        stage.assert_not_called()


if __name__ == '__main__':
    unittest.main()
