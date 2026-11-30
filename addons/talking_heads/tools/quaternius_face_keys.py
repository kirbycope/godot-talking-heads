"""Adds TalkingHead's viseme and expression shape keys to Quaternius Fantasy Races Kit character GLBs, in place.

The kit (https://quaternius.itch.io/characters-fantasy-races-kit) ships its characters with no face shapes.
Buy it, put its GLBs in your project, and run this on them with Blender 5.2:
    blender -b --python addons/talking_heads/tools/quaternius_face_keys.py -- "Characters - Fantasy Races Kit/Elf_Female.glb" [more.glb ...]
    blender -b --python addons/talking_heads/tools/quaternius_face_keys.py -- --report <glb ...>     # measure the mouth, change nothing

The heads already have a mouth. The upper and lower lips meet (or nearly meet) at the front, and behind
them a sealed cavity runs back into the head, so the mesh is closed with the mouth shut. Parting the
lips opens it. Each shape is a sum of a few deformations measured from that mouth: a jaw rotation, the
corners pulled out or in, the lips pushed forward, the corners lifted. The lips and the cavity are found
on the mesh; how far the lips run to each side is written down per body in MOUTHS, measured on the kit's
November 2026 release. A GLB that already has the keys is left alone, and nothing else in the file changes.
"""
import bpy, sys, math, heapq, json, struct
from collections import deque
from mathutils import Vector, Matrix, kdtree

# The keys, in the order they are added. Oculus/Meta's viseme set (the names Ready Player Me, VRM tools
# and most lip sync libraries use; viseme_sil is the rest pose, so it is the basis) plus a few expressions.
# Each value is a mix of the deformations below: jaw (0..1 of JAW_OPEN), wide, pucker, forward,
# smile, roll (lips pressed and rolled in), tuck (lower lip under the upper teeth).
SHAPES = {
    'viseme_PP': dict(roll=1.0, pucker=0.1),
    'viseme_FF': dict(jaw=0.12, tuck=1.0, wide=0.2),
    'viseme_TH': dict(jaw=0.25, wide=0.15),
    'viseme_DD': dict(jaw=0.3, wide=0.3),
    'viseme_kk': dict(jaw=0.35, wide=0.35),
    'viseme_CH': dict(jaw=0.25, pucker=0.5, forward=0.8),
    'viseme_SS': dict(jaw=0.12, wide=0.6),
    'viseme_nn': dict(jaw=0.22, wide=0.25),
    'viseme_RR': dict(jaw=0.25, pucker=0.6, forward=0.5),
    'viseme_aa': dict(jaw=1.0, wide=0.15),
    'viseme_E': dict(jaw=0.5, wide=0.6),
    'viseme_I': dict(jaw=0.3, wide=0.5),
    'viseme_O': dict(jaw=0.7, pucker=0.6, forward=0.5),
    'viseme_U': dict(jaw=0.3, pucker=1.0, forward=1.0),
    'jawOpen': dict(jaw=1.0),
    'mouthSmile': dict(smile=1.0, wide=0.3),
    'mouthFrown': dict(smile=-0.8),
    'mouthPucker': dict(pucker=1.0, forward=1.0),
}
# How far each body's lips run either side of the middle, in metres, and where its jaw hinges if not at
# the default. Measured on a front orthographic render of each face with a millimetre grid: the corners
# of the painted lips, which the geometry follows. No rule found them on every head (the lips touch only
# near the middle on some, the rows have unequal vertex counts on others), so they are written down. The
# dragonborns' mouth is the line between the red snout and the grey jaw, right across and back along the
# sides, and their jaw hinges at the back of the cavity.
MOUTHS = {
    'Elf_Female_Body': (0.0235, None),
    'Elf_Male_Body': (0.029, None),
    'Ape_Female_Body': (0.027, None),
    'Ape_Male_Body': (0.036, None),
    'Orc_Female_Body': (0.032, None),
    'Orc_Male_Body': (0.047, None),
    'WaterElf_Female_Body': (0.028, None),
    'WaterElf_Male_Body': (0.029, None),
    'Dragonborn_Female_Body': (0.055, 0.095),
    'Dragonborn_Male_Body': (0.058, 0.10),
}
LIP_REACH = 0.03     # the lip shapes fade out this far from the line between the corners, at most
JAW_OPEN = 0.8       # a fully open jaw drops the lower lip this many mouth half-widths
HINGE_REACH = 2.8    # the hinge sits at least this many mouth half-widths behind the lips (or at the cavity's back)


def smoothstep(e0: float, e1: float, x: float) -> float:
    t = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def head_weights(obj) -> list:
    g = obj.vertex_groups.get('Head')
    w = [0.0] * len(obj.data.vertices)
    if g is not None:
        for v in obj.data.vertices:
            for ge in v.groups:
                if ge.group == g.index:
                    w[v.index] = ge.weight
    return w


def path(nbr: list, allowed: set, a: int, b: int) -> list:
    """Shortest edge path from a to b through the allowed vertices."""
    prev = {a: None}
    q = deque([a])
    while q:
        v = q.popleft()
        if v == b:
            break
        for n in nbr[v]:
            if n in allowed and n not in prev:
                prev[n] = v
                q.append(n)
    if b not in prev:
        return []
    out = [b]
    while out[-1] != a:
        out.append(prev[out[-1]])
    return out[::-1]


def measure_mouth(obj) -> dict:
    """Finds the lip contact F and the back of the cavity K on the centre line, the plane between the lips,
    and which lip each vertex belongs to, in the object's local space."""
    me = obj.data
    co = [v.co.copy() for v in me.vertices]
    nbr = [set() for _ in co]
    for e in me.edges:
        a, b = e.vertices
        nbr[a].add(b); nbr[b].add(a)
    # Some heads stay split along UV seams after the import's merge (the ape male's lips are), so vertices
    # on the same spot share their neighbours here. The mesh itself is not welded.
    tree = kdtree.KDTree(len(co))
    for i, c in enumerate(co):
        tree.insert(c, i)
    tree.balance()
    for i, c in enumerate(co):
        twins = [j for _, j, _ in tree.find_range(c, 2e-5)]
        if len(twins) > 1:
            shared = set().union(*(nbr[j] for j in twins)) - set(twins)
            for j in twins:
                nbr[j] = set(shared)
    hw = head_weights(obj)
    # The centre line: the profile loop where x = 0, on the head.
    centre = {i for i, c in enumerate(co) if abs(c.x) < 5e-4 and hw[i] > 0.5}
    # The lip contact: the profile leaves the upper lip, loops back through the cavity and comes out at
    # the lower lip, so the lips are a pair of centre vertices that nearly touch but are far apart along
    # the profile. A snout's cavity can be a slit whose walls nearly touch all the way back (the dragonborn
    # female's is), so of the pairs that touch, the lips are the one whose loop goes furthest round,
    # enclosing all the others.
    found = []
    cl = sorted(centre)
    for ia, a in enumerate(cl):
        for b in cl[ia + 1:]:
            gap = (co[a] - co[b]).length
            if gap > 0.01:
                continue
            p = path(nbr, centre, a, b)
            # A mouth's loop runs well back into the head; a fold on the nose does not.
            if len(p) >= 6 and max(co[i].y for i in p) - max(co[a].y, co[b].y) > 0.015:
                found.append((gap, a, b, p))
    if not found:
        raise RuntimeError(f'{obj.name}: no lip contact on the centre line')
    touching = [f for f in found if f[0] < 0.004] or found
    _, a, b, loop = max(touching, key=lambda f: (len(f[3]), -f[0]))
    F = (co[a] + co[b]) / 2
    K = max((co[i] for i in loop), key=lambda c: c.y)      # deepest point of the cavity (+y is back)
    depth_vec = Vector((0.0, K.y - F.y, K.z - F.z))
    depth = depth_vec.length
    u = depth_vec.normalized()                              # from the lips back into the mouth
    n = u.cross(Vector((1, 0, 0)))
    if n.z < 0:
        n = -n                                              # up, across the plane between the lips
    d = [(c - F).dot(n) for c in co]
    proj = [(c - F).dot(u) for c in co]
    # Which lip each vertex belongs to, by distance over the surface rather than by height: the two lip
    # rows share no edge, so a vertex on the lower lip's edge is a few millimetres from the lower lip's
    # middle and a corner's width from the upper one's, even where the lip line curves up above the plane
    # (the ape male's does). Vertices about as far from both, at the back of the cavity, are split evenly.
    def spread(seed: int) -> list:
        dist = [math.inf] * len(co)
        heap = []
        for j in tree.find_range(co[seed], 2e-5):
            dist[j[1]] = 0.0
            heap.append((0.0, j[1]))
        while heap:
            dv, v = heapq.heappop(heap)
            if dv > dist[v]:
                continue
            for w in nbr[v]:
                nd = dv + (co[w] - co[v]).length
                if nd < dist[w]:
                    dist[w] = nd
                    heapq.heappush(heap, (nd, w))
        return dist
    a_side, b_side = spread(a), spread(b)
    a_upper = co[a].z >= co[b].z if abs(co[a].z - co[b].z) > 1e-6 else         sum(co[j].z for j in nbr[a]) / len(nbr[a]) > sum(co[j].z for j in nbr[b]) / len(nbr[b])
    up_side, lo_side = (a_side, b_side) if a_upper else (b_side, a_side)
    lower = [smoothstep(-0.002, 0.002, up_side[i] - lo_side[i]) for i in range(len(co))]
    up_row, lo_row = (a, b) if a_upper else (b, a)
    if obj.name not in MOUTHS:
        raise RuntimeError(f'{obj.name}: no entry in MOUTHS. Measure where its lips end (see MOUTHS) and add it.')
    cw, hinge_reach = MOUTHS[obj.name]
    hinge = F + u * (hinge_reach if hinge_reach else max(depth, HINGE_REACH * cw))
    return dict(co=co, nbr=nbr, hw=hw, F=F, K=K, u=u, n=n, depth=depth, d=d, proj=proj, lower=lower,
                cw=cw, hinge=hinge, rows=(up_row, lo_row))


def deformations(m: dict, co: list, hw: list, lower: list) -> dict:
    """Per-vertex offsets for each building block at full strength, for any mesh in the body's space,
    given each vertex's Head weight and how far it belongs to the lower lip and jaw."""
    F, u, n, cw, depth = m['F'], m['u'], m['n'], m['cw'], m['depth']
    d = [(c - F).dot(n) for c in co]
    proj = [(c - F).dot(u) for c in co]
    hinge = m['hinge']
    reach = (hinge - F).length
    jaw_angle = math.atan2(JAW_OPEN * cw, reach)
    out = {k: [Vector() for _ in co] for k in ('jaw', 'wide', 'pucker', 'forward', 'smile', 'roll', 'tuck')}
    back = Vector((0, 1, 0))
    for i, c in enumerate(co):
        if hw[i] <= 0.0:
            continue
        ax = abs(c.x)
        sx = 1.0 if c.x >= 0 else -1.0
        front = 1.0 - smoothstep(0.6 * reach, 1.0 * reach, proj[i])   # nothing behind the hinge moves
        if front <= 0.0:
            continue
        # Jaw: everything below the lips turns about the hinge. Right at the lip line the opening is an
        # ellipse between the corners; further down the jaw moves as one piece, fading out past the corners.
        if lower[i] > 0.0:
            below = max(0.0, -d[i])
            ellipse = math.sqrt(max(0.0, 1.0 - (ax / cw) ** 2))
            rigid = 1.0 - smoothstep(cw, 2.2 * cw, ax)
            t = smoothstep(0.0, 0.35 * cw, below)
            w = hw[i] * front * lower[i] * (ellipse + (rigid - ellipse) * t)
            if w > 0.0:
                rot = Matrix.Rotation(jaw_angle * w, 4, 'X')
                out['jaw'][i] = (hinge + rot @ (c - hinge)) - c
        # The lips: weight falls off with distance from the line between the corners. Height counts as
        # the larger of the distance from the plane between the lips and the plain height difference,
        # since a snout's plane tilts up toward the eyes; and the reach is capped, since a snout's mouth
        # is far wider than its lips are tall.
        lx = max(0.0, ax - cw)
        up = max(abs(d[i]), abs(c.z - F.z))
        dist = math.sqrt(lx * lx + up * up + max(0.0, -proj[i]) ** 2)
        mouth = hw[i] * front * (1.0 - smoothstep(0.0, min(0.9 * cw, LIP_REACH), dist))
        if mouth <= 0.0:
            continue
        along = min(ax / cw, 1.0)                     # 0 at the middle of the mouth, 1 at a corner
        lips = 1.0 - smoothstep(0.0, min(0.45 * cw, LIP_REACH / 2), up)   # just the lips, not the cheeks
        side = Vector((sx, 0, 0))
        out['wide'][i] = (side * 0.28 * cw * along + back * 0.08 * cw * along * along) * mouth
        out['pucker'][i] = side * (-0.38 * cw * along) * mouth
        out['forward'][i] = -back * 0.22 * cw * lips * (1.0 - 0.6 * along) * mouth
        out['smile'][i] = (n * 0.3 * cw * along * along + side * 0.06 * cw * along + back * 0.08 * cw * along) * mouth
        out['roll'][i] = (back * 0.12 * cw * lips + n * (0.05 * cw * lips * (1.0 if lower[i] > 0.5 else -1.0))) * mouth
        if lower[i] > 0.5:
            out['tuck'][i] = (back * 0.16 * cw * lips + n * 0.1 * cw * lips) * mouth
    return out


def add_shape_keys(body) -> list:
    """Adds the keys to the body and to every other mesh on the head that the jaw or lips move (a beard,
    hair hanging by the mouth), so they open together. Returns the names of the meshes given keys."""
    m = measure_mouth(body)
    done = []
    for obj in [body] + [o for o in bpy.data.objects if o.type == 'MESH' and o is not body]:
        if obj.vertex_groups.get('Head') is None:
            continue
        if obj.matrix_world != body.matrix_world:
            raise RuntimeError(f'{obj.name} is not in the same space as {body.name}')
        if obj is body:
            co, hw, lower = m['co'], m['hw'], m['lower']
        else:
            co = [v.co.copy() for v in obj.data.vertices]
            hw = head_weights(obj)
            # No surface links another mesh to the lips, so it goes by position: below the plane between
            # the lips and below the lips themselves (a snout's plane tilts up toward the back of the
            # head, which would otherwise take the dragonborns' eyes with the jaw), blended over a few mm.
            lower = [(1.0 - smoothstep(-0.003, 0.003, (c - m['F']).dot(m['n'])))
                     * (1.0 - smoothstep(-0.003, 0.003, c.z - m['F'].z)) for c in co]
        parts = deformations(m, co, hw, lower)
        if obj is not body and max(v.length for part in parts.values() for v in part) < 1e-4:
            continue
        if obj.data.shape_keys is None:
            obj.shape_key_add(name='Basis', from_mix=False)
        basis = obj.data.shape_keys.reference_key
        for name, mix in SHAPES.items():
            key = obj.shape_key_add(name=name, from_mix=False)
            for i, p in enumerate(basis.data):
                off = Vector()
                for part, amount in mix.items():
                    off += parts[part][i] * amount
                key.data[i].co = p.co + off
            key.value = 0.0
        done.append(obj.name)
    return done


def bodies() -> list:
    return [o for o in bpy.data.objects if o.type == 'MESH' and o.name.endswith('_Body')]


def load(path_: str) -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    # Merging gives back the welded mesh the kit was modelled as, which the measuring walks over.
    bpy.ops.import_scene.gltf(filepath=path_, merge_vertices=True)


def report(path_: str) -> None:
    load(path_)
    for o in bodies():
        m = measure_mouth(o)
        F, K = m['F'], m['K']
        print(f"REPORT {o.name:24s} lips ({F.y:+.4f},{F.z:.4f}) cavity back ({K.y:+.4f},{K.z:.4f}) "
              f"depth {m['depth']:.4f} half width {m['cw']:.4f} hinge {(m['hinge'] - F).length:.4f} "
              f"lower verts {sum(1 for x in m['lower'] if x > 0.5)}")


def read_glb(path_: str) -> tuple:
    data = open(path_, 'rb').read()
    json_len = struct.unpack('<I', data[12:16])[0]
    gltf = json.loads(data[20:20 + json_len])
    bin_start = 20 + json_len
    bin_len = struct.unpack('<I', data[bin_start:bin_start + 4])[0]
    return gltf, bytearray(data[bin_start + 8:bin_start + 8 + bin_len])


def write_glb(path_: str, gltf: dict, binary: bytearray) -> None:
    text = json.dumps(gltf, separators=(',', ':')).encode('utf-8')
    text += b' ' * (-len(text) % 4)
    binary += bytes(1) * (-len(binary) % 4)
    gltf_len = 12 + 8 + len(text) + 8 + len(binary)
    with open(path_, 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, gltf_len))
        f.write(struct.pack('<II', len(text), 0x4E4F534A) + text)
        f.write(struct.pack('<II', len(binary), 0x004E4942) + binary)


def write_targets(path_: str, objs: list) -> None:
    """Adds the objects' new shape keys to the GLB as morph targets, and changes nothing else in it.

    Blender's exporter would rewrite the whole file: reorder the joints, re-encode the textures, and
    duplicate a material (and its textures) for every mesh without vertex colours, such as the
    dragonborns' tails. So the targets are written straight into the original instead, as sparse
    accessors holding position and normal offsets, the way the kit's own Size target is stored."""
    gltf, binary = read_glb(path_)
    names = list(SHAPES)

    def add_view(raw: bytes) -> int:
        binary.extend(bytes(1) * (-len(binary) % 4))
        gltf['bufferViews'].append({'buffer': 0, 'byteOffset': len(binary), 'byteLength': len(raw)})
        binary.extend(raw)
        return len(gltf['bufferViews']) - 1

    def add_sparse(offsets: list, count: int, bounds: bool) -> int:
        idx = [i for i, v in enumerate(offsets) if v[0] or v[1] or v[2]] or [0]
        wide = count > 65535
        acc = {'componentType': 5126, 'count': count, 'type': 'VEC3', 'sparse': {
            'count': len(idx),
            'indices': {'bufferView': add_view(struct.pack(f"<{len(idx)}{'I' if wide else 'H'}", *idx)),
                        'componentType': 5125 if wide else 5123},
            'values': {'bufferView': add_view(struct.pack(f'<{3 * len(idx)}f', *[c for i in idx for c in offsets[i]]))}}}
        if bounds:  # glTF requires min and max on positions; the zeros of the vertices left alone count
            acc['min'] = [min(0.0, min(offsets[i][k] for i in idx)) for k in range(3)]
            acc['max'] = [max(0.0, max(offsets[i][k] for i in idx)) for k in range(3)]
        gltf['accessors'].append(acc)
        return len(gltf['accessors']) - 1

    for obj in objs:
        mesh = next(m for m in gltf['meshes'] if m['name'] == obj.data.name or m['name'] == obj.name)
        keys = obj.data.shape_keys.key_blocks
        basis_n = keys[0].normals_vertex_get()
        tree = kdtree.KDTree(len(obj.data.vertices))
        for v in obj.data.vertices:
            tree.insert(v.co, v.index)
        tree.balance()
        for prim in mesh['primitives']:
            a = gltf['accessors'][prim['attributes']['POSITION']]
            view = gltf['bufferViews'][a['bufferView']]
            start = view.get('byteOffset', 0) + a.get('byteOffset', 0)
            pos = struct.unpack_from(f"<{3 * a['count']}f", binary, start)
            # glTF is y-up and Blender z-up: Blender (x, y, z) is glTF (x, -z, y).
            match = []
            for i in range(a['count']):
                co, j, dist = tree.find(Vector((pos[3 * i], -pos[3 * i + 2], pos[3 * i + 1])))
                if dist > 1e-5:
                    raise RuntimeError(f'{obj.name}: glTF vertex {i} has no Blender vertex at its position')
                match.append(j)
            targets = prim.setdefault('targets', [])
            for name in names:
                k = keys[name]
                kn = k.normals_vertex_get()
                dp = [(k.data[j].co - keys[0].data[j].co) for j in match]
                dn = [Vector(kn[3 * j:3 * j + 3]) - Vector(basis_n[3 * j:3 * j + 3]) for j in match]
                targets.append({
                    'POSITION': add_sparse([(v.x, v.z, -v.y) for v in dp], a['count'], True),
                    'NORMAL': add_sparse([(v.x, v.z, -v.y) if v.length > 1e-5 else (0.0, 0.0, 0.0) for v in dn], a['count'], False),
                })
        mesh.setdefault('extras', {}).setdefault('targetNames', [])
        mesh['extras']['targetNames'] += names
        mesh['weights'] = mesh.get('weights', []) + [0] * len(names)
    gltf['buffers'][0]['byteLength'] = len(binary)
    write_glb(path_, gltf, binary)


def process(path_: str) -> None:
    gltf, _ = read_glb(path_)
    if any('viseme_aa' in m.get('extras', {}).get('targetNames', []) for m in gltf['meshes']):
        print(f'SKIP {path_}: already has face shape keys')
        return
    load(path_)
    for o in bodies():
        done = add_shape_keys(o)
        write_targets(path_, [bpy.data.objects[name] for name in done])
        print(f'DONE {len(SHAPES)} face shape keys on {", ".join(done)}')


if __name__ == '__main__':
    args = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    if args and args[0] == '--report':
        for p in args[1:]:
            report(p)
    else:
        for p in args:
            process(p)
