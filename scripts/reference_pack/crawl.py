"""Collects product pages + candidate photo URLs from makers' sites. Output: raw2/cand_<site>.json"""
import json, re, subprocess, sys, html, collections
from concurrent.futures import ThreadPoolExecutor
from urllib.parse import urljoin

def get(u):
    try:
        return subprocess.run(['curl', '-sL', '-m', '40', '-A', 'Mozilla/5.0 (X11; Linux x86_64) Chrome/120', u],
                              capture_output=True, timeout=60).stdout.decode('utf-8', 'replace')
    except Exception:
        return ''

SITES = {
 'hobbywing': dict(home='https://www.hobbywing.com/en/', cat=r'https://www\.hobbywing\.com/en/drone-propulsion(/[A-Za-z0-9_-]+)*',
                   prod=r'https://www\.hobbywing\.com/en/products/[A-Za-z0-9_.-]+', img=r'oss\.hobbywing\.com|hobbywing\.com'),
 'tmotor': dict(home='https://uav-en.tmotor.com/', cat=r'https://uav-en\.tmotor\.com/[A-Za-z_-]+/[A-Za-z_/-]*',
                prod=r'https://uav-en\.tmotor\.com/20\d\d/[^"\']+?\.html', img=r'tmotor\.com'),
 'foxeer': dict(home='https://www.foxeer.com/', cat=r'https://www\.foxeer\.com/[a-z0-9-]+-t-\d+',
                prod=r'https://www\.foxeer\.com/[a-z0-9-]+-g-\d+', img=r'foxeer\.com'),
 'iflight': dict(home='https://shop.iflight.com/FPV-Products--cat424/components-parts',
                 cat=r'https://shop\.iflight\.com/FPV-Products--cat424/components-parts[A-Za-z0-9/_?=-]*',
                 prod=r'https://shop\.iflight\.com/[A-Za-z0-9._-]+-[Pp]ro\d+', img=r'iflight\.com'),
 'speedybee': dict(sitemap='https://www.speedybee.com/xmlsitemap.php?type=products&page=1', img=r'bigcommerce\.com|speedybee'),
 'flysky': dict(home='https://www.flysky-cn.com/', cat=None,
                prod=r'https://www\.flysky-cn\.com/[a-z0-9-]*(description|specifications)[a-z0-9-]*', img=r'squarespace-cdn\.com'),
 'siyi': dict(home='https://siyi.biz/en/home', cat=r'https://siyi\.biz/en/category/[a-z-]+',
              prod=r'https://siyi\.biz/en/product/[a-z0-9-]+/[a-z0-9-]+', img=r'res\.siyi\.biz'),
}

def links(page, base):
    out = set()
    for h in re.findall(r'href="([^"#]+)"', page):
        h = html.unescape(h)
        if h.startswith('javascript'): continue
        out.add(urljoin(base, h).split('#')[0].rstrip('/') if not h.endswith('/') else urljoin(base, h))
    return out

def images(page, base, imgrx):
    out = []
    og = re.findall(r'property="og:image"\s+content="([^"]+)"|content="([^"]+)"\s+property="og:image"', page)
    for a, b in og:
        out.append(a or b)
    for m in re.finditer(r'<img[^>]+?(?:data-src|data-original|src|data-image)="([^"]+)"', page):
        out.append(m.group(1))
    out += re.findall(r'"(https?://[^"\s]+?\.(?:jpe?g|png|webp)(?:\?[^"\s]*)?)"', page)
    res = []
    for u in out:
        u = urljoin(base, html.unescape(u))
        if not re.search(imgrx, u) or re.search(r'logo|icon|favicon|banner|qrcode|\.svg|placeholder|loading|flag', u, re.I):
            continue
        if u not in res: res.append(u)
    return res

def title(page):
    m = re.search(r'property="og:title"\s+content="([^"]+)"', page) or re.search(r'<title>([^<]+)', page)
    return html.unescape(m.group(1)).strip() if m else ''

def run(name):
    c = SITES[name]
    if 'sitemap' in c:
        prods = sorted(set(html.unescape(x) for x in re.findall(r'<loc>([^<]+)', get(c['sitemap']))))
    else:
        home = get(c['home']); prods = set(); cats = {c['home']}
        L = links(home, c['home'])
        if c['cat']:
            cats |= {u for u in L if re.fullmatch(c['cat'], u)}
        prods |= {u for u in L if re.fullmatch(c['prod'], u)}
        seen = set()
        for depth in range(2):
            todo = [u for u in cats if u not in seen]
            seen |= set(todo)
            with ThreadPoolExecutor(8) as ex:
                pages = list(ex.map(get, todo))
            for u, p in zip(todo, pages):
                L = links(p, u)
                prods |= {x for x in L if re.fullmatch(c['prod'], x)}
                if c['cat']: cats |= {x for x in L if re.fullmatch(c['cat'], x)}
            if len(seen) > 150: break
        prods = sorted(prods)
    print(name, 'products', len(prods), file=sys.stderr)
    with ThreadPoolExecutor(8) as ex:
        pages = list(ex.map(get, prods))
    recs = [{'url': u, 'title': title(p), 'imgs': images(p, u, c['img'])} for u, p in zip(prods, pages) if p]
    cnt = collections.Counter(i for r in recs for i in set(r['imgs']))
    lim = max(3, len(recs) // 5)
    for r in recs:
        r['imgs'] = [i for i in r['imgs'] if cnt[i] <= lim][:10]
    json.dump(recs, open(f'raw2/cand_{name}.json', 'w'), indent=0, ensure_ascii=False)
    print(name, len(recs), sum(1 for r in recs if r['imgs']), file=sys.stderr)

if __name__ == '__main__':
    for n in sys.argv[1:]:
        run(n)
