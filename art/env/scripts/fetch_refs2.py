import json
import os
import sys
import time
import urllib.request
import urllib.parse
import urllib.error

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "reference")
H = {"User-Agent": "asset-reference-fetch/1.0 (polite; 1 request per 6 s)"}
Q = {
    "armco2": ["Armco", "Leitplanke Rennstrecke", "guardrail W-beam", "Schutzplanke"],
    "tyrewall2": ["tyre barrier", "Reifenstapel Rennstrecke", "tire barrier"],
    "catchfence2": ["catch fencing", "debris fence", "Fangzaun Rennstrecke"],
    "gantry2": ["start lights", "Startampel", "start finish line circuit"],
    "floodlight2": ["floodlight mast", "Flutlichtmast"],
    "brakeboard2": ["brake marker", "Bremspunkt Schild Rennstrecke"],
    "pit2": ["pit lane", "Boxengasse", "pit wall"],
}


def get(url, tries=6):
    delay = 8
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


for key, queries in Q.items():
    n = 0
    for q in queries:
        time.sleep(6)
        u = "https://commons.wikimedia.org/w/api.php?" + urllib.parse.urlencode(dict(action="query", generator="search", gsrsearch=q, gsrnamespace=6, gsrlimit=5, prop="imageinfo", iiprop="url|mime", iiurlwidth=1000, format="json"))
        raw = get(u)
        if not raw:
            continue
        for p in json.loads(raw).get("query", {}).get("pages", {}).values():
            ii = p["imageinfo"][0]
            if "jpeg" not in ii.get("mime", ""):
                continue
            fn = os.path.join(OUT, "%s_s%02d.jpg" % (key, n))
            if os.path.exists(fn):
                n += 1
                continue
            time.sleep(6)
            data = get(ii["thumburl"])
            if data:
                open(fn, "wb").write(data)
                open(os.path.join(OUT, "sources.txt"), "a").write("%s_r%02d.jpg\t%s\n" % (key, n, p["title"]))
                n += 1
    print(key, n, flush=True)
