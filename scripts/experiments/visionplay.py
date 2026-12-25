from datetime import datetime
from pathlib import Path
import time
from .simulators import installed,digest


def capture(folder,app):
    from PIL import Image,ImageStat
    report={}
    with installed(folder,app,'vision') as device:
        for asset in ('AuthoredTable','FoldingTable'):
            log=folder/(asset+'.log')
            start=datetime.now().strftime('%Y-%m-%d %H:%M:%S')
            result=device.simctl('launch','--terminate-running-process','--stdout='+str(log),
                device.udid,device.bundle,'--sim-hand','--sim-hand-rally',
                child={'BOUNCYBALL_AUTORALLY':1,'REVIVAL_TABLE':asset})
            device.pid=int(result.split(':')[-1])
            device.verify_running()
            time.sleep(6)
            path=Path('/tmp')/('court-'+datetime.now().strftime('%y-%m-%d-%H-%M-%S')+'.png')
            device.simctl('io',device.udid,'screenshot',path)
            time.sleep(10)
            device.verify_running()
            logs=device.simctl('spawn',device.udid,'log','show','--start',start,'--info',
                               '--predicate','process == "BouncyBall"','--style','compact')
            (folder/(asset+'-play.log')).write_text(logs)
            image=Image.open(path).convert('L')
            if ImageStat.Stat(image).stddev[0]<5 or min(image.size)<400:
                raise ValueError('blank production capture')
            if 'Loaded '+asset not in log.read_text() or 'hand_hit speed=' not in logs:
                raise ValueError('missing production table or simulated hand contact')
            report[asset]=dict(path=str(path),sha256=digest(path),size=image.size,bytes=path.stat().st_size,
                               hits=logs.count('hand_hit speed='))
    return report
