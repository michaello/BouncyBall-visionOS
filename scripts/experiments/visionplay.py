from datetime import datetime
from pathlib import Path
import time
from .simulators import installed,digest


def capture(folder,app):
    from PIL import Image,ImageStat
    report={}
    missing=[]
    with installed(folder,app,'vision') as device:
        for asset in ('AuthoredTable','FoldingTable'):
            log=folder/(asset+'.log')
            traces=device.data/'Documents/VisionHandTraces'
            start={p:p.stat().st_size for p in traces.glob('*.jsonl')}
            result=device.simctl('launch','--terminate-running-process','--stdout='+str(log),
                device.udid,device.bundle,'--sim-hand','--sim-hand-rally',
                child={'BOUNCYBALL_RECORD_HAND_TRACE':1,'NSUnbufferedIO':'YES','REVIVAL_TABLE':asset})
            device.pid=int(result.split(':')[-1])
            device.verify_running()
            time.sleep(6)
            path=Path('/tmp')/('court-'+datetime.now().strftime('%y-%m-%d-%H-%M-%S')+'.png')
            device.simctl('io',device.udid,'screenshot',path)
            time.sleep(10)
            device.verify_running()
            logs=''.join(p.read_bytes()[start.get(p,0):].decode(errors='replace') for p in traces.glob('*.jsonl'))
            (folder/(asset+'-play.log')).write_text(logs)
            image=Image.open(path).convert('L')
            if ImageStat.Stat(image).stddev[0]<5 or min(image.size)<400:
                raise ValueError('blank production capture')
            if 'Loaded '+asset not in log.read_text() or 'hand_hit speed=' not in logs:
                missing.append(asset)
            report[asset]=dict(path=str(path),sha256=digest(path),size=image.size,bytes=path.stat().st_size,
                               hits=logs.count('hand_hit speed='))
            print(asset,report[asset],flush=True)
    if missing:
        raise ValueError('missing production table or simulated hand contact '+str(missing))
    return report
