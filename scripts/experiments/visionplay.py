from datetime import datetime
from pathlib import Path
import time
from .simulators import installed,digest


def court_pixels(image):
    # The taller volume centres the deck higher. Test equal-area strips
    # for both window sizes, without adding up disjoint background pixels.
    w,h=image.size
    def strip(y):
        region=image.crop((int(.395*w),int(y*h),int(.605*w),int((y+.057)*h))).convert('RGB')
        colors=region.getcolors(region.width*region.height)
        return sum(n for n,(r,g,b) in colors if (b>r+18 and b>g+6 and b>70) or (g>r+5 and g>b+2 and 30<r<140))
    return max(strip(y) for y in (.495,.52,.545,.575,.61))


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
            deadline=time.monotonic()+45
            while not (log.exists() and 'Loaded '+asset in log.read_text()):
                if time.monotonic()>deadline:
                    raise TimeoutError('table load '+asset)
                time.sleep(.2)
                device.verify_running()
            time.sleep(8)
            path=Path('/tmp')/('court-'+datetime.now().strftime('%y-%m-%d-%H-%M-%S')+'.png')
            device.simctl('io',device.udid,'screenshot',path)
            time.sleep(10)
            device.verify_running()
            logs=''.join(p.read_bytes()[start.get(p,0):].decode(errors='replace') for p in traces.glob('*.jsonl'))
            (folder/(asset+'-play.log')).write_text(logs)
            original=Image.open(path)
            pixels=court_pixels(original)
            image=original.convert('L')
            if pixels<0.002*image.width*image.height or ImageStat.Stat(image).stddev[0]<5 or min(image.size)<400:
                raise ValueError('blank production capture')
            if 'Loaded '+asset not in log.read_text() or 'hand_hit speed=' not in logs:
                missing.append(asset)
            report[asset]=dict(path=str(path),sha256=digest(path),size=image.size,bytes=path.stat().st_size,
                               courtPixels=pixels,hits=logs.count('hand_hit speed='))
            print(asset,report[asset],flush=True)
    if missing:
        raise ValueError('missing production table or simulated hand contact '+str(missing))
    return report
