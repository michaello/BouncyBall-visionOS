from datetime import datetime
import json
from pathlib import Path
import subprocess
import struct
import time
import uuid
from .simulators import installed,digest


def until(fn,timeout=25):
    deadline=time.monotonic()+timeout
    while time.monotonic()<deadline:
        if result:=fn():
            return result
        time.sleep(.15)
    raise TimeoutError(str(fn))


def rows(file,offset=0):
    if not file.exists():
        return []
    return [json.loads(line) for line in file.read_bytes()[offset:].splitlines(keepends=True) if line.endswith(b'\n')]


def snapshot(device,folder,stage):
    path = Path('/tmp')/('pong-'+device.kind+'-'+stage+'-'+datetime.now().strftime('%y-%m-%d-%H-%M-%S')+'.png')
    device.run('axe','screenshot','--udid',device.udid,'--output',path)
    w,h=struct.unpack('>II',path.read_bytes()[16:24])
    if path.stat().st_size<12000 or min(w,h)<600:
        raise ValueError('invalid screenshot')
    tree=device.run('axe','describe-ui','--udid',device.udid)
    (folder/(stage+'.json')).write_text(tree)
    # AXe exports the native sensor raster even when XCTest rotates the device.
    frame=json.loads(tree)[0]['frame']
    if device.kind=='ipad' and frame['width']>frame['height'] and w<h:
        raw=path
        path=path.with_name(path.name.replace('pong-','landscape-'))
        device.run('sips','-r','90',raw,'--out',path)
        w,h=struct.unpack('>II',path.read_bytes()[16:24])
        device.record(raw=str(raw),sha256=digest(raw),frame=frame)
    info = dict(sha256=digest(path),path=str(path),size=[w,h],bytes=path.stat().st_size)
    print(stage,info,flush=True)
    (folder/(stage+'-capture.json')).write_text(json.dumps(info))
    return info


def tap(device,identifier):
    device.run('axe','tap','--udid',device.udid,'--id','match.'+identifier,'--wait-timeout','15')


def pairing(device,folder,port,name):
    source=device.data/'Documents/match-touch.jsonl'
    offset=source.stat().st_size if source.exists() else 0
    log=folder/'host.jsonl'
    def statuses():
        return [row.get('status') for row in rows(log)]
    def attempt():
        for _ in range(10):
            tap(device,'return')
            deadline=time.monotonic()+2.2
            while time.monotonic()<deadline:
                if any(r.get('right',0)>0 for r in rows(log)):
                    return
                time.sleep(.15)
        raise ValueError('no authoritative return score')
    try:
        device.launch({'REVIVAL_ROOM':name,'REVIVAL_PORT':port})
        time.sleep(6)
        if device.kind=='ipad':
            import tempfile,shutil
            with tempfile.TemporaryDirectory(dir=Path('artifacts/revival/work').resolve()) as tmp:
                src=Path(tmp)/'orientation'
                shutil.copytree(Path(__file__).parent/'orientation',src)
                device.run('xcodegen','generate','--spec',src/'project.yml')
                device.run('xcodebuild','test','-project',src/'PadOrientation.xcodeproj',
                           '-scheme','Rotate','-destination','platform=iOS Simulator,id='+device.udid,
                           '-derivedDataPath',Path.home()/'Library/Developer/Xcode/DerivedData/BouncyBall-Rotate',
                           '-parallel-testing-enabled','NO',timeout=180)
                time.sleep(1)
        snapshot(device,folder,'menu')
        tap(device,'open')
        tap(device,'join')
        until(lambda:'Connected' in statuses())
        attempt()
        until(lambda:any(r.get('right',0)>0 for r in rows(source,offset)))
        image = snapshot(device,folder,'playing')
        tap(device,'disconnect')
        until(lambda:'Waiting to reconnect' in statuses())
        snapshot(device,folder,'offline')
        tap(device,'rejoin')
        until(lambda:statuses().count('Connected')>=2)
        time.sleep(1)
        snapshot(device,folder,'rejoined')
        device.verify_running()
        evidence=rows(source,offset)
        strokes=[r for r in rows(log) if r.get('accepted')]
        if not strokes or not any(r['kind']=='touch' for r in evidence):
            raise ValueError('no input evidence')
        if not all(any(e['kind']=='sent' and e['sequence']==s['sequence'] for e in evidence) for s in strokes):
            raise ValueError('unmatched host stroke')
        starts=[r for r in evidence if r['kind']=='start']
        if len(starts)!=2 or starts[0]['session']!=starts[1]['session'] or starts[1]['right']<1:
            raise ValueError('failed to resume scored session')
        camera=next(r for r in reversed(evidence) if r['kind']=='camera')
        if (camera['width']>camera['height'])!=(device.kind=='ipad'):
            raise ValueError('wrong camera aspect '+str(camera))
        if not any('hit-right' in r.get('events',[]) and r['point']==s['point']
                   and any('settled' in t.get('events',[]) and t['point']==r['point']+1
                           and t['right']==r['right']+1 for t in rows(log))
                   for r in rows(log) for s in strokes):
            raise ValueError('input did not drive a rally')
        if (image['size'][0]>image['size'][1])!=(device.kind=='ipad'):
            raise ValueError('wrong orientation')
        return dict(accepted=strokes,rejoined=True,capture=image,events=len(evidence))
    finally:
        if source.exists():
            (folder/'touch.jsonl').write_bytes(source.read_bytes()[offset:])


def check(folder,app,binary,kinds=('ipad','iphone')):
    results = {}
    for kind in kinds:
        target=folder/kind
        target.mkdir()
        name='Rally-'+uuid.uuid4().hex[:8]
        with installed(target,app,kind) as device:
            with (target/'host.log').open('xb') as out:
                host=subprocess.Popen([binary,str(target),name],stdout=out,stderr=subprocess.STDOUT)
                try:
                    port=until(lambda:(target/'port').exists() and (target/'port').read_text().strip())
                    print('Host',host.pid,name,port,flush=True)
                    results[kind]=pairing(device,target,port,name)
                finally:
                    if host.poll() is None:
                        host.terminate()
                    host.wait(timeout=10)
    return results


def compare(folder,kinds=('iphone','ipad')):
    report={}
    for kind in kinds:
        root=folder/kind
        game=rows(root/'touch.jsonl')
        camera=next(e for e in reversed(game) if e['kind']=='camera')
        pitch=.27 if kind=='iphone' else .32
        if abs(pitch-camera['pitch'])>1e-5:
            raise ValueError('M pitch drift')
        scores=[(e['point'],e['left'],e['right'],e['server']) for e in game if e['kind']=='score']
        official=[(e['point'],e['left'],e['right'],e['serve']) for e in rows(root/'host.jsonl') if 'settled' in e.get('events',[])]
        if not scores or scores!=official[:len(scores)]:
            raise ValueError('score or serve divergence')
        proof=json.loads((root/'playing-capture.json').read_text())
        if digest(Path(proof['path']))!=proof['sha256']:
            raise ValueError('changed mobile capture')
        def buttons(nodes):
            for n in nodes:
                if n.get('role')=='AXButton':
                    yield n['AXLabel'],n['frame']
                yield from buttons(n.get('children',[]))
        tree=json.loads((root/'playing.json').read_text())
        w,h=tree[0]['frame']['width'],tree[0]['frame']['height']
        action=dict(buttons(tree))['Return']
        if (action['y']<h*.65 or action['y']+action['height']>h or
            action['x']<0 or action['x']+action['width']>w):
            raise ValueError('unsafe return button')
        report[kind]=dict(scores=scores,camera=camera,deltaRadians=camera['pitch']-pitch,
            action=action,viewport=[w,h],limits='M bottom actions retained. Centered receiver with top score, larger strike target and dedicated connection controls. Phone radius 3.55 vs M 6.1 m. Tablet M baseline portrait.')
    return report
