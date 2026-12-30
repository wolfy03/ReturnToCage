"""Builds the park's enemies after the 2D sprites (Blender 5.x, headless).

    blender -b --factory-startup -P tools/art3d/build_foes.py -- [name ...]

Same conventions as build_models.py. Joints are separate objects named for
ParkFoeRig: Body, Head, Leg0.., Wing, Seg.
"""
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_models import EYE, PINK, Kit, blob, critter, export, fbm, mix, reset, rgb, step


def start():
    reset()
    root = bpy.data.objects.new("Rig", None)
    bpy.context.collection.objects.link(root)
    root["pivot"] = Vector((0, 0, 0))
    return root


def glare(face, at, size, iris, angle, side):
    """An angry eye: glowing iris, slit, and a heavy brow."""
    x, y, z = at
    face.ball((x * side, y, z), size, iris, (0, 0, angle * side), detail=3)
    face.ball((x * side * 1.02, y + size[1] * .34, z), (size[0] * .42, size[1] * .5, size[2] * .62), EYE, (0, 0, angle * side), detail=2)


def rat():
    critter("foe_sewer_rat", "6a4a3c", "c79f7f", tail="long", size=1.12, snout=1.7, scarf="b5342b")


def beetle():
    root = start()
    shell, deep = rgb("8a3d6e"), rgb("3d1a38")

    def back(p, n):
        seam = step(.022, .006, abs(p.x)) * step(.12, .02, p.y)
        ridge = .5 + .5 * math.sin(abs(p.x) * 60)
        return mix(mix(shell, rgb("c877a4"), step(.4, 1, n.z) * .55 * ridge), deep, max(seam, step(.30, .16, p.z)))
    body = blob("Body", [((0, -.12, .36), (.34, .46, .25)), ((0, .25, .34), (.26, .20, .19))], back, root, (0, 0, .30), voxel=.03, ratio=.5)
    head = blob("Head", [((0, .47, .30), (.17, .15, .13))], lambda p, n: mix(deep, shell, step(.3, .9, n.z)), body, (0, .38, .30), voxel=.02)
    face = Kit(1)
    for s in (-1, 1):
        glare(face, (.11, .54, .34), (.08, .07, .08), rgb("f3b63a"), -35, s)
        face.tube([(.07 * s, .56, .25), (.15 * s, .72, .25), (.10 * s, .86, .27), (.02 * s, .92, .28)], [.038, .034, .022, .005], rgb("d9a26a"), 7)
        face.tube([(.08 * s, .52, .41), (.17 * s, .66, .56), (.28 * s, .74, .60)], [.014, .010, .006], deep, 5)
    face.finish("Face", head, (0, .38, .30))
    i = 0
    for y in (.22, -.05, -.34):
        for s in (-1, 1):
            kit = Kit(i)
            splay = (y + .05) * .7
            kit.tube([(.20 * s, y, .26), (.42 * s, y + splay * .6, .36), (.56 * s, y + splay, .05), (.62 * s, y + splay * 1.3, .012)], [.042, .036, .022, .010], lambda p: mix(rgb("c48a5a"), deep, step(.1, .3, p.z)), 7)
            kit.finish("Leg%d" % i, body, (.22 * s, y, .28))
            i += 1
    export("foe_sewer_beetle")


def frog():
    root = start()
    green, dark, pale = rgb("7f9a3a"), rgb("39491c"), rgb("e0d79a")

    def skin(p, n):
        spot = step(.10, .20, fbm(p + Vector((3, 1, 0)), 4.2)) * step(-.1, .3, n.z)
        c = mix(mix(green, rgb("a9bf52"), step(.2, .9, n.z)), dark, spot * .85)
        return mix(c, pale, step(.30, .20, p.z) * step(-.35, .1, p.y))
    body = blob("Body", [((0, -.12, .34), (.33, .38, .26)), ((0, .12, .36), (.30, .28, .22))], skin, root, (0, -.10, .22), voxel=.03, ratio=.45)
    head = blob("Head", [((0, .34, .44), (.29, .26, .17)), ((.15, .33, .59), (.105, .105, .095)), ((-.15, .33, .59), (.105, .105, .095))], skin, body, (0, .20, .40), voxel=.024, ratio=.5)
    face = Kit(1)
    for s in (-1, 1):
        glare(face, (.19, .385, .61), (.13, .13, .13), rgb("e8b84a"), -38, s)
        face.ball((.055 * s, .585, .48), (.022, .02, .016), dark, detail=1)
    face.tube([(math.sin(a) * .285, .335 + math.cos(a) * .262, .405 + .03 * abs(math.sin(a)) ** 2) for a in (k * .19 - 1.33 for k in range(15))], [.011] * 15, dark, 5)
    face.finish("Face", head, (0, .20, .40))
    for i, s in enumerate((-1, 1)):
        blob("Arm%s" % "LR"[i], [((.27 * s, .14, .26), (.085, .09, .14)), ((.31 * s, .20, .12), (.052, .06, .11)), ((.33 * s, .28, .035), (.10, .11, .03))], skin, body, (.25 * s, .12, .32), voxel=.018)
        blob("Leg%s" % "LR"[i], [((.31 * s, -.22, .24), (.14, .25, .17)), ((.37 * s, -.36, .11), (.085, .16, .075)), ((.40 * s, -.12, .04), (.11, .22, .035))], skin, body, (.26 * s, -.32, .26), voxel=.02)
    export("foe_frog")


def spider():
    root = start()
    dark, teal = rgb("2b3a40"), rgb("54858c")

    def hide(p, n):
        v = abs(((p.y * 6.5 + abs(p.x) * 5.0) % 1) - .5)
        mark = step(.13, .07, v) * step(.25, .7, n.z) * step(.26, .16, abs(p.x)) * step(.0, -.1, p.y)
        return mix(mix(dark, rgb("4a626a"), .5 + fbm(p, 9)), rgb("9fd0cf"), mark)
    body = blob("Body", [((0, -.36, .46), (.32, .36, .29)), ((0, .08, .36), (.20, .20, .15))], hide, root, (0, .05, .34), voxel=.03, ratio=.5)
    head = blob("Head", [((0, .28, .36), (.18, .16, .14))], lambda p, n: mix(dark, teal, step(.3, 1, n.z) * .5), body, (0, .18, .36), voxel=.02)
    face = Kit(1)
    for s in (-1, 1):
        for x, z, r in ((.07, .40, .085), (.13, .43, .055), (.045, .475, .045)):
            face.ball((x * s, .40 - x * .5, z), (r, r * .8, r), rgb("ff5a2c"), detail=2)
        face.tube([(.05 * s, .40, .29), (.07 * s, .50, .24), (.045 * s, .52, .14)], [.036, .028, .005], rgb("b06a4a"), 6)
    face.finish("Face", head, (0, .18, .36))
    i = 0
    for y, turn in ((.20, 48), (.10, 16), (.0, -18), (-.10, -50)):
        for s in (-1, 1):
            d = Vector((math.cos(math.radians(turn)) * s, math.sin(math.radians(turn)), 0))
            base = Vector((.13 * s, y, .34))
            kit = Kit(i)
            kit.tube([base, base + d * .30 + Vector((0, 0, .26)), base + d * .62 + Vector((0, 0, .02)), base + d * .78 + Vector((0, 0, -.33))], [.040, .036, .026, .007],
                     lambda p: mix(dark, teal, step(.25, .02, abs(((p.x * p.x + (p.y - .05) ** 2) ** .5 * 4.2) % 1 - .5))), 7)
            kit.finish("Leg%d" % i, body, base)
            i += 1
    export("foe_cave_spider")


def caterpillar():
    root = start()
    lime, dark, brown = rgb("a6c21f"), rgb("5e7f12"), rgb("6b3218")
    radii = (.17, .21, .235, .24, .235, .22)
    y = -.80
    for i, r in enumerate(radii):
        y += r * .62
        centre = Vector((0, y, r + .06))

        def color(p, n, c=centre, r=r):
            dot = step(.055, .03, (Vector((abs(p.x), p.y, p.z)) - c - Vector((r * .8, 0, r * .35))).length)
            return mix(mix(dark, mix(lime, rgb("d8e65a"), step(.3, 1, n.z)), step(-.5, .5, n.z)), rgb("f0a32c"), dot)
        seg = blob("Seg%d" % i, [(centre, (r, r * .88, r))], color, root, centre, voxel=.026, ratio=.5)
        kit = Kit(i)
        for s in (-1, 1):
            kit.ball((.10 * s, y, .05), (.11, .13, .11), brown, detail=2)
        kit.finish("Feet%d" % i, seg, centre)
        y += r * .62
    centre = Vector((0, y + .06, .36))
    head = blob("Head", [(centre, (.25, .23, .24))], lambda p, n: mix(rgb("c25a17"), rgb("f0913a"), step(-.2, .9, n.z)), root, centre, voxel=.024, ratio=.5)
    face = Kit(2)
    for s in (-1, 1):
        face.ball((.115 * s, centre.y + .19, .40), (.10, .06, .13), EYE, (0, 0, -30 * s), detail=3)
        face.ball((.108 * s, centre.y + .222, .43), (.032, .02, .036), (1, 1, 1), detail=2)
        face.box((.12 * s, centre.y + .195, .485), (.13, .05, .03), brown, (0, 26 * s, -30 * s), bevel=.01)
        face.tube([(.08 * s, centre.y, .57), (.13 * s, centre.y + .05, .74), (.22 * s, centre.y + .12, .80), (.27 * s, centre.y + .10, .74)], [.026, .022, .024, .036], brown, 7)
    face.finish("Face", head, centre)
    export("foe_caterpillar")


def pigeon():
    root = start()
    grey, navy, sheen = rgb("8b9cb8"), rgb("2c3450"), rgb("3f9a94")

    def coat(p, n):
        neck = step(.10, .22, p.y) * step(.42, .30, p.y)
        c = mix(mix(grey, rgb("b9c6da"), step(.3, -.6, n.z)), mix(sheen, rgb("8a4f96"), .5 + fbm(p, 6)), neck * .8)
        return mix(c, navy, step(-.15, -.45, p.y))
    body = blob("Body", [((0, -.05, .52), (.24, .38, .23)), ((0, .24, .66), (.15, .16, .17)), ((0, -.42, .52), (.14, .20, .09))], coat, root, (0, 0, .50), voxel=.028, ratio=.5)
    head = blob("Head", [((0, .34, .84), (.15, .165, .15))], lambda p, n: mix(navy, grey, step(.80, .72, p.z)), body, (0, .28, .74), voxel=.02, ratio=.6)
    face = Kit(1)
    face.tube([(math.cos(a) * .158, .335 + math.sin(a) * .172, .885) for a in (k * math.tau / 20 for k in range(21))], [.034] * 21, rgb("c2293a"), 8, cap=False)
    for s in (-1, 1):
        face.ball((.098 * s, .462, .885), (.105, .06, .10), rgb("f4d35c"), (0, 0, -34 * s), detail=3)
        face.ball((.092 * s, .487, .883), (.045, .04, .06), EYE, (0, 0, -34 * s), detail=2)
        face.tube([(.03 * s, .175, .885), (.09 * s, .04, .86), (.11 * s, -.05, .90)], [.02, .03, .008], rgb("c2293a"), 6)
    face.tube([(0, .47, .83), (0, .58, .815), (0, .65, .775)], [.055, .036, .006], rgb("f08a2c"), 8)
    face.finish("Face", head, (0, .28, .74))
    for tag, s in (("L", -1), ("R", 1)):
        kit = Kit(3)
        rng = random.Random(7)
        for row, (count, length, z, tone) in enumerate(((9, .62, 0, navy), (7, .40, .03, rgb("4c5a80")), (5, .26, .05, grey))):
            for k in range(count):
                t = k / (count - 1)
                base = Vector((.17 + t * .50, .10 - t * .12, .62 + z))
                angle = math.radians(-95 + t * 72)
                d = Vector((math.cos(angle), math.sin(angle), 0))
                reach = length * (.72 + .45 * t) * rng.uniform(.96, 1.04)
                kit.box(tuple(Vector(((base + d * reach * .5).x * s, (base + d * reach * .5).y, base.z))), (reach, .13 - row * .015, .018), mix(tone, rgb("d8def0"), .16 * (k % 2)), (0, 0, math.degrees(angle) if s > 0 else 180 - math.degrees(angle)), bevel=.03)
        kit.tube([(.16 * s, .10, .635), (.42 * s, .10, .655), (.70 * s, .0, .635)], [.055, .045, .02], navy, 7)
        kit.finish("Wing" + tag, body, (.17 * s, .06, .63), angle=60)
        kit = Kit(5)
        kit.tube([(.09 * s, -.05, .32), (.10 * s, -.08, .16), (.10 * s, -.02, .03)], [.03, .022, .02], rgb("e8792e"), 6)
        for a in (-28, 0, 28):
            t = math.radians(a)
            kit.tube([(.10 * s, -.02, .03), (.10 * s + math.sin(t) * .15, -.02 + math.cos(t) * .15, .015)], [.018, .008], rgb("e8792e"), 5)
        kit.finish("Leg" + tag, body, (.09 * s, -.05, .32))
    export("foe_pigeon_diver")


SETS = dict(rat=rat, beetle=beetle, frog=frog, spider=spider, caterpillar=caterpillar, pigeon=pigeon)
if __name__ == "__main__":
    wanted = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for key in wanted or SETS:
        SETS[key]()
