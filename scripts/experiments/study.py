from collections import defaultdict
from datetime import date
from pathlib import Path
import json,math


def summarize(records,fields,source):
    people=defaultdict(list)
    for r in records:
        if r['origin']!=source or r['consent'] is not True or set(fields)-r.keys():
            raise ValueError('unverified observation')
        date.fromisoformat(r['date'])
        if (not r['device'] or not r['participant'] or not r['grip'] or not 1<=r['fairness']<=5
            or not 0<=r['fatigue']<=10 or r['perceivedMissCount']<0 or r['minutes']<=0):
            raise ValueError('invalid condition')
        if r['minutes']<10 and r['voluntaryReplay'] is not None:
            raise ValueError('early continuation question')
        for key in ['firstReturnSeconds','fiveHitSeconds']:
            t=r[key]
            if t is not None and (not math.isfinite(t) or not 0<=t<=60*r['minutes']):
                raise ValueError('bad time')
        if r['fiveHitSeconds'] is not None and (r['mode']=='wall' or r['firstReturnSeconds'] is None
             or r['firstReturnSeconds']>r['fiveHitSeconds'] or r['alternatingLegalContacts']<5):
            raise ValueError('invalid rally')
        people[r['participant']].append(r)
    if len(people)<5 or not {'casual','experienced'}<={r['experience'] for r in records}:
        raise ValueError('insufficient cohort')
    starts=[]
    for rows in people.values():
        rows.sort(key=lambda r:r['order'])
        if sorted(r['mode'] for r in rows)!=['bot','friend','friend','wall'] or [r['order'] for r in rows]!=[1,2,3,4]:
            raise ValueError('unmatched study')
        a,b=[r for r in rows if r['mode']=='friend']
        if not b['swap'] or a['swap'] or {a['role'],b['role']}!={'touch','host'}:
            raise ValueError('missing swap')
        starts.append(a['role'])
    if abs(starts.count('touch')-starts.count('host'))>1:
        raise ValueError('unbalanced roles')
    new=[rows[0] for rows in people.values() if rows[0]['headsetExperience']=='new']
    if not new:
        raise ValueError('no new users')
    modes={}
    for mode in ['wall','bot','friend']:
        rows=[r for r in records if r['mode']==mode]
        asked=[r for r in rows if r['voluntaryReplay'] is not None]
        modes[mode]=dict(n=len(rows),returnsUnder30=sum(r['firstReturnSeconds'] is not None and r['firstReturnSeconds']<30 for r in rows),
            fiveUnder120=None if mode=='wall' else sum(r['fiveHitSeconds'] is not None and r['fiveHitSeconds']<120 for r in rows),
            replayAsked=len(asked),continued=sum(r['voluntaryReplay'] is True for r in asked),
            paired=[{key:r[key] for key in ('participant','role','fairness','fatigue','grip','perceivedMissCount','discomfort')} for r in rows])
    return dict(origin=source,people=len(people),novices=len(new),unaided=sum(not r['assistance'] for r in new),modes=modes)


def check(previous,save,unavailable):
    guide=json.loads((previous('Q18')/'study.json').read_text())
    fields=guide['fields']+['origin','alternatingLegalContacts']
    save('form.json',dict(guide,fields=fields,ratings='Fairness 1 to 5. Fatigue 0 to 10. Use null for unreached times and unasked replay.'))
    fixture=[]
    for i in range(6):
        modes=['wall','bot','friend']
        modes=modes[i%3:]+modes[:i%3]
        modes.insert(modes.index('friend')+1,'friend')
        for j,mode in enumerate(modes):
            swap=mode=='friend' and modes.index(mode)!=j
            touch=mode=='friend' and bool(i%2)!=swap
            fixture.append(dict(origin='synthetic',date='2026-12-25',participant=f'fixture-{i}',consent=True,
                device='simulated mobile' if touch else 'simulated headset',headsetExperience='new' if i<4 else 'prior',
                experience='casual' if i%2 else 'experienced',mode=mode,order=j+1,role='touch' if touch else 'host',
                swap=swap,assistance=i==0,firstReturnSeconds=26+i,fiveHitSeconds=None if mode=='wall' else 118+i,
                alternatingLegalContacts=0 if mode=='wall' else 5,perceivedMissCount=i,fairness=3,fatigue=1,
                discomfort=False,grip='fixture',minutes=10,voluntaryReplay=i%2==0))
    summary=summarize(fixture,fields,'synthetic')
    if summary['unaided']!=3 or summary['modes']['bot']['fiveUnder120']!=2:
        raise ValueError('threshold regression')
    for bad,origin in [(fixture,'physical'),(fixture[:16],'synthetic'),(fixture[1:],'synthetic'),
                       ([dict(fixture[0],consent=False)]+fixture[1:],'synthetic'),
                       ([dict(r,swap=False) for r in fixture],'synthetic')]:
        try: summarize(bad,fields,origin)
        except ValueError: continue
        raise ValueError('invalid session accepted')
    save('synthetic.json',dict(records=fixture,summary=summary))
    print('24 synthetic forms. Rejected 5 invalid study controls.')
    file=Path('artifacts/revival/inputs/study.json')
    if not file.exists():
        unavailable('No consented participant records. Observed people 0 of 5 minimum','Synthetic form validation only. Human outcomes unknown.')
    result=summarize(json.loads(file.read_text()),fields,'physical')
    save('metrics.json',dict(results=result,finding=f"Unaided {result['unaided']}/{result['novices']} novice starts."))
