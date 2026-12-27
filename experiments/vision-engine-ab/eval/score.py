"""Score a saved run. No need for a GPU to rescore the paired pixel measurements."""
import csv
import hashlib
import json
import math
from pathlib import Path
from statistics import median
import struct
import sys

from PIL import Image


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def quantile(values, q):
    return sorted(values)[math.ceil(q * len(values)) - 1]


def assess_region(image, rule):
    patch = image.crop(tuple(rule["box"])).convert("L")
    counts = patch.histogram()
    n = sum(counts)
    def q(f):
        return next(i for i in range(256) if sum(counts[:i + 1]) >= f * n)
    mid, span, dark = q(.50), q(.95) - q(.05), sum(counts[:24]) / n
    lo, hi = rule["median"]
    # One blown-out lamp cannot compensate for a black counter.
    quality = min(1, mid / lo, hi / max(1, mid), span / rule["spread"],
                  (1 - dark) / (1 - rule["dark"]), (1 - sum(counts[246:]) / n) / .97)
    return dict(median=mid, spread=span, dark=round(dark, 4), quality=round(quality, 4))


def inspect_mesh(path, dim):
    data = path.read_bytes()
    count, indices = struct.unpack_from("<II", data)
    require(count > 0 and count % 4 == 0 and indices == count * 3 // 2, "incomplete quads")
    require(len(data) == 8 + 20*count + 4*indices, "bad mesh size")
    require(max(memoryview(data)[8+20*count:].cast('I')) < count, "bad index")
    densities = {"stall": [], "repair": []}
    for pos in range(8, 8 + count*20, 80):
        quad = list(struct.iter_unpack("<5f", data[pos:pos+80]))
        for x, y, z, u, v in quad:
            require(math.isfinite(x+y+z) and 0 <= u <= 1 and 0 <= v <= 1, "bad position or UV")
        if dim is None:
            continue
        x,y,z = (sum(v[i] for v in quad)/4 for i in range(3))
        if not (2 < x < 6 and 0 < y < 3.55 and 3 < abs(z) < 6.8):
            continue
        a, b, _, d = quad
        w, h = math.dist(a[:3], b[:3]), math.dist(a[:3], d[:3])
        if min(w,h) <= .12 or w*h <= .25:
            continue
        pixels = (abs(a[3]-b[3])*dim+1) * (abs(a[4]-d[4])*dim+1)
        densities["stall" if z < 0 else "repair"].append(math.sqrt(pixels/(w*h)))
    return densities


def unreal_blade(path):
    data = path.read_bytes()
    [sections] = struct.unpack_from("<i",data)
    offset, points = 4, []
    for _ in range(sections):
        n, m = struct.unpack_from("<ii",data,offset)
        offset += 20
        points.extend(struct.iter_unpack("<3f",data[offset:offset+n*12]))
        offset += n*12 + m*4
    require(offset == len(data) and len(points)>0, "invalid Unreal paddle")
    xs, _, zs = zip(*points)
    return dict(width=(max(xs)-min(xs))/100, bottom=min(zs)/100, height=(max(zs)-min(zs))/100)


def physics(rows, plan):
    require(len(rows) == plan["ticks"], "missing ticks")
    require(all(f['tick'] == i and abs(f['t'] - i/plan['Hz']) < 1e-8 for i,f in enumerate(rows)), "time step")
    locked = [{k:v for k,v in f.items() if k not in ('paddle','rotation')} for f in rows]
    fingerprint = hashlib.sha256(json.dumps(locked,sort_keys=True,separators=(',',':')).encode()).hexdigest()
    require(fingerprint == plan["physicsSHA256"], "ball trajectory, events, or spin changed")
    # Both replayers in this fixture use yaw only, so the measured bottom is rotation invariant.
    for f in rows:
        x,y,z,w = f['rotation']
        require(abs(x)+abs(z)<1e-6 and abs(math.hypot(y,w)-1)<1e-5, "unexpected paddle rotation")
        require(all(math.isfinite(t) for t in f["paddle"]), "invalid pose")
    return fingerprint


def evaluate(root):
    plan = json.loads((root/"cases.json").read_text())
    rows = list(map(json.loads,(root/"rally.jsonl").read_text().splitlines()))
    locked = physics(rows,plan)
    assets = root/"assets"
    result = {"inputs":digest(root/"cases.json"), "physics":locked, "scores":{}, "failures":[]}
    def award(case, amount, fraction):
        require(0 <= fraction <= 1, case)
        result["scores"][case] = [round(amount*fraction, 3), amount]
        if fraction < .99999:
            result["failures"].append(case)

    metrics = list(csv.DictReader((root/"visibility.csv").read_text().splitlines()))
    samples, times = {}, []
    for item in metrics:
        key = (item["view"], int(item["tick"]))
        n, seen = int(item["core"]), int(item["visible"])
        ms = float(item["ms"])
        require(0 <= seen <= n and n>0 and math.isfinite(ms) and ms>0 and key not in samples, "invalid paired sample")
        require(1 < float(item["radius"]) < 40, "ball projection")
        samples[key] = seen/n
        times.append(ms)
    expected = set()
    rates = {}
    images = {}
    evidence = {}
    for view in plan["cameras"]:
        name = view["id"]
        ticks = plan["witnesses"] if not view["stride"] else range(view["offset"],len(rows),view["stride"])
        if view["stride"] or name in ("sideline","low"):
            expected.update((name,i) for i in ticks)
        for tick in plan["witnesses"]:
            if tick not in ticks:
                continue
            path = root/f"{name}-{tick}.png"
            with Image.open(path) as image:
                require(image.size==(1920,1080), "resolution")
                images[name,tick] = image.convert("RGB")
            evidence[path.name] = digest(path)
    require(set(samples)==expected, "missing, extra or shifted paired measurements")
    require(len(set(evidence.values())) == len(evidence), "identical image reused")
    result["frame_ms_p95"] = round(quantile(times,.95),3)
    seen = lambda key: samples[key] >= plan["ballCoverage"]
    for view in plan["cameras"]:
        if view["stride"]:
            keys = [k for k in samples if k[0]==view["id"]]
            rates[view["id"]] = dict(clear=sum(map(seen,keys)),total=len(keys))
    # Measure both leans separately with a sampling phase distinct from the benchmark.
    award("in-flight visibility",20,sum(max(0,min(1,(r["clear"]/r["total"]-.75)/.21))
                                      for r in rates.values())/len(rates))
    result["visibility"] = rates
    result["witnessCoverage"] = {f"{n}-{t}":round(samples[n,t],3) for n in ("player","low","sideline") for t in plan["witnesses"]}
    award("player at five seconds",10,int(seen(("player",600))))
    controls = [key for key in samples if key[1] in plan["witnesses"] and key!=("player",600)]
    award("other camera witnesses",10,sum(map(seen,controls))/len(controls))
    # Guard against an empty or dimmed-out paddle. Check visible red rubber in all player witnesses.
    for t in plan["witnesses"]:
        im = images["player",t]
        red = ((r,g,b) for r,g,b in im.crop((370,465,1550,1030)).resize((590,282)).get_flattened_data())
        require(sum(r>70 and r>3*g and r>2*b for r,g,b in red)>400, "missing paddle or red channel")
    contacts = [i for i,f in enumerate(rows) if "hit-left" in f["events"]]
    speeds = [math.dist(rows[i-1]['paddle'],f['paddle'])*plan['Hz'] if i and 'reset' not in f['events'] else 0
              for i,f in enumerate(rows)]
    jumps = sum(v>plan["maxSpeed"] for v in speeds)
    miss = max(math.dist(rows[i-1]['ball'],rows[i]['paddle']) for i in contacts)
    require(miss <= .045, "scripted blade moved away from impact")
    result["motion"] = dict(contacts=len(contacts), peak_mps=round(max(speeds),3), jumps=jumps,
                            worst_contact_mm=round(1000*miss,2))
    award("stroke speed",10,max(0,1-jumps/len(contacts)))
    blades = {"RealityKit":json.loads((root/"blade.json").read_text()),
              "Unreal":unreal_blade(assets/"AuthoredPaddle.bin")}
    for label,b in blades.items():
        require(.14 <= b["width"] <= .17 and .24 < b["height"] < .30, "incorrect paddle scale")
        b["clips"] = sum(abs(x) < 1.37 and abs(z) < .7625 and y + b["bottom"] < -.001
                         for x,y,z in (r['paddle'] for r in rows))
        award(label+" handle clearance",5,max(0,1-b["clips"]/(.1*len(rows))))
    result["blades"] = blades
    delta = max(abs(blades['RealityKit'][k]-blades['Unreal'][k]) for k in ("width","height","bottom"))
    award("cross-engine registration",10,int(delta < .001))
    result["regions"] = {}
    for rule in plan["regions"]:
        values = [assess_region(images[rule["camera"],t], rule) for t in plan["witnesses"]]
        worst = min(values,key=lambda v:v["quality"])
        result["regions"][rule["name"]] = worst
        award(rule["name"],4,worst["quality"])
    layers = json.loads((root/'unreal/recipe.json').read_text())
    for i in range(3):
        mesh = assets/f"city{i}.bin"
        require(digest(mesh)==layers['files'][mesh.name],"stale stage")
        density = inspect_mesh(mesh,4096 if not i else None)
        if not i:
            result['texelsPerMetre'] = {}
            for shop, values in density.items():
                require(len(values) >= 50, "missing shop surfaces")
                actual = median(values)
                result['texelsPerMetre'][shop] = round(actual,2)
                award(shop+" resolution",5,min(1,actual/plan["minTexelsPerMetre"]))
    size = int((root/"shared.bytes").read_text())
    require(0 < size <= plan["maxSharedMiB"]*1024**2, "shared asset size budget")
    result["sharedBytes"] = size
    result["images"] = evidence
    result["score"] = round(sum(v[0] for v in result["scores"].values()),2)
    result["pass"] = (result["score"]>=plan["target"] and jumps==0 and
                      all(b["clips"]==0 for b in blades.values()) and delta<.001 and
                      all(v>=plan["ballCoverage"] for v in result["witnessCoverage"].values()))
    return result


if __name__ == "__main__":
    root = Path(sys.argv[1])
    try:
        report = evaluate(root)
    except (KeyError,ValueError,OSError,struct.error,IndexError,TypeError) as e:
        print("Invalid evidence:",e,file=sys.stderr)
        raise SystemExit(2)
    (root/"score.json").write_text(json.dumps(report,indent=2)+"\n")
    print(json.dumps({k:v for k,v in report.items() if k not in ("inputs","physics","images")},indent=2))
    raise SystemExit(0 if report["pass"] else 1)
