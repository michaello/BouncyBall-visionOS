"""Sequential, headless simulator runs with product and process provenance."""
from contextlib import contextmanager
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import time
import uuid


# Require generic device names so an unrelated project's simulator is never selected.
PREFERENCES = {
    'iphone': ('iOS', 'iPhone', 'iPhone 17', 'iphonesimulator', 1),
    'ipad': ('iOS', 'iPad', 'iPad Pro 11-inch (M5)', 'iphonesimulator', 2),
    'vision': ('(?:xrOS|visionOS)', 'Apple Vision Pro', 'Apple Vision Pro', 'xrsimulator', 7),
}


def select(devices, kind):
    os_name, family, preferred, _, _ = PREFERENCES[kind]
    candidates = []
    for runtime, entries in devices.items():
        match = re.fullmatch(r'com\.apple\.CoreSimulator\.SimRuntime\.'+os_name+r'-([0-9-]+)', runtime)
        if not match:
            continue
        version = tuple(map(int, match.group(1).split('-')))
        for entry in entries:
            name = entry['name']
            if not entry['isAvailable'] or entry['state'] != 'Shutdown':
                continue
            if not name.startswith(family) or not re.fullmatch(r'[a-zA-Z0-9 .()+-]+', name):
                continue
            type_name = entry['deviceTypeIdentifier'].split('.')[-1]
            normalize = lambda s: re.sub('[^a-z0-9]', '', s.lower())
            if not normalize(type_name).startswith(normalize(name)):
                continue
            candidates.append(((version, name == preferred, name, entry['udid']), runtime, entry))
    if not candidates:
        raise RuntimeError('No available shutdown simulator for '+kind)
    _, runtime, entry = max(candidates)
    return runtime, entry


def digest(path):
    with path.open('rb') as source:
        return hashlib.file_digest(source, 'sha256').hexdigest()


class Device:
    def __init__(self, folder, kind):
        self.kind = kind
        self.log = folder/(kind+'-simulator.jsonl')
        self.pid = None
        self.udid = None

    def record(self, **event):
        with self.log.open('a') as stream:
            stamp = datetime.now(timezone.utc).isoformat()
            stream.write(json.dumps(dict(timestamp=stamp, **event))+'\n')

    def run(self, *cmd, child=None, timeout=120):
        cmd = list(map(str, cmd))
        env = os.environ.copy()
        env.update({'SIMCTL_CHILD_'+k: str(v) for k,v in (child or {}).items()})
        self.record(command=cmd, child=child)
        try:
            result = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=env)
        except subprocess.TimeoutExpired as exc:
            self.record(timeout=timeout, stdout=str(exc.stdout), stderr=str(exc.stderr))
            raise
        self.record(exitCode=result.returncode, stdout=result.stdout, stderr=result.stderr)
        if result.returncode:
            raise RuntimeError(f'{cmd} exited {result.returncode}: {result.stderr or result.stdout}')
        return result.stdout.strip()

    def simctl(self, *args, **options):
        return self.run('xcrun','simctl',*args,**options)

    def install(self, app):
        metadata = plistlib.loads((app/'Info.plist').read_bytes())
        self.bundle = metadata['CFBundleIdentifier']
        self.executable = metadata['CFBundleExecutable']
        _,_,_,sdk,family = PREFERENCES[self.kind]
        if (self.bundle != 'com.test.BouncyBall' or self.executable != 'BouncyBall' or
                metadata['DTPlatformName'] != sdk or family not in metadata['UIDeviceFamily']):
            raise ValueError(f'Incompatible {self.kind} product: {app}')
        self.run('codesign','--verify',app)
        self.simctl('install',self.udid,app)
        self.installed = Path(self.simctl('get_app_container',self.udid,self.bundle,'app'))
        self.data = Path(self.simctl('get_app_container',self.udid,self.bundle,'data'))
        self.run('codesign','--verify',self.installed)
        names = [self.executable, 'Info.plist']
        if (app/'BouncyBall.debug.dylib').exists():
            names.append('BouncyBall.debug.dylib')
        for name in names:
            source, target = digest(app/name), digest(self.installed/name)
            self.record(file=name, builtSHA256=source, installedSHA256=target)
            if source != target:
                raise ValueError('Installed file differs: '+name)

    def launch(self, child=None):
        result = self.simctl('launch','--terminate-running-process',self.udid,self.bundle,child=child)
        self.pid = int(result.split(':')[-1])
        self.verify_running()
        return self.pid

    def verify_running(self):
        if self.pid is None:
            raise ValueError('No launch PID')
        command = self.run('ps','-ww','-p',self.pid,'-o','command=')
        expected = (self.installed/self.executable).resolve()
        if str(expected) not in command and str(self.installed/self.executable) not in command:
            raise RuntimeError(f'PID {self.pid} does not match {expected}')

    def replay(self, target, seed):
        token = uuid.uuid4().hex
        output = self.data/'Documents'/('revival-'+token+'.json')
        if output.exists() or target.exists():
            raise FileExistsError('Stale replay output')
        self.launch({'REVIVAL_REPLAY_SEED':seed,'REVIVAL_TOKEN':token})
        deadline = time.monotonic()+120
        while not output.is_file():
            if time.monotonic() >= deadline:
                raise TimeoutError(str(output))
            time.sleep(.5)
            self.verify_running()
        target.write_bytes(output.read_bytes())
        self.verify_running()
        if not json.loads(target.read_bytes()):
            raise ValueError('Empty replay output')
        self.record(token=token, result=target.name, bytes=target.stat().st_size, sha256=digest(target))


@contextmanager
def installed(folder: Path, app: Path, kind: str):
    device = Device(folder,kind)
    booted = False
    try:
        inventory = json.loads(device.simctl('list','devices','available','-j'))
        runtime, entry = select(inventory['devices'],kind)
        device.udid = entry['udid']
        device.record(runtime=runtime,device=entry['name'],udid=device.udid)
        print('Simulator',entry['name'],runtime,flush=True)
        device.simctl('boot',device.udid)
        booted = True
        device.simctl('bootstatus',device.udid,timeout=300)
        device.install(app.resolve())
        yield device
    except Exception as exc:
        device.record(failure=repr(exc))
        raise
    finally:
        if booted:
            device.simctl('shutdown',device.udid)


def replay(folder: Path, app: Path, seed: int):
    for kind in ('iphone','ipad'):
        with installed(folder,app,kind) as device:
            device.replay(folder/(kind+'.json'),seed)
