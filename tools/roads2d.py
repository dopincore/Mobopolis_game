# Road network from the rendered region map (assets/city_map.jpg, 4096 px over 9000 m).
# Asphalt is the dark, nearly grey colour; grass, sand, rock, water and the streetcar tracks are not.
# Output: roads2d.json  {nodes: [[x, z]], edges: [{a, b, pts: [[x, z]...], hw}]}  (world metres, hw = half width)
import json, sys
import numpy as np, cv2
from skimage.morphology import skeletonize
from scipy import ndimage as ndi

SRC, OUT, DEBUG = sys.argv[1], sys.argv[2], sys.argv[3]
X0, Z0, SIZE = -4500.0, -3935.0, 9000.0
img = cv2.imread(SRC)[:, :, ::-1].astype(np.int16)          # RGB
N = img.shape[0]
MPP = SIZE / N                                                 # metres per pixel
r, g, b = img[..., 0], img[..., 1], img[..., 2]
mx = img.max(-1); mn = img.min(-1)
road = (mx < 108) & (mx - mn < 34) & (b >= r - 4) & (g < r + 22) & (b - r < 34)
# the streetcar tracks in the middle of the avenues are part of the roadway
tracks = (mx > 100) & (mx < 125) & (mx - mn < 8)
road = road | (tracks & (ndi.binary_dilation(road, iterations=2)))
road = cv2.morphologyEx(road.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))
# keep large connected pieces only (trees' shadows, rocks and dark spots are small)
n, lab, stats, _ = cv2.connectedComponentsWithStats(road, connectivity=8)
keep = np.zeros(n, bool); keep[1:] = stats[1:, cv2.CC_STAT_AREA] > 260
road = keep[lab]
road = cv2.morphologyEx(road.astype(np.uint8), cv2.MORPH_OPEN, np.ones((2, 2), np.uint8)).astype(bool)
dist = ndi.distance_transform_edt(road)                        # px to the nearest non-road pixel
sk = skeletonize(road)
sk &= dist >= 1.4                                              # thin slivers are not roads

# ---- skeleton graph
ys, xs = np.nonzero(sk)
on = set(zip(ys.tolist(), xs.tolist()))
NB = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]
def nbrs(p):
    return [(p[0] + dy, p[1] + dx) for dy, dx in NB if (p[0] + dy, p[1] + dx) in on]
deg = {p: len(nbrs(p)) for p in on}
special = {p for p, d in deg.items() if d != 2}
# merge touching junction pixels into one node
node_of = {}
nodes = []
for p in special:
    if p in node_of: continue
    stack = [p]; group = []
    node_of[p] = len(nodes)
    while stack:
        q = stack.pop(); group.append(q)
        for w in nbrs(q):
            if w in special and w not in node_of:
                node_of[w] = len(nodes); stack.append(w)
    nodes.append(group)
edges = []
seen = set()
for p in special:
    for q in nbrs(p):
        if q in special or (p, q) in seen: continue
        path = [p, q]; prev, cur = p, q
        while cur not in special:
            nx = [w for w in nbrs(cur) if w != prev and w not in path[-3:]]
            if not nx: break
            prev, cur = cur, nx[0]; path.append(cur)
        seen.add((path[-1], path[-2])); seen.add((p, q))
        if cur in special:
            edges.append([node_of[p], node_of[cur], path])
# loops with no special pixel at all (rings): ignore
print('raw nodes', len(nodes), 'edges', len(edges))

def length(path): return sum(np.hypot(a[0] - b[0], a[1] - b[1]) for a, b in zip(path, path[1:]))
def hw_of(path): return float(np.median([dist[p] for p in path])) * MPP

# ---- clean up: drop spurs (short dead ends) and merge junctions joined by very short edges
for it in range(6):
    degree = {}
    for a, b, _ in edges:
        degree[a] = degree.get(a, 0) + 1; degree[b] = degree.get(b, 0) + 1
    out = []
    for a, b, path in edges:
        if a == b and length(path) < 30: continue
        L = length(path) * MPP
        spur = (degree[a] == 1) != (degree[b] == 1) and L < max(14.0, 3.2 * hw_of(path))
        if spur: continue
        out.append([a, b, path])
    changed = len(out) != len(edges)
    edges = out
    # contract junction-to-junction stubs shorter than the road width
    parent = list(range(len(nodes)))
    def find(i):
        while parent[i] != i: parent[i] = parent[parent[i]]; i = parent[i]
        return i
    for a, b, path in edges:
        if a != b and length(path) * MPP < max(9.0, 2.2 * hw_of(path)):
            ra, rb = find(a), find(b)
            if ra != rb: parent[rb] = ra; changed = True
    edges = [[find(a), find(b), path] for a, b, path in edges if not (find(a) == find(b) and length(path) * MPP < 30)]
    if not changed: break
used = sorted({a for a, b, _ in edges} | {b for a, b, _ in edges})
remap = {o: i for i, o in enumerate(used)}
def centre(group):
    return (float(np.mean([p[0] for p in group])), float(np.mean([p[1] for p in group])))
# a node's position: the mean of all its merged pixel groups
groups = {}
for i in range(len(nodes)):
    groups.setdefault(find(i), []).extend(nodes[i])
node_xy = [centre(groups[o]) for o in used]

def rdp(pts, eps):
    if len(pts) < 3: return pts
    a, b = np.array(pts[0], float), np.array(pts[-1], float)
    ab = b - a; L = np.hypot(*ab)
    d = [abs(ab[0] * (p[1] - a[1]) - ab[1] * (p[0] - a[0])) / L if L > 0 else float(np.hypot(p[0] - a[0], p[1] - a[1])) for p in pts]
    i = int(np.argmax(d))
    if d[i] > eps: return rdp(pts[:i + 1], eps)[:-1] + rdp(pts[i:], eps)
    return [pts[0], pts[-1]]

def world(p): return [X0 + (p[1] + 0.5) * MPP, Z0 + (p[0] + 0.5) * MPP]
out_edges = []
for a, b, path in edges:
    if a == b: continue
    pts = [node_xy[remap[a]]] + [(float(p[0]), float(p[1])) for p in path[2:-2]] + [node_xy[remap[b]]]
    # light smoothing, then simplify
    arr = np.array(pts, float)
    if len(arr) > 4:
        sm = arr.copy()
        for _ in range(3):
            sm[1:-1] = (sm[:-2] + 2 * sm[1:-1] + sm[2:]) / 4
        arr = sm
    pts = rdp([tuple(p) for p in arr], 0.6)
    hw = hw_of(path)
    out_edges.append({'a': remap[a], 'b': remap[b], 'pts': [world(p) for p in pts], 'hw': round(hw, 2), 'len': round(length(path) * MPP, 1)})
# ---- keep real road networks only: shadowed rock reads as asphalt too, but as a tangle of short pieces
import networkx as nx
G = nx.MultiGraph()
for i, e in enumerate(out_edges): G.add_edge(e['a'], e['b'], key=i)
keep_e = set()
for comp in nx.connected_components(G):
    ids = [k for u, v, k in G.subgraph(comp).edges(keys=True)]
    lens = sorted(out_edges[k]['len'] for k in ids)
    total = sum(lens); med = lens[len(lens) // 2]
    junction_density = len(comp) / max(total / 1000, 0.01)          # nodes per km
    straight = np.median([out_edges[k]['len'] / max(1.0, np.hypot(out_edges[k]['pts'][-1][0] - out_edges[k]['pts'][0][0], out_edges[k]['pts'][-1][1] - out_edges[k]['pts'][0][1])) for k in ids])
    hw_med = float(np.median([out_edges[k]['hw'] for k in ids]))
    ok = total > 350 and med > 40 and junction_density < 15 and 0.9 < straight < 1.35 and hw_med < 14.0
    print('component nodes %4d km %6.2f median edge %5.1f m  junctions/km %5.1f  winding %.2f hw %.1f %s' % (len(comp), total / 1000, med, junction_density, straight, hw_med, 'KEEP' if ok else 'drop') if total > 300 else '', end='\n' if total > 300 else '')
    if ok: keep_e.update(ids)
out_edges = [e for i, e in enumerate(out_edges) if i in keep_e]
json.dump({'nodes': [world(p) for p in node_xy], 'edges': out_edges, 'mpp': MPP}, open(OUT, 'w'))
print('nodes', len(node_xy), 'edges', len(out_edges), 'total km', round(sum(e['len'] for e in out_edges) / 1000, 1))
hws = sorted(e['hw'] for e in out_edges); print('half widths p10/p50/p90', hws[len(hws) // 10], hws[len(hws) // 2], hws[len(hws) * 9 // 10])

# ---- debug picture: mask, graph
dbg = (img.astype(np.uint8)[:, :, ::-1] // 2).copy()
dbg[road] = (dbg[road] * 0.4 + np.array([0, 90, 160]) * 0.6).astype(np.uint8)
for e in out_edges:
    pp = [(int((x - X0) / MPP), int((z - Z0) / MPP)) for x, z in e['pts']]
    for p, q in zip(pp, pp[1:]): cv2.line(dbg, p, q, (0, 255, 255), 1)
for x, z in [world(p) for p in node_xy]:
    cv2.circle(dbg, (int((x - X0) / MPP), int((z - Z0) / MPP)), 2, (0, 0, 255), -1)
cv2.imwrite(DEBUG, dbg)
