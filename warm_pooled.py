"""Pool alternating blocks: menu mark, the Frontier stage that holds the change, and everything else."""
import json, random, statistics as st, sys
from pathlib import Path
rows = []
for f in sys.argv[1:]:
    r = json.loads(Path(f).read_text()); seen = {'a': 0, 'b': 0}
    if r.get('error'): print(Path(f).stem, 'INCOMPLETE', len(r['visits']), 'of', r['o']['visits'], r['error'][:60])
    for v in r['visits']:
        assert v['ok'] == 1 and v['menu'], v
        assert not any('ERROR' in c[1] or c[1].startswith('EXC') for c in v['cons'])
        n = seen[v['side']]; seen[v['side']] += 1
        if n and v['bytes']: print(Path(f).stem, 'visit', v['visit'], v['side'], 'downloaded', v['bytes'], 'bytes: not counted as warm'); continue
        t = {k: x for x, k in v['t']['stages']}
        fr = t['Placing barriers and buildings'] - t['Raising mountains and filling the sea']
        rows.append(dict(block=Path(f).stem, visit=v['visit'], side=v['side'], n=n, menu=v['menu'], before=t['Raising mountains and filling the sea'], frontier=fr, after=v['menu'] - t['Placing barriers and buildings']))
for b in dict.fromkeys(r['block'] for r in rows):
    print(b, *(f"{r['side']}{r['n']}:{r['menu']}/{r['frontier']}" for r in rows if r['block'] == b))
rng = random.Random(1)
for label, pick in [('cold', lambda r: r['n'] == 0), ('warm, all', lambda r: r['n'] > 0), ('warm, without the disturbed pair (head3 visits 8 and 9)', lambda r: r['n'] > 0 and not (r['block'] == 'head3' and r['visit'] >= 8)), ('warm, second visit only', lambda r: r['n'] == 1), ('warm, third and later', lambda r: r['n'] > 1)]:
    sel = [r for r in rows if pick(r)]
    blocks = list(dict.fromkeys(r['block'] for r in sel))
    print(label)
    for k in ['menu', 'before', 'frontier', 'after']:
        g = {s: [r[k] for r in sel if r['side'] == s] for s in 'ab'}
        if min(map(len, g.values())) < 2: continue
        by = {b: {s: [r[k] for r in sel if r['side'] == s and r['block'] == b] for s in 'ab'} for b in blocks}
        d = [st.mean(x['b']) - st.mean(x['a']) for x in by.values() if x['a'] and x['b']]
        boot = sorted(st.mean(rng.choices(d, k=len(d))) for _ in range(20000)) if len(d) > 1 else [0]*20000
        print(f"  {k:8} n={len(g['a'])}/{len(g['b'])} median {st.median(g['a']):.0f} -> {st.median(g['b']):.0f}  mean {st.mean(g['a']):.0f} -> {st.mean(g['b']):.0f}  sd {st.stdev(g['a']):.0f}/{st.stdev(g['b']):.0f}  change per block {st.mean(d):+.0f} [{boot[500]:+.0f}, {boot[19499]:+.0f}]  slower in {sum(x > 0 for x in d)} of {len(d)}")
