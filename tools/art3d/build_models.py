"""Builds every park3d model from code (Blender 5.x, headless).

    blender -b --factory-startup -P tools/art3d/build_models.py -- [name ...]

Blender is Z up; the glTF exporter turns +Y (our forward) into Godot's -Z.
One unit is roughly one hamster (8 cm). Colours are vertex colours: the game
applies its own shared material, so no textures ship with these files.
"""
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector, noise

OUT = Path(__file__).resolve().parents[2] / "assets" / "park3d"


def rgb(code):
    values = [int(code[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in values)


def mix(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def step(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def fbm(p, scale=1.0):
    return noise.fractal(Vector(p) * scale, 0.8, 2.1, 3)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def link(mesh, name, parent=None, origin=(0, 0, 0)):
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    if parent is not None:
        obj.parent = parent
        origin = Vector(origin) - Vector(parent["pivot"])
        obj["pivot"] = Vector(origin) + Vector(parent["pivot"])
    else:
        obj["pivot"] = Vector(origin)
    obj.location = origin
    return obj


def paint(mesh, color):
    """color is a tuple or a function (position, normal) -> tuple, in linear RGB."""
    layer = mesh.color_attributes.new("Color", "FLOAT_COLOR", "POINT")
    for i, vertex in enumerate(mesh.vertices):
        c = color(vertex.co, vertex.normal) if callable(color) else color
        layer.data[i].color = (*c, 1.0)
    mesh.color_attributes.active_color = layer


def apply(obj):
    graph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph))
    obj.modifiers.clear()
    obj.data = mesh
    return mesh


def smooth(mesh, on=True):
    for polygon in mesh.polygons:
        polygon.use_smooth = on


def blob(name, balls, color, parent=None, pivot=(0, 0, 0), voxel=0.03, ratio=0.35, relax=6):
    """Ellipsoids (centre, radii, euler degrees) melted into one soft surface."""
    bm = bmesh.new()
    for ball in balls:
        centre, radii = ball[0], ball[1]
        angle = ball[2] if len(ball) > 2 else (0, 0, 0)
        matrix = Matrix.LocRotScale(Vector(centre), Euler([math.radians(a) for a in angle]), Vector(radii))
        bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1, matrix=matrix)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = link(mesh, name)
    remesh = obj.modifiers.new("r", "REMESH")
    remesh.mode, remesh.voxel_size = "VOXEL", voxel
    soft = obj.modifiers.new("s", "SMOOTH")
    soft.factor, soft.iterations = 0.6, relax
    thin = obj.modifiers.new("d", "DECIMATE")
    thin.ratio = ratio
    mesh = apply(obj)
    bpy.data.objects.remove(obj)
    paint(mesh, color)
    smooth(mesh)
    mesh.transform(Matrix.Translation(-Vector(pivot)))
    return link(mesh, name, parent, pivot)


class Kit:
    """Hard-surface parts merged into one mesh with per-part colours."""

    def __init__(self, seed=1):
        self.bm = bmesh.new()
        self.layer = self.bm.verts.layers.float_color.new("Color")
        self.rng = random.Random(seed)

    def _add(self, verts, color, matrix, rough=0.0, tint=0.0):
        shade = 1 + self.rng.uniform(-tint, tint)
        for v in verts:
            v.co = matrix @ v.co
            if rough:
                v.co += noise.noise_vector(v.co * 1.7 + Vector((3.1, 8.2, 1.7))) * rough
            c = color(v.co) if callable(color) else color
            v[self.layer] = (*[min(1, x * shade) for x in c], 1)

    def box(self, at, size, color, rot=(0, 0, 0), bevel=0.04, rough=0.0, tint=0.0, cuts=0):
        part = bmesh.new()
        bmesh.ops.create_cube(part, size=1, matrix=Matrix.Diagonal((*size, 1)))
        if cuts:
            bmesh.ops.subdivide_edges(part, edges=part.edges[:], cuts=cuts, use_grid_fill=True)
        bevel = min(bevel, min(size) * 0.45)
        if bevel > 0:
            sharp = [e for e in part.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > 0.5]
            bmesh.ops.bevel(part, geom=sharp, offset=bevel, segments=2, profile=0.6, affect="EDGES")
        self._merge(part, at, rot, color, rough, tint)

    def tube(self, path, radii, color, sides=10, rough=0.0, tint=0.0, cap=True):
        """A round section swept along path; radii has one value per point."""
        part = bmesh.new()
        rings = []
        points = [Vector(p) for p in path]
        frame = Vector((1, 0.13, 0.07))
        for i, p in enumerate(points):
            d = (points[min(i + 1, len(points) - 1)] - points[max(i - 1, 0)]).normalized()
            u = frame - d * frame.dot(d)
            if u.length < 0.05:
                u = d.orthogonal()
            u.normalize()
            frame = u
            w = d.cross(u)
            rings.append([part.verts.new(p + (u * math.cos(a) + w * math.sin(a)) * radii[i])
                          for a in (k * math.tau / sides for k in range(sides))])
        for a, b in zip(rings, rings[1:]):
            for k in range(sides):
                part.faces.new((a[k], a[(k + 1) % sides], b[(k + 1) % sides], b[k]))
        if cap:
            part.faces.new(list(reversed(rings[0])))
            part.faces.new(rings[-1])
        self._merge(part, (0, 0, 0), (0, 0, 0), color, rough, tint)

    def ball(self, at, size, color, rot=(0, 0, 0), detail=2, rough=0.0, tint=0.0):
        part = bmesh.new()
        bmesh.ops.create_icosphere(part, subdivisions=detail, radius=0.5, matrix=Matrix.Diagonal((*size, 1)))
        self._merge(part, at, rot, color, rough, tint)

    def lathe(self, profile, color, sides=16, at=(0, 0, 0), rot=(0, 0, 0), rough=0.0):
        """profile is [(radius, height)] from bottom to top."""
        part = bmesh.new()
        rings = []
        for r, z in profile:
            if r <= 0.0001:
                rings.append([part.verts.new((0, 0, z))])
            else:
                rings.append([part.verts.new((r * math.cos(k * math.tau / sides), r * math.sin(k * math.tau / sides), z))
                              for k in range(sides)])
        for a, b in zip(rings, rings[1:]):
            for k in range(sides):
                n = (k + 1) % sides
                loop = [a[k % len(a)], a[n % len(a)], b[n % len(b)], b[k % len(b)]]
                unique = list(dict.fromkeys(loop))
                if len(unique) >= 3:
                    part.faces.new(unique)
        self._merge(part, at, rot, color, rough, 0)

    def _merge(self, part, at, rot, color, rough, tint):
        bmesh.ops.recalc_face_normals(part, faces=part.faces[:])
        part.verts.index_update()
        matrix = Matrix.LocRotScale(Vector(at), Euler([math.radians(a) for a in rot]), None)
        verts = [self.bm.verts.new(v.co) for v in part.verts]
        for f in part.faces:
            try:
                self.bm.faces.new([verts[v.index] for v in f.verts])
            except ValueError:
                pass
        part.free()
        self._add(verts, color, matrix, rough, tint)

    def finish(self, name, parent=None, pivot=(0, 0, 0), angle=40):
        mesh = bpy.data.meshes.new(name)
        self.bm.normal_update()
        for f in self.bm.faces:
            f.smooth = True
        for e in self.bm.edges:
            if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(angle):
                e.smooth = False
        self.bm.to_mesh(mesh)
        self.bm.free()
        mesh.color_attributes.active_color_index = 0
        mesh.color_attributes.render_color_index = 0
        mesh.transform(Matrix.Translation(-Vector(pivot)))
        return link(mesh, name, parent, pivot)


def export(name):
    OUT.mkdir(parents=True, exist_ok=True)
    triangles = 0
    for obj in bpy.data.objects:
        if "pivot" in obj:
            del obj["pivot"]
        if obj.type == "MESH":
            obj.data.calc_loop_triangles()
            triangles += len(obj.data.loop_triangles)
    bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), export_format="GLB", export_yup=True,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False,
                              export_materials="NONE", export_animations=False)
    print("MODEL", name, triangles)


# ---------------------------------------------------------------- characters

EYE = rgb("1a100c")
PINK = rgb("eb9c8d")


def critter(name, back, belly, ear="round", tail="stub", size=1.0, snout=1.0, spikes=False, scarf=None, stripe=None, hat=None):
    """Upright rodent with separately pivoted limbs for procedural animation."""
    reset()
    back, belly = rgb(back), rgb(belly)
    dark = mix(back, rgb("3a1c10"), 0.35)

    def fur(p, base):
        return mix(base, mix(base, rgb("5a2c12"), 0.35), 0.5 + 1.1 * fbm(p, 7.0))

    def body_color(p, n):
        front = step(-0.02, 0.10, p.y - 0.07 - 0.35 * abs(p.x) + 0.03 * fbm(p, 9))
        c = mix(fur(p, back), belly, front)
        if stripe and p.y < 0.05:
            c = mix(c, rgb(stripe), step(0.075, 0.04, abs(p.x)))
        return c

    root = bpy.data.objects.new("Rig", None)
    bpy.context.collection.objects.link(root)
    root["pivot"] = Vector((0, 0, 0))
    body = blob("Body", [((0, -0.02, 0.30), (0.255, 0.235, 0.25)), ((0, 0.0, 0.50), (0.20, 0.18, 0.20)),
                         ((0.10, 0.03, 0.22), (0.13, 0.15, 0.14)), ((-0.10, 0.03, 0.22), (0.13, 0.15, 0.14))],
                body_color, root, (0, 0, 0.26), voxel=0.026)

    s = snout

    def head_color(p, n):
        cheek = step(0.0, 0.07, p.y - 0.10 + 0.55 * (0.80 - p.z) - 0.10 + 0.02 * fbm(p, 12))
        brow = step(0.05, 0.02, Vector((abs(p.x) - 0.095, 0, p.z - 0.905)).length * 1.2) * step(0.05, 0.1, p.y)
        c = mix(fur(p, back), belly, max(cheek, brow * 0.8))
        if stripe:
            c = mix(c, rgb(stripe), step(0.045, 0.02, abs(p.x)) * step(0.84, 0.88, p.z))
        return c

    head = blob("Head", [((0, 0.0, 0.78), (0.215, 0.205, 0.185)), ((0.10, 0.08, 0.715), (0.115, 0.115, 0.095)),
                         ((-0.10, 0.08, 0.715), (0.115, 0.115, 0.095)),
                         ((0, 0.10 + 0.08 * s, 0.745), (0.09, 0.115 * s, 0.075))],
                head_color, body, (0, 0, 0.64), voxel=0.024)
    face = Kit()
    for side in (-1, 1):
        face.ball((0.125 * side, 0.150, 0.81), (0.085, 0.06, 0.10), EYE, (0, 0, -28 * side), detail=3)
        face.ball((0.118 * side, 0.186, 0.832), (0.024, 0.018, 0.026), (1, 1, 1))
        for k in (-1, 0, 1):
            start = Vector((0.07 * side, 0.16 + 0.07 * s, 0.735 + 0.012 * k))
            face.tube([start, start + Vector((0.13 * side, 0.02, 0.03 * k)), start + Vector((0.22 * side, -0.02, 0.035 * k - 0.02))],
                      [0.0035, 0.0028, 0.001], rgb("fff4dc"), sides=4)
    face.ball((0, 0.175 + 0.125 * s, 0.765), (0.055, 0.04, 0.04), rgb("d9675f"), detail=2)
    face.finish("Face", head, (0, 0, 0.64))

    for side in (-1, 1):
        tag = "R" if side > 0 else "L"
        pivot = (0.15 * side, -0.02, 0.90)
        if ear == "round":
            balls = [((0.175 * side, -0.02, 0.965), (0.105, 0.035, 0.105), (0, 12 * side, -14 * side))]
        elif ear == "tuft":
            balls = [((0.13 * side, -0.03, 1.0), (0.06, 0.035, 0.12), (0, 14 * side, -10 * side)),
                     ((0.158 * side, -0.035, 1.12), (0.024, 0.02, 0.09), (0, 14 * side, 0))]
        else:
            balls = [((0.165 * side, -0.02, 0.925), (0.065, 0.03, 0.06), (0, 20 * side, -14 * side))]
        blob("Ear" + tag, balls, lambda p, n: mix(dark, PINK, step(0.25, 0.7, n.y)), head, pivot, voxel=0.016, relax=2)

        arm = (0.17 * side, 0.03, 0.55)
        blob("Arm" + tag, [((0.185 * side, 0.05, 0.50), (0.065, 0.07, 0.09)), ((0.165 * side, 0.115, 0.42), (0.048, 0.06, 0.06)),
                           ((0.15 * side, 0.165, 0.385), (0.045, 0.05, 0.038))],
             lambda p, n: mix(fur(p, back), mix(belly, PINK, 0.5), step(0.10, 0.15, p.y)), body, arm, voxel=0.018, relax=4)
        leg = (0.12 * side, 0.0, 0.20)
        blob("Leg" + tag, [((0.135 * side, 0.0, 0.17), (0.095, 0.125, 0.12)), ((0.135 * side, 0.09, 0.045), (0.06, 0.13, 0.042))],
             lambda p, n: mix(fur(p, back), PINK, step(0.10, 0.06, p.z)), body, leg, voxel=0.018, relax=4)

    pivot = (0, -0.20, 0.20)
    if tail == "stub":
        blob("Tail", [((0, -0.25, 0.19), (0.045, 0.06, 0.045))], lambda p, n: PINK, body, pivot, voxel=0.016)
    elif tail == "bushy":
        arc = [(0, -0.26, 0.16, .08), (0, -0.40, 0.20, .13), (0, -0.50, 0.36, .17), (0, -0.52, 0.56, .19),
               (0, -0.50, 0.76, .19), (0, -0.53, 0.94, .16), (0, -0.62, 1.05, .11)]
        blob("Tail", [((x, y, z), (r * .85, r, r * 1.05)) for x, y, z, r in arc],
             lambda p, n: mix(fur(p, back), mix(belly, back, 0.35), step(0.78, 1.05, p.z)), body, pivot, voxel=0.03)
    else:
        kit = Kit()
        kit.tube([(0, -0.20, 0.17), (0, -0.36, 0.10), (0.06, -0.52, 0.10), (0.16, -0.66, 0.17), (0.17, -0.74, 0.30)],
                 [0.032, 0.026, 0.02, 0.014, 0.006], PINK, sides=8)
        kit.finish("Tail", body, pivot)
    if spikes:
        rng = random.Random(4)
        for target, centre, radii, owner, piv in (
                ("Quills", Vector((0, -0.03, 0.40)), (0.24, 0.22, 0.32), body, (0, 0, 0.26)),
                ("Crest", Vector((0, -0.02, 0.80)), (0.20, 0.19, 0.17), head, (0, 0, 0.64))):
            kit = Kit()
            for i in range(230 if target == "Quills" else 110):
                a, z = rng.uniform(math.pi * 1.06, math.pi * 1.94), rng.uniform(-0.75, 0.98)
                r = math.sqrt(1 - z * z)
                d = Vector((r * math.cos(a), r * math.sin(a), z))
                if target == "Crest" and z < -0.1:
                    continue
                p = centre + Vector((d.x * radii[0], d.y * radii[1], d.z * radii[2]))
                tip = p + (d + Vector((0, -0.5, 0.15))).normalized() * rng.uniform(0.09, 0.14)
                kit.tube([p, tip], [0.014, 0.001], lambda c, o=p: mix(rgb("4b3424"), rgb("d9c19a"), (c - o).length * 9), sides=4)
            kit.finish(target, owner, piv)
    if scarf:
        kit = Kit()
        ring = [(0.205 * math.cos(a), 0.19 * math.sin(a) + 0.01, 0.625) for a in (k * math.tau / 16 for k in range(17))]
        kit.tube(ring, [0.042] * 17, rgb(scarf), sides=8, cap=False, rough=0.012)
        kit.box((0.09, 0.215, 0.53), (0.075, 0.025, 0.17), rgb(scarf), (12, 8, 0), bevel=0.01)
        kit.finish("Scarf", body, (0, 0, 0.26))
    if hat == "straw":
        kit = Kit()
        straw = rgb("e6c06c")
        kit.lathe([(0.0, 0.975), (0.27, 0.955), (0.29, 0.945), (0.27, 0.94), (0.0, 0.95)], straw, 20)
        kit.lathe([(0.15, 0.95), (0.15, 1.03), (0.11, 1.075), (0.0, 1.085)], straw, 18)
        kit.lathe([(0.155, 0.965), (0.157, 0.995), (0.152, 0.997)], rgb("c04a3c"), 18)
        kit.finish("Hat", head, (0, 0, 0.64))
    root.scale = (size,) * 3
    export(name)


def characters():
    critter("squirrel", "b8562c", "f4e2c8", ear="tuft", tail="bushy", size=1.12, snout=1.15)
    critter("chipmunk", "b98a52", "f6ead2", ear="small", tail="bushy", size=0.88, stripe="4b2d1c", hat="straw")
    critter("mouse", "9a9088", "efe6da", tail="long", size=0.9, snout=1.35, scarf="c8503e")
    critter("hedgehog", "a98058", "ecd9b8", ear="small", size=1.02, snout=1.45, spikes=True)


# ----------------------------------------------------------------- landscape

BARK, BARK_DARK, MOSS = rgb("8a6242"), rgb("4a3022"), rgb("7d9440")


def tree(name, height, radius, seed, limbs, palette=(BARK, BARK_DARK)):
    """Trunk plus limbs in one climbable mesh. Limb tips are exported as
    empties named Tip*, where the game hangs foliage."""
    reset()
    rng = random.Random(seed)
    sides, rows = 40, 46
    lean = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), 0)) * height * 0.05
    roots = [(k * math.tau / 6 + rng.uniform(-.35, .35), rng.uniform(.7, 1.25)) for k in range(6)]

    def centre(t):
        return lean * math.sin(t * 2.4) + Vector((0, 0, t * height))

    def ring(t, a):
        base = radius * (1 - 0.62 * t ** 1.25)
        flare = math.exp(-t * height / (radius * 0.75))
        bump = sum(w * max(0, math.cos(a - r)) ** 8 for r, w in roots)
        furrow = noise.noise(Vector((math.cos(a) * 5.5, math.sin(a) * 5.5, t * height * 0.16 + seed)))
        return base * (1 + flare * (0.30 + 1.15 * bump) + 0.075 * furrow)

    def color(p):
        a = math.atan2(p.y, p.x)
        ridge = noise.noise(Vector((math.cos(a) * 11, math.sin(a) * 11, p.z * 0.3 + seed)))
        c = mix(palette[1], palette[0], 0.62 + 0.8 * ridge)
        green = step(radius * 2.6, 0.0, p.z) * step(-0.25, 0.35, fbm(p, 0.55))
        return mix(c, MOSS, 0.85 * green)

    kit = Kit(seed)
    bm = kit.bm
    grid = []
    for i in range(rows):
        t = (i / (rows - 1)) ** 1.35
        grid.append([bm.verts.new(centre(t) + Vector((math.cos(a), math.sin(a), 0)) * ring(t, a) - Vector((0, 0, 0.8 * (i == 0))))
                     for a in (k * math.tau / sides for k in range(sides))])
    for a, b in zip(grid, grid[1:]):
        for k in range(sides):
            bm.faces.new((a[k], a[(k + 1) % sides], b[(k + 1) % sides], b[k]))
    bm.faces.new(grid[-1])
    for row in grid:
        for v in row:
            v[kit.layer] = (*color(v.co), 1)
    tips = []
    for index, (t, angle, length, lift) in enumerate(limbs):
        a = math.radians(angle)
        d = Vector((math.cos(a), math.sin(a), 0))
        start = centre(t)
        path, radii = [], []
        thick = radius * (0.40 - 0.16 * t) * (0.65 + length / 22)
        wave = rng.uniform(-1, 1)
        for i in range(11):
            u = i / 10
            side = Vector((-d.y, d.x, 0)) * math.sin(u * 3.2) * wave
            path.append(start + d * length * u + side + Vector((0, 0, lift * (u ** 1.6) - 0.25 * math.sin(u * math.pi))))
            radii.append(max(0.22, thick * (1 - 0.72 * u) * (1.35 if i == 1 else 1)))
        kit.tube(path, radii, color, sides=12, rough=0.05)
        tips.append((path[-1], 1.0))
        tips.append((path[7], 0.8))
        for s in (-1, 1):
            q = path[6]
            e = q + (d * 0.75 + Vector((-d.y, d.x, 0)) * s).normalized() * length * 0.36 + Vector((0, 0, length * 0.13))
            kit.tube([q, (q + e) / 2 + Vector((0, 0, 0.2)), e], [radii[6] * .62, radii[6] * .45, 0.16], color, sides=8)
            tips.append((e, 0.85))
    tips.append((centre(1.0), 1.25))
    kit.finish(name.capitalize())
    for i, (p, s) in enumerate(tips):
        empty = bpy.data.objects.new("Tip%d" % i, None)
        empty.location, empty.scale = p, (s, s, s)
        bpy.context.collection.objects.link(empty)
    export(name)


def trees():
    tree("oak_giant", 34, 3.4, 3, [(.24, 20, 11, 2.0), (.36, 145, 12, 2.4), (.44, 262, 12, 2.2), (.55, 60, 11, 3.0),
                                  (.63, 190, 10, 3.0), (.73, 310, 9, 3.2), (.82, 110, 7, 3.0), (.88, 235, 6, 2.8)])
    tree("oak_a", 23, 1.9, 11, [(.36, 40, 8, 1.8), (.48, 170, 8, 2.2), (.58, 285, 8, 2.2), (.70, 95, 6.5, 2.4), (.80, 220, 5.5, 2.4), (.88, 340, 4.5, 2.2)])
    tree("oak_b", 19, 1.55, 23, [(.40, 100, 7, 1.6), (.52, 230, 7, 2.0), (.64, 350, 6, 2.0), (.78, 160, 5, 2.2), (.86, 280, 4, 2.0)])
    tree("birch", 24, 1.05, 31, [(.45, 15, 5, 2.4), (.55, 140, 5, 2.4), (.66, 255, 4.6, 2.4), (.76, 60, 4, 2.4), (.85, 190, 3.4, 2.2)],
         (rgb("e9e2d2"), rgb("8d8274")))


def rocks_and_plants():
    for index, (seed, scale) in enumerate([(2, (2.6, 2.1, 1.7)), (7, (1.5, 1.8, 1.0)), (13, (3.6, 2.8, 2.8))]):
        reset()
        kit = Kit(seed)
        offset = Vector((seed * 3.3, seed, 0))

        def stone(p):
            c = mix(rgb("6f6f6c"), rgb("b3ada0"), 0.5 + 0.9 * fbm(p, 1.1))
            return mix(c, MOSS, 0.8 * step(0.25, 0.8, p.z / scale[2] + 0.5 * fbm(p, 0.9)))
        kit.ball((0, 0, 0), scale, stone, detail=4)
        for v in kit.bm.verts:
            p = v.co + offset
            cell = noise.cell_vector(p * 1.1)
            v.co *= 1 + 0.32 * fbm(p, 0.75) + 0.06 * cell.x
            v.co.z = max(v.co.z, -scale[2] * 0.25)
        kit.finish("Rock", angle=32)
        export("rock_%d" % index)

    reset()
    kit = Kit(5)
    for x, y, h, r in ((0, 0, 1.5, .8), (.95, .3, .9, .5), (-.6, .7, .65, .38)):
        kit.lathe([(.13 * r * 2, -.1), (.10 * r * 2, h * .5), (.12 * r * 2, h * .92), (0.01, h)], rgb("f1e6cd"), 12, (x, y, 0))
        kit.lathe([(.02, h * .86), (r * .8, h * .82), (r, h * .84), (r * .96, h * .95), (r * .62, h * 1.17), (0, h * 1.26)],
                  lambda p, zz=h: mix(rgb("e9dcbf"), rgb("c8402f"), step(zz * .83, zz * .87, p.z)), 20, (x, y, 0))
        for k in range(9):
            a, u = k * 2.4, .25 + .6 * ((k * .37) % 1)
            z = h * (1.24 - .32 * u * u)
            kit.ball((x + math.cos(a) * r * u, y + math.sin(a) * r * u, z), (.15 * r, .15 * r, .06), rgb("fff3da"), detail=1)
    kit.finish("Mushroom")
    export("mushroom")

    # Gather nodes -----------------------------------------------------------
    def leaf(kit, base, direction, length, width, color):
        d = Vector(direction).normalized()
        side = d.cross(Vector((0, 0, 1))).normalized() * width / 2
        b = Vector(base)
        mid, tip = b + d * length * .5 + Vector((0, 0, length * .10)), b + d * length - Vector((0, 0, length * .12))
        v = [kit.bm.verts.new(p) for p in (b, mid + side, tip, mid - side, mid - Vector((0, 0, length * .06)))]
        for f in ((0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4)):
            kit.bm.faces.new([v[i] for i in f])
        for i, vert in enumerate(v):
            vert[kit.layer] = (*mix(color, rgb("d7e07a"), .35 if i in (1, 3) else 0), 1)

    reset()
    kit = Kit(8)
    rng = random.Random(8)
    for k in range(150):
        a, z = rng.uniform(0, math.tau), rng.uniform(.05, 1)
        r = 1.15 * math.sqrt(max(0, 1 - (z * .9) ** 2))
        p = Vector((math.cos(a) * r, math.sin(a) * r, .2 + z * 1.15))
        leaf(kit, p * .82, (math.cos(a), math.sin(a), .35), rng.uniform(.42, .65), .36,
             mix(rgb("3f7a35"), rgb("6fa345"), rng.random()))
    for k in range(5):
        a = k * 1.26
        kit.tube([(0, 0, -.1), (math.cos(a) * .4, math.sin(a) * .4, .6), (math.cos(a) * .8, math.sin(a) * .8, 1.1)], [.07, .05, .02], BARK, 6)
    kit.finish("Leaves", angle=180)
    kit = Kit(9)
    for k in range(16):
        a, z = k * 2.4, .25 + .8 * ((k * .618) % 1)
        r = 1.32 * math.sqrt(max(0, 1 - (z * .72) ** 2))
        c = Vector((math.cos(a) * r, math.sin(a) * r, .2 + z))
        for j in range(7):
            kit.ball(c + Vector((math.cos(j) * .07, math.sin(j * 1.9) * .07, math.sin(j) * .07)), (.13,) * 3, rgb("c22d4a"), detail=1, tint=.2)
    kit.finish("Harvest")
    export("node_berry")

    reset()
    kit = Kit(3)
    for k, (x, y, r, ln) in enumerate([(0, 0, 14, 2.4), (.35, .3, 62, 1.9), (-.4, .15, -38, 2.1), (.1, -.35, 100, 1.6), (0, .1, -8, 1.9)]):
        a = math.radians(r)
        d = Vector((math.cos(a), math.sin(a), 0)) * ln / 2
        z = .12 + .09 * k
        o = Vector((x, y, z))
        kit.tube([o - d, o + Vector((0, 0, .06)), o + d + Vector((0, 0, .05))], [.085, .10, .06], BARK, 7, rough=.04, tint=.2)
        kit.tube([o + d * .3, o + d * .5 + Vector((-d.y, d.x, .4)) * .3], [.05, .02], BARK, 5)
    kit.finish("Harvest")
    export("node_twig")

    reset()
    kit = Kit(4)
    for k in range(9):
        a = k * 2.4
        r = .18 * math.sqrt(k) * 1.25
        kit.ball((math.cos(a) * r, math.sin(a) * r, .13 + (.22 if k < 3 else 0)), (.42, .34, .28), rgb("a9b0b4"), (0, 0, k * 50), rough=.05, tint=.25)
    kit.finish("Harvest")
    export("node_pebble")

    reset()
    kit = Kit(6)
    rng = random.Random(6)
    for k in range(60):
        a, r = rng.uniform(0, math.tau), math.sqrt(rng.random()) * 1.0
        kit.ball((math.cos(a) * r, math.sin(a) * r, .10 * (1.2 - r)), (.42, .42, .34 * (1.35 - r * .7)), mix(rgb("5d8a33"), rgb("a7c653"), rng.random()), detail=1)
    kit.finish("Harvest", angle=90)
    export("node_moss")

    reset()
    kit = Kit(12)
    metal = lambda p: mix(rgb("9b5430"), rgb("8d949a"), .5 + 1.3 * fbm(p, 2.2))
    kit.lathe([(.55, 0), (.55, .16), (.42, .20), (.42, .26), (.2, .26), (.2, .0)], metal, 6, (0, 0, .02))
    kit.tube([(-.7, .5, .12), (.5, .9, .14)], [.12, .12], metal, 8)
    kit.lathe([(.26, 0), (.26, .16), (0, .18)], metal, 6, (.5, .9, .14), (0, 80, 18))
    spring = [(.75 + .16 * math.cos(t * 1.2), -.4 + .16 * math.sin(t * 1.2), .18 + t * .028) for t in range(28)]
    kit.tube(spring, [.035] * 28, metal, 5)
    kit.finish("Harvest")
    export("node_scrap")

    reset()
    kit = Kit(14)
    kit.lathe([(0, 0), (.07, .035), (.19, .15), (.215, .30), (.19, .42)], rgb("e9a93a"), 16)
    kit.lathe([(.19, .40), (.25, .41), (.255, .47), (.17, .57), (.05, .61), (0, .61)],
              lambda p: mix(rgb("a86a24"), rgb("7c4617"), .5 + fbm(p, 9)), 16)
    kit.tube([(0, 0, .60), (.03, 0, .68), (.07, 0, .74)], [.03, .025, .03], rgb("6f3f18"), 6)
    kit.finish("Acorn")
    export("acorn")

    reset()
    kit = Kit(21)
    kit.lathe([(1.75, 0), (1.55, .5), (1.45, 1.35), (1.32, 1.5), (0, 1.52)],
              lambda p: mix(rgb("d9b27c"), rgb("b07f4c"), .5 + .5 * math.sin(math.hypot(p.x, p.y) * 13)) if p.z > 1.44 and math.hypot(p.x, p.y) < 1.36
              else mix(BARK_DARK, BARK, .6 + fbm(p, 1.6)), 28, rough=.10)
    kit.finish("Stump")
    export("stump")

    reset()
    kit = Kit(22)   # hollow log to run through
    bark = lambda p: mix(mix(BARK_DARK, BARK, .6 + fbm(p, 1.2)), MOSS, .9 * step(.7, 1.4, p.z - 1.5 + .5 * fbm(p, .8))) \
        if math.hypot(p.y, p.z - 1.5) > 1.42 else rgb("b98a5a")
    rows = [-5.5 + i for i in range(12)]
    shell = [(1.28, z) for z in reversed(rows)] + [(1.62 + .05 * math.sin(z * 1.7), z) for z in rows] + [(1.28, rows[-1])]
    kit.lathe(shell, bark, 28, (0, 0, 1.5), (0, 90, 0), rough=.09)
    kit.finish("Log")
    export("log")


# --------------------------------------------------------------- human things

def furniture():
    wood = lambda p: mix(rgb("9c6233"), rgb("c98a4e"), .5 + .9 * noise.noise(Vector((p.x * .35, p.y * 3, p.z * 3))))
    iron = rgb("33423f")
    reset()
    kit = Kit(1)
    for i in range(4):
        kit.box((0, -1.5 + i * 1.05, 5.5), (17, .9, .34), wood, bevel=.08, tint=.12, cuts=3)
    for i in range(3):
        kit.box((0, -2.35 - i * .22, 6.9 + i * 1.15), (17, .32, .95), wood, (-11, 0, 0), bevel=.08, tint=.12, cuts=3)
    for x in (-6.6, 6.6):
        kit.tube([(x, 2.0, -.3), (x, 1.6, 2.6), (x, 1.9, 5.2)], [.30, .24, .28], iron, 10)
        kit.tube([(x, -2.4, -.3), (x, -1.7, 2.6), (x, -2.0, 5.2), (x, -2.65, 7.4), (x, -3.15, 9.9)], [.30, .24, .28, .24, .18], iron, 10)
        kit.box((x, 0, 5.15), (.5, 4.4, .34), iron, bevel=.08)
        kit.tube([(x, -2.5, 7.6), (x, -.4, 7.9), (x, 1.9, 7.5), (x, 1.9, 5.3)], [.2, .2, .2, .2], iron, 8)
    kit.finish("Bench")
    export("bench")

    reset()
    kit = Kit(2)
    for i in range(6):
        kit.box((0, -3.4 + i * 1.36, 8.6), (18, 1.24, .4), wood, bevel=.08, tint=.12, cuts=3)
    for side in (-1, 1):
        for i in range(2):
            kit.box((0, side * (6.4 + i * 1.3), 5.0), (18, 1.2, .4), wood, bevel=.08, tint=.12, cuts=3)
    for x in (-6, 6):
        kit.box((x, 0, 4.7), (.5, 15.5, .8), wood, bevel=.08)
        kit.box((x, 0, 8.05), (.5, 7.4, .7), wood, bevel=.08)
        for side in (-1, 1):
            kit.box((x, side * 3.7, 4.05), (.55, .9, 9.3), wood, (side * 24, 0, 0), bevel=.08)
    kit.finish("Table")
    export("picnic_table")

    reset()
    kit = Kit(3)
    kit.lathe([(1.3, -.3), (1.3, .5), (.9, .9), (.62, 1.8), (.42, 2.6), (.34, 14), (.36, 21), (.75, 21.4), (.75, 21.8), (.3, 22)], iron, 16)
    kit.lathe([(1.0, 22), (1.5, 24.6), (1.5, 24.8), (1.9, 24.9), (.9, 26), (.2, 26.4), (0, 26.9)], iron, 16)
    kit.finish("Post")
    kit = Kit(3)
    kit.lathe([(.98, 22.1), (1.52, 24.6), (0, 24.7)], rgb("ffe9b0"), 16)
    kit.finish("Glass")
    export("lamp_post")

    reset()
    kit = Kit(4)
    green = lambda p: mix(rgb("2f6b52"), rgb("3f8465"), .5 + fbm(p, .7))
    for k in range(22):
        a = k * math.tau / 22
        kit.box((2.7 * math.cos(a), 2.7 * math.sin(a), 4.2), (.2, .55, 7.4), green, (0, 0, math.degrees(a)), bevel=.05)
    for z in (.7, 4.2, 7.8):
        kit.lathe([(2.62, z), (2.9, z), (2.9, z + .4), (2.62, z + .4), (2.62, z)], green, 28)
    kit.lathe([(0, .4), (2.5, .4), (2.5, 7.6), (2.42, 7.6), (2.42, .6), (0, .6)], rgb("4a5250"), 28)
    kit.finish("Bin")
    export("trash_bin")

    reset()
    kit = Kit(5)
    straw = lambda p: mix(rgb("b57b3f"), rgb("e0b06c"), .5 + .5 * math.sin(p.z * 9) * math.sin((p.x + p.y) * 7))
    kit.box((0, 0, 1.5), (5.4, 3.6, 3.0), straw, bevel=.25, cuts=9)
    kit.box((0, 0, 3.12), (5.8, 4.0, .35), straw, bevel=.12, cuts=6)
    kit.tube([(math.cos(a) * 2.5, 0, 3.0 + math.sin(a) * 2.6) for a in (k * math.pi / 14 for k in range(15))], [.17] * 15, rgb("a56a33"), 8)
    kit.box((1.2, 1.95, 2.3), (2.3, .12, 1.7), lambda p: mix(rgb("d64a3c"), rgb("fff2e0"), float((int(p.x * 2.5 + 40) + int(p.z * 2.5 + 40)) % 2)), (6, 0, 8), bevel=.02, cuts=8)
    kit.finish("Basket")
    export("picnic_basket")

    reset()   # the wrecked travel cage where the story starts
    kit = Kit(6)
    blue, wire = rgb("3f8fa8"), rgb("c9ccc6")
    kit.box((0, 0, .45), (8.4, 6, .9), blue, bevel=.28)
    kit.box((0, 0, .92), (7.7, 5.3, .16), lambda p: mix(rgb("d8b274"), rgb("f0d9a4"), .5 + 1.4 * fbm(p, 1.8)), bevel=.02, cuts=7, rough=.12)
    for k in range(17):
        x = -4 + k * .5
        if not 3 < k < 9:
            kit.tube([(x, 2.8, .8), (x, 2.8, 5.0)], [.05, .05], wire, 6)
        kit.tube([(x, -2.8, .8), (x, -2.8, 5.0), (x + .1, 0, 5.7), (x, 2.8, 5.0)], [.05] * 4, wire, 6)
    for k in range(11):
        y = -2.5 + k * .5
        for x in (-4, 4):
            kit.tube([(x, y, .8), (x, y, 5.0 + .65 * (1 - abs(y) / 2.8))], [.05, .05], wire, 6)
    for z in (2.4, 5.0):
        kit.tube([(-4, -2.8, z), (4, -2.8, z), (4, 2.8, z)], [.07] * 3, wire, 6)
        kit.tube([(-4, -2.8, z), (-4, 2.8, z)], [.07] * 2, wire, 6)
    kit.tube([(-4, 2.8, 5), (4, 2.8, 5)], [.07] * 2, wire, 6)
    kit.box((-1.7, 4.6, 1.0), (2.5, .1, 3.7), blue, (68, 6, 14), bevel=.03)
    ring = [(1.5 * math.cos(k * math.tau / 24), 0, 1.75 + 1.5 * math.sin(k * math.tau / 24)) for k in range(25)]
    for y in (-2.1, -1.2):
        kit.tube([(p[0] + 2.1, y, p[2] + .9) for p in ring], [.08] * 25, rgb("ef8f4c"), 6)
    for k in range(24):
        kit.box((ring[k][0] + 2.1, -1.65, ring[k][2] + .9), (.12, .9, .12), rgb("ef8f4c"), bevel=.02)
    kit.finish("Cage")
    export("cage")

    reset()
    kit = Kit(7)
    kit.lathe([(.85, 0), (1.05, .18), (1.05, 3.5), (.82, 3.85), (.82, 3.95), (.74, 3.95), (.70, 3.8), (0, 3.8)],
              lambda p: rgb("c9ced0") if p.z < .2 or p.z > 3.55 else (rgb("f4ead6") if 1.3 < p.z + .35 * math.sin(math.atan2(p.y, p.x) * 2) < 2.0 else rgb("d8622f")),
              28)
    kit.finish("Can")
    export("soda_can")

    reset()
    kit = Kit(8)
    kit.ball((0, 0, 2.6), (5.2, 5.2, 5.2), lambda p: rgb("33383c") if noise.cell(Vector((p.x, p.y, p.z - 2.6)).normalized() * 1.9 + Vector((9, 9, 9))) > .45 else rgb("f2eee4"), detail=5)
    kit.finish("Ball")
    export("football")

    reset()   # one section of the stone wall around the park
    kit = Kit(9)
    rng = random.Random(9)
    for row in range(4):
        x = -10 + (row % 2) * 1.1
        while x < 10:
            w = min(rng.uniform(2.0, 3.6), 10 - x)
            if w < .8:
                break
            kit.box((x + w / 2, 0, .9 + row * 1.75), (w - .12, 2.2, 1.65), lambda p: mix(mix(rgb("81796b"), rgb("b8ac94"), .5 + .9 * fbm(p, .8)), MOSS, .6 * step(.1, .5, fbm(p, .5))), bevel=.2, tint=.14, rough=.1)
            x += w
    kit.box((0, 0, 7.75), (20.1, 3.0, .7), rgb("9d9583"), bevel=.16)
    kit.finish("Wall")
    export("park_wall")


# ------------------------------------------------------------- building parts

def building():
    plank = lambda p: mix(rgb("b67b43"), rgb("dba566"), .5 + 1.0 * noise.noise(Vector((p.x * 2.2, p.y * 2.2, p.z * 2.2))))
    rope = rgb("8a9a4a")

    def piece(name, build):
        reset()
        kit = Kit(17)
        build(kit)
        kit.finish("Piece")
        export("build_" + name)

    def post(kit, x, y, top, r=.12, bottom=0.0):
        kit.tube([(x, y, bottom), (x + .02, y, top * .5), (x, y, top)], [r, r * .92, r], BARK, 8, rough=.03)

    def floor(kit):
        for i in range(6):
            kit.box((0, -1.67 + i * .667, -.09), (3.98, .62, .17), plank, bevel=.05, tint=.16, cuts=2)
        for y in (-1.3, 1.3):
            kit.tube([(-2, y, -.28), (2, y, -.28)], [.12, .12], BARK, 8)

    def wall(kit):
        for i in range(7):
            kit.box((-1.71 + i * .57, 0, 1.45), (.53, .15, 2.86), plank, bevel=.05, tint=.16, cuts=2)
        for z in (.55, 2.4):
            kit.tube([(-2, .13, z), (2, .13, z)], [.09, .09], BARK, 8)
        post(kit, -2, 0, 3); post(kit, 2, 0, 3)

    def window(kit):
        for i in range(7):
            x = -1.71 + i * .57
            if 1 < i < 5:
                kit.box((x, 0, .5), (.53, .15, .98), plank, bevel=.05, tint=.16)
                kit.box((x, 0, 2.62), (.53, .15, .62), plank, bevel=.05, tint=.16)
            else:
                kit.box((x, 0, 1.45), (.53, .15, 2.86), plank, bevel=.05, tint=.16)
        kit.tube([(-.88, 0, 1.0), (.88, 0, 1.0), (.88, 0, 2.3), (-.88, 0, 2.3), (-.88, 0, 1.0)], [.08] * 5, BARK, 8)
        kit.tube([(0, 0, 1.0), (0, 0, 2.3)], [.045, .045], BARK, 6)
        kit.tube([(-.88, 0, 1.65), (.88, 0, 1.65)], [.045, .045], BARK, 6)
        post(kit, -2, 0, 3); post(kit, 2, 0, 3)

    def door(kit):
        for x in (-1.71, -1.14, 1.14, 1.71):
            kit.box((x, 0, 1.45), (.53, .15, 2.86), plank, bevel=.05, tint=.16)
        kit.box((0, 0, 2.62), (1.7, .15, .62), plank, bevel=.05)
        kit.tube([(-.86, 0, 0), (-.86, 0, 1.7), (-.5, 0, 2.2), (0, 0, 2.36), (.5, 0, 2.2), (.86, 0, 1.7), (.86, 0, 0)], [.09] * 7, BARK, 8)
        post(kit, -2, 0, 3); post(kit, 2, 0, 3)

    def ramp(kit):
        length = math.hypot(4, 3)
        slope = math.degrees(math.atan2(3, 4))
        for i in range(9):
            u = (i + .5) / 9
            kit.box((0, -2 + 4 * u, 3 * u - .08), (2.6, length / 9 - .05, .13), plank, (slope, 0, 0), bevel=.04, tint=.16)
        for x in (-1.15, 1.15):
            kit.tube([(x, -2, -.2), (x, 2, 2.8)], [.11, .11], BARK, 8)

    def roof(kit):
        rng = random.Random(3)
        for row in range(5):
            for i in range(7):
                y, u = row, row / 4.4
                color = mix(rgb("5f8f3a"), rgb("c9a03c"), rng.random() * .75)
                kit.box((-1.8 + i * .6 + .15 * (row % 2), -2.05 + 4.0 * u + .28, .12 + 2.0 * u + .10), (.72, 1.15, .06), color, (27 + rng.uniform(-3, 3), rng.uniform(-5, 5), rng.uniform(-6, 6)), bevel=.025)
        for x in (-1.9, 0, 1.9):
            kit.tube([(x, -2.15, -.02), (x, 2, 2.05)], [.09, .09], BARK, 8)

    def fence(kit):
        for i in range(5):
            post(kit, -1.9 + i * .95, 0, 1.15 + .08 * (i % 2), .085)
        for z in (.4, .9):
            kit.tube([(-2, .05, z), (0, .08, z + .04), (2, .05, z)], [.055] * 3, BARK, 7)
            for i in range(5):
                kit.ball((-1.9 + i * .95, .04, z), (.24, .24, .16), rope, detail=1)

    def lantern(kit):
        post(kit, 0, 0, 2.1, .08)
        kit.tube([(0, 0, 2.05), (0, .3, 2.25), (0, .55, 2.15)], [.06, .05, .04], BARK, 7)
        kit.ball((0, .55, 1.75), (.5, .5, .6), rgb("ffd66e"), detail=3)
        kit.lathe([(.27, 1.95), (.16, 2.08), (0, 2.12)], rgb("5f8f3a"), 10, (0, .55, 0))

    def bed(kit):
        kit.lathe([(1.0, 0), (1.15, .25), (1.05, .5), (.8, .42), (.7, .22), (0, .2)], lambda p: mix(BARK, rgb("d9b27c"), .5 + .5 * math.sin(math.atan2(p.y, p.x) * 14 + p.z * 16)), 30, rough=.05)
        kit.ball((0, 0, .28), (1.6, 1.6, .5), MOSS, detail=3, rough=.08)
        kit.ball((0, -.45, .52), (.95, .5, .28), rgb("f4e4c6"), detail=3)
        kit.box((0, .3, .55), (1.25, .85, .1), rgb("c8503e"), bevel=.04)

    for key, build in dict(floor=floor, wall=wall, window=window, door=door, ramp=ramp, roof=roof, fence=fence, lantern=lantern, bed=bed).items():
        piece(key, build)


def gear():
    reset()
    kit = Kit(1)
    kit.tube([(0, 0, -.28), (.01, 0, .1), (0, 0, .42)], [.028, .024, .03], BARK, 7)
    kit.box((0, .10, .36), (.05, .24, .19), rgb("9aa3a8"), (0, 0, 0), bevel=.022, rough=.012)
    kit.tube([(0, 0, .30), (0, 0, .42)], [.042, .042], MOSS, 8)
    kit.finish("Axe")
    export("tool_axe")
    reset()
    kit = Kit(2)
    kit.tube([(0, 0, -.28), (.01, 0, .1), (0, 0, .42)], [.028, .024, .03], BARK, 7)
    kit.tube([(0, -.24, .30), (0, -.1, .38), (0, .1, .38), (0, .26, .28)], [.008, .035, .035, .006], rgb("a56b43"), 7)
    kit.finish("Pick")
    export("tool_pick")
    reset()
    kit = Kit(4)   # weapons: the grip is the origin, the point is up
    kit.tube([(0, 0, -.13), (.008, 0, .10), (-.006, 0, .42), (.004, 0, .66)], [.030, .028, .026, .010], lambda p: mix(BARK, rgb("d9b27c"), step(.40, .62, p.z)), 7)
    kit.tube([(-.13, 0, .10), (0, .01, .085), (.13, 0, .11)], [.016, .024, .016], BARK_DARK, 6)
    kit.tube([(0, 0, .30), (.05, 0, .36)], [.014, .006], BARK, 5)
    kit.box((.075, 0, .395), (.075, .012, .045), rgb("7fb04a"), (0, -40, 0), bevel=.005)
    kit.tube([(0, 0, -.11), (0, 0, .05)], [.034, .034], rgb("c9a46a"), 8)
    kit.finish("Sword")
    export("weapon_sword")
    reset()
    kit = Kit(5)
    kit.tube([(0, 0, -.55), (.012, 0, .1), (0, 0, .72)], [.022, .024, .020], BARK, 7)
    kit.lathe([(0, .70), (.085, .80), (.05, .95), (0, 1.12)], lambda p: mix(rgb("d3dce0"), rgb("84939b"), step(.0, .05, abs(p.x))), 4)
    kit.tube([(0, 0, .66), (0, 0, .76)], [.036, .034], rgb("c04a3c"), 8)
    kit.finish("Spear")
    export("weapon_spear")
    reset()
    kit = Kit(6)
    kit.tube([(0, 0, -.13), (0, 0, .07)], [.026, .026], BARK, 7)
    for x in (-1, 1):
        kit.tube([(0, 0, .05), (.07 * x, 0, .13), (.095 * x, 0, .26)], [.026, .022, .017], BARK, 7)
        kit.tube([(.092 * x, 0, .235), (.05 * x, -.07, .22), (0, -.10, .215)], [.008, .007, .007], rgb("d8b36a"), 5)
    kit.box((0, -.10, .215), (.07, .018, .05), rgb("6d4630"), bevel=.006)
    kit.finish("Sling")
    export("weapon_sling")
    reset()
    kit = Kit(7)
    kit.ball((0, 0, 0), (.15, .15, .13), rgb("a7a9a6"), rough=.03)
    kit.finish("Pebble")
    export("shot_pebble")
    reset()
    kit = Kit(8)
    silk = rgb("eef3f2")
    kit.ball((0, 0, 0), (.20, .20, .20), silk, rough=.03)
    for i in range(9):
        a = i * 2.4
        d = Vector((math.cos(a), math.sin(a), math.sin(i * 1.7))).normalized()
        kit.tube([d * .08, d * .24], [.012, .003], silk, 4)
    kit.finish("Web")
    export("shot_web")
    reset()
    kit = Kit(3)   # leaf glider held overhead
    nx, ny = 13, 17
    grid = []
    for j in range(ny):
        v = j / (ny - 1) * 2 - 1
        half = .86 * (1 - abs(v) ** 2.3) ** .75 + .015
        row = []
        for i in range(nx):
            u = i / (nx - 1) * 2 - 1
            p = Vector((u * half, v * .82, .30 - .30 * u * u * half - .12 * v * v))
            vert = kit.bm.verts.new(p)
            vein = max(step(.07, .02, abs(u * half)), step(.16, .03, abs(((abs(u * half) * 1.1 - v * .82) * 4.2) % 1 - .5)) * .5)
            vert[kit.layer] = (*mix(mix(rgb("4f8f34"), rgb("86b84a"), abs(u)), rgb("d6e58c"), vein), 1)
            row.append(vert)
        grid.append(row)
    for a, b in zip(grid, grid[1:]):
        for i in range(nx - 1):
            kit.bm.faces.new((a[i], a[i + 1], b[i + 1], b[i]))
    for x in (-.17, .17):
        kit.tube([(x, .1, .27), (x * 1.0, .12, -.02)], [.012, .012], BARK, 6)
    kit.finish("Glider", angle=180)
    export("glider")


SETS = dict(characters=characters, trees=trees, nature=rocks_and_plants, furniture=furniture, building=building, gear=gear)
if __name__ == "__main__":
    wanted = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for key in wanted or SETS:
        SETS[key]()
