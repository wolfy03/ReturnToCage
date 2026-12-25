"""Offline editing data for the RegionDefinition, marker and settlement link contracts."""

from dataclasses import dataclass
from pathlib import Path
import re

from objects import MAX_GEOMETRY, DocumentError, validate_id, validate_number, validate_text, validate_vector
from source_region import relative_path
from ground_space import BACK, FRONT, OAK_Z, supports_depth

SPAWN_SLOTS = 4
POINT_KINDS = ("ENTRY", "ESCAPE")
MAX_MARKERS = 4096
GATHER_BASE_Y = {"tree_bark": 30, "clean_pebble": 20, "berry": 30, "moss_fiber": 30, "rusty_scrap": 34}


_ENEMY_HEADER = re.compile(r'^\[gd_resource\b[^\]\n]*\bscript_class="EnemyDefinition"', re.MULTILINE)
_CONTENT_ID = re.compile(r'^id = &"([a-z][a-z0-9_]{0,63})"\s*$', re.MULTILINE)
MAX_CATALOG_FILES = 4096
SPAWN_ID_LIMIT = 64


def discover_items(project):
    return tuple(sorted(_discover(project, _ITEM_HEADER)))


_ITEM_HEADER = re.compile(r'^\[gd_resource\b[^\]\n]*\bscript_class="ItemDefinition"', re.MULTILINE)


def discover_enemies(project):
    """EnemyDefinition IDs authored anywhere under data/content, or () without a project.

    ContentRegistry loads that folder recursively, so the scan does too. It is a
    text scan for offline use: one unreadable or malformed file is skipped and
    never hides the others, and Godot remains the final authority at publication.
    """
    return tuple(sorted(enemy_sources(project)))


def enemy_sources(project):
    return _discover(project, _ENEMY_HEADER)


def _discover(project, header):
    if project is None:
        return {}
    found = {}
    try:
        paths = sorted(Path(project, "data/content").rglob("*.tres"))[:MAX_CATALOG_FILES]
    except OSError:
        return {}
    for path in paths:
        try:
            if path.is_symlink() or not path.is_file() or path.stat().st_size > 1024 * 1024:
                continue
            text = path.read_text(encoding="utf-8")
        except (OSError, UnicodeError):
            continue
        match = _CONTENT_ID.search(text) if header.search(text) else None
        if match:
            found[match[1]] = path.relative_to(project).as_posix()
    return found


def unique_spawn_id(enemy_id, taken):
    """A free "<enemy>_spawn_<n>" within the 64-character ID limit.

    The numeric suffix is never cut: a long enemy ID gives up its own tail
    instead, so every candidate is distinct and a free one always exists.
    """
    return _unique_id(enemy_id, "spawn", taken)


def gather_ground_position(position, item_id, objects, scale_y=1, depth=None):
    """Align the sprite base with the closest horizontal platform near the click."""
    x, y = position
    height = GATHER_BASE_Y.get(item_id, 21) * scale_y
    z = depth if depth is not None else (OAK_Z if item_id == "tree_bark" else 0)
    tops = (obj.position[1] - obj.size[1] / 2 for obj in objects
            if obj.type == "platform" and obj.rotation % 180 == 0 and supports_depth(obj.size, z, obj.depth)
            and abs(x - obj.position[0]) <= obj.size[0] / 2)
    top = min(tops, key=lambda value: abs(y - value), default=None)
    return (x, top - height) if top is not None and abs(y - top) <= 48 else position


def unique_gather_id(item_id, design):
    taken = {row.interaction_id for row in design.gather_points or ()}
    taken.update(row.point_id for row in design.region_points if row.kind == "ESCAPE")
    return _unique_id(item_id, "gather", taken)


def _unique_id(prefix, kind, taken):
    validate_id(prefix)
    taken = set(taken)
    for index in range(1, len(taken) + 2):
        suffix = f"_{kind}_{index}"
        candidate = prefix[:SPAWN_ID_LIMIT - len(suffix)] + suffix
        if candidate not in taken:
            return candidate
    raise DocumentError("no free marker ID")


@dataclass(frozen=True, slots=True)
class RegionPoint:
    id: str
    kind: str
    point_id: str
    position: tuple
    requires_landing: bool = False

    def __post_init__(self):
        validate_id(self.id)
        validate_id(self.point_id)
        if self.kind not in POINT_KINDS or type(self.requires_landing) is not bool:
            raise DocumentError("invalid region point kind or landing flag")
        object.__setattr__(self, "position", validate_vector(self.position, -MAX_GEOMETRY))


@dataclass(frozen=True, slots=True)
class Connection:
    exit_id: str
    region_id: str
    entry_id: str

    def __post_init__(self):
        for value in (self.exit_id, self.region_id, self.entry_id):
            validate_id(value)


@dataclass(frozen=True, slots=True)
class SpawnPoint:
    id: str
    spawn_index: int
    position: tuple

    def __post_init__(self):
        validate_id(self.id)
        if type(self.spawn_index) is not int or not 0 <= self.spawn_index < SPAWN_SLOTS:
            raise DocumentError("spawn_index must be an integer from 0 to 3")
        object.__setattr__(self, "position", validate_vector(self.position, -MAX_GEOMETRY))


@dataclass(frozen=True, slots=True)
class EnemySpawn:
    """One FieldEnemySpawnPoint. spawn_id is the runtime identity; id is the stable editing identity."""
    id: str
    spawn_id: str
    enemy_id: str
    position: tuple
    enabled: bool = True
    depth: float = 0

    def __post_init__(self):
        for value in (self.id, self.spawn_id, self.enemy_id):
            validate_id(value)
        validate_number(self.depth, BACK, FRONT)
        if type(self.enabled) is not bool:
            raise DocumentError("invalid enemy spawn enabled flag")
        object.__setattr__(self, "position", validate_vector(self.position, -MAX_GEOMETRY))


@dataclass(frozen=True, slots=True)
class GatherPoint:
    """Scene editing identity is independent from the runtime interaction ID."""
    id: str
    interaction_id: str
    item_id: str
    position: tuple
    amount: int = 1
    enabled: bool = True
    depth: float | None = None  # Original sites have separate pickup and scenery depths.

    def __post_init__(self):
        for value in (self.id, self.interaction_id, self.item_id):
            validate_id(value)
        if self.depth is not None:
            validate_number(self.depth, BACK, FRONT)
        if type(self.amount) is not int or not 1 <= self.amount <= 2_147_483_647:
            raise DocumentError("invalid gather amount")
        if type(self.enabled) is not bool:
            raise DocumentError("invalid gather enabled flag")
        object.__setattr__(self, "position", validate_vector(self.position, -MAX_GEOMETRY))


@dataclass(frozen=True, slots=True)
class RegionEnvironment:
    path: str = ""
    uid: str = ""
    loading_color: str = "#091a24"

    def __post_init__(self):
        validate_text(self.path, 1024)
        validate_text(self.uid, 32)
        if self.path:
            if not self.path.startswith("res://"):
                raise DocumentError("environment must reference a res:// resource")
            relative = self.path.removeprefix("res://")
            relative_path(relative, ".tres")
            if any(c in relative for c in '*?"<>|') or any(p.endswith((".", " ")) for p in relative.split("/")):
                raise DocumentError("invalid environment path")
        if self.uid and (not self.path or not re.fullmatch(r"uid://[a-z0-9]{1,20}", self.uid)):
            raise DocumentError("environment UID requires a valid resource path and UID")
        if not isinstance(self.loading_color, str) or not re.fullmatch(r"#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?", self.loading_color):
            raise DocumentError("loading color must be #RRGGBB or #RRGGBBAA")
        object.__setattr__(self, "loading_color", self.loading_color.lower())


@dataclass(frozen=True, slots=True)
class RegionDesign:
    region_points: tuple[RegionPoint, ...] = ()
    connections: tuple[Connection, ...] = ()
    spawn_points: tuple[SpawnPoint, ...] = ()
    environment: RegionEnvironment = RegionEnvironment()
    template_ladder: tuple | None = None
    # Schema V6. None means this draft does not manage enemy spawns: the bridge then
    # leaves the Scene's FieldEnemySpawnPoint nodes alone. A tuple, even an empty
    # one, is the complete authored list.
    enemy_spawns: tuple[EnemySpawn, ...] | None = None
    # V7: None preserves existing markers, () explicitly removes them.
    gather_points: tuple[GatherPoint, ...] | None = None

    def __post_init__(self):
        for values, cls in ((self.region_points, RegionPoint), (self.connections, Connection),
                            (self.spawn_points, SpawnPoint)):
            if (not isinstance(values, tuple) or len(values) > MAX_MARKERS
                    or not all(isinstance(item, cls) for item in values)):
                raise DocumentError("invalid region design data or count")
        if self.enemy_spawns is not None and (
                not isinstance(self.enemy_spawns, tuple) or len(self.enemy_spawns) > MAX_MARKERS
                or not all(isinstance(item, EnemySpawn) for item in self.enemy_spawns)):
            raise DocumentError("invalid enemy spawn data or count")
        if self.gather_points is not None and (
                not isinstance(self.gather_points, tuple) or len(self.gather_points) > MAX_MARKERS
                or not all(isinstance(item, GatherPoint) for item in self.gather_points)):
            raise DocumentError("invalid gather point data or count")
        ids = [item.id for item in self.markers]
        if len(ids) != len(set(ids)):
            raise DocumentError("duplicate stable marker ID")
        if not isinstance(self.environment, RegionEnvironment):
            raise DocumentError("invalid region environment")
        if self.template_ladder is not None:
            object.__setattr__(self, "template_ladder", validate_vector(self.template_ladder, -MAX_GEOMETRY))

    @property
    def markers(self):
        return (*self.region_points, *self.spawn_points, *(self.enemy_spawns or ()), *(self.gather_points or ()))

    @classmethod
    def from_data(cls, data, *, enemy_spawns=None, gather_points=None):
        """enemy_spawns: True requires the V6 field, False forbids it, None accepts either."""
        expected = cls.__dataclass_fields__.keys() - {"enemy_spawns", "gather_points"}
        if not isinstance(data, dict) or data.keys() - {"enemy_spawns", "gather_points"} != expected:
            raise DocumentError("invalid region design fields")
        if gather_points is not None and ("gather_points" in data) != gather_points:
            raise DocumentError("gather points require Schema V7")
        present = "enemy_spawns" in data
        if enemy_spawns is not None and present != enemy_spawns:
            raise DocumentError("enemy spawns require Schema V6")
        fields = {}
        try:
            if "gather_points" in data:
                rows = data["gather_points"]
                if not isinstance(rows, list) or len(rows) > MAX_MARKERS:
                    raise DocumentError("invalid gather_points count")
                fields["gather_points"] = tuple(GatherPoint(**row) for row in rows)
            if present and data["enemy_spawns"] is not None:
                rows = data["enemy_spawns"]
                if not isinstance(rows, list) or len(rows) > MAX_MARKERS:
                    raise DocumentError("invalid enemy_spawns count")
                fields["enemy_spawns"] = tuple(EnemySpawn(**row) for row in rows)
            for name, item_cls in (("region_points", RegionPoint), ("connections", Connection),
                                   ("spawn_points", SpawnPoint)):
                values = data[name]
                if not isinstance(values, list) or len(values) > MAX_MARKERS:
                    raise DocumentError(f"invalid {name} count")
                fields[name] = tuple(item_cls(**row) for row in values)
            return cls(**fields, environment=RegionEnvironment(**data["environment"]),
                       template_ladder=data["template_ladder"])
        except TypeError as error:
            raise DocumentError("invalid region design record") from error
