import json
import os
import time
import urllib.request
import urllib.parse
import urllib.error

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "reference")
H = {"User-Agent": "asset-reference-fetch/1.0 (polite; 1 request per 8 s)"}
CATS = {"armco": ["Category:Guard rails", "Category:Crash barriers", "Category:Traffic barriers"],
        "catchfence": ["Category:Catch fences", "Category:Chain-link fences", "Category:Circuit de Monaco"],
        "tyrewall": ["Category:Tyre barriers", "Category:Tire walls"],
        "gantry": ["Category:Starting lights", "Category:Motorsport start lights"],
        "circuit": ["Category:Silverstone Circuit", "Category:Circuit Zandvoort", "Category:Brands Hatch"]}


def get(url, tries=6):
    delay = 10
    for _ in range(tries):
        try:
            return urllib.request.urlopen(urllib.request.Request(url, headers=H), timeout=40).read()
        except urllib.error.HTTPError as e:
            if e.code in (429, 503):
                time.sleep(delay)
                delay *= 2
                continue
            return None
        except Exception:
            time.sleep(delay)
            delay *= 2
    return None


for key, cats in CATS.items():
    n = 0
    for c in cats:
        time.sleep(8)
        u = "https://commons.wikimedia.org/w/api.php?" + urllib.parse.urlencode(dict(action="query", generator="categorymembers", gcmtitle=c, gcmtype="file", gcmlimit=6, prop="imageinfo", iiprop="url|mime", iiurlwidth=1000, format="json"))
        raw = get(u)
        if not raw:
            print(key, c, "no response", flush=True)
            continue
        pages = json.loads(raw).get("query", {}).get("pages", {})
        print(key, c, len(pages), flush=True)
        for p in pages.values():
            ii = p["imageinfo"][0]
            if "jpeg" not in ii.get("mime", ""):
                continue
            fn = os.path.join(OUT, "%s_c%02d.jpg" % (key, n))
            time.sleep(8)
            data = get(ii["thumburl"])
            if data:
                open(fn, "wb").write(data)
                open(os.path.join(OUT, "sources.txt"), "a").write("%s_c%02d.jpg\t%s\n" % (key, n, p["title"]))
                n += 1
