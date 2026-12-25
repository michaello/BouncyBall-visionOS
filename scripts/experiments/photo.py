import hashlib
from pathlib import Path
import subprocess
import tempfile
from PIL import Image,ImageDraw

URL='https://butterflyonline.com/Catalogs/Butterfly-Table-Tennis-Catalog-2025.pdf'
SHA='4d34b75c4b528c1108bb730fb0f078cef591f3e3c08302e4171bd05293eb2c92'


def measure(file,vertices):
    image=Image.open(file).convert('RGB')
    mask=Image.new('L',image.size)
    ImageDraw.Draw(mask).polygon(vertices,fill=255)
    colors=[pixel for pixel,inside in zip(image.getdata(),mask.getdata()) if inside]
    if len(colors)<3000:
        raise ValueError('missing surface')
    luma=sorted(.2126*r+.7152*g+.0722*b for r,g,b in colors)
    return dict(sha256=hashlib.sha256(file.read_bytes()).hexdigest(),pixels=len(colors),
        luma=[round(luma[int(len(colors)*q)],2) for q in (.1,.5,.9)],
        rgb=[round(sum(c)/len(c),2) for c in zip(*colors)],polygon=vertices)


def check(folder,previous,run):
    work=Path('artifacts/revival/work')
    with tempfile.TemporaryDirectory(dir=work) as tmp:
        pdf=Path(tmp)/'catalog.pdf'
        if run('catalog','curl','-fsSL','--retry','2','--max-time','180',URL,'-o',str(pdf))['exit']:
            raise ConnectionError((folder/'catalog.log').read_text())
        if hashlib.sha256(pdf.read_bytes()).hexdigest()!=SHA:
            raise ValueError('catalog changed. Review crop before comparison')
        labels=subprocess.check_output(['pdftotext','-f','49','-l','49','-layout',pdf,'-'])
        if b'CENTREFOLD 25' not in labels or labels.index(b'CENTREFOLD 25')>labels.index(b'EUROPA 25'):
            raise ValueError('wrong product')
        crop=['-scale-to','1920','-x','16','-y','150','-W','700','-H','356']
        subprocess.run(['pdftoppm','-f','49','-l','49',*crop,'-singlefile','-png',pdf,Path(tmp)/'T'],check=True)
        photo=measure(Path(tmp)/'T.png',[(46,75),(255,59),(418,80),(104,114)])
        renders={}
        for q in ('Q06','Q07','Q08'):
            for path in sorted(previous(q).glob('*-elevated.png')):
                result=measure(path,[(283,294),(459,226),(665,278),(480,374)])
                result.update(deltaLuma=round(result['luma'][1]-photo['luma'][1],2),path=str(path))
                renders[q+'/'+path.stem]=result
        if len(renders)!=31 or len({r['sha256'] for r in renders.values()})<20:
            raise ValueError('incomplete comparison')
        print('T',photo['luma'],'folding',renders['Q06/folding-elevated']['luma'],'constant',renders['Q07/constant-elevated']['luma'])
        return dict(page=49,printedPages=[96,97],url=URL,sha256=SHA,crop=crop,
            reference=photo,renders=renders,limits='sRGB code luma p10, median, p90. Inset half-table polygons. Different perspective and exposures prevent calibrated reflectance comparison.',
            silhouette='Projected top depth / width about 74/659 in T and 229/620 in folding. T has white braces and light caster mounts. Folding has dark supports, brighter tape, red pivots. Both have dark apron, white edge lines, post-mounted mesh and casters.',
            finding='Keep original folding geometry for visible articulated chassis. Frame finish and viewing angle differ from the catalogue. No photorealism claim.')
