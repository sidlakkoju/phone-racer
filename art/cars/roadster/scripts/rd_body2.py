import bpy
import bmesh
import math
import numpy as np
from mathutils import Vector
from rd_common import *
import rd_lines as RL

OFF = [sum(RL.SEGS[:j]) for j in range(len(RL.SEGS) + 1)]
NC = OFF[-1] + 1
ARCH_F = FR + 0.033
ARCH_R = RR + 0.030
ELL_F = (0.392, 0.366)
ELL_R = (RR + 0.030, RR + 0.030)
GAP = 0.0018
P_DOOR, P_TRUNK, P_HOOD, P_COWL, P_FENDER, P_QUARTER, P_RAIL, P_WING, P_ROCKER = 1, 2, 3, 4, 5, 6, 7, 8, 9
P_WINDSHIELD, P_ROOF, P_REARGLASS, P_QGLASS_F, P_QGLASS_R, P_SPINE, P_LENS, P_SLOT = 11, 12, 13, 14, 15, 16, 17, 18
P_RAIL_F, P_RAIL_R = 19, 20
P_BARGE = 21
BARGE_Z = .634
FIXED_PAINT = (P_HOOD, P_COWL, P_FENDER, P_QUARTER, P_RAIL, P_RAIL_F, P_RAIL_R, P_ROCKER)
FIXED_GLASS = (P_WINDSHIELD, P_ROOF, P_REARGLASS, P_QGLASS_F, P_QGLASS_R, P_SPINE)


def row(s, crown=True):
    sec = RL.section(s)
    pts = []
    for j in range(8):
        a, b = sec[j], sec[j + 1]
        n = RL.SEGS[j]
        ch = np.array([b[0] - a[0], b[2] - a[2]])
        L = np.linalg.norm(ch)
        nrm = np.array([ch[1], -ch[0]]) / L if L > 1e-6 else np.zeros(2)
        mid = (a + b) / 2
        if nrm @ np.array([mid[0], mid[2] - 0.45]) < 0:
            nrm = -nrm
        for k in range(n):
            t = RL.T7[k] if j == 7 else k / n
            p = a * (1 - t) + b * t
            if j == 6 and 0 < k and s < RL.Y_TIP and abs(b[0] - a[0]) > 0.03:
                if s < RL.Y_RIDGE0:
                    tr = 0.75
                    for _ in range(4):
                        yr = a[1] + (b[1] - a[1]) * tr
                        tr = float(np.clip((RL.ridge_x(yr) - a[0]) / (b[0] - a[0]), 0.08, 0.99))
                    Rg = a * (1 - tr) + b * tr
                    Rg[2] = RL.ridge_z(Rg[0], Rg[1])
                else:
                    u = float(np.clip((RL.Y_TIP - s) / (RL.Y_TIP - RL.Y_RIDGE0), 0, 1))
                    tr = 0.5 + 0.49 * u * u * (3 - 2 * u)
                    Rg = a * (1 - tr) + b * tr
                m = n // 2
                p = a + (Rg - a) * k / m if k <= m else Rg + (b - Rg) * (k - m) / (n - m)
            if j == 7:
                wd = 1 - (1 - t) ** 2
                p[2] = a[2] + (b[2] - a[2]) * wd
                p[1] = a[1] + (b[1] - a[1]) * wd
            elif crown and RL.CROWN[j] and not (j in (4, 5) and (s > 1.18 or s < -1.08)) and not (j == 3 and s > 1.80):
                c = RL.CROWN[j] * 4 * t * (1 - t)
                if j == 3 and s < -0.85:
                    c += float(np.interp(s, [-2.1, -1.95, -1.75, -1.45, -0.85], [0.0, 0.010, 0.07, 0.08, 0.0])) * (t ** 1.2) * ((1 - t) ** 0.8) / 0.26
                if j == 3 and s < -1.90:
                    c *= float(np.interp(s, [-2.05, -1.90], [0.15, 1.0]))
                p[0] += nrm[0] * c
                p[2] += nrm[1] * c
            pts.append(p)
    pts.append(sec[8])
    w = float(np.clip((s - 0.95) / 0.3, 0, 1))
    if w > 0:
        a, b = OFF[3], OFF[6]
        P0, P1, P2, P3 = sec[3], sec[4], sec[5], sec[6]
        d = P0 - P1
        L = np.linalg.norm(d)
        if L > 1e-4 and np.linalg.norm(P3 - P1) > 1e-4:
            Pb = P1 + d / L * min(0.12, L * 0.5)
            M1, M2 = (Pb + P1) / 2, (P1 + P2) / 2
            cur = []
            for q0, q1, q2 in ((P0, Pb, M1), (M1, P1, M2), (M2, P2, P3)):
                for t in np.linspace(0, 1, 25)[:-1]:
                    cur.append(q0 * (1 - t) ** 2 + q1 * 2 * t * (1 - t) + q2 * t * t)
            cur.append(P3)
            cur = np.array(cur)
            cl = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(cur, axis=0), axis=1))])
            org = np.array(pts[a:b + 1])
            ol = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(org, axis=0), axis=1))])
            cur2 = []
            rf = 0.04
            d2 = P2 - P1
            L2 = np.linalg.norm(d2)
            Pa = P1 + d / L * min(rf, L * 0.4)
            Pc = P1 + d2 / max(L2, 1e-9) * min(rf, L2 * 0.4)
            for t in np.linspace(0, 1, 12)[:-1]:
                cur2.append(P0 + (Pa - P0) * t)
            for t in np.linspace(0, 1, 25)[:-1]:
                cur2.append(Pa * (1 - t) ** 2 + P1 * 2 * t * (1 - t) + Pc * t * t)
            for t in np.linspace(0, 1, 12)[:-1]:
                cur2.append(Pc + (P2 - Pc) * t)
            cur2.append(P2)
            cur2 = np.array(cur2)
            sg2 = np.diff(cur2, axis=0)
            ln2 = np.maximum(np.linalg.norm(sg2, axis=1), 1e-9)
            cl2 = np.concatenate([[0], np.cumsum(ln2)])
            un2 = sg2 / ln2[:, None]
            tn2 = np.arccos(np.clip(np.sum(un2[1:] * un2[:-1], axis=1), -1, 1))
            ct2 = np.concatenate([[0], np.cumsum(np.concatenate([[0], tn2]))])
            qm2 = 0.5 * cl2 / max(cl2[-1], 1e-9) + 0.5 * ct2 / max(ct2[-1], 1e-9)
            m = OFF[5] - a
            wa = 1.0
            if ol[-1] > 1e-4 and cl[-1] > 1e-4 and ol[m] > 1e-4 and cl2[-1] > 1e-4:
                for k in range(1, b - a):
                    f = ol[k] / ol[-1] * cl[-1]
                    q = np.array([np.interp(f, cl, cur[:, c]) for c in range(3)])
                    if k < m:
                        tt = ol[k] / ol[m]
                        den = (1 - tt) ** 2 + 2 * FENDER_W * tt * (1 - tt) + tt * tt
                        qc = ((1 - tt) ** 2 * P0 + 2 * FENDER_W * tt * (1 - tt) * P1 + tt * tt * P2) / den
                    else:
                        qc = org[k]
                    pts[a + k] = org[k] * (1 - w) + (q * (1 - wa) + qc * wa) * w
    return pts


def strip_of(k):
    for j in range(8):
        if OFF[j] <= k < OFF[j + 1]:
            return j
    return 7


def face_mat(j, ym):
    if j <= 2:
        return 2
    if j == 5 and RL.Y_TIP < ym < RL.Y_GLASS_FRONT:
        return 1
    if j == 7 and RL.Y_DECK < ym < RL.Y_GLASS_BASE:
        return 1
    if j == 7 and RL.Y_GLASS_BASE < ym < RL.Y_FLAP_TE:
        return 4
    if j == 5 and ym > RL.S_HL:
        return 3
    return 0


def face_panel(j, ym):
    if j <= 2:
        return P_ROCKER
    if j == 7:
        if ym > RL.Y_HOOD_SEAM:
            return P_HOOD
        if ym > RL.Y_FLAP_TE:
            return P_COWL
        if ym > RL.Y_GLASS_BASE:
            return P_SLOT
        if ym > RL.Y_ROOF_F:
            return P_WINDSHIELD
        if ym > RL.Y_ROOF_R:
            return P_ROOF
        return P_TRUNK if ym > RL.Y_DECK else P_WING
    if j == 6:
        if ym > RL.S_B:
            return P_FENDER
        if ym > RL.Y_TIP:
            return P_RAIL
        return P_TRUNK if ym > RL.Y_DECK else P_WING
    if j == 5:
        if ym > RL.S_HL:
            return P_LENS
        if ym > RL.Y_GLASS_FRONT:
            return P_FENDER
        if ym > RL.Y_DOOR_F:
            return P_QGLASS_F
        if ym > RL.Y_DOOR_R:
            return P_DOOR
        if ym > RL.Y_TIP:
            return P_QGLASS_R
        return P_QUARTER if ym > RL.Y_DECK_S else P_WING
    if j == 4:
        if ym > RL.Y_DOOR_F:
            return P_FENDER
        if ym > RL.Y_DOOR_R:
            return P_DOOR
        return P_QUARTER if ym > RL.Y_DECK_S else P_WING
    if ym > RL.Y_DOOR_F:
        return P_FENDER
    if ym > RL.Y_DOOR_R:
        return P_DOOR
    return P_QUARTER


def cut_arches(bm, grow=0.0):
    for sx in (1, -1):
        for (yc, zc, ell) in ((FA, FR, ELL_F), (RA, RR, ELL_R)):
            ry, rz = ell[0] + grow, ell[1] + grow
            rc = max(ry, rz)

            def local(t):
                fs = []
                for f in bm.faces:
                    c = f.calc_center_median()
                    if c.x * sx <= 0.5 or abs(c.y - yc) > rc + 0.2 or c.z > zc + rc + 0.2:
                        continue
                    qy, qz = (c.y - yc) / ry, (c.z - zc) / rz
                    rho = math.hypot(qy, qz)
                    if rho > 1.4:
                        continue
                    da = abs((math.atan2(qz, qy) - t + math.pi) % (2 * math.pi) - math.pi)
                    if rho > 0.6 and da > math.radians(18):
                        continue
                    fs.append(f)
                vs = set(v for f in fs for v in f.verts)
                es = set(e for f in fs for e in f.edges)
                return fs, list(vs) + list(es) + fs
            planes = []
            for k in range(-3, 40):
                t = math.radians(k * 5.0)
                n = Vector((0, math.cos(t) / ry, math.sin(t) / rz)).normalized()
                d = ry * math.cos(t) * n.y + rz * math.sin(t) * n.z
                planes.append((n, d, t))
            for n, d, t in planes:
                fs, geom = local(t)
                bmesh.ops.bisect_plane(bm, geom=geom, dist=0.0002, plane_co=Vector((0, yc, zc)) + n * d, plane_no=n, clear_inner=False, clear_outer=False)
            kill = []
            for f in bm.faces:
                c = f.calc_center_median()
                if c.x * sx > 0.5 and abs(c.y - yc) < rc + 0.01 and c.z < zc + rc + 0.01:
                    if all((c.y - yc) * n.y + (c.z - zc) * n.z < d - 1e-5 for n, d, t in planes) or (c.z < zc - 0.05 and abs(c.y - yc) < ry * 0.96):
                        kill.append(f)
            bmesh.ops.delete(bm, geom=kill, context="FACES")
            near = [v for v in bm.verts if v.co.x * sx > 0.5 and abs(math.hypot((v.co.y - yc) / ry, (v.co.z - zc) / rz) - 1.0) < 0.08]
            bmesh.ops.remove_doubles(bm, verts=near, dist=0.006)
            for e in bm.edges:
                if len(e.link_faces) != 1:
                    continue
                for v in e.verts:
                    if v.co.x * sx <= 0.5:
                        continue
                    qy, qz = (v.co.y - yc) / ry, (v.co.z - zc) / rz
                    rho = math.hypot(qy, qz)
                    if abs(rho - 1.0) < 0.035 and v.co.z > zc - rz * 0.55:
                        v.co.y = yc + ry * qy / rho
                        v.co.z = zc + rz * qz / rho
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=0.0005)


NRM = {}
RIDGE_IN = {}
CREASE_A, CREASE_W = 8.0, 5.0
FENDER_W = 2.0


def tangent(a, b, c, eps):
    d0, d1 = b - a, c - b
    h0, h1 = np.linalg.norm(d0), np.linalg.norm(d1)
    if h0 < eps or h1 < eps:
        return None
    return d1 * (h0 / h1) + d0 * (h1 / h0)


def edge_tangent(a, b, c):
    d0, d1 = b - a, c - b
    h0, h1 = np.linalg.norm(d0), np.linalg.norm(d1)
    if h0 < 2e-3 or h1 < 2e-3:
        return None
    return d0 * ((h0 + h1) / h0) - (c - a) * (h0 / (h0 + h1))


def build_normals(S, P):
    from mathutils.kdtree import KDTree
    n = len(S)
    N = {}
    for j in range(8):
        k0, k1 = OFF[j], OFF[j + 1]
        arr = np.zeros((n, k1 - k0 + 1, 3))
        ok = np.zeros((n, k1 - k0 + 1), bool)
        for i in range(n):
            for k in range(k0, k1 + 1):
                du = tangent(P[max(i - 1, 0), k], P[i, k], P[min(i + 1, n - 1), k], 1e-4)
                if du is None:
                    for d in (2, 3, 4):
                        v = P[min(i + d, n - 1), k] - P[max(i - d, 0), k]
                        if np.linalg.norm(v) > 1e-4:
                            du = v
                            break
                dv = None
                if k1 - k0 >= 2:
                    if k == k0:
                        dv = edge_tangent(P[i, k], P[i, k + 1], P[i, k + 2])
                    elif k == k1:
                        dv = edge_tangent(P[i, k], P[i, k - 1], P[i, k - 2])
                        dv = None if dv is None else -dv
                    else:
                        dv = tangent(P[i, k - 1], P[i, k], P[i, k + 1], 2e-3)
                if dv is None:
                    for d in (1, 2, 3):
                        v = P[i, min(k + d, k1)] - P[i, max(k - d, k0)]
                        if np.linalg.norm(v) > 2e-3:
                            dv = v
                            break
                if du is None or dv is None:
                    continue
                nn = np.cross(dv, du)
                L = np.linalg.norm(nn)
                if L < 1e-12:
                    continue
                nn = nn / L
                ref = P[i, k] - np.array([0.0, P[i, k][1], 0.45])
                if nn @ ref < 0:
                    nn = -nn
                arr[i, k - k0] = nn
                ok[i, k - k0] = True
        for c in range(k1 - k0 + 1):
            last = None
            for i in range(n):
                if ok[i, c]:
                    last = arr[i, c].copy()
                elif last is not None:
                    arr[i, c] = last
                    ok[i, c] = True
            last = None
            for i in range(n - 1, -1, -1):
                if ok[i, c] and np.linalg.norm(arr[i, c]) > 0.5:
                    last = arr[i, c].copy()
                elif last is not None:
                    arr[i, c] = last
                    ok[i, c] = True
        names = [RL.ORDER[j], RL.ORDER[j + 1]]
        Sa = np.asarray(S, float)
        pins = set([0, n - 1])
        for nm in names:
            for y in pin_stations(nm):
                pins.add(int(np.argmin(np.abs(Sa - y))))
        for c in range(k1 - k0 + 1):
            if not ok[:, c].all():
                continue
            org = P[:, k0 + c, :]
            seg = np.linalg.norm(np.diff(org, axis=0), axis=1)
            good = seg[seg > 1e-5]
            if len(good) < 6:
                continue
            u = np.concatenate([[0.0], np.cumsum(seg / float(np.mean(good)))])
            w = np.ones(n)
            for i in pins:
                for ii in (i - 1, i, i + 1):
                    if 0 <= ii < n:
                        w[ii] = 200.0
            rows = []
            for i in range(n - 2):
                uu = u[i:i + 3]
                if np.min(np.diff(uu)) < 0.08 or (i + 1) in pins:
                    continue
                cc = np.array([2.0 / ((uu[0] - uu[1]) * (uu[0] - uu[2])), 2.0 / ((uu[1] - uu[0]) * (uu[1] - uu[2])), 2.0 / ((uu[2] - uu[0]) * (uu[2] - uu[1]))])
                r = np.zeros(n)
                r[i:i + 3] = cc
                rows.append(r)
            if not rows:
                continue
            D = np.array(rows)
            A = np.diag(w) + 6.0 * (D.T @ D)
            sm = np.linalg.solve(A, w[:, None] * arr[:, c, :])
            ln = np.linalg.norm(sm, axis=1)
            arr[:, c, :] = sm / np.maximum(ln, 1e-9)[:, None]
        if j == 6:
            RIDGE_IN.clear()
            cm = RL.SEGS[6] // 2
            km = k0 + cm
            for i in range(n):
                if S[i] >= RL.Y_RIDGE0:
                    continue
                du = tangent(P[max(i - 1, 0), km], P[i, km], P[min(i + 1, n - 1), km], 1e-4)
                if du is None:
                    continue
                pair = []
                for ka, kb in ((km - 1, km - 2), (km + 1, km + 2)):
                    dv = P[i, kb] - P[i, km]
                    if np.linalg.norm(dv) < 2e-3:
                        dv = P[i, ka] - P[i, km]
                    nn = np.cross(dv, du)
                    L = np.linalg.norm(nn)
                    if L < 1e-12:
                        break
                    nn = nn / L
                    if nn @ (P[i, km] - np.array([0.0, P[i, km][1], 0.45])) < 0:
                        nn = -nn
                    pair.append(nn)
                if len(pair) == 2:
                    arr[i, cm] = pair[0]
                    RIDGE_IN[i] = pair[1]
        N[j] = (arr, ok)
    cs = math.cos(math.radians(24))
    for j in range(7):
        a_arr, a_ok = N[j]
        b_arr, b_ok = N[j + 1]
        for i in range(n):
            if a_ok[i, -1] and b_ok[i, 0]:
                na, nb = a_arr[i, -1], b_arr[i, 0]
                ang = math.degrees(math.acos(float(np.clip(na @ nb, -1, 1))))
                wk = float(np.clip((ang - CREASE_A) / CREASE_W, 0, 1))
                wk = wk * wk * (3 - 2 * wk)
                if j == 3:
                    wk *= 1.0 - float(np.clip((S[i] - 0.95) / 0.3, 0, 1))
                if j == 4 and S[i] > 1.25:
                    wk = 1.0
                if j == 5 and S[i] < RL.Y_TIP:
                    wk = 0.0
                m = na + nb
                m = m / max(np.linalg.norm(m), 1e-9)
                va = m * (1 - wk) + na * wk
                vb = m * (1 - wk) + nb * wk
                a_arr[i, -1] = va / np.linalg.norm(va)
                b_arr[i, 0] = vb / np.linalg.norm(vb)
    NRM.clear()
    for j in range(8):
        arr, ok = N[j]
        k0 = OFF[j]
        pts, nls = [], []
        pts2, nls2 = [], []
        m = arr.shape[1]
        A = np.linspace(0, 1, 7)[:, None, None]
        B = np.linspace(0, 1, 4)[None, :, None]
        for i in range(n - 1):
            for c in range(m - 1):
                if not (ok[i, c] and ok[i, c + 1] and ok[i + 1, c] and ok[i + 1, c + 1]):
                    continue
                q00, q01, q10, q11 = P[i, k0 + c], P[i, k0 + c + 1], P[i + 1, k0 + c], P[i + 1, k0 + c + 1]
                n00, n01, n10, n11 = arr[i, c], arr[i, c + 1], arr[i + 1, c], arr[i + 1, c + 1]
                Bc = B
                inner = False
                if j == 6 and i in RIDGE_IN and (i + 1) in RIDGE_IN:
                    cm = RL.SEGS[6] // 2
                    inner = c >= cm
                    if c == cm:
                        n00, n10 = RIDGE_IN[i], RIDGE_IN[i + 1]
                pp = (q00 * (1 - A) * (1 - Bc) + q01 * (1 - A) * Bc + q10 * A * (1 - Bc) + q11 * A * Bc).reshape(-1, 3)
                nn = (n00 * (1 - A) * (1 - Bc) + n01 * (1 - A) * Bc + n10 * A * (1 - Bc) + n11 * A * Bc).reshape(-1, 3)
                nn = nn / np.maximum(np.linalg.norm(nn, axis=1)[:, None], 1e-9)
                tp, tn = (pts2, nls2) if inner else (pts, nls)
                for q in range(len(pp)):
                    tp.append((pp[q, 0], pp[q, 1], pp[q, 2]))
                    tn.append((nn[q, 0], nn[q, 1], nn[q, 2]))
                    tp.append((-pp[q, 0], pp[q, 1], pp[q, 2]))
                    tn.append((-nn[q, 0], nn[q, 1], nn[q, 2]))
        for key, tp, tn in ((j, pts, nls), (60 + j, pts2, nls2)):
            if not tp:
                continue
            kd = KDTree(len(tp))
            for q, p in enumerate(tp):
                kd.insert(p, q)
            kd.balance()
            NRM[key] = (kd, tn)


def apply_normals(o):
    me = o.data
    att = me.attributes.get("strip")
    if att is None or not NRM:
        return False
    cn = [c.vector.copy() for c in me.corner_normals]
    out = []
    for p in me.polygons:
        j = att.data[p.index].value
        kd, nls = NRM.get(j, (None, None))
        if j == 6 and p.center.y < RL.Y_RIDGE0 and abs(p.center.x) < RL.ridge_x(p.center.y) and 66 in NRM:
            kd, nls = NRM[66]
        for li in p.loop_indices:
            use = cn[li]
            if kd is not None:
                hits = kd.find_n(me.vertices[me.loops[li].vertex_index].co, 3)
                if hits and hits[0][2] < 0.05:
                    t = Vector((0, 0, 0))
                    for co, idx, dist in hits:
                        t += Vector(nls[idx]) / (dist * dist + 1e-8)
                    if t.length > 1e-9:
                        t.normalize()
                        if t.dot(p.normal) > 0.86:
                            use = t
            out.append(use)
    me.normals_split_custom_set(out)
    return True


def pin_stations(name):
    Y = RL
    base = [Y.Y_FRONT, Y.Y_TAIL]
    front = [Y.Y_HOOD_SEAM, Y.Y_FLAP_TE, (Y.Y_FLAP_TE + Y.Y_GLASS_BASE) / 2, Y.Y_GLASS_BASE]
    if name == "C":
        return base + front + [Y.Y_DECK]
    if name == "L7":
        return base + front + [Y.S_B, Y.Y_DECK, Y.RAIL_S0, Y.Y_RIDGE0]
    if name == "L6":
        return base + [Y.Y_GLASS_BASE, Y.S_B, Y.T_TIP[1], Y.RAIL_S0, Y.Y_TIP]
    if name == "L5":
        return base + [Y.S_B, Y.T_TIP[1], Y.Y_K, Y.Y_DECK_S, Y.BELT_S0]
    return base


def fair(S, P, lam=5.0):
    n = len(S)
    out = P.copy()
    for k in range(NC):
        j = strip_of(k)
        names = [RL.ORDER[j]] if k == OFF[j] else [RL.ORDER[j], RL.ORDER[j + 1]]
        if k == NC - 1:
            names = ["C"]
        Sa = np.asarray(S, float)
        pins = set([0, n - 1])
        for nm in names:
            for y in pin_stations(nm):
                pins.add(int(np.argmin(np.abs(Sa - y))))
        org = P[:, k, :]
        seg = np.linalg.norm(np.diff(org, axis=0), axis=1)
        good = seg[seg > 1e-5]
        if len(good) < 4:
            continue
        h = float(np.mean(good))
        u = np.concatenate([[0.0], np.cumsum(seg / h)])
        w = np.ones(n)
        for i in pins:
            w[i] = 1e5
        rows = []
        for i in range(n - 3):
            if (i + 1) in pins or (i + 2) in pins:
                continue
            uu = u[i:i + 4]
            if np.min(np.diff(uu)) < 0.08:
                continue
            c = np.array([1.0 / np.prod([uu[a] - uu[b] for b in range(4) if b != a]) for a in range(4)]) * 6.0
            r = np.zeros(n)
            r[i:i + 4] = c
            rows.append(r)
        if not rows:
            continue
        D = np.array(rows)
        A = np.diag(w) + lam * (D.T @ D)
        for c in (0, 2):
            out[:, k, c] = np.linalg.solve(A, w * org[:, c])
    return out


def plane_cut(bm, pan, stl, p0, n, strips, id_front, id_rear):
    p0, n = Vector(p0), Vector(n).normalized()
    fs = [f for f in bm.faces if f[stl] in strips and abs((f.calc_center_median() - p0).dot(n)) < 0.2]
    geom = list(set(v for f in fs for v in f.verts)) + list(set(e for f in fs for e in f.edges)) + fs
    bmesh.ops.bisect_plane(bm, geom=geom, dist=0.0008, plane_co=p0, plane_no=n, clear_inner=False, clear_outer=False)
    for f in bm.faces:
        if f[stl] in strips and f[pan] in (id_front, id_rear):
            f[pan] = id_front if (f.calc_center_median() - p0).dot(n) > 0 else id_rear


def glass_cut(bm, pan, stl, A, B, glass_ids, rail_ids, strips=(5, 6), paint_rear=False):
    A, B = Vector(A), Vector(B)
    pn = (B - A).cross(Vector((0.75, 0.0, 0.66))).normalized()
    if pn.y < 0:
        pn = -pn
    ylo, yhi = min(A.y, B.y) - 0.07, max(A.y, B.y) + 0.07
    fs = [f for f in bm.faces if f[stl] in strips and ylo < f.calc_center_median().y < yhi]
    geom = list(set(v for f in fs for v in f.verts)) + list(set(e for f in fs for e in f.edges)) + fs
    bmesh.ops.bisect_plane(bm, geom=geom, dist=0.0008, plane_co=A, plane_no=pn, clear_inner=False, clear_outer=False)
    for f in bm.faces:
        c = f.calc_center_median()
        front = (c - A).dot(pn) > 0
        if f[stl] == 5 and f[pan] in glass_ids:
            f[pan] = glass_ids[0] if front else glass_ids[1]
            if paint_rear and not front:
                f.material_index = 0
        elif f[stl] == 6 and f[pan] in rail_ids:
            f[pan] = rail_ids[0] if front else rail_ids[1]


def grid(step, crown, bevel):
    bm = bmesh.new()
    pan = bm.faces.layers.int.new("panel")
    stl = bm.faces.layers.int.new("strip")
    coll_ = bm.faces.layers.int.new("col")
    tag = bm.edges.layers.int.new("line")
    S = RL.stations(step)
    P = fair(S, np.array([row(s, crown) for s in S], float))
    if bevel:
        build_normals(S, P)
    V = []
    for i in range(len(S)):
        V.append([bm.verts.new(P[i][k]) for k in range(NC)])
    for i in range(len(S) - 1):
        ym = (S[i] + S[i + 1]) / 2
        for k in range(NC - 1):
            q = (V[i][k], V[i][k + 1], V[i + 1][k + 1], V[i + 1][k])
            j = strip_of(k)
            f = bm.faces.new(q)
            f.material_index = face_mat(j, ym)
            pid = face_panel(j, ym)
            f[pan] = pid
            f[stl] = j
            f[coll_] = k
            if j == 5 and f.material_index == 1:
                wmin = min((V[i][OFF[5]].co - V[i][OFF[6]].co).length, (V[i + 1][OFF[5]].co - V[i + 1][OFF[6]].co).length)
                if wmin < 0.003:
                    f.material_index = 0
        for j in range(3, 8):
            e = bm.edges.get((V[i][OFF[j]], V[i + 1][OFF[j]]))
            if e:
                gap = 1.0
                for ii in (i, i + 1):
                    for jj in (j - 1, j + 1):
                        if 3 <= jj <= 8:
                            kk = OFF[jj] if jj < 8 else NC - 1
                            gap = min(gap, (V[ii][OFF[j]].co - V[ii][kk].co).length)
                e[tag] = 1 if gap > 0.04 else 0
                if j == 4 and ym > 1.0:
                    e[tag] = 0
                if j == 5 and ym > 1.30:
                    e[tag] = 0
                if face_panel(j - 1, ym) != face_panel(j, ym):
                    e[tag] = 0
    Sa = np.asarray(S, float)
    ix = lambda y: int(np.argmin(np.abs(Sa - y)))
    cuts = ((RL.Y_DOOR_F, RL.Y_AF, (P_QGLASS_F, P_DOOR), (P_RAIL_F, P_RAIL)), (RL.Y_DOOR_R, RL.Y_AR, (P_DOOR, P_QGLASS_R), (P_RAIL, P_RAIL_R)))
    ends = [(V[ix(a)][OFF[5]].co.copy(), V[ix(b)][OFF[6]].co.copy(), g, r) for a, b, g, r in cuts]
    for A, B, g, r in ends:
        glass_cut(bm, pan, stl, A, B, g, r)
    glass_cut(bm, pan, stl, V[ix(RL.Y_K)][OFF[5]].co.copy(), V[ix(RL.Y_TIP)][OFF[6]].co.copy(), (P_QGLASS_R, P_QUARTER), (), strips=(5,), paint_rear=True)
    cand = [f for f in bm.faces if f[stl] == 3 and f[pan] == P_FENDER and f.calc_center_median().y < FA - ELL_F[0] + 0.05]
    geom = list(set(v for f in cand for v in f.verts)) + list(set(e for f in cand for e in f.edges)) + cand
    bmesh.ops.bisect_plane(bm, geom=geom, dist=0.0008, plane_co=Vector((0, 0, BARGE_Z)), plane_no=Vector((0, 0, 1)), clear_inner=False, clear_outer=False)
    for f in bm.faces:
        c = f.calc_center_median()
        if f[stl] == 3 and f[pan] == P_FENDER and c.y < FA - ELL_F[0] + 0.05 and c.z < BARGE_Z:
            f[pan] = P_BARGE
    h0, h1, hx = RL.HEADER
    plane_cut(bm, pan, stl, (0.0, h0, 0.0), (-(h1 - h0), hx, 0.0), (7,), P_WINDSHIELD, P_ROOF)
    plane_cut(bm, pan, stl, (0.0, RL.Y_ROOF_RW, 0.0), (0.0, 1.0, 0.0), (7,), P_ROOF, P_TRUNK)
    plane_cut(bm, pan, stl, (0.0, RL.Y_DECK, 0.0), (0.0, 1.0, 0.0), (6, 7), P_TRUNK, P_WING)
    plane_cut(bm, pan, stl, (1.0, -1.954, 0.924), (0.0, 0.223, -0.112), (3, 4, 5), P_QUARTER, P_WING)
    for f in bm.faces:
        if f[stl] == 7:
            if f[pan] == P_ROOF and f[coll_] >= OFF[7] + 6:
                f[pan] = P_SPINE
            if f[pan] == P_WING:
                f.material_index = 0
            elif f[pan] in (P_TRUNK, P_ROOF):
                f.material_index = 1
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0025)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=0.0025)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    ref = max(bm.faces, key=lambda f: f.calc_center_median().z)
    if ref.normal.z < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    if bevel:
        tag = bm.edges.layers.int.get("line")
        es = [e for e in bm.edges if e[tag] == 1 and len(e.link_faces) == 2 and e.calc_length() > 0.002]
        bmesh.ops.bevel(bm, geom=es, offset=bevel, offset_type="OFFSET", segments=2, profile=0.5, affect="EDGES", clamp_overlap=True)
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    bmesh.ops.mirror(bm, geom=geom, axis="X", merge_dist=0.0006)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    ref = max(bm.faces, key=lambda f: f.calc_center_median().z)
    if ref.normal.z < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    return bm


def inset_boundary(bm, d):
    bm.normal_update()
    move = {}
    for e in bm.edges:
        if len(e.link_faces) == 1:
            f = e.link_faces[0]
            ev = (e.verts[1].co - e.verts[0].co)
            if ev.length < 1e-7:
                continue
            inw = f.normal.cross(ev.normalized())
            if inw.dot(f.calc_center_median() - e.verts[0].co) < 0:
                inw = -inw
            for v in e.verts:
                move.setdefault(v, []).append(inw)
    for v, l in move.items():
        s = sum(l, Vector())
        if s.length > 1e-6:
            a = s.normalized()
            v.co += a * (d / max(0.5, a.dot(l[0])))


def emit(name, src, pred, mats, rim=0.012, full=False, glass=False, thick=0.022, lining="suede"):
    bm = src.copy()
    pan = bm.faces.layers.int.get("panel")
    kill = [f for f in bm.faces if not pred(f, f[pan])]
    bmesh.ops.delete(bm, geom=kill, context="FACES")
    if not bm.faces:
        bm.free()
        return None
    bm.normal_update()
    bm.faces.ensure_lookup_table()
    before = [f.normal.copy() for f in bm.faces]
    orig = {v: v.co.copy() for v in bm.verts}
    inset_boundary(bm, GAP)
    for _ in range(3):
        bm.normal_update()
        bad = [f for k, f in enumerate(bm.faces) if f.normal.dot(before[k]) < 0.3]
        if not bad:
            break
        for f in bad:
            for v in f.verts:
                v.co = orig[v]
    if "carbon" in mats:
        box_uv(bm)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(mat(m))
    o = bpy.data.objects.new(name, me)
    coll("car").objects.link(o)
    s = o.modifiers.new("solid", "SOLIDIFY")
    s.thickness = 0.004 if glass else (thick if full else rim)
    s.offset = -1
    s.use_rim = True
    s.use_rim_only = not full
    if full and not glass:
        # Dark returns on opening panels. Keep the fixed shell's material
        # partitions stable for Godot's convex hull sampling.
        s.material_offset_rim = mats.index("trim_black")
    if full:
        # Solidify adds the index to the face material (and clamps it).
        # Keeping the lining last also handles the lens material on the lids.
        me.materials.append(mat(lining))
        s.material_offset = len(me.materials) - 1
    apply_mods(o)
    for v in o.data.vertices:
        if abs(v.co.x) < 0.5:
            continue
        for (yc, zc, ell) in ((FA, FR, ELL_F), (RA, RR, ELL_R)):
            qy, qz = (v.co.y - yc) / ell[0], (v.co.z - zc) / ell[1]
            rho = math.hypot(qy, qz)
            if 0.88 < rho < 0.9995 and v.co.z > zc - ell[1] * 0.5:
                v.co.y = yc + ell[0] * qy / rho
                v.co.z = zc + ell[1] * qz / rho
    for p in o.data.polygons:
        p.use_smooth = True
    o.data.set_sharp_from_angle(angle=math.radians(38))
    if not apply_normals(o):
        w = o.modifiers.new("wn", "WEIGHTED_NORMAL")
        w.keep_sharp = True
    return o


def emit_group(name, src, preds, mats, **kw):
    parts = []
    for k, pr in enumerate(preds):
        o = emit("%s_p%d" % (name, k), src, pr, mats, **kw)
        if o:
            parts.append(o)
    if not parts:
        return None
    for o in bpy.context.selected_objects:
        o.select_set(False)
    for o in parts:
        o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    if len(parts) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = name
    o.data.name = name
    return o


def build():
    wipe(["body", "glass", "door_", "trunk", "wing_main", "interior_liner", "_tmp", "light_head", "headlight_", "flap_front", "bargeboard_"])
    bm = grid(0.05, True, 0.006)
    cut_arches(bm)
    pan = bm.faces.layers.int.get("panel")
    cutoff = RA - ARCH_R + 0.07
    kill = [f for f in bm.faces if (f[pan] == P_ROCKER and f.calc_center_median().y < cutoff) or (min(v.co.y for v in f.verts) < RA - RR + 0.02 and max(v.co.z for v in f.verts) < 0.45)]
    bmesh.ops.delete(bm, geom=kill, context="FACES")
    M = ["paint", "glass", "carbon", "lens", "trim_black"]
    gi = 1
    out = {}
    X = lambda f: f.calc_center_median().x
    preds = []
    for pid in (P_HOOD, P_SLOT):
        preds.append(lambda f, p, pid=pid: p == pid and f.material_index != gi)
    for pid in (P_FENDER, P_QUARTER, P_RAIL, P_RAIL_F, P_RAIL_R, P_ROCKER):
        for sx in (1, -1):
            preds.append(lambda f, p, pid=pid, sx=sx: p == pid and f.material_index != gi and X(f) * sx > 0)
    out["body"] = emit_group("body", bm, preds, M)
    preds = [lambda f, p: p == P_WINDSHIELD, lambda f, p: p == P_REARGLASS, lambda f, p: p == P_SPINE]
    for pid in (P_ROOF, P_QGLASS_F, P_QGLASS_R):
        for sx in (1, -1):
            preds.append(lambda f, p, pid=pid, sx=sx: p == pid and X(f) * sx > 0)
    out["glass"] = emit_group("glass", bm, preds, M, glass=True)
    for side, sx in (("l", -1), ("r", 1)):
        out["door_" + side] = emit("door_" + side, bm, lambda f, p: p == P_DOOR and f.material_index != gi and X(f) * sx > 0, M, full=True)
        out["glass_door_" + side] = emit("glass_door_" + side, bm, lambda f, p: p == P_DOOR and f.material_index == gi and X(f) * sx > 0, M, glass=True)
    out["trunk"] = emit("trunk", bm, lambda f, p: p == P_TRUNK and f.material_index != gi, M, full=True)
    out["glass_trunk"] = emit("glass_trunk", bm, lambda f, p: p == P_TRUNK and f.material_index == gi, M, glass=True)
    out["wing_main"] = emit("wing_main", bm, lambda f, p: p == P_WING, M, full=True, thick=0.034, lining="carbon")
    out["flap_front"] = emit("flap_front", bm, lambda f, p: p == P_COWL, M, full=True, thick=.014, lining="carbon")
    # Leave room for the trailing seal and the front edge that dives
    # below the hood. Preserve the existing crown of the paint surface.
    for v in out["flap_front"].data.vertices:
        v.co.y += (1.73 - v.co.y) * .042
    for side, sx in (("l", -1), ("r", 1)):
        out["bargeboard_" + side] = emit("bargeboard_" + side, bm, lambda f, p: p == P_BARGE and X(f) * sx > 0, M, full=True, thick=.010, lining="carbon")
    for side, sx in (("l", -1), ("r", 1)):
        o = emit("headlight_cover_" + side, bm, lambda f, p: p == P_LENS and X(f) * sx > 0, M, full=True, thick=.006, lining="trim_black")
        if o:
            # Clearance for the black return around the triangular lid.
            centre = sum((v.co for v in o.data.vertices), Vector()) / len(o.data.vertices)
            for v in o.data.vertices:
                v.co = v.co.lerp(centre, .024)
            for pl in o.data.polygons:
                if pl.material_index == 3:
                    pl.material_index = 0
        out["headlight_cover_" + side] = o
    bm.free()
    under()
    return out


def body_x(y, z):
    sec = RL.section(RL.unwarp_y(0.97, y))
    zs = [sec[k][2] for k in (3, 4, 5)]
    xs = [sec[k][0] for k in (3, 4, 5)]
    if zs[1] <= zs[0]:
        return xs[0]
    return float(np.interp(z, zs if zs[2] > zs[1] else zs[:2], xs if zs[2] > zs[1] else xs[:2]))


def under():
    wipe(["body_under"])
    bm = grid(0.15, False, 0)
    cut_arches(bm, grow=0.004)
    pan = bm.faces.layers.int.get("panel")
    cutoff = RA - ARCH_R + 0.07
    kill = [f for f in bm.faces if f.material_index == 1 or f[pan] in (P_COWL, P_SLOT, P_LENS, P_DOOR) or (f[pan] == P_ROCKER and f.calc_center_median().y < cutoff)]
    bmesh.ops.delete(bm, geom=kill, context="FACES")
    bm.normal_update()
    for v in bm.verts:
        v.co -= v.normal * 0.014
    for f in bm.faces:
        f.material_index = 0
    for sx in (1, -1):
        for (yc, zc, ell) in ((FA, FR, ELL_F), (RA, RR, ELL_R)):
            ry_, rz_ = ell[0] + 0.03, ell[1] + 0.03
            rings = []
            for x in (0.50, None):
                ring = []
                for a in range(-20, 201, 5):
                    yy = yc + ry_ * math.cos(math.radians(a))
                    zz = zc + rz_ * math.sin(math.radians(a))
                    xx = x if x else body_x(yy, zz) - (0.05 if yc > 0 else 0.11)
                    ring.append(bm.verts.new((sx * xx, yy, zz)))
                rings.append(ring)
            for k in range(len(rings[0]) - 1):
                if yc < 0 and -20 + 5 * k >= 150:
                    continue
                q = (rings[0][k], rings[0][k + 1], rings[1][k + 1], rings[1][k])
                bm.faces.new(q if sx > 0 else q[::-1])
            wall = [bm.verts.new((sx * 0.50, yc, zc))] + rings[0]
            for k in range(1, len(wall) - 1):
                q = (wall[0], wall[k + 1], wall[k])
                bm.faces.new(q if sx > 0 else q[::-1])
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    o = new_obj("body_under", bm, ["trim_black"], smooth=True, angle=40)
    return o
