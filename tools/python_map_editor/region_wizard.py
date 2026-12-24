"""Build the native editor's three adventure layouts in a Python draft."""

from document import MapDocument
from ground_space import MIN_GROUND_HEIGHT
from objects import MIN_SIZE, DocumentError, MapObject, ObjectProperties
from region_design import SPAWN_SLOTS, RegionDesign, RegionEnvironment, RegionPoint, SpawnPoint

TEMPLATES = ("empty", "flat", "platform")


def create_region(region_id, name, width, height, template, slots, environment, known_ids=()):
    draft = MapDocument(region_id, name, width, height)
    if not name.strip():
        raise DocumentError("지역 표시 이름을 입력하세요.")
    if region_id in known_ids:
        raise DocumentError(f"이미 인덱스에 있는 지역 ID입니다. {region_id}")
    if template not in TEMPLATES or type(slots) is not int or not 1 <= slots <= SPAWN_SLOTS:
        raise DocumentError("템플릿 또는 스폰 슬롯 수가 올바르지 않습니다.")
    if not isinstance(environment, RegionEnvironment):
        raise DocumentError("환경 설정이 올바르지 않습니다.")

    def point(x, y):
        return round(x * width / 1200, 3), round(y * height / 600, 3)

    def ledge(key, x, y, w):
        center_x, top = point(x, y - 10)
        span, thickness = point(w, 20)
        thickness = max(MIN_SIZE, min(thickness, span, MIN_GROUND_HEIGHT - 1))
        return MapObject(key, "platform", "terrain", (center_x, top + thickness / 2),
                         (max(MIN_SIZE, span), thickness), properties=ObjectProperties(one_way=True))

    top = point(0, 535)[1]

    def anchor(x):
        # The 34 px player capsule does not scale with the draft dimensions.
        return point(x, 0)[0], round(top - 18, 3)

    base = region_id[:58].rstrip("_")
    design = RegionDesign(
        (RegionPoint("initial_entry", "ENTRY", base + "_entry", anchor(150)),
         RegionPoint("initial_escape", "ESCAPE", base + "_exit", anchor(1050))),
        spawn_points=tuple(SpawnPoint(f"slot_{i}", i, anchor(150 + i * 48)) for i in range(slots)),
        environment=environment, template_ladder=point(490, 454) if template == "platform" else None,
    )
    objects = ()
    if template != "empty":
        # Preserve the authored surface and spawn heights at every map size.
        thickness = min(width, max(MIN_GROUND_HEIGHT, round(height / 10, 3)))
        objects = (MapObject("flat_ground", "platform", "terrain",
                             (width / 2, top + thickness / 2), (width, thickness)),)
    if template == "platform":
        objects += (ledge("low_platform", 490, 444, 200), ledge("high_platform", 800, 365, 220))
    return MapDocument(draft.region_id, draft.display_name, draft.width, draft.height, objects=objects, design=design)
