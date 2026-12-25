import math
from itertools import product


def analyze(rows):
    modes = ['replication','trajectory','rollback','validation','reconciliation']
    results = []
    if len(rows)!=4000:
        raise ValueError('incomplete trial count')
    def p95(xs):
        return sorted(xs)[math.ceil(.95*len(xs))-1]
    for mode,rtt,impaired in product(modes,[20,50,100,150],[False,True]):
        batch = [row for row in rows if (row['mode'],row['rtt'],row['impaired'])==(mode,rtt,impaired)]
        if sorted(r['point'] for r in batch)!=list(range(1,101)):
            raise ValueError('missing point')
        corrections = [x for row in batch for x in row['corrections']]
        delays = [r['delay']*1000/120 for r in batch]
        losses = sum(r['lost'] for r in batch)
        if bool(losses)!=impaired:
            raise ValueError('impairment not exercised')
        report = dict(mode=mode,rtt=rtt,impaired=impaired,n=len(batch),losses=losses,
            correctionP95M=p95(corrections),correctionMaxM=max(corrections),
            holdP95MS=p95([r["heldTicks"]*1000/120 for r in batch]),inputP95MS=p95(delays),rejected=sum(r['rejected'] for r in batch),
            disagreements=sum(r['disagreement'] for r in batch),unsettled=sum(r['peerMismatch'] for r in batch))
        results.append(report)
    if any(r['unsettled'] for r in results):
        raise ValueError('unsettled replica')
    if any(r['disagreements'] or r['rejected'] for r in results if r['mode']=='reconciliation'):
        raise ValueError('chosen path diverged from legal offline returns')
    return results
