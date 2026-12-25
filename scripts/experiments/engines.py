from pathlib import Path
import json, tempfile, zipfile, hashlib, subprocess, shutil, statistics
from . import impact


def inputs(folder,ref):
    shots=impact.fixtures()
    raw=json.dumps(shots)
    if json.loads(raw)!=json.loads((ref/'fixtures.json').read_bytes()) or len(shots)!=59:
        raise ValueError('Q02 input drift')
    (folder/'fixtures.json').write_text(raw)
    text=''.join(' '.join(map(str,[s['id'],s['obstacle'],*s['p'],*s['v'],*s['w'],s['paddleSpeed'],s['duration']]))+'\n' for s in shots)
    (folder/'bench.txt').write_text(text)
    for row,shot in zip(text.splitlines(),shots,strict=True):
        if list(map(float,row.split()[2:]))!=[*shot['p'],*shot['v'],*shot['w'],shot['paddleSpeed'],shot['duration']]:
            raise ValueError('bad adapter')
    return text


def bench(folder,ref,run,name='box3d',repo='erincatto/box3d',pin='804557eb957ae77454c33f09b34a23bd4ffb0708'):
    data=inputs(folder,ref)
    with tempfile.TemporaryDirectory(dir=Path('artifacts/revival/work').resolve()) as tmp:
        src=Path(tmp)
        tar=src/'engine.tar.gz'
        url=f'https://codeload.github.com/{repo}/tar.gz/{pin}'
        if run(name+'-fetch','curl','-fsSL','--retry','2','--max-time','120',url,'-o',str(tar))['exit']:
            raise ConnectionError((folder/(name+'-fetch.log')).read_text())
        engine=src/'engine'
        engine.mkdir()
        subprocess.run(['tar','-xzf',tar,'--strip-components=1','-C',engine],check=True)
        licence=(engine/'LICENSE').read_text()
        if 'THE SOFTWARE IS PROVIDED' not in licence or 'Permission is hereby granted' not in licence:
            raise ValueError('unexpected licence')
        (folder/(name+'-LICENSE')).write_text(licence)
        hashes={}
        with zipfile.ZipFile(Path.home()/'stuff/visionos-game-research.zip') as archive:
            for f in ('phys.h','backend_box3d.cpp' if name=='box3d' else 'backend_jolt.cpp'):
                raw=archive.read('research/starter/core/'+f)
                hashes[f]=hashlib.sha256(raw).hexdigest()
                (src/f).write_bytes(raw.replace(b'-9.81f',b'-9.8f'))
        shutil.copy('scripts/experiments/Bench.cpp',src)
        (src/'CMakeLists.txt').write_text("""cmake_minimum_required(VERSION 3.22)
project(RallyBench C CXX)
set(CMAKE_CXX_STANDARD 17)
set(BOX3D_SAMPLES OFF CACHE BOOL "")
set(BOX3D_UNIT_TESTS OFF CACHE BOOL "")
set(BOX3D_VALIDATE OFF CACHE BOOL "")
add_subdirectory(engine)
add_executable(testball Bench.cpp backend_box3d.cpp)
target_link_libraries(testball PRIVATE box3d)
""")
        if name.startswith('jolt'):
            (src/'CMakeLists.txt').write_text("""cmake_minimum_required(VERSION 3.22)
project(RallyBench C CXX)
set(CMAKE_CXX_STANDARD 17)
foreach(key INTERPROCEDURAL_OPTIMIZATION ENABLE_ALL_WARNINGS DEBUG_RENDERER_IN_DEBUG_AND_RELEASE PROFILER_IN_DEBUG_AND_RELEASE GENERATE_DEBUG_SYMBOLS)
  set(${key} OFF CACHE BOOL "")
endforeach()
set(CPP_EXCEPTIONS_ENABLED ON CACHE BOOL "")
set(CPP_RTTI_ENABLED ON CACHE BOOL "")
add_subdirectory(engine/Build)
add_executable(testball Bench.cpp backend_jolt.cpp)
target_compile_definitions(testball PRIVATE JOLT_TEST)
target_link_libraries(testball PRIVATE Jolt)
""")
        build=src/'out'
        for step,cmd in [('configure',['cmake','-S',str(src),'-B',str(build),'-DCMAKE_BUILD_TYPE=Release']),
                         ('build',['cmake','--build',str(build),'--target','testball','-j','4'])]:
            if run(name+'-'+step,*cmd)['exit']:
                raise ValueError(name+' '+step)
        raw=subprocess.run([build/'testball'],input=data,text=True,capture_output=True)
        (folder/(name+'.json')).write_text(raw.stdout)
        (folder/(name+'.log')).write_text(raw.stderr)
        raw.check_returncode()
        metrics=impact.compare(folder,[name])[name]
        rows=json.loads((folder/(name+'-errors.json')).read_text())
        metrics.update(pin=pin,source=url,archiveSHA256=hashlib.sha256(tar.read_bytes()).hexdigest(),wrapper=hashes,
            medianCPUus=statistics.median(r['cpuPerSampleUs'] for r in rows),
            limits='SI m kg s rad, gravity 9.8, 2.7 g solid sphere, 240 Hz CCD, tuned margins. No air forces, hollow inertia, deformable net or rubber. CPU includes readback. Q02 impulse criterion and 220 to 240 mm apex.',
            licence='MIT')
        if name.startswith('jolt'):
            spins={round(float(r)*2000):float(w) for label,r,w in (line.split() for line in raw.stderr.splitlines() if line.startswith('spin '))}
            if set(spins)!={16,20,40}:
                raise ValueError('missing torque trial')
            metrics.update(radSByDiameterMM=spins,expectedRadS=10,toleranceRadS=.1)
            print(name,spins)
        return metrics
