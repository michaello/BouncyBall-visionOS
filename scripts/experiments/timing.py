"""Analyze internal host times. Display and audible onset require external observation."""
from collections import defaultdict
from math import ceil, isfinite
from statistics import mean, median


def distribution(values):
    if not values:
        return None
    ordered = sorted(values)
    return dict(n=len(values),p50=median(values),p95=ordered[ceil(.95*len(values))-1],
                maximum=ordered[-1],mean=mean(values))


def analyze(frames, hz=90):
    periods = []
    minutes = defaultdict(list)
    timings = defaultdict(list)
    rss = []
    worst = elapsed = missed = 0
    previous = None
    for i,row in enumerate(frames):
        keys = ['sample','arrival','frame','simulation']
        if row['contacts']:
            keys.append('collision')
        keys.append('simulationEnd')
        if row['contacts']:
            keys.extend(['audioScheduled','audioRendered'])
        keys.extend(['renderSubmit','gpuComplete','estimatedDisplay'])
        times = [row[k] for k in keys]
        if (any(not isfinite(v) for v in times) or sorted(times)!=times or row['index']!=i
                or (previous is not None and row['frame']<=previous)):
            raise ValueError(f'clock skew or lost ordering at frame {i}')
        t = row['frame']
        if not i:
            start = t
        bucket = minutes[int((t-start)/60)]
        if previous is not None:
            dt = t-previous
            periods.append(dt*1000)
            missed += max(round(dt*hz)-1,0)
            elapsed = elapsed+dt if 1.75 <= dt*hz <= 2.25 else 0
            worst = max(worst,elapsed)
        previous = t
        if row['rssBytes']<=0 or row['thermal'] not in range(4):
            raise ValueError('invalid process sample')
        rss.append((t-start,row['rssBytes']/1048576))
        bucket.append((rss[-1][1],row['thermal'],(row['gpuComplete']-t)*1000))
        for name,a,b in [('input','sample','arrival'),('simulation','simulation','simulationEnd'),
                         ('submit','sample','renderSubmit'),('gpu','renderSubmit','gpuComplete'),
                         ('estimatedDisplay','sample','estimatedDisplay'),('audio','sample','audioScheduled'),
                         ('collisionToSchedule','collision','audioScheduled'),
                         ('offlineAudio','audioScheduled','audioRendered')]:
            if row.get(b) is not None:
                timings[name].append((row[b]-row[a])*1000)
    if len(periods)<2 or not timings['audio']:
        raise ValueError('insufficient frames or no scheduled impact')
    summary = []
    for minute,values in minutes.items():
        memory,heat,work = zip(*values)
        summary.append(dict(minute=minute+1,medianMiB=median(memory),maxThermal=max(heat),
                            frameWorkMS=distribution(work)))
    t0 = mean(t for t,_ in rss)
    slope = 60*sum((t-t0)*mb for t,mb in rss)/sum((t-t0)**2 for t,_ in rss)
    drift = growth = None
    if len(summary)>=4:
        base = summary[1]['frameWorkMS']['p95']
        drift = max(abs(m['frameWorkMS']['p95']/base-1) for m in summary[2:])
        growth = slope>0 and all(b['medianMiB']>a['medianMiB'] for a,b in zip(summary[1:],summary[2:]))
    failures = []
    miss_rate = missed/(missed+len(periods))
    for failure,condition in [('halfRate',worst>=1-1e-8),('thermal',max(m['maxThermal'] for m in summary)>1),
            ('memoryGrowth',growth),('drift',drift is not None and drift>.15),
            ('physics',mean(timings['simulation'])>=1),('missed',miss_rate>=.001)]:
        if condition:
            failures.append(failure)
    return dict(frames=len(rss),elapsedS=rss[-1][0],observedLoopHz=1000/mean(periods),
                frameMS=distribution(periods),timingsMS={k:distribution(v) for k,v in timings.items()},
                missedIntervals=missed,missFraction=miss_rate,maxHalfRateS=worst,
                rssMiBPerMinute=slope,sustainedGrowth=growth,minuteTwoDrift=drift,
                minutes=summary,failures=failures)


def synthetic(case):
    t = 0
    for i in range(4*60*90):
        t += (2 if (case=='halfRate' and 200<=i<254) or
              (case=='missed' and i%300==1) else 1)/90
        duration = .006 if case=='drift' and i>=120*90 else .004
        yield dict(index=i,frame=t,sample=t-.002,arrival=t-.001,simulation=t+.0001,
            simulationEnd=t+.0003,collision=t+.0002,audioScheduled=t+.0004,audioRendered=t+.0005,
            renderSubmit=t+.001,gpuComplete=t+duration,estimatedDisplay=t+.011,
            rssBytes=128*1048576+(4*i if case=='memoryGrowth' else 0),contacts=['table'],
            thermal=2 if case=='thermal' and i==20 else 1)


def verify(data):
    if data['targetHz']!=90 or len(data['frames'])<360:
        raise ValueError('short capture')
    controls = {}
    for case in ('fair','thermal','memoryGrowth','halfRate','missed','drift'):
        control = analyze(synthetic(case))
        expected = {'halfRate','missed'} if case=='halfRate' else set() if case=='fair' else {case}
        if set(control['failures'])!=expected:
            raise ValueError((case,control['failures']))
        controls[case]=control
    corrupt = data['frames'].copy()
    corrupt[1] = dict(corrupt[1],arrival=corrupt[1]['frame']+1)
    try:
        analyze(corrupt)
    except ValueError as e:
        controls['skew']=str(e)
    else:
        raise ValueError('clock skew accepted')
    result = analyze(data['frames'])
    print('Measured',result['frames'],'frames. Local target failures',result['failures'])
    print('Detected half rate, missed intervals, thermal, growth, drift and skew. Fair control passed.')
    return dict(results=result,syntheticControls=controls,clock=data['clock'],
        limits='Paced desktop loop with synthetic input, GPU completion and offline audio. No measured display refresh, photons, speaker onset or sustained device claim. Short-run drift and growth unknown.')
