"""Downloads candidate photos for sel_new.json and keeps up to 3 product-like views per item (img2/)."""
import json, subprocess, io, os, sys
import numpy as np
from PIL import Image
from concurrent.futures import ThreadPoolExecutor
sel = json.load(open('sel_new.json')); os.makedirs('img2', exist_ok=True)
def dl(u):
    try:
        b = subprocess.run(['curl', '-sL', '-m', '40', '-A', 'Mozilla/5.0', u], capture_output=True, timeout=60).stdout
        im = Image.open(io.BytesIO(b)); im.load(); return im
    except Exception:
        return None
def score(im):
    w, h = im.size
    if min(w, h) < 150 or max(w, h) / min(w, h) > 2.0: return -1
    if im.mode in ('RGBA', 'LA', 'P'):
        im = im.convert('RGBA'); bg = Image.new('RGBA', im.size, (255, 255, 255, 255)); bg.alpha_composite(im); im = bg
    a = np.asarray(im.convert('RGB').resize((96, 96)), dtype=np.float32)
    b = np.concatenate([a[:6].reshape(-1, 3), a[-6:].reshape(-1, 3), a[:, :6].reshape(-1, 3), a[:, -6:].reshape(-1, 3)])
    med = np.median(b, 0); uni = float((np.abs(b - med).max(1) < 25).mean())
    centre = a[24:72, 24:72]; busy = float(np.abs(centre - med).max(2).mean() > 20)
    return uni * (0.5 + 0.5 * busy), im
def work(n):
    o = sel[n]; best = []
    for v, u in enumerate(o['images'][:6]):
        im = dl(u)
        if im is None: continue
        s = score(im)
        if s == -1: continue
        sc, im2 = s
        best.append((sc + (0.15 if v == 0 else 0), v, im2))
    best.sort(key=lambda x: -x[0])
    keep = [b for b in best if b[0] >= 0.55][:3] or best[:1]
    for k, (sc, v, im) in enumerate(keep):
        im = im.convert('RGB'); im.thumbnail((480, 480)); im.save(f'img2/{10000+n}_{k}.jpg', quality=85)
    return n, len(keep), round(max([b[0] for b in best] or [0]), 2)
with ThreadPoolExecutor(12) as ex:
    res = list(ex.map(work, range(len(sel))))
for n, k, s in res:
    sel[n]['idx'] = 10000 + n; sel[n]['kept'] = k; sel[n]['best'] = s
json.dump(sel, open('sel_new.json', 'w'), indent=0, ensure_ascii=False)
print('items with photos', sum(1 for r in res if r[1]), 'photos', sum(r[1] for r in res))
