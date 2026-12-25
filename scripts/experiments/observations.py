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
