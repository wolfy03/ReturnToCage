"""Skeleton, weights, clips and export of the player hamster.

Every bone rests upright (local Y is up), so a pose is written as plain
degrees around the world axes: pitch leans forward, yaw turns to the
character's left, roll tips to its right shoulder... all in its parent's frame.
Clip names ending in -loop repeat in Godot. Attack clips put the blow at the
share of the clip that GameRules.WEAPONS gives as startup.
"""
import math
from pathlib import Path

import bpy
from mathutils import Euler, Matrix, Quaternion, Vector

import build_hamster as body
from build_hamster import ANKLE, EAR, ELBOW, FPS, HIP, OUT, SHOULDER, SIZE, TAIL, WORK, WRIST, lerp, step

PALM = WRIST + (WRIST - ELBOW).normalized() * .040
JOINTS = {"root": ((0, 0, 0), None), "hips": ((0, 0, .20), "root"), "spine": ((0, 0, .33), "hips"), "chest": ((0, 0, .47), "spine"),
          "neck": ((0, -.01, .62), "chest"), "head": ((0, .01, .70), "neck"), "tail": ((0, -.24, .19), "hips")}
for _s, _t in ((1, ".L"), (-1, ".R")):
    for _name, _at, _up in (("ear", EAR + Vector((-.03, 0, -.07)), "head"), ("upper_arm", SHOULDER, "chest"), ("forearm", ELBOW, "upper_arm" + _t),
                            ("hand", WRIST, "forearm" + _t), ("grip", PALM, "hand" + _t), ("thigh", HIP, "hips"), ("foot", ANKLE, "thigh" + _t)):
        JOINTS[_name + _t] = ((_at.x * _s, _at.y, _at.z), _up)


def at(p):
    return Vector((p[0], -p[1], p[2])) * SIZE


def skeleton():
    data = bpy.data.armatures.new("Hamster")
    rig = bpy.data.objects.new("Rig", data)
    bpy.data.collections["RIG_DEF"].objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    for name, (point, parent) in JOINTS.items():
        bone = data.edit_bones.new(name)
        bone.head = at(point)
        bone.tail = bone.head + Vector((0, 0, .08))
        bone.roll = 0
        if parent:
            bone.parent = data.edit_bones[parent]
        bone.use_deform = name != "root" and not name.startswith("grip")
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


def spine_weights(p):
    """Soft steps up the body. Chin and nape join the head at different heights."""
    z = p.z + .10 * max(0, p.y) - .06 * max(0, -p.y)
    marks = [("hips", .0), ("spine", .27), ("chest", .41), ("neck", .585), ("head", .675)]
    left, result = 1.0, {}
    for (name, _), (_, edge) in zip(marks, marks[1:]):
        t = step(edge - .055, edge + .055, z)
        result[name] = left * (1 - t)
        left *= t
    result["head"] = left
    return result


def weights(part, p):
    if part.startswith("Ear"):
        tag = "." + part[3]
        t = step(-.07, -.01, p.z - EAR.z)
        return {"ear" + tag: t, "head": 1 - t}
    if part.startswith("Arm"):
        tag = "." + part[3]
        q = Vector((abs(p.x), p.y, p.z))
        _, along = body.chain(q, [SHOULDER, ELBOW, WRIST, WRIST + (WRIST - ELBOW)])
        a, b = (ELBOW - SHOULDER).length, (ELBOW - SHOULDER).length + (WRIST - ELBOW).length
        bend, wrist = step(a - .045, a + .045, along), step(b - .022, b + .022, along)
        hold = .45 * step(.05, -.03, (q - SHOULDER).dot((ELBOW - SHOULDER).normalized()))
        return {"chest": hold, "upper_arm" + tag: (1 - bend) * (1 - hold), "forearm" + tag: bend * (1 - wrist) * (1 - hold), "hand" + tag: bend * wrist * (1 - hold)}
    if part.startswith("Leg"):
        tag = "." + part[3]
        t = step(.095, .045, p.z)
        hold = .5 * step(.17, .24, p.z)
        return {"foot" + tag: t, "thigh" + tag: (1 - t) * (1 - hold), "hips": (1 - t) * hold}
    if part.startswith("TailPuff"):
        return {"tail": 1}
    if part == "Face":
        return {"head": 1}
    result = spine_weights(p)
    # Haunches follow the legs a little.
    side = step(.10, .22, abs(p.x)) * step(.24, .14, p.z) * .35
    if side > 0:
        result = {k: v * (1 - side) for k, v in result.items()}
        result["thigh" + (".L" if p.x > 0 else ".R")] = side
    return result


def bind(obj, part, rig):
    groups = {name: obj.vertex_groups.new(name=name) for name in JOINTS if name != "root" and not name.startswith("grip")}
    for v in obj.data.vertices:
        p = v.co / SIZE
        found = weights(part, Vector((p.x, -p.y, p.z)))
        best = sorted(((w, n) for n, w in found.items() if w > .01), reverse=True)[:4]
        total = sum(w for w, _ in best)
        for w, n in best:
            groups[n].add([v.index], w / total, "REPLACE")
    obj.modifiers.new("Armature", "ARMATURE").object = rig
    obj.parent = rig


# --------------------------------------------------------------------- clips

def clip(rig, name, length, keys, blow=None):
    """keys: {frame: {bone: (pitch, yaw, roll) or (pitch, yaw, roll, dx, forward, up)}}"""
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    rig.animation_data_create()
    rig.animation_data.action = action
    last = {}
    for bone in rig.pose.bones:
        bone.rotation_mode = "QUATERNION"
        bone.matrix_basis = Matrix()
    if 0 not in keys:
        keys[0] = {}
    for bone in rig.pose.bones:
        if bone.name not in keys[0] and any(bone.name in k for k in keys.values()) or not any(bone.name in k for k in keys.values()):
            keys[0].setdefault(bone.name, (0, 0, 0))
    for frame in sorted(keys):
        for bone_name, value in keys[frame].items():
            bone = rig.pose.bones[bone_name]
            pitch, yaw, roll = (math.radians(a) for a in value[:3])
            world = (Matrix.Rotation(yaw, 3, "Z") @ Matrix.Rotation(pitch, 3, "X") @ Matrix.Rotation(roll, 3, "Y"))
            rest = bone.bone.matrix_local.to_3x3()
            q = (rest.inverted() @ world @ rest).to_quaternion()
            if bone_name in last:
                q.make_compatible(last[bone_name])
            last[bone_name] = q
            bone.rotation_quaternion = q
            bone.keyframe_insert("rotation_quaternion", frame=frame, group=bone_name)
            if len(value) > 3 or bone_name == "hips":
                move = Vector(value[3:6]) if len(value) > 3 else Vector((0, 0, 0))
                bone.location = rest.inverted() @ (Vector((move.x, -move.y, move.z)) * SIZE)
                bone.keyframe_insert("location", frame=frame, group=bone_name)
    action.frame_range = (0, length)
    action.use_frame_range = True
    if blow is not None:
        action.pose_markers.new("blow").frame = blow
    return action


def cycle(length, count, pose):
    """Samples pose(phase in turns) on every frame and closes the loop."""
    count = length if length < 45 else count
    return {round(length * i / count): pose(i / count) for i in range(count)} | {length: pose(0.0)}


def wave(t, offset=0.0):
    return math.sin((t + offset) * math.tau)


def both(name, pitch, yaw, roll):
    return {name + ".L": (pitch, yaw, roll), name + ".R": (pitch, -yaw, -roll)}


def tumble(length, steps):
    """A forward roll about the belly, not the hips."""
    keys = {}
    tuck = {"spine": (26, 0, 0), "chest": (30, 0, 0), "neck": (24, 0, 0), "head": (24, 0, 0),
            **both("upper_arm", -30, 0, 10), **both("forearm", -25, 0, 0), **both("thigh", -70, 0, 0), **both("foot", 25, 0, 0)}
    for i in range(steps + 1):
        u = i / steps
        angle = 360 * (u ** 1.05)
        turn = Matrix.Rotation(math.radians(angle), 3, "X")
        middle = Vector((0, 0, .15))
        moved = turn @ middle
        curl = math.sin(u * math.pi) ** .6
        height = lerp(.35, .245, curl)
        keys[round(length * u)] = {"hips": (angle, 0, 0, 0, moved.y, height - moved.z - .20)}
        if i in (0, steps):
            keys[round(length * u)].update({k: (0, 0, 0) for k in tuck})
        elif i in (1, steps - 1):
            keys[round(length * u)].update(tuck)
    return keys


def grooming(rig):
    """Short one-shots, framed by neutral poses so either blends back to idle."""
    def wash(reach, nod, turn=0, flick=0):
        # Rub the paws at the muzzle, then sweep apart over both cheeks.
        return {"spine": (4, 0, 0), "chest": (3, turn * .35, 0),
                "neck": (8 + nod, 0, 0), "head": (12 + nod, turn, -turn * .5),
                **both("upper_arm", -42 - 48 * reach, -7 + reach * 19, -8 + 5 * reach),
                **both("forearm", -12 + 8 * reach, 9, 0),
                **both("hand", -10 + 15 * reach, 0, 0),
                "ear.L": (5 + nod, 0, 9 * reach + flick),
                "ear.R": (4 + nod, 0, -8 * reach), "tail": (4, -turn, 0)}

    wash_keys = {0: {}, 6: {"head": (9, 6, -4), **both("upper_arm", -16, 0, -8)},
                 12: wash(0, 0), 15: wash(.10, 3), 19: wash(0, -1),
                 25: wash(1, -4, 4), 32: wash(.05, 3, -3),
                 38: wash(.94, -3, -5), 45: wash(0, 3, 3),
                 51: wash(.98, -4, 1), 59: wash(0, 2, 0, 12),
                 65: wash(0, 0, 0, -3), 73: {"head": (-7, -5, 3), **both("ear", -8, 0, 0)}}
    # Let the second paw follow across the muzzle, then lead on the next
    # sweep. Offset the whole chain so the wrist never snaps back alone.
    for peak, low, side in ((25, 32, ".R"), (38, 45, ".L"), (51, 59, ".R")):
        for frame in (peak, low):
            for joint in ("upper_arm", "forearm", "hand"):
                bone = joint + side
                wash_keys.setdefault(frame + 2, {})[bone] = wash_keys[frame].pop(bone)
    wash_keys[73].update({bone: (0, 0, 0) for bone in wash_keys[12] if bone not in wash_keys[73]})
    wash_keys[81] = {bone: (0, 0, 0) for bone in wash_keys[12]}
    clip(rig, "idle_wash", 81, wash_keys)

    # Fold down onto the forepaws first. Keep the chest and planted feet
    # stationary during the strokes, letting the neck lean into the raised paw.
    crouch = {"hips": (42, 0, 0, 0, -.075, .004), "spine": (49, 0, 0),
              "chest": (-1, 0, 0), "neck": (-42, 0, 0), "head": (-34, 0, 0),
              **both("upper_arm", -55, 0, 0), **both("forearm", -16, 0, 0),
              **both("hand", -36, 0, 0), "thigh.R": (-42, 0, 0),
              "thigh.L": (-42, 0, 0, 0, 0, 0), "foot.L": (0, 0, 0),
              "ear.L": (0, 0, 0), "ear.R": (0, 0, 0), "tail": (-15, 0, 0)}

    def scratch(stroke):
        return {**crouch, "neck": (-49, -5, 5),
                "head": (-42 + 4 * stroke, -19, 14 + 4 * stroke),
                "thigh.L": (-136 - 26 * stroke, 0, -38, .045, .157, .180),
                "foot.L": (7 + 6 * stroke, -90, 0),
                "ear.L": (4 - 22 * stroke, 0, 8 + 16 * stroke),
                "ear.R": (2 + 5 * stroke, 0, 0), "tail": (-11, 6, 0)}

    neutral = {bone: (0,) * len(value) for bone, value in crouch.items()}
    halfway = {**neutral, "hips": (20, 0, 0, 0, -.04, .002), "spine": (21, 0, 0),
               "neck": (-12, 0, 0), "head": (-5, 0, 0), **both("upper_arm", -31, 0, 0),
               "thigh.L": (-20, 0, 0, 0, 0, 0), "thigh.R": (-20, 0, 0)}
    lift = {**crouch, "thigh.L": (-85, 0, -42, .055, .07, .073),
            "foot.L": (20, -45, 0), "head": (-35, -12, 7)}
    keys = {0: neutral, 7: halfway, 15: crouch, 21: lift, 25: scratch(0),
            46: {**scratch(.18), "head": (-46, -15, 12), "ear.L": (11, 0, 3)},
            70: scratch(0), 75: lift, 81: crouch,
            89: {**halfway, "ear.L": (12, 0, 16)}, 98: neutral}
    # Two bursts with the ear springing back just after each contact.
    for frame, reach in ((28, 1), (34, .90), (40, 1), (51, 1), (57, .94), (64, .85)):
        keys[frame] = scratch(reach)
        keys[frame + 1] = {"ear.L": (-21 * reach, 0, 27 * reach)}
        keys[frame + 3] = scratch(0)
    clip(rig, "idle_scratch", 98, keys)



def clips(rig):
    def idle(t):
        # Two breaths per loop. Lift the muzzle for a double sniff on the
        # second inhale, with the ears reacting a couple of frames apart.
        breath = wave(2 * t)
        def pulse(center, width):
            return 1 - step(0, width, abs(t - center))

        sniff = pulse(.60, .065) + .75 * pulse(.72, .065)
        glance = pulse(.65, .24)
        return {"hips": (0, 0, 0, 0, 0, -.003 + .003 * breath),
                "spine": (.9 * breath, 0, 0), "chest": (1.3 * wave(2 * t, -.05), 0, 0),
                "neck": (-1.3 * breath - 3 * glance, 0, 0),
                "head": (-wave(2 * t, -.10) - 4 * sniff, 9 * glance - 4 * pulse(.24, .16), 3 * glance),
                "ear.L": (3 * breath - 10 * pulse(.54, .06), 0, 8 * pulse(.57, .08)),
                "ear.R": (3 * breath - 8 * pulse(.58, .06), 0, -7 * pulse(.61, .08)),
                **both("upper_arm", 2 * wave(2 * t, -.12) - 4 * glance, 0, 0),
                **both("forearm", 3 * wave(2 * t, -.18) - 2 * sniff, 0, 0),
                "tail": (0, 5 * wave(t, .3), 0)}
    clip(rig, "idle-loop", 90, cycle(90, 90, idle))
    grooming(rig)

    def stride(t, power, lean, swing):
        s, c = wave(t), wave(t, .25)
        return {"hips": (lean * .45, 5 * power * s, 4 * power * s, 0, 0, .030 * power * abs(c) - .012), "spine": (lean * .3, -4 * power * s, -2 * power * s),
                "chest": (lean * .25, -8 * power * s, 0), "neck": (-lean * .4, 3 * power * s, 0), "head": (-lean * .55 + 2 * power * wave(t * 2, -.1), 4 * power * s, 0),
                "thigh.L": (-swing * s, 0, 0), "thigh.R": (swing * s, 0, 0),
                "foot.L": (swing * .45 * s + 26 * power * max(0, -wave(t, .22)), 0, 0), "foot.R": (-swing * .45 * s + 26 * power * max(0, wave(t, .22)), 0, 0),
                "upper_arm.L": (swing * .75 * wave(t, -.03), 0, 0), "upper_arm.R": (-swing * .75 * wave(t, -.03), 0, 0),
                "forearm.L": (-12 * power + 10 * wave(t, -.10), 0, 0), "forearm.R": (-12 * power - 10 * wave(t, -.10), 0, 0),
                **both("ear", -14 * power + 5 * wave(t * 2, -.15), 0, 0), "tail": (8 * wave(t * 2, -.2), 8 * s, 0)}
    clip(rig, "walk-loop", 22, cycle(22, 8, lambda t: stride(t, .7, 8, 34)))
    clip(rig, "run-loop", 14, cycle(14, 7, lambda t: stride(t, 1.25, 30, 58)))
    clip(rig, "jump", 9, {0: {"hips": (8, 0, 0, 0, 0, -.05), **both("thigh", -34, 0, 0), **both("foot", 30, 0, 0), **both("upper_arm", 30, 0, 0), "head": (0, 0, 0)},
                          4: {"hips": (-6, 0, 0, 0, 0, .02), **both("thigh", 34, 0, 0), **both("foot", 34, 0, 0), **both("upper_arm", -75, 0, -16), **both("forearm", -20, 0, 0), "head": (-12, 0, 0), **both("ear", 16, 0, 0)},
                          9: {"hips": (2, 0, 0), "thigh.L": (-30, 0, 0), "thigh.R": (12, 0, 0), **both("foot", 14, 0, 0), **both("upper_arm", -60, 0, -20), "head": (-6, 0, 0), **both("ear", 6, 0, 0)}})
    clip(rig, "fall-loop", 16, cycle(16, 4, lambda t: {"hips": (10, 0, 3 * wave(t)), "spine": (-6, 0, 0), "head": (10, 0, 0), "thigh.L": (-28 + 9 * wave(t), 0, 0), "thigh.R": (6 - 9 * wave(t), 0, 0),
                                                         **both("foot", 16, 0, 0), "upper_arm.L": (-95 + 12 * wave(t, .1), 0, -34), "upper_arm.R": (-95 - 12 * wave(t, .1), 0, 34),
                                                         **both("forearm", -20, 0, 0), **both("ear", -26 + 5 * wave(t, .3), 0, 0), "tail": (30, 0, 0)}))
    clip(rig, "land", 9, {0: {"hips": (12, 0, 0, 0, 0, -.02), "head": (0, 0, 0), **both("thigh", -20, 0, 0), **both("upper_arm", -50, 0, -14)},
                          2: {"hips": (20, 0, 0, 0, 0, -.075), **both("thigh", -46, 0, 0), **both("foot", 26, 0, 0), "head": (12, 0, 0), **both("upper_arm", 12, 0, -14), **both("ear", 20, 0, 0)},
                          5: {"hips": (-4, 0, 0, 0, 0, .012), **both("thigh", 6, 0, 0), "head": (-6, 0, 0), **both("ear", -10, 0, 0)},
                          9: {"hips": (0, 0, 0), **both("thigh", 0, 0, 0), **both("foot", 0, 0, 0), "head": (0, 0, 0), **both("upper_arm", 0, 0, 0), **both("ear", 0, 0, 0)}})

    def climb(t, k):
        s = wave(t) * k
        return {"hips": (-6, 0, 6 * s, 0, 0, .012 * abs(wave(t, .25)) * k), "spine": (0, 0, -4 * s), "chest": (-2, 6 * s, -4 * s), "neck": (-14, 0, 0), "head": (-16 + 2 * wave(t, .1), -6 * s, 0),
                "upper_arm.L": (-104 - 26 * s, 0, -14), "upper_arm.R": (-104 + 26 * s, 0, 14), "forearm.L": (-16 + 18 * s, 0, 0), "forearm.R": (-16 - 18 * s, 0, 0), **both("hand", -34, 0, 0),
                "thigh.L": (-34 + 26 * s, 0, 16), "thigh.R": (-34 - 26 * s, 0, -16), "foot.L": (-26 - 8 * s, 0, 0), "foot.R": (-26 + 8 * s, 0, 0),
                "tail": (-10, 10 * s, 0), **both("ear", -8 + 3 * wave(t), 0, 0)}
    clip(rig, "climb-loop", 18, cycle(18, 6, lambda t: climb(t, 1)))
    clip(rig, "climb_idle-loop", 60, cycle(60, 6, lambda t: climb(t, .08)))
    clip(rig, "glide-loop", 40, cycle(40, 8, lambda t: {"hips": (20 + 2 * wave(t), 0, 2 * wave(t, .2)), "spine": (4, 0, 0), "chest": (-6, 0, 0), "neck": (-12, 0, 0), "head": (-14, 0, 0),
                                                          **both("upper_arm", -150, 0, 6), **both("forearm", 34, 0, 0), "thigh.L": (12 + 12 * wave(t, .1), 0, 0), "thigh.R": (12 - 12 * wave(t, .1), 0, 0),
                                                          **both("foot", 30, 0, 0), **both("ear", -28 + 5 * wave(t * 3), 0, 0), "tail": (18 + 8 * wave(t * 2), 0, 0)}))
    clip(rig, "swim-loop", 24, cycle(24, 8, lambda t: {"hips": (58, 0, 5 * wave(t), 0, -.05, .05 + .012 * wave(t * 2)), "spine": (4, 0, 0), "neck": (-26, 0, 0), "head": (-30 + 2 * wave(t * 2), 0, 0),
                                                         "upper_arm.L": (-46 + 46 * wave(t), 0, 0), "upper_arm.R": (-46 - 46 * wave(t), 0, 0), "forearm.L": (-20 - 18 * wave(t, .2), 0, 0), "forearm.R": (-20 + 18 * wave(t, .2), 0, 0),
                                                         "thigh.L": (18 - 34 * wave(t, .1), 0, 0), "thigh.R": (18 + 34 * wave(t, .1), 0, 0), **both("foot", 40, 0, 0), "tail": (0, 14 * wave(t, .2), 0)}))
    guard = {"upper_arm.L": (-10, 0, 0), "forearm.L": (-10, 0, 0)}
    # A flat cut from right to left, its return, and an overhead chop.
    clip(rig, "attack_1", 15, {0: {"hips": (0, 0, 0), "chest": (0, 0, 0), "upper_arm.R": (-30, -20, 0), "forearm.R": (0, 0, 0), "hand.R": (0, 0, 0), "head": (0, 0, 0), **guard},
                               3: {"hips": (0, -14, 0, 0, -.02, -.01), "chest": (-4, -30, 0), "upper_arm.R": (-62, -86, 0), "forearm.R": (10, -20, 0), "hand.R": (0, -20, 0), "head": (0, 32, 0)},
                               6: {"hips": (8, 16, 0, 0, .05, -.03), "chest": (10, 34, 0), "upper_arm.R": (-70, 44, 0), "forearm.R": (12, 24, 0), "hand.R": (0, 34, 0), "head": (-4, -34, 0), "thigh.L": (-22, 0, 0), "thigh.R": (18, 0, 0)},
                               9: {"hips": (6, 18, 0, 0, .04, -.02), "chest": (8, 38, 0), "upper_arm.R": (-52, 56, 0), "hand.R": (0, 44, 0), "head": (-2, -30, 0)},
                               15: {"hips": (0, 0, 0), "chest": (0, 0, 0), "upper_arm.R": (0, 0, 0), "forearm.R": (0, 0, 0), "hand.R": (0, 0, 0), "head": (0, 0, 0), "thigh.L": (0, 0, 0), "thigh.R": (0, 0, 0), "upper_arm.L": (0, 0, 0), "forearm.L": (0, 0, 0)}}, 4)
    clip(rig, "attack_2", 15, {0: {"hips": (4, 14, 0, 0, .03, -.02), "chest": (8, 34, 0), "upper_arm.R": (-52, 52, 0), "forearm.R": (10, 20, 0), "hand.R": (0, 40, 0), "head": (-2, -30, 0), **guard},
                               3: {"hips": (2, 18, 0, 0, .02, -.03), "chest": (12, 42, 0), "upper_arm.R": (-58, 64, 0), "hand.R": (0, 50, 0), "head": (-4, -38, 0)},
                               6: {"hips": (4, -16, 0, 0, .06, -.02), "chest": (4, -26, 0), "upper_arm.R": (-78, -46, 0), "forearm.R": (18, -20, 0), "hand.R": (0, -40, 0), "head": (-4, 28, 0), "thigh.R": (-22, 0, 0), "thigh.L": (18, 0, 0)},
                               9: {"hips": (2, -18, 0, 0, .05, -.02), "chest": (2, -30, 0), "upper_arm.R": (-66, -70, 0), "hand.R": (0, -46, 0), "head": (0, 28, 0)},
                               15: {"hips": (0, 0, 0), "chest": (0, 0, 0), "upper_arm.R": (0, 0, 0), "forearm.R": (0, 0, 0), "hand.R": (0, 0, 0), "head": (0, 0, 0), "thigh.L": (0, 0, 0), "thigh.R": (0, 0, 0), "upper_arm.L": (0, 0, 0), "forearm.L": (0, 0, 0)}}, 4)
    clip(rig, "attack_3", 21, {0: {"hips": (0, 0, 0), "chest": (0, 0, 0), "upper_arm.R": (-50, -30, 0), "forearm.R": (0, 0, 0), "hand.R": (0, 0, 0), "head": (0, 0, 0), **both("thigh", 0, 0, 0), "upper_arm.L": (-20, 0, 0)},
                               5: {"hips": (-14, -4, 0, 0, -.03, .02), "chest": (-20, -8, 0), "upper_arm.R": (-172, 0, 0), "forearm.R": (-20, 0, 0), "hand.R": (-26, 0, 0), "upper_arm.L": (-120, 0, 0), "head": (16, 4, 0), **both("thigh", 10, 0, 0), **both("ear", -14, 0, 0)},
                               8: {"hips": (30, 6, 0, 0, .10, -.07), "chest": (26, 8, 0), "upper_arm.R": (-52, 14, 0), "forearm.R": (24, 0, 0), "hand.R": (40, 0, 0), "upper_arm.L": (-40, 0, 0), "head": (-22, -8, 0), "thigh.L": (-56, 0, 0), "thigh.R": (6, 0, 0), **both("ear", 20, 0, 0)},
                               13: {"hips": (28, 6, 0, 0, .09, -.08), "chest": (28, 8, 0), "upper_arm.R": (-44, 14, 0), "head": (-20, -8, 0), "thigh.L": (-54, 0, 0)},
                               21: {"hips": (0, 0, 0), "chest": (0, 0, 0), "upper_arm.R": (0, 0, 0), "forearm.R": (0, 0, 0), "hand.R": (0, 0, 0), "head": (0, 0, 0), **both("thigh", 0, 0, 0), "upper_arm.L": (0, 0, 0), **both("ear", 0, 0, 0)}}, 6)
    clip(rig, "thrust", 16, {0: {"hips": (0, 0, 0), "chest": (0, 0, 0), "upper_arm.R": (-30, 0, 0), "forearm.R": (0, 0, 0), "upper_arm.L": (-20, 0, 0), "head": (0, 0, 0)},
                             3: {"hips": (-6, -20, 0, 0, -.05, -.01), "chest": (-4, -32, 0), "upper_arm.R": (26, -10, 0), "forearm.R": (-40, 0, 0), "upper_arm.L": (-60, 10, 0), "head": (4, 44, 0), "thigh.R": (14, 0, 0)},
                             5: {"hips": (16, 12, 0, 0, .12, -.05), "chest": (10, 26, 0), "upper_arm.R": (-84, 10, 0), "forearm.R": (56, 0, 0), "upper_arm.L": (14, 0, 0), "head": (-12, -30, 0), "thigh.L": (-44, 0, 0), "thigh.R": (26, 0, 0)},
                             8: {"hips": (15, 12, 0, 0, .11, -.05), "chest": (10, 26, 0), "upper_arm.R": (-80, 10, 0), "forearm.R": (50, 0, 0), "head": (-12, -30, 0)},
                             16: {"hips": (0, 0, 0), "chest": (0, 0, 0), "upper_arm.R": (0, 0, 0), "forearm.R": (0, 0, 0), "upper_arm.L": (0, 0, 0), "head": (0, 0, 0), "thigh.L": (0, 0, 0), "thigh.R": (0, 0, 0)}}, 5)
    clip(rig, "throw", 15, {0: {"hips": (0, 0, 0), "chest": (0, 0, 0), "upper_arm.R": (-40, -20, 0), "forearm.R": (0, 0, 0), "head": (0, 0, 0), "upper_arm.L": (-20, 0, 0)},
                            4: {"hips": (-8, -16, 0, 0, -.03, 0), "chest": (-10, -26, 0), "upper_arm.R": (-140, -50, 0), "forearm.R": (-40, 0, 0), "upper_arm.L": (-80, 10, 0), "head": (4, 34, 0)},
                            7: {"hips": (14, 14, 0, 0, .05, -.03), "chest": (14, 26, 0), "upper_arm.R": (-78, 24, 0), "forearm.R": (30, 0, 0), "upper_arm.L": (10, 0, 0), "head": (-10, -26, 0), "thigh.L": (-26, 0, 0)},
                            15: {"hips": (0, 0, 0), "chest": (0, 0, 0), "upper_arm.R": (0, 0, 0), "forearm.R": (0, 0, 0), "upper_arm.L": (0, 0, 0), "head": (0, 0, 0), "thigh.L": (0, 0, 0)}}, 5)
    clip(rig, "roll", 14, tumble(14, 7))
    clip(rig, "hurt", 9, {0: {"hips": (-10, 0, 6, 0, -.03, 0), "chest": (-12, 14, 0), "head": (-16, 18, 8), **both("upper_arm", -46, 0, -24), **both("thigh", 12, 0, 0), **both("ear", 26, 0, 0)},
                          3: {"hips": (-18, 0, 8, 0, -.06, -.02), "chest": (-10, 16, 0), "head": (12, 20, 10), **both("upper_arm", -70, 0, -30), **both("ear", 34, 0, 0)},
                          9: {"hips": (0, 0, 0), "chest": (0, 0, 0), "head": (0, 0, 0), **both("upper_arm", 0, 0, 0), **both("thigh", 0, 0, 0), **both("ear", 0, 0, 0)}})
    clip(rig, "faint", 30, {0: {"hips": (0, 0, 0), "head": (0, 0, 0), "chest": (0, 0, 0), **both("upper_arm", 0, 0, 0), **both("thigh", 0, 0, 0)},
                            7: {"hips": (6, 0, 8, 0, 0, -.03), "chest": (4, 0, 6), "head": (14, 0, 16), **both("upper_arm", 16, 0, 0), **both("thigh", -20, 0, 0)},
                            17: {"hips": (-84, 0, 0, 0, -.10, .02), "chest": (-6, 0, 0), "head": (-10, 12, 0), **both("upper_arm", -80, 0, -50), "thigh.L": (-50, 0, 0), "thigh.R": (-24, 0, 0)},
                            21: {"hips": (-80, 0, 0, 0, -.10, .06), "head": (-4, 14, 0), **both("upper_arm", -60, 0, -56)},
                            30: {"hips": (-86, 0, 0, 0, -.10, .02), "chest": (-6, 0, 0), "head": (-10, 16, 0), **both("upper_arm", -84, 0, -58), "thigh.L": (-40, 0, 0), "thigh.R": (-22, 0, 0)}})
    clip(rig, "gather", 12, {0: {"hips": (0, 0, 0), "chest": (0, 0, 0), "head": (0, 0, 0), **both("upper_arm", 0, 0, 0), **both("thigh", 0, 0, 0)},
                             5: {"hips": (34, 0, 0, 0, .02, -.06), "chest": (22, 0, 0), "head": (-14, 0, 0), **both("upper_arm", -52, 0, 0), **both("forearm", 20, 0, 0), **both("thigh", -46, 0, 0), **both("foot", 14, 0, 0)},
                             12: {"hips": (0, 0, 0), "chest": (0, 0, 0), "head": (0, 0, 0), **both("upper_arm", 0, 0, 0), **both("forearm", 0, 0, 0), **both("thigh", 0, 0, 0), **both("foot", 0, 0, 0)}}, 5)
    clip(rig, "eat", 24, {0: {"head": (0, 0, 0), **both("upper_arm", 0, 0, 0), **both("forearm", 0, 0, 0)}, 5: {"head": (12, 0, 0), **both("upper_arm", -30, 0, 0), **both("forearm", -58, 0, 0)},
                          8: {"head": (17, 0, 0)}, 11: {"head": (11, 0, 0)}, 14: {"head": (17, 0, 0)}, 18: {"head": (10, 0, 0), **both("upper_arm", -28, 0, 0), **both("forearm", -54, 0, 0)},
                          24: {"head": (0, 0, 0), **both("upper_arm", 0, 0, 0), **both("forearm", 0, 0, 0)}})


def finish():
    bpy.ops.wm.open_mainfile(filepath=str(WORK / "master.blend"))
    scene = bpy.context.scene
    scene.render.fps = FPS
    lows = [o for o in bpy.data.collections["LOW"].objects if o.name.endswith("_LOD0")]
    rig = skeleton()
    coat = bpy.data.materials.new("Coat_shared")
    tree = coat.node_tree
    picture = tree.nodes.new("ShaderNodeTexImage")
    picture.image = bpy.data.images.load(str(OUT / "hero_orange.png"))
    shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    tree.links.new(picture.outputs[0], shader.inputs["Base Color"])
    shader.inputs["Roughness"].default_value = .85
    for o in lows:
        o.data.materials.clear()
        o.data.materials.append(coat)
    main = next(o for o in lows if "_Body_" in o.name)
    tufts = body.surface_tufts(main)
    for o in lows + [tufts]:
        part = "Body" if o is tufts else o.name.split("_")[2]
        bind(o, part, rig)
    bpy.ops.object.select_all(action="DESELECT")
    for o in lows + [tufts]:
        o.select_set(True)
    bpy.context.view_layer.objects.active = main
    bpy.ops.object.join()
    main.name = main.data.name = "Coat"
    face = bpy.data.objects["CH_Hamster_Face"]
    face.name = face.data.name = "Face"
    face.data.color_attributes.active_color = face.data.color_attributes["Color"]
    face.data.color_attributes.render_color_index = 0
    bind(face, "Face", rig)
    # Closed eyes in the drawing are one dark curved line.
    eye = [v.value for v in face.data.attributes["eye"].data]
    face.shape_key_add(name="Basis")
    blink = face.shape_key_add(name="Blink")
    blink.value = 0
    for v in face.data.vertices:
        if eye[v.index]:
            centre = Vector((body.EYE.x * eye[v.index], -body.EYE.y, body.EYE.z)) * SIZE
            q = v.co - centre
            sag = -.010 * SIZE * (1 - (q.x / (.039 * SIZE)) ** 2)
            blink.data[v.index].co = centre + Vector((q.x * 1.02, q.y * 1.02, q.z * .10 + sag))
    clips(rig)
    rig.animation_data.action = bpy.data.actions["idle-loop"]
    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "rigged.blend"))
    bpy.data.collections["HIGH"].hide_viewport = True
    bpy.ops.object.select_all(action="DESELECT")
    for o in (rig, main, face):
        o.select_set(True)
    rig.rotation_euler.z = math.pi          # the game looks along -Z
    main.data.materials.clear()
    bpy.ops.export_scene.gltf(filepath=str(OUT / "hero.glb"), export_format="GLB", use_selection=True, export_yup=True, export_materials="NONE",
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_animations=True, export_animation_mode="ACTIONS",
                              export_force_sampling=True, export_def_bones=False, export_morph=True, export_skins=True, export_optimize_animation_size=True)
    for o in (main, face):
        o.data.calc_loop_triangles()
        print("HERO", o.name, len(o.data.loop_triangles))
