"""Turns crawled candidates into selection rows (brand, model, type, images, src). Output: sel_new.json"""
import json, re, collections, html
BR = {'siyi': 'SIYI Technology', 'hobbywing': 'Hobbywing', 'tmotor': 'T-Motor', 'foxeer': 'Foxeer',
      'iflight': 'iFlight', 'speedybee': 'SpeedyBee', 'flysky': 'FlySky'}
RULES = [(r'gimbal|pod\b|unipod|zr10|zr30|zt30|zt6|a8 mini|a2 mini|c12\b|c11\b|c01', 'gimbal'),
 (r'gps|gnss|rtk|compass|m10\b', 'gnss'), (r'airspeed', 'other'),
 (r'telemetry|data ?link|datalink|data transmission|dk32|hm30|digital link|image transmission|tr01|yl20|yl50', 'telemetry'),
 (r'power module|pm0|hall power', 'power_module'), (r'frame', 'frame'), (r'\bstack\b', 'flight_controller'),
 (r'flight control|autopilot|\bfc\b|unifc|\bn7\b|f4 |f405|f722|f745|h743|aio|avionics|s3\b', 'flight_controller'),
 (r'propulsion system|integrated|power system|x-?series|\bx6\b|\bx8\b|\bx9\b|x11|x13|h\d+md|p\d+m\b|e3\b|e6\b|e8\b|d6\b', 'motor'),
 (r'\besc\b|speed controller|4-?in-?1', 'esc'), (r'motor|kv\b|\d{4}\s*\d{3,4}kv', 'motor'),
 (r'propeller|blade|\bprops?\b|\bmfp\b|\bmsc\b|\bvsc\b|\bmfc\b|\bhf\b', 'propeller'),
 (r'receiver|\brx\b|elrs|gr02|fbr8|inr4', 'rc_receiver'),
 (r'radio|transmitter|remote|controller|\bmk15|\bmk32|uni-?rc|ft24|fm30|commando|pl18|paladin|nb4|noble|i6|g11p|st16', 'rc_transmitter'),
 (r'vtx|video transmi|air unit', 'video_tx'), (r'camera|\bcam\b', 'camera'), (r'frame', 'frame'),
 (r'battery|lipo', 'battery')]
BAD = (r'accessor|spare|sticker|cable|strap|case|bag|shirt|hat|merch|airsoft|bundle|gift|canopy|screw|tool|charger|antenna|'
       r'mount|holder|lanyard|cover|replacement|software|t-shirt|hoodie|protective|foam|plate|set of|pcs\b|parts$|parts\b|lens|'
       r'adapter|tester|pump|spray|nozzle|scooter|skateboard|car\b|crawler|ezrun|xerun|platinum|skywalker|seps|switch|'
       r'buzzer|led|goggle|module board|connector|wire|screen|filter|swag|gauge|rtf|bnf|pnp|drone$|\bquad|whoop.*(rtf|bnf)|'
       r'duct|guard|bracket|wrapped|extension|chimera|scope camera battery|studio|uniai|uavlist|discontinued|hobbywing:|helicopter|rc plane|airplane|aircraft esc|f3p|boat|marine|ship|crawler')
def norm(site, u):
    if site == 'foxeer': return u.replace('.images.100x100.', '.images.400x400.')
    if site == 'iflight': return re.sub(r'\?x-oss-process=.*$', '', u) + '?x-oss-process=image/resize,w_480/format,jpg'
    if site == 'flysky': return u.split('?')[0] + '?format=500w'
    return u
def clean_title(t, brand):
    t = re.split(r'\s+[|–-]\s+(?:SIYI|iFlight Store|Flysky|Foxeer)\b', t)[0]
    t = re.sub(r'^Buy\s+', '', t); t = re.sub(r'-DESCRIPTION|-SPECIFICATIONS| description| SPECIFICATIONS', '', t, flags=re.I)
    t = t.split(' | ')[0]
    t = re.sub(r'^(Foxeer|SpeedyBee|iFlight|HOBBYWING|T-Motor)\s+', '', t, flags=re.I)
    return re.sub(r'\s+', ' ', html.unescape(t)).strip()[:60]
out = []; seen = set()
def add(brand, model, typ, imgs, src):
    m = model.lower()
    if re.match(r'(tbs|team blacksheep|lumenier|t-?motor for|ethix)\b', m): return
    for b in ('Gemfan', 'HQProp', 'DJI', 'Caddx', 'Walksnail', 'RunCam'):
        if m.startswith(b.lower()):
            brand = {'Caddx': 'Caddx / Walksnail', 'Walksnail': 'Caddx / Walksnail'}.get(b, b); model = model[len(b):].strip(' -')
    key = (brand, model.lower())
    if key in seen or not imgs: return
    seen.add(key); out.append({'brand': brand, 'model': model, 'type': typ, 'images': imgs[:6], 'src': src})
def typeof(t):
    return next((ty for rx, ty in RULES if re.search(rx, t)), None)
for site, brand in BR.items():
    for r in json.load(open(f'raw2/cand_{site}.json')):
        t = r['title']; tl = (t + ' ' + r['url']).lower()
        if re.search(BAD, t.lower()): continue
        if site == 'hobbywing' and not re.search(r'drone|uav|vtol|multirotor|fpv|propulsion|xrotor|fixed.wing|propeller|datalink', tl): continue
        typ = typeof(t.lower()) or (typeof(tl) if site in ('siyi', 'flysky') else None)
        if not typ: continue
        imgs = [norm(site, u) for u in r['imgs'] if not u.endswith('_thumb.webp')]
        add(brand, clean_title(t, brand), typ, imgs, r['url'])
# Skydroid (official API)
SKY = {'遥控器': 'rc_transmitter', '相机/吊舱': 'gimbal', '航电系统': 'flight_controller', '接收机': 'rc_receiver'}
for c in json.load(open('raw2/sky_getProductCategoryAndInfoList.json'))['data']:
    for p in c.get('productInfoList') or []:
        typ = SKY.get(c['name']) or ({'YL20': 'telemetry', 'YL50': 'telemetry', 'TR01': 'telemetry'}.get(p['name']))
        if not typ or p['name'].startswith('三体'): continue
        imgs = [p['url']] + re.findall(r'src="([^"]+)"', p.get('description') or '')[:5]
        add('Skydroid', p['name'], typ, imgs, f'https://www.skydroid.xin/productInfo?id={p["id"]}')
# cap per (brand,type)
cap = collections.Counter(); fin = []
for o in out:
    k = (o['brand'], o['type'])
    lim = 24 if o['brand'] in ('Skydroid', 'SIYI Technology', 'Hobbywing', 'T-Motor') else 14
    if cap[k] >= lim: continue
    cap[k] += 1; fin.append(o)
json.dump(fin, open('sel_new.json', 'w'), indent=0, ensure_ascii=False)
print(len(fin), collections.Counter(o['brand'] for o in fin))
print(collections.Counter((o['brand'], o['type']) for o in fin))
