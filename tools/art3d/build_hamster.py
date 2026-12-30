"""Builds the player hamster from the 2D art (Blender 5.x, headless).

    blender -b --factory-startup -P tools/art3d/build_hamster.py -- forms|finish

forms   master file with HIGH and LOW collections: build/hamster/master.blend
finish  (after baking) fur tufts, skeleton, clips and assets/park3d/hero.glb

Reference: assets/characters/player_hamster/source/hamster_idle.png, seen from
azimuth -50 (camera left of the front), with the back taken from the climbing
sheets. All positions are in units of the drawing's height, feet to ear tip,
measured in that picture; the subject faces -Y until it is exported.
"""
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector, noise

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / "build" / "hamster"
OUT = ROOT / "assets" / "park3d"
SIZE = 1.06             # drawing height in game units
FPS = 30


def rgb(code):
    values = [int(code[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in values)


def step(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def lerp(a, b, t):
    return a + (b - a) * t


def curve(points, x):
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        if x <= x1:
            return lerp(y0, y1, step(x0, x1, x)) if x > x0 else y0
    return points[-1][1]


# --------------------------------------------------------------------- forms
# (centre x, forward, up), (radii), optional euler degrees

# height: half width, half depth, centre forward. Read off both outlines of the
# drawing, which a camera at 50 degrees sees as a mix of width and depth.
PROFILE = [(.09, .175, .165, .0), (.14, .235, .215, .0), (.20, .272, .245, .0), (.27, .285, .255, .0), (.35, .275, .250, .0),
           (.43, .250, .232, -.005), (.51, .222, .212, -.012), (.58, .204, .208, -.020), (.65, .192, .212, -.018), (.71, .182, .205, -.004)]
TORSO = []
for i in range(25):
    h = .15 + .53 * i / 24
    TORSO.append(((0, curve([(q[0], q[3]) for q in PROFILE], h), h), (curve([(q[0], q[1]) for q in PROFILE], h), curve([(q[0], q[2]) for q in PROFILE], h), .075)))
SKULL = [((0, .040, .798), (.192, .202, .142)), ((0, .135, .780), (.156, .168, .124)), ((0, .222, .757), (.114, .124, .094)),
         ((0, .200, .690), (.098, .130, .062)), ((0, .302, .744), (.062, .056, .053)), ((.036, .270, .708), (.052, .064, .046)), ((-.036, .270, .708), (.052, .064, .046)),
         ((.100, .110, .708), (.098, .125, .080)), ((-.100, .110, .708), (.098, .125, .080))]
SHOULDER, ELBOW, WRIST = Vector((.150, .055, .520)), Vector((.205, .125, .425)), Vector((.115, .225, .392))
HIP, ANKLE = Vector((.145, .005, .19)), Vector((.165, .03, .06))
EYE = Vector((.124, .200, .818))
EAR = Vector((.156, -.010, .884))
NOSE = Vector((0, .356, .766))
TAIL = Vector((0, -.262, .185))


def arm(s):
    balls = []
    for a, b, ra, rb in ((SHOULDER, ELBOW, .092, .070), (ELBOW, WRIST, .067, .044)):
        for i in range(6):
            t = i / 5
            r = lerp(ra, rb, t)
            balls.append((a.lerp(b, t), (r, r, r)))
    d = (WRIST - ELBOW).normalized()
    palm = WRIST + d * .032
    balls.append((palm, (.041, .041, .032)))
    for k in range(4):
        side = Vector((d.y, -d.x, 0)) * (k - 1.5) * .0205
        balls.append((palm + d * .036 + side + Vector((0, 0, -.012)), (.0125, .0125, .0125)))
        balls.append((palm + d * .052 + side * 1.15 + Vector((0, 0, -.026)), (.0105, .0105, .0105)))
    return [((c.x * s, c.y, c.z), r) for c, r in balls]


def leg(s):
    balls = [((.138, .010, .160), (.098, .125, .10)), ((.160, .025, .085), (.062, .075, .055)), ((.166, .075, .034), (.052, .088, .033))]
    for k in range(4):
        balls.append(((.166 + (k - 1.5) * .025, .158 - abs(k - 1.4) * .009, .026), (.0155, .030, .020)))
    return [((c[0] * s, c[1], c[2]), r) for c, r in balls]


def melt(name, balls, voxel, relax, collection, target=None, faces=0):
    bm = bmesh.new()
    for ball in balls:
        angle = ball[2] if len(ball) > 2 else (0, 0, 0)
        c, r = ball[0], ball[1]
        # Authored forward is +Y; the working file faces -Y.
        matrix = Matrix.LocRotScale(Vector((c[0], -c[1], c[2])) * SIZE, Euler([math.radians(-a) for a in angle]), Vector(r) * SIZE)
        bmesh.ops.create_icosphere(bm, subdivisions=4, radius=1, matrix=matrix)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.data.collections[collection].objects.link(obj)
    m = obj.modifiers.new("r", "REMESH")
    m.mode, m.voxel_size = "VOXEL", voxel * SIZE
    m = obj.modifiers.new("s", "SMOOTH")
    m.factor, m.iterations = .5, relax
    if target:
        m = obj.modifiers.new("w", "SHRINKWRAP")
        m.target = target
    bake_modifiers(obj)
    for p in obj.data.polygons:
        p.use_smooth = True
    return obj


def bake_modifiers(obj):
    graph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph))
    obj.modifiers.clear()
    obj.data = mesh


def ear(s, collection, rings, sides):
    """A dished shell: pink bowl in front, furred back, thick pale rim."""
    bm = bmesh.new()
    turn = Euler((math.radians(-8), 0, math.radians(48 * s))).to_matrix() @ Euler((0, math.radians(16 * s), 0)).to_matrix()
    base = EAR.copy()
    base.x *= s

    def put(r, a, front):
        x, z = .096 * r * math.cos(a), .104 * r * math.sin(a)
        if z < 0:
            x *= 1 - .25 * (z / .104) ** 2
        y = (-.030 * (1 - r ** 2.2) if front else -.018 - .040 * (1 - r ** 2)) if r < 1 else -.005
        p = turn @ Vector((x, -y, z)) + Vector((base.x, -base.y, base.z))
        return bm.verts.new(p * SIZE)
    for front in (True, False):
        centre = put(0, 0, front)
        last = None
        for i in range(1, rings + 1):
            r = (i / rings) ** .8
            ring = [put(r * (1 if front else 1.0), k * math.tau / sides, front) for k in range(sides)]
            for k in range(sides):
                n = (k + 1) % sides
                bm.faces.new((centre, ring[k], ring[n]) if last is None else (last[k], ring[k], ring[n], last[n]))
            last = ring
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=.0008)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    name = "CH_Hamster_Ear" + ("L" if s > 0 else "R")
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    bpy.data.collections[collection].objects.link(obj)
    front_layer = mesh.attributes.new("front", "FLOAT", "POINT")
    inverse = turn.inverted()
    for v in mesh.vertices:
        q = inverse @ (v.co / SIZE - Vector((base.x, -base.y, base.z)))
        r = math.hypot(q.x / .096, q.z / .104)
        front_layer.data[v.index].value = r if v.normal @ (turn @ Vector((0, -1, 0))) > .1 else -r
    return obj


# ------------------------------------------------------------------- markings
# Signed lengths: above zero the marking shows, and the fur noise ragged it.

def chain(p, points):
    """Closest offset and length along a polyline, for fur that follows a limb."""
    best = (9, None, 0)
    total = 0
    for a, b in zip(points, points[1:]):
        d = b - a
        t = max(0, min(1, (p - a).dot(d) / d.length_squared))
        gap = (p - a - d * t)
        if gap.length < best[0]:
            best = (gap.length, gap, total + d.length * t)
        total += d.length
    return best[1], best[2]


def describe(part, p, front):
    """fur coordinate, second fur coordinate, blend, cream, pink, stripe, band"""
    x, f, z = p.x, p.y, p.z
    if part.startswith("Ear"):
        inner = .80 - abs(front) if front > 0 else -1
        return Vector((x, f, z / 5)), Vector(), 0, (.12 if front > 0 else -.2 + abs(front) * .16), inner, -1, 1
    if part.startswith("Arm"):
        q = Vector((abs(x), f, z))
        gap, along = chain(q, [SHOULDER, ELBOW, WRIST, WRIST + (WRIST - ELBOW)])
        return Vector((gap.x, gap.y + gap.z, along / 6)), Vector(), 0, (along - .135) * .8, (along - .222) * 1.0, -1, 1 if along < .19 else -1
    if part.startswith("Leg"):
        limit = curve([(.05, 128), (.17, 112), (.24, 88)], z)
        around = math.degrees(math.atan2(abs(x), f))
        return Vector((x, f / 3, z / 5)), Vector(), 0, math.radians(limit - around) * .24, (.066 - z) if f > -.02 else (.05 - z), -1, .335 - z - max(0, f) * .9 if z > .09 else -1
    if part.startswith("Tail"):
        return Vector((x, f / 5, z)), Vector(), 0, 1, -1, -1, -1
    angle = math.degrees(math.atan2(abs(x), f))
    limit = curve([(.05, 128), (.17, 112), (.24, 88), (.32, 66), (.42, 57), (.55, 55), (.63, 66)], z)
    cream = math.radians(limit - angle) * .24
    head = step(.60, .68, z + .12 * f)
    away = p - NOSE
    cheek = min(.712 + .15 * (f - .10) - z, f + .035 - .5 * max(0, z - .66))
    brow = .021 - (Vector(((abs(x) - .088) * .75, f - .185, z - .872))).length
    ring = .044 - (Vector((abs(x), f, z)) - EYE).length
    cream = lerp(cream, max(cheek, brow, ring), head)
    if .60 < z < .69 and f > .0:
        cream = max(cream, cheek)
    back = 1 if f < .10 else -1
    stripe = (.030 + .012 * math.sin(z * 9)) * step(.10, .24, z) * step(.12, -.04, f) - .05 * step(-.02, .1, f) - abs(x) if back > 0 else -1
    band = max(z - .50 + .10 * max(0, f), .335 - z - max(0, f) * .9)
    band = max(band, -cheek * 9 - 9) if head < .5 else min(1, -cheek)
    return Vector((x, f, z / 6)), away.normalized() * .22 + Vector((0, 0, away.length / 6)), head, cream, -1, stripe, band


def mark(obj):
    part = obj.name.split("_")[2]
    mesh = obj.data
    front = mesh.attributes.get("front")
    layers = {n: mesh.attributes.new(n, k, "POINT") for n, k in (("fur", "FLOAT_VECTOR"), ("fur2", "FLOAT_VECTOR"), ("head", "FLOAT"),
              ("cream", "FLOAT"), ("pink", "FLOAT"), ("stripe", "FLOAT"), ("band", "FLOAT"))}
    for v in mesh.vertices:
        p = v.co / SIZE
        a = describe(part, Vector((p.x, -p.y, p.z)), front.data[v.index].value if front else 0)
        layers["fur"].data[v.index].vector, layers["fur2"].data[v.index].vector = a[0], a[1]
        for name, value in zip(("head", "cream", "pink", "stripe", "band"), a[2:]):
            layers[name].data[v.index].value = max(-1, min(1, value))


def fur_material(name, banded):
    """Painted strands: stretched noise breaks every colour edge and ripples the surface."""
    material = bpy.data.materials.new(name)
    tree = material.node_tree
    n, link = tree.nodes, tree.links
    n.clear()

    def node(kind, **values):
        made = n.new("ShaderNode" + kind)
        for key, value in values.items():
            setattr(made, key, value)
        return made

    def attr(key, out="Fac"):
        return node("Attribute", attribute_name=key).outputs[out]

    def math_(op, a, b=0.0, c=0.0):
        made = node("Math", operation=op)
        for i, v in enumerate((a, b, c)):
            if isinstance(v, (int, float)):
                made.inputs[i].default_value = v
            else:
                link.new(v, made.inputs[i])
        return made.outputs[0]

    def strands(scale, detail):
        outs = []
        for key in ("fur", "fur2"):
            t = node("TexNoise")
            link.new(attr(key, "Vector"), t.inputs["Vector"])
            t.inputs["Scale"].default_value, t.inputs["Detail"].default_value = scale, detail
            outs.append(t.outputs[0])
        blend = attr("head")
        return math_("ADD", math_("MULTIPLY", outs[0], math_("SUBTRACT", 1.0, blend)), math_("MULTIPLY", outs[1], blend))

    def mix(factor, a, b):
        made = node("Mix", data_type="RGBA")
        link.new(factor, made.inputs[0]) if not isinstance(factor, float) else setattr(made.inputs[0], "default_value", factor)
        for socket, v in ((made.inputs[6], a), (made.inputs[7], b)):
            if isinstance(v, tuple):
                socket.default_value = (*v, 1)
            else:
                link.new(v, socket)
        return made.outputs[2]

    def edge(value, soft):
        made = node("MapRange", interpolation_type="SMOOTHSTEP")
        link.new(value, made.inputs[0])
        made.inputs[1].default_value, made.inputs[2].default_value = -soft, soft
        return made.outputs[0]
    broad, fine = strands(34, 2), strands(95, 3)
    ragged = math_("ADD", math_("MULTIPLY", math_("SUBTRACT", broad, .5), .11), math_("MULTIPLY", math_("SUBTRACT", fine, .5), .05))
    ragged = math_("MULTIPLY", ragged, math_("SUBTRACT", 1.0, math_("MULTIPLY", attr("head"), .55)))
    tone = edge(math_("SUBTRACT", math_("ADD", math_("MULTIPLY", broad, .5), math_("MULTIPLY", fine, .5)), .5), .14)
    if banded:
        coat = mix(tone, rgb("3b2a24"), rgb("6d5449"))
        pale = mix(tone, rgb("e3bfa2"), rgb("fbe6d0"))
        show = edge(math_("ADD", attr("band"), ragged), .010)
        color = mix(show, pale, coat)
    else:
        coat = mix(tone, rgb("dc7f2a"), rgb("ffb04e"))
        coat = mix(math_("MULTIPLY", edge(math_("ADD", attr("stripe"), math_("MULTIPLY", ragged, .7)), .022), .78), coat, mix(tone, rgb("4f3020"), rgb("7d4f30")))
        pale = mix(tone, rgb("efc49a"), rgb("ffecd2"))
        color = mix(edge(math_("ADD", attr("cream"), ragged), .009), coat, pale)
    color = mix(edge(math_("ADD", attr("pink"), math_("MULTIPLY", ragged, .25)), .010), color, mix(tone, rgb("e58f80"), rgb("f7b6a6")))
    shader, out = node("BsdfPrincipled"), node("OutputMaterial")
    link.new(color, shader.inputs["Base Color"])
    shader.inputs["Roughness"].default_value = .85
    bump = node("Bump")
    bump.inputs["Strength"].default_value, bump.inputs["Distance"].default_value = .55, .012
    link.new(math_("ADD", math_("MULTIPLY", broad, .6), math_("MULTIPLY", fine, .4)), bump.inputs["Height"])
    link.new(bump.outputs[0], shader.inputs["Normal"])
    link.new(shader.outputs[0], out.inputs[0])
    return material


def face(collection):
    """Eyes, nose, mouth and whiskers: vertex colours, no fur."""
    bm = bmesh.new()
    layer = bm.verts.layers.float_color.new("Color")
    tag = bm.verts.layers.int.new("eye")

    def add(verts, color, eye=0):
        for v in verts:
            v[layer] = (*(color(v.co) if callable(color) else color), 1)
            v[tag] = eye

    def ball(at, radii, color, rot=(0, 0, 0), eye=0, detail=3):
        m = Matrix.LocRotScale(Vector((at[0], -at[1], at[2])) * SIZE, Euler([math.radians(a) for a in rot]), Vector(radii) * SIZE)
        add(bmesh.ops.create_icosphere(bm, subdivisions=detail, radius=1, matrix=m)["verts"], color, eye)

    def hair(points, r):
        rings = []
        for i, p in enumerate(points):
            w = r * (1 - .85 * i / (len(points) - 1))
            rings.append([bm.verts.new((Vector((p[0], -p[1], p[2])) + Vector((math.cos(k * 2.1), 0, math.sin(k * 2.1))) * w) * SIZE) for k in range(3)])
        for a, b in zip(rings, rings[1:]):
            for k in range(3):
                bm.faces.new((a[k], a[(k + 1) % 3], b[(k + 1) % 3], b[k]))
        return [v for ring in rings for v in ring]
    for s in (1, -1):
        dark = lambda c, s=s: tuple(lerp(a, b, step(.80, .765, c.z / SIZE)) for a, b in zip(rgb("140b08"), rgb("5a2c16")))
        ball((EYE.x * s, EYE.y, EYE.z), (.039, .033, .043), dark, (0, 0, 32 * s), s)
        ball((EYE.x * s * 1.06, EYE.y + .025, EYE.z + .014), (.0100, .0085, .012), (1, 1, 1), (0, 0, 32 * s), s, 2)
        ball((EYE.x * s * 1.17, EYE.y + .016, EYE.z - .012), (.0045, .004, .0055), (.75, .55, .45), (0, 0, 32 * s), s, 2)
        add(hair([(0, .362, .744), (.008 * s, .360, .722), (.028 * s, .345, .703), (.054 * s, .312, .692), (.070 * s, .284, .696)], .0052), rgb("4a2418"))
        for k in (-1, 0, 1):
            a = Vector((.046 * s, .312, .742 + .012 * k))
            add(hair([a, a + Vector((.085 * s, .035, .016 + .030 * k)), a + Vector((.165 * s, .035, .010 + .058 * k))], .0028), rgb("6b4a38"))
    ball(NOSE, (.021, .016, .017), rgb("e8837a"))
    ball((NOSE.x, NOSE.y + .010, NOSE.z + .007), (.007, .005, .004), rgb("ffd0c4"), detail=2)
    mesh = bpy.data.meshes.new("CH_Hamster_Face")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj = bpy.data.objects.new("CH_Hamster_Face", mesh)
    bpy.data.collections[collection].objects.link(obj)
    uv = mesh.uv_layers.new(name="UVMap")          # no texture, but importers want one
    for loop in mesh.loops:
        p = mesh.vertices[loop.vertex_index].co
        uv.data[loop.index].uv = (p.x + .5 + p.y * .1, p.z + p.y * .1)
    material = bpy.data.materials.new("Face")
    color = material.node_tree.nodes.new("ShaderNodeVertexColor")
    color.layer_name = "Color"
    shader = next(k for k in material.node_tree.nodes if k.type == "BSDF_PRINCIPLED")
    material.node_tree.links.new(color.outputs[0], shader.inputs["Base Color"])
    shader.inputs["Roughness"].default_value = .15
    mesh.materials.append(material)
    return obj


def surface_tufts(low, seed=5):
    """Locks of fur that break the outline as in the drawing. Their UVs sit on
    the root's texel, so each lock wears the colour it grows from."""
    rng = random.Random(seed)
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    source = low.data.uv_layers.active.data
    low.data.calc_loop_triangles()
    count, lean = 0, []
    faces = list(low.data.polygons)
    rng.shuffle(faces)
    roots = []
    for poly in faces:
        c = poly.center / SIZE
        f, z = -c.y, c.z
        side = abs(c.x)
        back = step(.10, -.06, f)
        keep = 0
        if .10 < z < .66:
            keep = max(back, step(.17, .21, side) * step(.16, .05, f))
        elif .66 <= z < .74 and f < .12:
            keep = max(back, step(.12, .16, side))
        elif .74 <= z < .92 and f < -.08:
            keep = .8
        gap = .036
        if keep < .3 or any((poly.center / SIZE - r).length < gap for r in roots):
            continue
        roots.append(poly.center / SIZE)
        n = poly.normal
        down = Vector((0, .22, -1)) if z < .66 else Vector((0, 1, -.55))
        flow = (down - n * down.dot(n)).normalized()
        out = (flow + n * rng.uniform(.30, .55)).normalized()
        side_v = n.cross(flow).normalized()
        length, width = rng.uniform(.052, .085) * SIZE, rng.uniform(.020, .028) * SIZE
        base = poly.center - n * .010 * SIZE - flow * .012
        tip = base + out * length
        mid = base + (flow + n * .75).normalized() * length * .45
        verts = [bm.verts.new(p) for p in (base + side_v * width, base - side_v * width, mid + side_v * width * .7, mid - side_v * width * .7, tip)]
        lean += [n.copy()] * 5
        coords = [source[i].uv for i in poly.loop_indices]
        middle = sum((Vector(q) for q in coords), Vector((0, 0))) / len(coords)
        for tri in ((0, 1, 3), (0, 3, 2), (2, 3, 4)):
            made = bm.faces.new([verts[i] for i in tri])
            made.smooth = True
            for loop, i in zip(made.loops, tri):
                loop[uv].uv = middle + (Vector(coords[i % len(coords)]) - middle) * .8
        count += 1
    bm.verts.ensure_lookup_table()
    mesh = bpy.data.meshes.new("Tufts")
    bm.verts.index_update()
    bm.to_mesh(mesh)
    bm.free()
    print("TUFTS", count)
    mesh.normals_split_custom_set_from_vertices(lean)    # lit like the coat below
    obj = bpy.data.objects.new("CH_Hamster_Tufts", mesh)
    bpy.data.collections["LOW"].objects.link(obj)
    for m in low.data.materials:
        mesh.materials.append(m)
    return obj


def forms():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for name in ("REF", "HIGH", "LOW", "RIG_CTRL", "RIG_DEF", "COLLISION", "SOCKETS", "EXPORT"):
        bpy.context.scene.collection.children.link(bpy.data.collections.new(name))
    parts = {"Body": (TORSO + SKULL, .010, 14, .027, 3), "TailPuff": ([((0, TAIL.y - .02, TAIL.z), (.052, .055, .052))], .006, 4, .018, 1)}
    for s, tag in ((1, "L"), (-1, "R")):
        parts["Arm" + tag] = (arm(s), .0045, 3, .0125, 1)
        parts["Leg" + tag] = (leg(s), .0055, 4, .0145, 1)
    fur, banded = fur_material("Fur", False), fur_material("FurBanded", True)
    banded.use_fake_user = True
    for name, (balls, fine, relax, coarse, soften) in parts.items():
        high = melt("CH_Hamster_" + name, balls, fine, relax, "HIGH")
        low = melt("CH_Hamster_%s_LOD0" % name, balls, coarse, soften, "LOW", high)
        high.name = "CH_Hamster_%s_HIGH" % name
        mark(high)
        high.data.materials.append(fur)
        low.data.materials.append(bpy.data.materials.new("Coat"))
    for s in (1, -1):
        high = ear(s, "HIGH", 16, 48)
        name = high.name
        high.name = name + "_HIGH"
        mark(high)
        high.data.materials.append(fur)
        low = ear(s, "LOW", 4, 16)
        low.name = name + "_LOD0"
        low.data.materials.append(bpy.data.materials.new("Coat"))
    face("LOW")
    lows = [o for o in bpy.data.collections["LOW"].objects if o.name.endswith("LOD0")]
    # One shared 0..1 layout, so the whole coat is one texture.
    bpy.ops.object.select_all(action="DESELECT")
    for o in lows:
        o.select_set(True)
    bpy.context.view_layer.objects.active = lows[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(62), island_margin=.004, scale_to_bounds=False)
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    bpy.ops.uv.pack_islands(margin=.004)
    bpy.ops.object.mode_set(mode="OBJECT")
    for o in lows:
        o.data.uv_layers.active.name = "UVMap"
        o.data.calc_loop_triangles()
        print("LOW", o.name, len(o.data.loop_triangles))
    WORK.mkdir(parents=True, exist_ok=True)
    (WORK / ".gdignore").touch()
    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "master.blend"))
    for o in bpy.data.collections["HIGH"].objects:
        o.data.materials[0] = banded
    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "master_banded.blend"))


if __name__ == "__main__":
    command = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "forms"
    if command == "forms":
        forms()
    else:
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        import hamster_rig
        hamster_rig.finish()
