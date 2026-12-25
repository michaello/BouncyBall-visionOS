"""Review decisions pinned to the runs on which they were based."""
import copy
import hashlib
import json

# Run prefixes are immutable. A repeat never silently changes a reviewed observation.
REVIEWS = """111211824171|59 fixtures|drops 36/36 Swift vs 0/36 native|Swift|native cadence and contact mismatch
110559758137|5 rates|120 Hz median 0.838 mm, p95 2.948 mm full flight|fixed drag|synthetic endpoints
110847565922|12000 swings|7200 hits, 4800 clear, zero wrong or duplicate|swept contact|synthetic geometry
110559758137|5 rates|5 swapped-sign controls rejected|retain Magnus and spin decay|no measured spins
111149306093|120 impacts|56 prior failures, zero after repair, 144 net trials|analytic net|cloth duplicates
112830630311|4 constructions|both originals within 1 mm, folding 25172 vs bridge 23432 triangles|folding|T0 studio only
113733359070|40 frames|line contrast 0.532 to 0.548|constant PBR|mapped alternatives inconclusive
114131570082|21 conditions|dim contrast combined 0.381 vs dynamic 0.319|combined in lab, system lighting in room|desktop shadow differences
114336862305|4 sizes|16.8 to 40 mm ball, max registration error 0.000060 mm|100%, compact optional|seated reach limited
114912196193|480 frames|p95 7.941 vs 8.216 ms|RealityKit|Metal aliasing and missing environment
115153085120|112 frames|current p50 5.16 mm, p95 116.42 mm|raw contact pose|synthetic gaps
115153085120|108 pairs|overshoot 89.7 vs hybrid 30.8 mm|avoid extrapolated hits|native predictions unavailable
121243011958|240 trials|120 contacts, zero duplicates|live sweep|no physical misses measured
121243011958|120 contacts|legal 5, 10, 40 per 40|standard volume, assisted room|grip fairness unknown
121502601969|360 frames|69.61 Hz, 56 missed, physics mean 0.00373 ms|frame target failed|short desktop sample
121502601969|16 contacts|audio schedule p95 2.924 ms|keep internal instrumentation|physical onset unknown
121805495326|3382 ticks|12 points, zero observed state delta|fixed tick|Vision runtime separate
122620603255|100 points|zero disagreements across independent processes|host authority|local transport only
122634266319|4000 trials|0/800 disagreements chosen path, worst correction 740 mm|40 tick rewind|visible correction risk
123904021478|120 attempts|contacts 24, 3, 24, 10, 24 per 24. Both simulators won points|assisted|direct drag weak
124605005628|2 drills|8 wall contacts, 9 alternating bot contacts|practice plus local host|no volunteer timing
124605005628|0 people|unaided fraction unknown|withhold viability claim|study protocol only""".splitlines()


def link(path):
    if not path.stat().st_size:
        raise ValueError('empty '+str(path))
    return dict(path=str(path),sha256=hashlib.sha256(path.read_bytes()).hexdigest())


def collect(root,design):
    base=root/'20261225T105924506833Z/Q01/baseline.json'
    template=json.loads(base.read_text())['experiments']
    if design!=template or len(template)!=22:
        raise ValueError('baseline disagreement')
    history={}
    for path in sorted(root.glob('*/Q*/run.json')):
        q=path.parent.name
        if q=='Q19':
            continue
        run=json.loads(path.read_text())
        if run.get('item')!=q:
            raise ValueError(str(path))
        history.setdefault(q,[]).append((path,run))
    rows=[]
    for plan,line in zip(design,REVIEWS,strict=True):
        stamp,count,observed,choice,risk=line.split('|')
        q=plan['evidence'][0]
        proof=root/('20261225T'+stamp+'Z')/q
        if not json.loads((proof/'run.json').read_text()).get('passed'):
            raise ValueError('unverified '+q)
        attempts={}
        for key in plan['evidence']:
            attempts[key]=[]
            for file,run in history.get(key,[]):
                evidence=file.parent/'metrics.json'
                record=dict(run=link(file),passed=bool(run.get('passed')))
                if evidence.exists():
                    record['metrics']=link(evidence)
                if int(key[1:])>=20 and record['passed']:
                    record['finding']=json.loads(evidence.read_text())['finding']
                elif (file.parent/'block.json').exists():
                    record['block']=json.loads((file.parent/'block.json').read_text())
                attempts[key].append(record)
        pending=[k for k,v in attempts.items() if not v or not v[-1]['passed']]
        rows.append(dict(plan,observation=observed,trialCountAndUnits=count,decision=choice,
            remainingRisk=risk,baselineProof=link(base),reviewed=link(proof/'metrics.json'),
            attempts=attempts,unresolved=pending,scope='local controls only. Gated findings listed separately.'))
    return rows


def generate(folder,design):
    def validate(rows):
        if rows!=collect(folder.parents[1],design):
            raise ValueError('incomplete, stale or unsupported claim')
    rows=collect(folder.parents[1],design)
    matrix=folder/'matrix.json'
    matrix.write_text(json.dumps(rows,indent=2)+'\n')
    validate(json.loads(matrix.read_text()))
    for kind in ('missing','stale','promotion','failure'):
        bad=copy.deepcopy(rows)
        if kind=='missing': bad.pop()
        if kind=='stale': bad[0]['reviewed']['sha256']='old'
        if kind=='promotion': bad[-1]['scope']='physical headset and five users'
        if kind=='failure': bad[14]['observation']='timing passed'
        try: validate(bad)
        except ValueError: continue
        raise ValueError('accepted '+kind)
    print('22 reviewed rows. Rejected missing row, stale link, false hardware promotion and hidden timing failure')
    return dict(rows=len(rows),matrix=link(matrix),unresolved=sorted(set(q for row in rows for q in row['unresolved'])))
