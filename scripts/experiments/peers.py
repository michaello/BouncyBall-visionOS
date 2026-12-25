import json
import subprocess
import time
import uuid


def execute(folder,binary):
    room = 'Pong-'+uuid.uuid4().hex[:10]
    jobs = []
    try:
        for role in ['host','client']:
            with (folder/(role+'.log')).open('xb') as stream:
                jobs.append(subprocess.Popen([binary,role,room,str(folder)],stdout=stream,stderr=subprocess.STDOUT))
        start = time.monotonic()
        while any(job.poll() is None for job in jobs):
            if any(job.poll() not in (0,None) for job in jobs) or time.monotonic()-start>160:
                raise RuntimeError('peer failed, see logs')
            time.sleep(.1)
        if any(job.returncode for job in jobs):
            raise RuntimeError('peer exit')
    finally:
        for job in jobs:
            if job.poll() is None:
                job.terminate()
                job.wait()
    host,client = [json.loads((folder/(role+'.json')).read_bytes()) for role in ('host','client')]
    if (host['pid']==client['pid'] or host['joins']!=2 or client['joins']!=2 or
            (folder/'client.log').read_text().count('Discovered '+room)<2):
        raise ValueError('missing independent peer discovery or reconnect')
    if host['frames']!=client['frames'] or host['strokes']!=client['strokes']:
        raise ValueError('authoritative mismatch')
    score = (0,0)
    last = 0
    settled = []
    contacts = []
    for frame in host['frames']:
        if frame['tick']<=last or len(set(frame['events']))!=len(frame['events']):
            raise ValueError('duplicate state or contact')
        last = frame['tick']
        if 'hit-right' in frame['events']:
            contacts.append(last)
        if 'settled' in frame['events']:
            a,b = frame['score']['leftPoints'],frame['score']['rightPoints']
            if (a-score[0],b-score[1]) not in ((1,0),(0,1)) or a+b!=frame['point']:
                raise ValueError('invalid scoring')
            settled.append(dict(point=frame['point'],winner='left' if a>score[0] else 'right',
                                score=[a,b],server=frame['server'],tick=last))
            score = a,b
    if (len(settled)!=100 or not contacts or contacts!=[s['tick']+1 for s in host['strokes']] or
            host['rejected']!=2*len(contacts)+1 or not any(client['corrections'])):
        raise ValueError('missing stroke, stale packet, correction or settled point')
    print('Identical',len(settled),'settled points, score',score,'remote contacts',len(contacts),'rejected',host['rejected'])
    return dict(results=settled,remoteHits=len(contacts),rejected=host['rejected'],joins=2,
                correctionMaxM=max(client['corrections']),room=room,
                limits='Accelerated two-process Mac test. Host role on Mac, synthetic strokes, no human or headset claims.')
