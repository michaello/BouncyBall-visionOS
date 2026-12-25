from pathlib import Path
import json,math,statistics,zipfile


def inventory(folder):
    extensions={'.mov','.mp4','.mkv','.avi','.nut','.m4v','.wav','.csv','.jsonl'}
    names=[]
    for root in (Path('artifacts'),Path('research-revival'),Path('recordings'),Path('BouncyBallVisionTests'),Path('captures')):
        for path in root.rglob('*'):
            if path.suffix.lower() in extensions and 'revival/results' not in str(path) and 'revival/work' not in str(path):
                names.append(str(path))
    with zipfile.ZipFile(Path.home()/'stuff/visionos-game-research.zip') as archive:
        names.extend(x for x in archive.namelist() if Path(x).suffix.lower() in extensions)
    (folder/'available.json').write_text(json.dumps(names,indent=2))
    return names


def distribution(samples):
    if not samples or not all(math.isfinite(x) for x in samples):
        raise ValueError('missing or invalid measurement')
    return dict(n=len(samples),median=statistics.median(samples),p95=sorted(samples)[math.ceil(.95*len(samples))-1],maximum=max(samples))


def holdouts(folder,previous,save,unavailable):
    from . import calibration
    names=inventory(folder)
    classes='drop flat topspin backspin sidespin block edge net serve'.split()
    targets=dict(reboundM=.01,landingM=.03,timingS=.01,angleDeg=3,speedFraction=.05)
    save('capture.json',dict(classes=classes,minimumUnseenPerClass=3,targets=targets,
        setup=['Record dated synchronized rectified stereo at 240 Hz or faster with frame timestamps and reference flash.',
               'Survey 2.74 x 1.525 m table in metres, origin at top centre, y up. Check calibration residuals on independent markers.',
               'Use a marked 40 mm 2.7 g ball. Independently measure launch centre, velocity and spin with uncertainties.',
               'Use 0.30 m bottom clearance, no spin, 12 locations for drops. Measure first apex minus radius.',
               'Reserve holdouts before fitting. Freeze solver revision, classify impact and track outgoing velocity separately.',
               'Compare absolute errors by class. Report median, p95, maximum and propagated calibration uncertainty. Mark unresolved when intervals overlap thresholds.']))
    source=json.loads((previous('Q03')/'projection-traces.json').read_text())
    result=calibration.verify(folder,{k:[(s['t'],s['truthM']) for s in v['samples']] for k,v in source.items()})
    print('Synthetic projection',result['frames'],result['p95M'])
    manifest=Path('artifacts/revival/inputs/holdouts.json')
    if not manifest.exists():
        unavailable('No calibrated physical holdout set for the nine shot classes',f"{result['frames']} synthetic stereo frames and capture.json")
    records=json.loads(manifest.read_text())
    report={}
    for kind in classes:
        subset=[r for r in records if r['class']==kind and r['unseen'] and r['source']=='physical']
        if len(set(r['video'] for r in subset))<3:
            unavailable('Insufficient physical holdouts for '+kind,'Synthetic stereo and capture.json')
        for r in subset:
            if not all(r[k] for k in ('date','spinRadS','initialM','velocityMps','solverRevision')):
                raise ValueError('incomplete launch')
            if len(list(calibration.ingest(manifest.parent/r['video'],r['rig'])))<3:
                raise ValueError('short trace')
        report[kind]={}
        for metric,target in targets.items():
            errors=distribution([abs(r['observed'][metric]-r['predicted'][metric]) for r in subset])
            uncertainty=max(r['uncertainty'][metric] for r in subset)
            if not math.isfinite(uncertainty) or uncertainty<0:
                raise ValueError('invalid uncertainty')
            delta=errors['median']-target
            report[kind][metric]=dict(errors,uncertainty=uncertainty,
                outcome='inconclusive' if abs(delta)<=uncertainty else 'pass' if delta<0 else 'fail')
    save('metrics.json',dict(results=report,finding='Physical comparison by shot class. See uncertainty intervals.'))


def devices(folder,run,types):
    path=folder/'devices.json'
    if run('inventory','xcrun','devicectl','list','devices','--json-output',str(path))['exit']:
        raise RuntimeError('device inventory failed')
    available={}
    for kind in types:
        states=[]
        for d in json.loads(path.read_text())['result']['devices']:
            h=d['hardwareProperties']
            if h.get('reality')=='simulated' or h.get('deviceType')!=kind:
                continue
            tunnel=d['connectionProperties'].get('tunnelState')
            states.append([h.get('productType'),tunnel])
            if tunnel in ('connected','disconnected') and d['connectionProperties'].get('pairingState')=='paired':
                if not run('probe-'+h['udid'],'xcrun','devicectl','device','info','details','--device',h['udid'],'--timeout','10')['exit']:
                    available[kind]=h['udid']
        print(kind,states)
    return available


def visuals(folder,previous,save,unavailable,run):
    from . import timing,evidence
    from PIL import Image,ImageStat
    hardware=devices(folder,run,['realityDevice'])
    gallery=[]
    for q in ('Q06','Q07','Q08','Q09','Q10'):
        root=previous(q)
        for file in (['bright.png','dim.png','hall.png'] if q=='Q08' else ['comparison.png']):
            path=root/file
            im=Image.open(path).convert('L')
            if min(im.size)<500 or ImageStat.Stat(im).stddev[0]<5:
                raise ValueError('invalid comparison '+file)
            gallery.append(dict(evidence.link(path),size=im.size))
    reference=json.loads((previous('Q22')/'metrics.json').read_text())
    stress=timing.verify(json.loads((previous('Q13')/'trace.json').read_text()))
    save('fallback.json',dict(gallery=gallery,table=reference['silhouette'],stress=stress))
    if 'realityDevice' not in hardware:
        unavailable('No accessible paired Vision Pro for sustained visual trials','Seven desktop sheets, catalogue comparison and 360-frame timing stress. Missed intervals retained.')
    trials=Path('artifacts/revival/inputs/visuals.json')
    if not trials.exists():
        unavailable('No sustained finalist sessions with observations','Desktop gallery and timing stress')
    observations=json.loads(trials.read_text())
    if {r['renderer'] for r in observations}!={'Metal','RealityKit'} or {r['scale'] for r in observations}!={42,65,85,100}:
        raise ValueError('missing renderer or scale')
    for r in observations:
        if not all(r[k] for k in ('model','date','rooms','readability','comfort','signedInstall','activeBuild','variant')):
            raise ValueError('incomplete observation')
    results={r['renderer']:timing.analyze(r['frames'],r['hz']) for r in observations if r['finalist']}
    if len(results)!=2 or any(r['elapsedS']<1800 for r in results.values()):
        raise ValueError('missing sustained trial')
    save('metrics.json',dict(results=results,finding='Sustained timings by renderer. See failures by target.'))
