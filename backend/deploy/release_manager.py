"""EC2 release helper, invoked by the two Windows deployment entry points.

No model/secret/config replacement, no recursive deletion, no shared pip writes.
The fixed paths deliberately match the existing Ubuntu deployment.
"""
import argparse
import contextlib
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.error
import urllib.request

BASE = Path('/home/ubuntu/emotrack')
RELEASES = Path('/home/ubuntu/emotrack-releases')
CONTROL = Path('/home/ubuntu/emotrack-deploy')
DROPIN = Path('/etc/systemd/system/emotrack.service.d/90-emotrack-release.conf')
SERVICE = 'emotrack'
RELEASE_PATTERN = re.compile(r'^\d{8}T\d{6}Z-[a-f0-9]{12}$')


def run(*command, cwd=None, env=None, capture=False):
    return subprocess.run(command, cwd=cwd, env=env, check=True, text=True,
                          stdout=subprocess.PIPE if capture else None).stdout


def save_state(state):
    """Atomic journal; records recovery before touching the live service."""
    descriptor, name = tempfile.mkstemp(dir=CONTROL, prefix='state-', suffix='.json')
    try:
        with os.fdopen(descriptor, 'w') as stream:
            json.dump(state, stream, indent=2)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(name, CONTROL / 'state.json')
    finally:
        if os.path.exists(name):
            os.unlink(name)


def load_state():
    path = CONTROL / 'state.json'
    return json.loads(path.read_text()) if path.exists() else {'history': [], 'pending': None}


@contextlib.contextmanager
def deployment_lock():
    import fcntl  # Linux only; importing this module for local unit tests is safe.
    CONTROL.mkdir(mode=0o700, exist_ok=True)
    os.chmod(CONTROL, 0o700)
    with (CONTROL / 'lock').open('a') as stream:
        try:
            fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise RuntimeError('Another deployment is running. Do not run update/restore concurrently.') from error
        yield


def active_directory():
    value = run('systemctl', 'show', SERVICE, '--property=WorkingDirectory', '--value', capture=True).strip()
    directory = Path(value)
    if directory != BASE and not (directory.parent == RELEASES and RELEASE_PATTERN.fullmatch(directory.name)):
        raise RuntimeError(f'Unsupported service WorkingDirectory: {value}. Inspect the service manually.')
    if not (directory / '.venv/bin/python').is_file():
        raise RuntimeError('The active virtual environment is missing.')
    command = run('systemctl', 'show', SERVICE, '--property=ExecStart', '--value', capture=True)
    if f'{directory}/.venv/bin/gunicorn' not in command or f'{directory}/backend/gunicorn_config.py' not in command:
        raise RuntimeError('Unsupported service ExecStart. Inspect conflicting service overrides manually.')
    return directory


def snapshot():
    directory = active_directory()
    content = run('sudo', '-n', 'cat', str(DROPIN), capture=True) if DROPIN.exists() else None
    return {'directory': str(directory), 'dropin': content}


def set_dropin(content):
    if content is None:
        # Remove only our single known drop-in; original service file is untouched.
        run('sudo', '-n', 'rm', '-f', str(DROPIN))
    else:
        descriptor, name = tempfile.mkstemp(dir=CONTROL, prefix='dropin-')
        try:
            with os.fdopen(descriptor, 'w') as stream:
                stream.write(content)
            run('sudo', '-n', 'mkdir', '-p', str(DROPIN.parent))
            run('sudo', '-n', 'install', '-m', '644', name, str(DROPIN))
        finally:
            os.unlink(name)
    run('sudo', '-n', 'systemctl', 'daemon-reload')


def restart_and_check(expected_directory):
    run('sudo', '-n', 'systemctl', 'reset-failed', SERVICE)
    run('sudo', '-n', 'systemctl', 'restart', SERVICE)
    if active_directory() != Path(expected_directory):
        raise RuntimeError('systemd did not select the intended release. Inspect other service overrides.')
    wait_ready()


def http_response(path, method='GET'):
    request = urllib.request.Request('http://127.0.0.1:5000' + path, method=method)
    try:
        with urllib.request.urlopen(request, timeout=5) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.read()


def wait_ready(seconds=180):
    deadline = time.monotonic() + seconds
    last = 'No response'
    while time.monotonic() < deadline:
        try:
            code, body = http_response('/health')
            if code == 200 and json.loads(body).get('status') == 'ok':
                # All three analysis endpoints must remain protected.
                for path in ('/voice/emotion', '/explain', '/cbt/intervention'):
                    denial, _ = http_response(path, 'POST')
                    if denial != 401:
                        raise RuntimeError(f'Authentication check failed: {path} returned {denial}, expected 401.')
                if run('systemctl', 'is-active', SERVICE, capture=True).strip() != 'active':
                    raise RuntimeError('Service is not active.')
                return
            last = f'Health HTTP {code}'
        except (OSError, ValueError) as error:
            last = str(error)
        time.sleep(3)
    raise RuntimeError(f'Backend did not become ready within {seconds}s: {last}')


def validate_member(member):
    path = PurePosixPath(member.name)
    parts = path.parts
    if path.is_absolute() or '..' in parts or not member.isfile():
        raise RuntimeError(f'Unsafe archive entry: {member.name}')
    allowed = (len(parts) == 2 and parts[0] == 'backend' and
               (parts[1].endswith('.py') or parts[1] in
                {'requirements.txt', 'requirements-server.txt', 'freecbt_en_cache.json'}))
    allowed |= len(parts) == 3 and parts[:2] == ('backend', 'tests') and parts[2].endswith('.py')
    if not allowed:
        raise RuntimeError(f'Unexpected upload file: {member.name}. Secrets/models must not be uploaded.')
    return path


def extract_release(archive, release):
    with tarfile.open(archive, 'r:gz') as bundle:
        members = bundle.getmembers()
        paths = [validate_member(member) for member in members]
        if len(set(paths)) != len(paths):
            raise RuntimeError('Duplicate archive entries are not allowed.')
        if sum(member.size for member in members) > 100 * 1024 * 1024:
            raise RuntimeError('Source archive is unexpectedly large (>100 MB).')
        for member, path in zip(members, paths):
            target = release.joinpath(*path.parts)
            target.parent.mkdir(parents=True, exist_ok=True)
            with bundle.extractfile(member) as source, target.open('xb') as destination:
                shutil.copyfileobj(source, destination)
    for required in ('app.py', 'gunicorn_config.py', 'firebase_auth_guard.py', 'requirements.txt', 'requirements-server.txt'):
        if not (release / 'backend' / required).is_file():
            raise RuntimeError(f'Required backend file missing: {required}')
    if not list((release / 'backend/tests').glob('test_*.py')):
        raise RuntimeError('Backend tests are missing from the upload.')


def requirements_match(previous, release):
    for name in ('requirements.txt', 'requirements-server.txt'):
        old, new = previous / 'backend' / name, release / 'backend' / name
        if not old.is_file() or hashlib.sha256(old.read_bytes()).digest() != hashlib.sha256(new.read_bytes()).digest():
            return False
    return True


def stage_release(archive, release, previous, install_dependencies):
    RELEASES.mkdir(mode=0o700, exist_ok=True)
    release.mkdir(mode=0o700)  # Never reuse/overwrite an existing release.
    extract_release(archive, release)
    assets = BASE / 'assets'
    if not (assets / 'emotion_model_output').is_dir():
        raise RuntimeError('Existing text model assets are missing. No assets will be uploaded automatically.')
    (release / 'assets').symlink_to(assets, target_is_directory=True)
    # Preserve any existing dotenv configuration without transferring it from Windows.
    dotenv = previous / 'backend/.env'
    if dotenv.exists():
        (release / 'backend/.env').symlink_to(dotenv.resolve())
    if install_dependencies:
        if shutil.disk_usage(RELEASES).free < 6 * 1024 ** 3:
            raise RuntimeError('At least 6 GiB free disk required for an independent dependency environment.')
        run(str(previous / '.venv/bin/python'), '-m', 'venv', str(release / '.venv'))
        python = str(release / '.venv/bin/python')
        run(python, '-m', 'pip', 'install', '--no-cache-dir', 'torch==2.5.1',
            '--index-url', 'https://download.pytorch.org/whl/cpu', cwd=release)
        run(python, '-m', 'pip', 'install', '--no-cache-dir', '-r', 'backend/requirements-server.txt', cwd=release)
    else:
        if not requirements_match(previous, release):
            raise RuntimeError('Requirements changed. Rerun Update-Backend.ps1 -InstallDependencies. '
                               'The running environment has NOT been modified.')
        (release / '.venv').symlink_to((previous / '.venv').resolve(), target_is_directory=True)
    python = str(release / '.venv/bin/python')
    env = os.environ.copy()
    env.update(HOME='/home/ubuntu', HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1',
               EMOTRACK_REQUIRE_AUTH='1', FIREBASE_PROJECT_ID='emotrack-fyp',
               PYTHONDONTWRITEBYTECODE='1', OMP_NUM_THREADS='2', MKL_NUM_THREADS='2',
               TF_NUM_INTRAOP_THREADS='2', TF_NUM_INTEROP_THREADS='1')
    print('Checking dependencies and backend tests; live service is still running.', flush=True)
    run(python, '-m', 'pip', 'check', cwd=release, env=env)
    run(python, '-m', 'unittest', 'discover', '-s', 'backend/tests', '-v', cwd=release, env=env)
    print('Warming staged voice/text models using the existing offline cache.', flush=True)
    run(python, '-c', 'import logging; from types import SimpleNamespace; '
        'from backend.gunicorn_config import post_worker_init; '
        'post_worker_init(SimpleNamespace(log=logging.getLogger("preflight")))', cwd=release, env=env)
    freeze = run(python, '-m', 'pip', 'freeze', capture=True, cwd=release)
    (release / 'installed-packages.txt').write_text(freeze)


def release_dropin(release):
    return ('# Managed by EmoTrack deployment scripts. Do not edit manually.\n'
            f'[Service]\nWorkingDirectory={release}\nExecStart=\n'
            f'ExecStart={release}/.venv/bin/gunicorn --config {release}/backend/gunicorn_config.py backend.app:app\n')


def activate(state, destination, history_after):
    before = snapshot()
    state['pending'] = before
    save_state(state)
    try:
        set_dropin(destination['dropin'])
        restart_and_check(destination['directory'])
    except BaseException:
        print('Activation failed/interrupted. Attempting automatic restoration of the previous service.', flush=True)
        try:
            set_dropin(before['dropin'])
            restart_and_check(before['directory'])
        except BaseException as recovery_error:
            print(f'AUTOMATIC RESTORATION FAILED: {recovery_error}. Run Restore-Backend.ps1 and inspect journalctl.', flush=True)
            # Keep pending recovery journal. Never claim the old service is healthy.
            raise
        state['pending'] = None
        save_state(state)
        print('Previous service restored and health/authentication checks passed.', flush=True)
        raise
    state['history'] = history_after
    state['pending'] = None
    save_state(state)
    print(f"SUCCESS: {destination['directory']} is active; health and anonymous-denial checks passed.", flush=True)


def deploy(args):
    run('sudo', '-n', 'true')
    with deployment_lock():
        state = load_state()
        if args.action == 'restore':
            if state['pending']:
                destination = state['pending']
                # Recovery after connection/process loss; don't snapshot a broken current release.
                set_dropin(destination['dropin'])
                restart_and_check(destination['directory'])
                state['pending'] = None
                save_state(state)
                print('Interrupted deployment recovered; previous service is healthy.', flush=True)
            elif state['history']:
                activate(state, state['history'][-1], state['history'][:-1])
            else:
                raise RuntimeError('No previous scripted deployment exists. Nothing was changed.')
            return
        if state['pending']:
            raise RuntimeError('An interrupted deployment needs recovery. Run Restore-Backend.ps1 first.')
        previous = snapshot()
        wait_ready(15)  # Require a known-good, protected service before staging.
        release = RELEASES / args.release
        stage_release(args.archive, release, Path(previous['directory']), args.install_dependencies)
        activate(state, {'directory': str(release), 'dropin': release_dropin(release)},
                 state['history'] + [previous])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('update', 'restore'))
    parser.add_argument('--release', required=True)
    parser.add_argument('--archive', type=Path)
    parser.add_argument('--install-dependencies', action='store_true')
    args = parser.parse_args()
    if not RELEASE_PATTERN.fullmatch(args.release):
        parser.error('Invalid release identifier.')
    expected_archive = Path(f'/home/ubuntu/emotrack-deploy-{args.release}.tar.gz')
    if args.action == 'update' and (args.archive != expected_archive or not expected_archive.is_file()):
        parser.error('Missing or unexpected upload archive.')
    os.umask(0o077)
    try:
        deploy(args)
    except Exception as error:
        print(f'DEPLOYMENT FAILED: {error}', file=sys.stderr, flush=True)
        return 1
    finally:
        # Exact per-invocation upload files only; releases/backups are kept.
        if args.archive == expected_archive and expected_archive.exists():
            expected_archive.unlink()
        helper = Path(f'/home/ubuntu/emotrack-deploy-{args.release}.py')
        if Path(__file__).absolute() == helper:
            helper.unlink(missing_ok=True)
    return 0


if __name__ == '__main__':
    sys.exit(main())
