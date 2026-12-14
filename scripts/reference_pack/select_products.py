"""Chooses drone components and their photo URLs from makers' store feeds (see README.md)."""
import json,glob,re,sys
OUT=sys.argv[1]
BR={'betafpv.com':'BetaFPV','www.radiomasterrc.com':'RadioMaster','holybro.com':'Holybro',
    'caddxfpv.com':'Caddx / Walksnail','www.runcam.com':'RunCam','www.diatone.us':'Diatone'}
# (regex on type+title, typeId) first match wins
RULES=[(r'gps|gnss|rtk|compass','gnss'),(r'telemetry|sik radio|microhard','telemetry'),
 (r'power module|pm0|pm[0-9]','power_module'),(r'\bstack\b','flight_controller'),
 (r'flight controller|\bfc\b|pixhawk|kakute|durandal|pix32|f4 |f405|f722|h743|aio','flight_controller'),
 (r'\besc\b|speed controller|tekko','esc'),(r'motor','motor'),(r'propeller|\bprops?\b','propeller'),
 (r'receiver|\brx\b|elrs','rc_receiver'),(r'radio|transmitter|controller|boxer|zorro|tx16|tx12|gx12|mt12|pocket','rc_transmitter'),
 (r'vtx|video transmi|air unit|avatar.*(vtx|module|transmitter)|o3|o4','video_tx'),
 (r'camera|cam\b|gofilm','camera'),(r'gimbal','gimbal'),(r'frame','frame'),
 (r'battery|lipo','battery'),(r'goggle','other'),(r'quad|drone|rtf|bnf|kopis|whoop','other')]
BAD=r'accessor|spare|sticker|cable|strap|case|bag|shirt|hat|merch|airsoft|bundle|gift|canopy|screw|tool|charger|antenna|mount|holder|lanyard|cover|lens protector|replacement|sim card|software|t-shirt|hoodie|kit upgrade|protective|foam|plate|set of|pcs\b'
seen=set();out=[]
for h,b in BR.items():
    ps=[]
    for f in sorted(glob.glob(f'raw/{h}.*.json')):
        try: ps+=json.load(open(f))['products']
        except Exception: pass
    for p in ps:
        t=(p.get('product_type') or '')+' | '+p['title']; tl=t.lower()
        if re.search(BAD,tl) or not p['images']: continue
        typ=next((ty for rx,ty in RULES if re.search(rx,tl)),None)
        if not typ: continue
        key=(b,p['title'].lower())
        if key in seen: continue
        seen.add(key)
        imgs=[i['src'] for i in p['images'][:3]]
        out.append({'brand':b,'model':re.sub(r'\s+',' ',p['title']).strip(),'type':typ,'images':imgs,'src':f'https://{h}/products/{p["handle"]}'})
json.dump(out,open(OUT,'w'),indent=0)
import collections
print(len(out),collections.Counter(o['brand'] for o in out),collections.Counter(o['type'] for o in out))
