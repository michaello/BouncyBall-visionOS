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


def strokes(folder,previous,save,unavailable,run):
    inventory(folder)
    connected=devices(folder,run,['realityDevice'])
    grips=['bare','passive','phone','controller','paddle']
    targets=dict(forehand=50,backhand=50,block=30,smash=30,miss=50)
    sources=Path('artifacts/revival/inputs/strokes')
    results={}
    for grip in grips:
        source=sources/(grip+'.jsonl')
        if not source.exists():
            results[grip]={'observed':0,'status':'no labelled recording'}
            continue
        rows=[json.loads(line) for line in source.read_text().splitlines()]
        counts={}
        for label,n in targets.items():
            group=[r for r in rows if r['label']==label and r['labelSource']=='independent' and r['physical']]
            if not group:
                continue
            total=len(group)
            contacts=sum(int(r['contact']) for r in group)
            fraction=contacts/total
            z=1.96
            center=(fraction+z*z/(2*total))/(1+z*z/total)
            half=z*math.sqrt(fraction*(1-fraction)/total+z*z/(4*total**2))/(1+z*z/total)
            counts[label]=dict(n=total,minimum=n,contacts=contacts,legal=sum(r['legal'] for r in group),
                wilson95=[center-half,center+half],targetMet=fraction<=.02 if label=='miss' else fraction>=(.9 if label=='smash' else .95))
        predictions=[math.dist(r['predictedM'],r['laterM']) for r in rows if r.get('native')=='ARKit' and r.get('targetTime')==r.get('laterTime') and r.get('targetTime') is not None]
        results[grip]=dict(observed=len(rows),counts=counts,nativeErrorM=distribution(predictions) if predictions else None,
            losses=sum(bool(r['lost']) for r in rows),stale=sum(r['lost'] and r['contact'] for r in rows))
    save('conditions.json',dict(results=results,targets=targets,connected=bool(connected)))
    for q in ('Q11','Q12'):
        if run('replay-'+q,'scripts/revival','check',q)['exit']:
            raise ValueError('failed '+q)
    poses=json.loads((previous('Q11')/'metrics.json').read_text())
    frame=json.loads((previous('Q12')/'metrics.json').read_text())
    save('fallback.json',dict(origin=poses['origin'],native=poses['nativeSamples'],controls=poses['controls'],
        contacts=frame['contacts'],legal=frame['legalReturns'],trials=frame['trials'],duplicates=frame['duplicates']))
    bare=results['bare']
    if not bare['observed']:
        unavailable('No independently labelled headset strokes or native predictions','Replayed Q11 and Q12. Five grip conditions recorded separately as unavailable.')
    if not bare['nativeErrorM'] or not bare['losses'] or any(bare['counts'].get(k,{}).get('n',0)<n for k,n in targets.items()):
        unavailable('Incomplete prediction, loss or bare-hand coverage','Partial counts and Q11/Q12 replays')
    save('metrics.json',dict(results=results,finding='Observed contact fractions and legal returns by condition. Missing grips excluded.'))


def latency(folder,previous,save,unavailable):
    from . import timing
    inventory(folder)
    data=timing.verify(json.loads((previous('Q13')/'trace.json').read_text()))
    stages=data['results']['timingsMS']
    save('internal.json',dict(clock=data['clock'],limits=data['limits'],stagesMS=stages))
    print('Internal collision to schedule ms',stages['collisionToSchedule'])
    def evaluate(events):
        if len({r['id'] for r in events})!=len(events) or len(events)<30:
            raise ValueError('need 30 distinct events')
        result={}
        for a,b in [('motion','visible'),('impact','audible')]:
            values=[(r[b]-r[a])*1000 for r in events]
            if min(values)<0:
                raise ValueError('onset precedes stimulus')
            result[b]=distribution(values)
        return result
    sample=[dict(id=i,motion=i,visible=i+.020,impact=i+.1,audible=i+.110) for i in range(30)]
    if abs(evaluate(sample)['visible']['median']-20)>.001:
        raise ValueError('incorrect units')
    for bad in [sample[:-1],sample+[sample[0]],sample[:-1]+[dict(sample[-1],visible=1)]]:
        try: evaluate(bad)
        except ValueError: continue
        raise ValueError('invalid timing accepted')
    path=Path('artifacts/revival/inputs/latency.json')
    if not path.exists():
        unavailable('No synchronized external motion, display, impact and audio recording','Internal stage p50 and p95 only, 16 scheduled impacts. See internal.json.')
    observed=json.loads(path.read_text())
    if not all((path.parent/observed[k]).stat().st_size for k in ('video','audio')):
        raise ValueError('missing recording')
    if not (observed['date'] and observed['clockAlignment'] and 0<observed['resolutionMS']<1000):
        raise ValueError('unmeasured alignment or resolution')
    save('metrics.json',dict(results=evaluate(observed['events']),resolutionMS=observed['resolutionMS'],
        alignment=observed['clockAlignment'],finding='External event intervals in ms, median and p95.'))


def physical_match(model,save,unavailable):
    root=Path('artifacts/revival/inputs')/model
    logs=[root/(name+'.json') for name in ('host','opponent')]
    if not all(path.exists() for path in logs):
        unavailable('Missing physical point records for '+model,'See network and mobile controls')
    host,guest=[json.loads(path.read_text()) for path in logs]
    if (host['model']!='Vision Pro' or guest['model']!=model or not guest['touches'] or not host['strokes'] or
        any(not r['signedBuild'] or not r['date'] or r['joins']<2 for r in [host,guest]) or
        host['points']!=guest['points'] or len(host['points'])!=100):
        raise ValueError('unmatched physical records')
    seen=set()
    score=[0,0]
    for index,row in enumerate(host['points'],1):
        score[['left','right'].index(row['winner'])]+=1
        if row['score']!=score or row['point']!=index or row['server'] not in ('left','right'):
            raise ValueError('invalid point')
        for event in row['contacts']:
            if event in seen:
                raise ValueError('duplicate contact')
            seen.add(event)
    if not seen:
        raise ValueError('no contacts')
    save('metrics.json',dict(score=score,contacts=len(seen),finding='Matched 100 physical points on '+model))
