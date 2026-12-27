"""Contact sheet of the same camera, replay tick and exposure across the main stages."""
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
import sys,json

root=Path(sys.argv[1])
results=json.loads((root/'results.json').read_text())
page=Image.new('RGB',(1968,1820),'#111416')
ink=ImageDraw.Draw(page)
def label(x,y,text,size=28,fill='#e4e5e7',align='lm'):
    font=ImageFont.truetype('/System/Library/Fonts/Helvetica.ttc',size)
    ink.text((x,y),text,fill=fill,font=font,anchor=align)
def shot(folder,name,pos,width):
    with Image.open(root/folder/(name+'.png')) as frame:
        assert frame.size==(1920,1080)
        page.paste(frame.convert('RGB').resize((width,width*9//16),Image.Resampling.LANCZOS),pos)
label(24,42,'Temple Street, Hong Kong',44)
label(1944,45,'RealityKit  /  M2 Max  /  5.00 s',26,'#b3bfc6','rm')
shot('hk09','corner',(24,84),1920)
label(25,1200,'HK09     Night lighting, path-traced pavement and live ray-traced reflections',29)
label(1942,1200,'Combined scene',24,'#b3bfc6','rm')
for n,text,x in [(4,'Procedural street',24),(5,'Daylight capture',669),(8,'Physical pavement and reflections',1314)]:
    shot('hk0'+str(n),'corner',(x,1246),630)
    label(x,1639,'HK0'+str(n)+'     '+text,25)
label(24,1717,'The same 120 Hz rally in each view. Mac offscreen captures. No headset frame rate inferred.',25,'#b3bfc6')
label(24,1762,'Adapted from Hong Kong - Temple Street Night Market by Tommy Lahitte, superspl.at/scene/c0c28787. CC BY 4.0. See CREDIT.txt.',24,'#b3bfc6')
page.save(root/'Temple-Street.jpg',quality=94,subsampling=0)
