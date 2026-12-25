"""Calibrated, synchronized side-by-side video of one isolated bright ball.

The rectified stereo rig faces +z. x points right, y up. Lens coefficients
use normalized radii. Only the forward projection needs ground truth.
"""
import json
import math
from pathlib import Path
import re
import statistics
import subprocess


RIG = dict(width=640, height=288, focalPx=335., cx=320., cy=144.,
           baselineM=1.25, origin=[0., .55, -2.45], k1=-.075, k2=.015,
           sigmaPixel=.12, sigmaFocalPx=.25, sigmaBaselineM=.0005,
           sigmaK1=.001, sigmaOriginM=.0005, sigmaSyncS=.0001,
           threshold=100, rateHz=240)


def project(point, rig):
    x, y, z = (a-b for a, b in zip(point, rig['origin']))
    for eye in (-.5, .5):
        u, v = (x-eye*rig['baselineM'])/z, -y/z
        r2 = u*u+v*v
        scale = rig['focalPx']*(1+rig['k1']*r2+rig['k2']*r2*r2)
        yield rig['cx']+u*scale, rig['cy']+v*scale, .02*scale/z


def frame(point, rig):
    w, h = rig['width'], rig['height']
    data = bytearray(2*w*h)
    for eye, (cx, cy, radius) in enumerate(project(point, rig)):
        if min(cx, cy, w-cx, h-cy) <= radius+1:
            raise ValueError('synthetic ball clipped')
        for j in range(int(cy-radius)-1, int(cy+radius)+2):
            for i in range(int(cx-radius)-1, int(cx+radius)+2):
                cover = radius+.5-math.hypot(i+.5-cx, j+.5-cy)
                data[2*w*j+eye*w+i] = round(255*max(0., min(1., cover)))
    return data


def encode(video, points, rig):
    w, h = rig['width'], rig['height']
    subprocess.run(['ffmpeg', '-v', 'error', '-n', '-f', 'rawvideo', '-pix_fmt', 'gray',
                    '-video_size', f'{2*w}x{h}', '-framerate', str(rig['rateHz']),
                    '-i', '-', '-c:v', 'ffv1', '-threads', '1', str(video)],
                   input=b''.join(frame(point, rig) for _, point in points), check=True)


def centers(data, rig):
    w = rig['width']
    pixels = [[], []]
    for match in re.finditer(rb'[^\x00]+', data):
        for index in range(match.start(), match.end()):
            if data[index] < rig['threshold']:
                continue
            j, column = divmod(index, w*2)
            eye, i = divmod(column, w)
            pixels[eye].append((i+.5, j+.5, data[index]))
    for points in pixels:
        if len(points) < 4:
            raise ValueError('missing or unresolved ball')
        weight = sum(p[2] for p in points)
        x, y = [sum(p[a]*p[2] for p in points)/weight for a in range(2)]
        if max(math.hypot(i-x, j-y) for i, j, _ in points) > 2*math.sqrt(len(points)):
            raise ValueError('ambiguous foreground')
        yield x
        yield y


def triangulate(uv, rig):
    rays = []
    for x, y in (uv[:2], uv[2:]):
        xd, yd = (x-rig['cx'])/rig['focalPx'], (y-rig['cy'])/rig['focalPx']
        u, v = xd, yd
        for _ in range(10):
            r2 = u*u+v*v
            factor = 1+rig['k1']*r2+rig['k2']*r2*r2
            u, v = xd/factor, yd/factor
        rays.append((u, v))
    (left, yl), (right, yr) = rays
    if left <= right or abs(yl-yr)*rig['focalPx'] > 1.5:
        raise ValueError('invalid disparity or stereo alignment')
    z = rig['baselineM']/(left-right)
    return [a+b for a, b in zip(rig['origin'], ((left+right)*z/2, -(yl+yr)*z/2, z))]


def reconstruct(data, rig):
    uv = list(centers(data, rig))
    xyz = triangulate(uv, rig)
    # First-order propagation of independent, one-sigma calibration inputs.
    perturbations = []
    for i in range(4):
        shifted = uv.copy()
        shifted[i] += rig['sigmaPixel']
        perturbations.append(triangulate(shifted, rig))
    for parameter, sigma in [('focalPx', 'sigmaFocalPx'), ('baselineM', 'sigmaBaselineM'), ('k1', 'sigmaK1')]:
        perturbations.append(triangulate(uv, dict(rig, **{parameter: rig[parameter]+rig[sigma]})))
    uncertainty = [math.sqrt(rig['sigmaOriginM']**2 + sum((p[i]-x)**2 for p in perturbations))
                   for i, x in enumerate(xyz)]
    return xyz, uncertainty


def ingest(video: Path, rig: dict):
    probe = subprocess.check_output(['ffprobe', '-v', 'error', '-select_streams', 'v:0',
                                     '-show_entries', 'stream=width,height,time_base:frame=pts',
                                     '-of', 'json', str(video)])
    details = json.loads(probe)
    stream, = details['streams']
    if (stream['width'], stream['height']) != (rig['width']*2, rig['height']):
        raise ValueError('resolution differs from calibration')
    num, den = map(int, stream['time_base'].split('/'))
    times = [f['pts']*num/den for f in details['frames']]
    if len(times) < 2 or any(abs((b-a)*rig['rateHz']-1) > .05 for a, b in zip(times, times[1:])):
        raise ValueError('discontinuous or wrong frame clock')
    size = stream['width']*stream['height']
    with subprocess.Popen(['ffmpeg', '-v', 'error', '-i', str(video), '-map', '0:v:0',
                           '-pix_fmt', 'gray', '-fps_mode', 'passthrough', '-f', 'rawvideo', '-'],
                          stdout=subprocess.PIPE) as decoder:
        try:
            for t in times:
                data = decoder.stdout.read(size)
                if len(data) != size:
                    raise ValueError('truncated frame')
                yield t, *reconstruct(data, rig)
            if decoder.stdout.read() or decoder.wait():
                raise ValueError('decoder and timestamps disagree')
        finally:
            if decoder.poll() is None:
                decoder.terminate()


def verify(folder: Path, shots: dict):
    if not shots:
        raise ValueError('no synthetic shots')
    (folder/'rig.json').write_text(json.dumps(RIG, indent=2))
    errors, records, controls = [], {}, []
    for index, (name, points) in enumerate(shots.items()):
        video = folder/f'projection-{index:02}.nut'
        encode(video, points, RIG)
        samples = []
        for (t, truth), (stamp, xyz, sigma) in zip(points, ingest(video, RIG), strict=True):
            if abs(stamp-t) > 1e-6:
                raise ValueError('timestamp mismatch')
            error = math.dist(xyz, truth)
            errors.append(error)
            samples.append(dict(t=stamp, truthM=truth, xyzM=xyz, sigmaM=sigma, errorM=error))
        records[name] = dict(video=video.name, bytes=video.stat().st_size, samples=samples)
    (folder/'projection-traces.json').write_text(json.dumps(records, indent=2))

    def evaluate(items):
        if not items or max(items) >= .01:
            raise ValueError('reconstruction outside 10 mm envelope')

    evaluate(errors)
    for label, trial in [
        ('wrong rate', lambda: list(ingest(video, dict(RIG, rateHz=120)))),
        ('missing ball', lambda: reconstruct(bytes(RIG['width']*RIG['height']*2), RIG)),
        ('wrong scale', lambda: evaluate([math.dist(xyz, truth) for (_, truth), (_, xyz, _)
                                          in zip(points, ingest(video, dict(RIG, baselineM=1.1)), strict=True)])),
    ]:
        try:
            trial()
        except ValueError as exc:
            controls.append([label, str(exc)])
        else:
            raise ValueError('negative control passed '+label)
    metrics = dict(source='synthetic stereo FFV1', shots=len(shots), frames=len(errors),
                   p50M=statistics.median(errors), p95M=sorted(errors)[math.ceil(.95*len(errors))-1],
                   maxM=max(errors), sigmaClockS=RIG['sigmaSyncS'], rejections=controls,
                   limits='Assumed independent calibration uncertainties, fixed rectification and isolated bright foreground. No real recording evidence.')
    (folder/'projection.json').write_text(json.dumps(metrics, indent=2))
    return metrics
