"""XZ sections through the legacy EnemyAgent range checks at a given height difference."""

from dataclasses import dataclass
from math import hypot, inf, sqrt

from .schema import resolve

MELEE_DEPTH = 34  # checked against GroundSpace.MELEE_REACH by the live contract probe
RAT_ATTACKS = {f"res://gameplay/actors/enemies/rat/{name}_attack.gd": name
               for name in ("bow", "shield", "spear")}
RAT_ATTACKS["res://gameplay/actors/enemies/rat/rat_attack_state.gd"] = "melee"


def rat_weapon(data):
    extra = (data.get("source_binding") or {}).get("passthrough")
    script = extra.get("attack_script") if isinstance(extra, dict) else None
    return RAT_ATTACKS.get(script) if isinstance(script, str) else None


@dataclass(frozen=True)
class Area:
    radius: float
    depth: float = inf
    inner: float = 0

    def contains(self, x, z):
        return abs(z) <= self.depth and self.inner <= hypot(x, z) <= self.radius


def sections(data, pattern, dy):
    """Distance gates only. A missing hit area means the pattern has no supported contact model."""
    stats = data["stats"]

    def radius(distance):
        return sqrt(max(0, distance ** 2 - dy ** 2)) if distance >= abs(dy) else -1

    chase = Area(radius(stats["chase_range"]))
    if pattern is None:
        weapon = rat_weapon(data)
        reach = stats["attack_range"]
        if weapon == "bow":
            return chase, Area(radius(reach)), None  # projectile flight decides contact
        if not weapon:
            return chase, None, None
        high = weapon == "spear" and abs(dy) > 28
        start = Area(-1 if high else radius(reach), MELEE_DEPTH)
        hit = radius(reach + 12)
        if weapon == "spear":
            hit = min(hit, reach)
        return chase, start, Area(-1 if high else hit, MELEE_DEPTH)
    limits = pattern["range"]
    leap = pattern["kind"] == "leap"
    high = limits["vertical"] is not None and abs(dy) > limits["vertical"]
    outer = radius(resolve(limits["max"], stats))
    inner = max(0, radius(resolve(limits["min"], stats)))
    strike = next((e for e in pattern["events"] if e["type"] == "RangeStrike"), None)
    start = Area(-1 if high else outer, MELEE_DEPTH if strike and not leap else inf, inner)
    if strike:
        hit = Area(radius(resolve(strike["reach"], stats) + strike["slack"]), MELEE_DEPTH)
    elif leap:
        # The legacy frog checks centre distance during flight, then calls perform_attack.
        armed = {e["hitbox"] for e in pattern["events"] if e["type"] == "EnableHitbox"}
        shape = next((h["shape"] for h in data["collision"]["hitboxes"]
                      if h["id"] == "leap_contact" and h["id"] in armed), None)
        if not shape or shape["type"] != "rectangle":
            return chase, start, None
        contact, vertical = (n / 2 for n in shape["size"])
        hit = Area(-1 if abs(dy) > vertical else min(contact, radius(stats["attack_range"] + 12)), MELEE_DEPTH)
    else:
        hit = None
    return chase, start, hit
