"""Exercise the actual Vision app and the same client used by the Mac window."""
from datetime import datetime,timezone
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
root=Path(__file__).resolve().parents[2]
os.chdir(root)
sys.path.insert(0,str(root/'scripts'))
from experiments.simulators import installed

out=root/'artifacts/monitor'/datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
out.mkdir(parents=True)
print(out,flush=True)
dd=Path.home()/'Library/Developer/Xcode/DerivedData/BouncyBall-Revival'
app=dd/'Build/Products/Debug-xrsimulator/BouncyBall.app'
with (out/'vision-build.log').open('w') as log:
    subprocess.run(['xcodebuild','-project','BouncyBall.xcodeproj','-scheme','BouncyBall',
        '-configuration','Debug','-destination','generic/platform=visionOS Simulator',
        '-derivedDataPath',dd,'build'],stdout=log,stderr=subprocess.STDOUT,check=True)
with tempfile.TemporaryDirectory() as temp:
    binary=Path(temp)/'Probe'
    subprocess.run(['swiftc','-swift-version','5','-target','arm64-apple-macos15.0',
        'BouncyBall/Shared/MatchTransport.swift','BouncyBall/Shared/Telemetry.swift',
        'scripts/dashboard/Monitor.swift','scripts/dashboard/Probe.swift','-o',binary],check=True)
    with installed(out,app,'vision') as device:
        pin=device.data/'Documents/rally-probe'
        pin.unlink(missing_ok=True)
        try:
            device.launch({'RALLY_PROBE':'1'})
            import time
            for _ in range(120):
                if pin.exists(): break
                time.sleep(.5)
            device.verify_running()
            if not pin.is_file(): raise RuntimeError('No pairing code')
            result=subprocess.run([binary,pin],capture_output=True,text=True,timeout=170)
            (out/'monitor.log').write_text(result.stdout+result.stderr)
            print(result.stdout,result.stderr,flush=True)
            result.check_returncode()
            if 'Monitor PASS' not in result.stdout: raise RuntimeError('incomplete test')
            device.verify_running()
        finally:
            pin.unlink(missing_ok=True)
