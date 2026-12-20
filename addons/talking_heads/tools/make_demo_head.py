"""Builds assets/demo_head.glb, the demo's talking head, with every shape key TalkingHead moves.

Run with Blender 5.2 from the repository root:
    blender -b --python addons/talking_heads/tools/make_demo_head.py

An egg-shaped head with two eyes, two eyelids and a cartoon mouth. The mouth is a flat disc laid on the face, and each
shape key is a new outline for it: how wide, how open, how far the corners curl up or down. That is enough
to show every key plainly without a rigged face, and it is made here, so the demo carries nobody else's model.
Each eye has an upper and a lower lid, caps of skin over its top and bottom that sweep together to meet across
the middle. A shape key moves each point in a straight line, which cuts inside the curve it stands in for, so a
lid that swept the whole eye would pass through the pupil halfway; two lids each sweep half as far.
"""
import bpy, bmesh, math, os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'demo_head.glb')
HEAD = (0.25, 0.23, 0.28)   # the head's radii across, front to back, and up, in metres
MOUTH_Z = -0.09             # the middle of the mouth, below the head's centre
RING = 48                   # points around the mouth's outline
EYE = (0.045, 0.03, 0.05)   # an eye's radii across, front to back, and up
LID_SCALE = 1.45            # a lid sits this far out from its eye, so it clears the eye and the pupil all the way across
UPPER = (29.0, 100.0)       # degrees down from the top of the eye that an upper lid covers, open and shut
LOWER = (22.0, 82.0)        # and up from the bottom that a lower lid covers; shut, the two overlap a little
LID_RINGS, LID_SEGMENTS = 8, 32
RINGS = 6                   # rings from the middle of the mouth out to its outline

# Each mouth: (half width, half height, corner curl). The rest pose is a thin closed line.
REST = (0.075, 0.004, 0.0)
MOUTHS = {
    'viseme_PP': (0.07, 0.0015, 0.0),
    'viseme_FF': (0.075, 0.014, 0.0),
    'viseme_TH': (0.075, 0.022, 0.0),
    'viseme_DD': (0.08, 0.03, 0.0),
    'viseme_kk': (0.085, 0.034, 0.0),
    'viseme_CH': (0.055, 0.03, 0.0),
    'viseme_SS': (0.095, 0.015, 0.0),
    'viseme_nn': (0.075, 0.022, 0.0),
    'viseme_RR': (0.05, 0.038, 0.0),
    'viseme_aa': (0.075, 0.07, 0.0),
    'viseme_E': (0.1, 0.034, 0.0),
    'viseme_I': (0.09, 0.022, 0.0),
    'viseme_O': (0.05, 0.058, 0.0),
    'viseme_U': (0.032, 0.034, 0.0),
    'jawOpen': (0.072, 0.08, 0.0),
    'mouthSmile': (0.095, 0.01, 1.0),
    'mouthFrown': (0.075, 0.008, -1.0),
    'mouthPucker': (0.03, 0.024, 0.0),
}


def on_face(x: float, z: float, lift: float = 0.006):
    """The point on the front of the head above (x, z), raised a little off it, in Blender's axes (front is -y)."""
    rx, ry, rz = HEAD
    inside = max(0.0, 1.0 - (x / rx) ** 2 - (z / rz) ** 2)
    return (x, -ry * math.sqrt(inside) - lift, z)


def outline(width: float, height: float, curl: float) -> list:
    """The points of the mouth for one shape: its centre, then RINGS rings out to the outline. Each point is laid
    on the face, so a wide mouth follows the head's curve instead of cutting under it."""
    points = []
    for ring in range(RINGS + 1):
        f = ring / RINGS
        for i in range(RING if ring else 1):
            t = 2.0 * math.pi * i / RING
            x = f * width * math.cos(t)
            # The lower lip drops further than the upper lifts, as a jaw would take it
            z = f * height * math.sin(t) * (1.0 if math.sin(t) > 0 else 1.4)
            # A smile curls the corners up and the middle down; a frown the other way
            z += curl * 0.022 * ((x / width) ** 2 - 0.35)
            points.append(on_face(x, MOUTH_Z + z))
    return points


def mouth_faces() -> list:
    """A fan from the centre to the first ring, then quads between each ring and the next."""
    faces = [(0, 1 + i, 1 + (i + 1) % RING) for i in range(RING)]
    for ring in range(1, RINGS):
        inner, outer = 1 + (ring - 1) * RING, 1 + ring * RING
        for i in range(RING):
            j = (i + 1) % RING
            faces.append((inner + i, outer + i, outer + j, inner + j))
    return faces


def eyelid_points(centre: tuple, cover: float, upper: bool) -> list:
    """A lid covering its eye from the top (or the bottom) to cover degrees: the pole, then rings of points."""
    rx, ry, rz = EYE[0] * 1.2, EYE[1] * LID_SCALE, EYE[2] * 1.18
    up = 1.0 if upper else -1.0
    points = [(centre[0], centre[1], centre[2] + up * rz)]
    for ring in range(1, LID_RINGS + 1):
        polar = math.radians(cover * ring / LID_RINGS)
        for i in range(LID_SEGMENTS):
            # Going the other way round the lower lid keeps its faces turned outward
            around = up * 2.0 * math.pi * i / LID_SEGMENTS
            points.append((centre[0] + rx * math.sin(polar) * math.cos(around),
                           centre[1] + ry * math.sin(polar) * math.sin(around),
                           centre[2] + up * rz * math.cos(polar)))
    return points


def eye_lids(centre: tuple, shut: bool) -> list:
    """Both lids of one eye, open or shut: the upper's points, then the lower's."""
    return (eyelid_points(centre, UPPER[1] if shut else UPPER[0], True)
            + eyelid_points(centre, LOWER[1] if shut else LOWER[0], False))


def eyelid_faces(first: int) -> list:
    """A fan from the top point to the first ring, then quads between rings, numbered from first."""
    faces = [(first, first + 1 + (i + 1) % LID_SEGMENTS, first + 1 + i) for i in range(LID_SEGMENTS)]
    for ring in range(1, LID_RINGS):
        a, b = first + 1 + (ring - 1) * LID_SEGMENTS, first + 1 + ring * LID_SEGMENTS
        for i in range(LID_SEGMENTS):
            j = (i + 1) % LID_SEGMENTS
            faces.append((a + i, a + j, b + j, b + i))
    return faces


def material(name: str, colour: tuple):
    mat = bpy.data.materials.new(name)  # colours are linear, as Blender stores them
    mat.diffuse_color = colour
    node = mat.node_tree.nodes.get('Principled BSDF') if mat.node_tree else None
    if node:
        node.inputs['Base Color'].default_value = colour
        node.inputs['Roughness'].default_value = 0.6
    return mat


def ellipsoid(name: str, radii: tuple, at: tuple, mat):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, radius=1.0, location=at)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = radii
    bpy.ops.object.transform_apply(scale=True)
    bpy.ops.object.shade_smooth()
    obj.data.materials.append(mat)
    return obj


def shaped_mesh(name, mat, faces, sample, keys):
    """Sample a surface at rest and at the extremes of each independent motion."""
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(sample(''), [], faces)
    mesh.materials.append(mat)
    mesh.update()
    uv = mesh.uv_layers.new(name='UVMap')
    for loop in mesh.loops:
        x, y, z = mesh.vertices[loop.vertex_index].co
        uv.data[loop.index].uv = (0.5 + x, 0.5 + z - y)
    for poly in mesh.polygons:
        poly.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.shape_key_add(name='Basis', from_mix=False)
    for name in keys:
        key = obj.shape_key_add(name=name, from_mix=False)
        for vertex, point in zip(key.data, sample(name), strict=True):
            vertex.co = point


def brows(mat):
    steps = 24

    def points(key):
        for side, label in [(1, 'Left'), (-1, 'Right')]:
            for i in range(steps + 1):
                t = i / steps  # inner to outer
                arch = math.sin(math.pi * t)
                z = .132 + .016 * arch - .006 * t
                if key == 'browInnerUp':
                    z += .032 * (1 - t)
                if key == 'browDown' + label:
                    z -= .026 * (1 - t)
                if key == 'browOuterUp' + label:
                    z += .038 * t
                for edge in [-1, 1]:
                    yield on_face(side * (.039 + .095 * t), z + edge * (.002 + .005 * arch))

    faces = []
    for i in range(steps):
        j = 2 * i
        faces.append((j, j + 2, j + 3, j + 1))
        j += 2 * (steps + 1)
        faces.append((j, j + 1, j + 3, j + 2))
    shaped_mesh('Brows', mat, faces, lambda key: list(points(key)),
                ['browInnerUp', 'browDownLeft', 'browDownRight', 'browOuterUpLeft', 'browOuterUpRight'])


def tongue(mat):
    # Sweep a flattened, tapered cross-section out of the mouth. Bend only
    # the free end so steering the tip cannot drag the root through the lip.
    steps, sides = 40, 32

    def points(key):
        for i in range(steps + 1):
            t = i / steps
            # Spend more sections at the rounded tip.
            if t > .8:
                t = .8 + .2 * math.sin((t - .8) * math.pi / .4)
            bend = t * t
            cap = math.sqrt(max(.0001, 1 - (max(0, t - .86) / .14) ** 2))
            long_cap = math.sqrt(max(.0001, 1 - (max(0, t - .81) / .19) ** 2))
            for j in range(sides):
                a = math.tau * j / sides
                x = (.044 - .004 * bend) * cap * math.cos(a)
                # Narrow the free end with reach. The straight corrective
                # cancels this change until the tip has cleared the lip.
                stretched = (.044 - .016 * bend) * long_cap * math.cos(a)
                h = (.016 - .006 * t) * cap * math.sin(a)
                h -= .003 * math.exp(-(x / .006) ** 2) * max(0, math.sin(a)) * cap
                # Folded behind the mouth at rest. Each corrective key is
                # relative to rest, since Godot adds morph deltas.
                y = -.195 - .020 * t
                z = MOUTH_Z - .008 - .008 * bend
                if key == 'tongueOut':
                    x = stretched
                    y = -.201 - .083 * math.sin(1.5 * t) - h * t
                    z -= .094 * bend
                elif key == 'tongueStraight':
                    x += x - stretched
                    z += .075 * bend
                elif key in ('tongueLeft', 'tongueRight'):
                    x += (.066 if key == 'tongueLeft' else -.066) * bend
                elif key in ('tongueUp', 'tongueDown'):
                    z += (.080 if key == 'tongueUp' else -.017) * bend
                elif key in ('tongueRollLeft', 'tongueRollRight'):
                    z += (.64 if key == 'tongueRollLeft' else -.64) * x * t
                yield (x, y, z + h * (1 - .6 * t))

    faces = []
    for i in range(steps):
        for j in range(sides):
            a = i * sides + j
            b = i * sides + (j + 1) % sides
            faces.append((a, a + sides, b + sides, b))
    faces.append(tuple(range(steps * sides, (steps + 1) * sides)))
    shaped_mesh('Tongue', mat, faces, lambda key: list(points(key)),
                ['tongueOut', 'tongueStraight', 'tongueLeft', 'tongueRight', 'tongueUp', 'tongueDown',
                 'tongueRollLeft', 'tongueRollRight'])


def main() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    skin = material('Skin', (0.88, 0.42, 0.12, 1.0))
    white = material('EyeWhite', (0.95, 0.95, 0.95, 1.0))
    pupil = material('Pupil', (0.05, 0.05, 0.06, 1.0))
    mouth_mat = material('Mouth', (0.16, 0.012, 0.025, 1.0))
    ellipsoid('Head', HEAD, (0, 0, 0), skin)
    brows(material('Brow', (.085, .030, .015, 1.0)))
    tongue(material('Tongue', (.86, .058, .116, 1.0)))
    centres = {}
    for side in (-1, 1):
        x = side * 0.085
        eye = on_face(x, 0.05, -0.01)
        centres[side] = eye
        ellipsoid('Eye', EYE, eye, white)
        ellipsoid('Pupil', (0.022, 0.015, 0.026), (eye[0], eye[1] - 0.022, eye[2] - 0.004), pupil)
    # The eyelids: one mesh, both lids, a blink key for each. The character's left eye is on +x.
    lid_points = eye_lids(centres[1], False) + eye_lids(centres[-1], False)
    cap = len(lid_points) // 4
    half = 2 * cap
    lids_me = bpy.data.meshes.new('Eyelids')
    lids_me.from_pydata(lid_points, [], [f for first in range(0, len(lid_points), cap) for f in eyelid_faces(first)])
    for poly in lids_me.polygons:
        poly.use_smooth = True
    lids_me.update()
    lids_uv = lids_me.uv_layers.new(name='UVMap')
    for loop in lids_me.loops:
        lx, _, lz = lid_points[loop.vertex_index]
        lids_uv.data[loop.index].uv = (0.5 + lx, 0.5 + lz)
    lids = bpy.data.objects.new('Eyelids', lids_me)
    bpy.context.scene.collection.objects.link(lids)
    lids_me.materials.append(skin)
    lids.shape_key_add(name='Basis', from_mix=False)
    for name, side in (('eyeBlinkLeft', 1), ('eyeBlinkRight', -1)):
        key = lids.shape_key_add(name=name, from_mix=False)
        shut = eye_lids(centres[side], True)
        start = 0 if side == 1 else half
        for i, p in enumerate(shut):
            key.data[start + i].co = p
    for side, label in [(1, 'Left'), (-1, 'Right')]:
        start = 0 if side == 1 else half
        for prefix, upper, lower in [('eyeSquint', 55, 64), ('eyeWide', 14, 12)]:
            key = lids.shape_key_add(name=prefix + label, from_mix=False)
            points = eyelid_points(centres[side], upper, True) + eyelid_points(centres[side], lower, False)
            for i, p in enumerate(points):
                key.data[start + i].co = p
    # The mouth: a fan of triangles from the centre to the ring, its rest pose the basis
    me = bpy.data.meshes.new('Mouth')
    rest = outline(*REST)
    me.from_pydata(rest, [], mouth_faces())
    for poly in me.polygons:
        poly.use_smooth = True
    me.update()
    # A flat map across the mouth, so Godot can work out tangents for it
    uv = me.uv_layers.new(name='UVMap')
    for loop in me.loops:
        co = rest[loop.vertex_index]
        uv.data[loop.index].uv = (0.5 + co[0] / 0.2, 0.5 + (co[2] - MOUTH_Z) / 0.2)
    mouth = bpy.data.objects.new('Mouth', me)
    bpy.context.scene.collection.objects.link(mouth)
    me.materials.append(mouth_mat)
    # Face the front: the fan's normals point out of the head, toward -y
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table(); bm.normal_update()
    if bm.faces[0].normal.y > 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
    bm.to_mesh(me); bm.free()
    mouth.shape_key_add(name='Basis', from_mix=False)
    for name, shape in MOUTHS.items():
        key = mouth.shape_key_add(name=name, from_mix=False)
        for i, p in enumerate(outline(*shape)):
            key.data[i].co = p
    bpy.ops.export_scene.gltf(filepath=os.path.normpath(OUT), export_format='GLB', export_morph=True)
    print('WROTE', os.path.normpath(OUT))


main()
