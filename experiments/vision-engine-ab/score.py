import json,sys,hashlib,statistics,math
from pathlib import Path
cmd,folder=sys.argv[1:]
root=Path(folder)
engines=['realitykit','unreal']
def require(x,why):
    if not x:raise ValueError(why)
def sha(path):return hashlib.sha256(path.read_bytes()).hexdigest()
def assess(r):
    if not all(r.get(k) for k in engines):return 'Provisional'
    left,right=[r[k] for k in engines]
    for x in [left,right]:
        require(x['platform']=='physical' and x['model'].startswith('RealityDevice') and x['paired'] is True,'physical device required')
        require(x['hash']==sha(root/'rally.jsonl'),'different fixture')
        require(len(x['trials'])==3 and all(t['frames']>0 and t['seconds']>=60 for t in x['trials']),'incomplete trial')
        require(x['soak']>=1800 and min(x['serves'],x['returns'])>=30,'incomplete device test')
        require(len(x['ratings'])==5 and all(1<=s<=5 for s in x['ratings']),'ratings')
        require(len(x['edit'])==2 and min(x['edit'])>0,'edit timings')
    require(left['device']==right['device'] and left['wearer']==right['wearer'],'unpaired')
    def passes(x):
        return all(t['hz']>=90 and t['missed']/t['frames']<.01 for t in x['trials']) and x['healthy'] and x['poseDeltaMs']<=1000/120
    if not passes(right):return 'Keep RealityKit' if passes(left) else 'Retest both'
    gain=statistics.mean(right['ratings'])-statistics.mean(left['ratings'])
    faster=sum(right['edit'])<=.7*sum(left['edit'])
    if right['ratings'][0]>=left['ratings'][0] and right['payback'] and (gain>=1 or (gain>=0 and faster)):return 'Consider Unreal'
    return 'Keep RealityKit' if passes(left) else 'Retest both'
def validate(r):
    require(r['verdict']==assess(r.get('device',{})),'unjustified verdict')
    for path,h in r['evidence'].items():require(sha(root/path)==h,'hash mismatch')
def test():
    import copy
    def bad(f,x):
        try:f(x)
        except ValueError as e:print('rejected',e)
        else:raise RuntimeError('false pass')
    x=dict(platform='physical',paired=True,model='RealityDevice14,1',device='fixture',wearer='test',hash=sha(root/'rally.jsonl'),trials=[dict(frames=5400,hz=90,seconds=60,missed=53)]*3,soak=1800,serves=30,returns=30,ratings=[3]*5,edit=[10,10],healthy=True,poseDeltaMs=1000/120,payback=True)
    y=copy.deepcopy(x)
    pair=dict(realitykit=x,unreal=y)
    assert assess({})=='Provisional' and assess(pair)=='Keep RealityKit'
    y['edit']=[7,7]
    assert assess(pair)=='Consider Unreal'
    y['edit']=[7,7.01]
    assert assess(pair)=='Keep RealityKit'
    y['ratings']=[4]*5
    assert assess(pair)=='Consider Unreal'
    for key,v in [('poseDeltaMs',8.34),('healthy',False)]:
        assert assess(dict(pair,unreal=dict(y,**{key:v})))=='Keep RealityKit'
    for key,v in [('platform','simulator'),('hash','bad'),('trials',[])]:
        bad(assess,dict(pair,unreal=dict(y,**{key:v})))
    y['trials'][0]['missed']=54
    assert assess(pair)=='Keep RealityKit'
    bad(validate,dict(verdict='Consider Unreal',device={}))
    bad(validate,dict(verdict='Provisional',evidence={'rally.jsonl':'bad'}))
    print('score thresholds passed')
if cmd=='test':test()
elif cmd=='report':
    load=lambda p:json.loads(p.read_text()) if p.exists() else {}
    data=load(root/'measurements.json')
    d=data.get('device',{})
    result=dict(data,verdict=assess(d),evidence={str(p.relative_to(root)):sha(p) for p in sorted(root.rglob('*')) if p.is_file() and p.name not in ('results.json','summary.md') and 'bin' not in p.parts})
    validate(result)
    (root/'results.json').write_text(json.dumps(result,indent=2))
    (root/'summary.md').write_text('# '+result['verdict']+'\n\n'+'\n\n'.join(data.get('findings',[]))+'\n')
    print(result['verdict'],len(result['evidence']))
else:
    r=json.loads((root/'results.json').read_text())
    validate(r)
    require(r.get('findings') and r['evidence'],'missing findings')
    print('verified',len(r['evidence']),'files',r['verdict'])
