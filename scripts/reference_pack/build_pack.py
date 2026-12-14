"""Builds the built-in reference pack (see README.md). Args: model.tflite work_dir out_dir."""
import json,sys,os,io,zipfile,numpy as np
from PIL import Image
from ai_edge_litert.interpreter import Interpreter
M,REFS,OUTD=sys.argv[1:4]
i=Interpreter(M); i.allocate_tensors()
inp=i.get_input_details()[0]['index']; out=i.get_output_details()[0]['index']
def emb(im):
    im=im.convert('RGB'); w,h=im.size; side=max(w,h)
    bg=Image.new('RGB',(side,side),(255,255,255)); bg.paste(im,((side-w)//2,(side-h)//2))
    a=np.asarray(bg.resize((224,224),Image.BILINEAR),dtype=np.float32)/127.5-1
    i.set_tensor(inp,a[None]); i.invoke(); v=i.get_tensor(out)[0]; return v/np.linalg.norm(v)
import pathlib
KB=pathlib.Path(__file__).resolve().parents[2]/'frontend_flutter/assets/data/component_brands.json'
kb={b['name']:b for b in json.load(open(KB))['brands']}
sel=json.load(open(f'{REFS}/sel_all.json'))
allv=[]   # every kept view so far: a photo reused for another product (shared banner) is dropped
items=[];rows=[];scales=[];z=zipfile.ZipFile(f'{OUTD}/reference_thumbs.zip','w',zipfile.ZIP_STORED)
for n,o in enumerate(sel):
    vecs=[];first=None
    for v in range(len(o['images'])):
        f=f'{REFS}/img/{o.get("idx",n)}_{v}.jpg'
        try: im=Image.open(f); im.load()
        except Exception: continue
        e=emb(im)
        if any(float(e@x)>0.97 for x in vecs): continue   # near-duplicate view
        if any(float(e@x)>0.97 for x in allv): continue   # same photo already used for another product
        vecs.append(e); first=first or im
    if not vecs: continue
    allv+=vecs
    pid=f'b{len(items):04d}'
    for e in vecs:
        s=float(np.abs(e).max()); rows.append(np.round(e/s*127).astype(np.int8)); scales.append(round(s/127,7))
    b=kb.get(o['brand'],{})
    model=o['model']
    for pre in (o['brand'],'GEPRC','Holybro','RadioMaster','BetaFPV','RunCam','Caddx','Walksnail','Diatone','SIYI','Hobbywing','T-Motor','Foxeer','iFlight','SpeedyBee','FlySky','Skydroid'):
        if model.lower().startswith(pre.lower()+' '): model=model[len(pre)+1:]
    items.append({'id':pid,'brand':o['brand'],'model':model.strip(),'type':o['type'],'company':b.get('company',''),
                  'country':b.get('country','China'),'src':o['src'],'views':len(vecs)})
    t=first.convert('RGB'); t.thumbnail((160,160)); buf=io.BytesIO(); t.save(buf,'JPEG',quality=70,optimize=True)
    z.writestr(f'{pid}.jpg',buf.getvalue())
z.close()
np.stack(rows).tofile(f'{OUTD}/reference_pack.bin')
json.dump({'version':'mnv3s-1','dims':1024,'collected':'2026-12','scales':scales,'items':items},open(f'{OUTD}/reference_pack.json','w'),separators=(',',':'))
print(len(items),len(rows))
