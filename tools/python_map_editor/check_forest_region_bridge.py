"""Round-trip the Forest Trail, enemy spawns included, through the Godot bridge in an isolated project snapshot."""

import argparse
from dataclasses import replace
import json
from pathlib import Path
from threading import Event

from document import decode, encode
from godot_bridge import BridgeError, GodotSession, ProjectSettings
from region_design import EnemySpawn, GatherPoint
from terrain_atlas import discover_themes

FOREST = "data/content/regions/forest_region.tres"
THEMES = {"forest_grass_dirt", "forest_soil", "forest_tree_root", "forest_fallen_log"}
ENEMY_SPAWNS = {"SpawnPoints/LedgeBeetle": "sewer_beetle", "SpawnPoints/HollowFrog": "frog",
                "SpawnPoints/TrailBeetle": "sewer_beetle", "SpawnPoints/EastFrog": "frog",
                "SpawnPoints/FernBeetle": "sewer_beetle", "SpawnPoints/BrookFrog": "frog",
                "SpawnPoints/RidgeBeetle": "sewer_beetle", "SpawnPoints/OrchardFrog": "frog"}


def enemy_spawns(receipt):
    """Enemy markers are outside the Python document; the bridge must carry them through untouched."""
    found = {}
    for path, node in receipt["scene_state"]["nodes"].items():
        enemy = node.get("properties", {}).get("enemy_id")
        if enemy is not None:
            found[path] = (str(enemy).lstrip("&").strip('"'), node)
    return found


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, required=True)
    parser.add_argument("--artifacts", type=Path, required=True)
    args = parser.parse_args()
    settings = ProjectSettings(Path.cwd(), args.godot, args.artifacts)
    themes, errors = discover_themes(settings.project)
    assert not errors and THEMES <= set(themes), (errors, sorted(themes))
    with GodotSession(settings, Event(), print) as session:
        draft, original = session.import_region(FOREST, design=True)
        assert draft.region_id == "forest_region" and draft.design is not None
        payload = encode(draft)
        assert json.loads(payload)["schema_version"] == 8 and decode(payload) == draft
        authored = {row.spawn_id: row for row in draft.design.enemy_spawns}
        assert {key: (row.enemy_id, row.enabled) for key, row in authored.items()} == {
            "forest_beetle_ledge": ("sewer_beetle", True), "forest_frog_hollow": ("frog", True),
            "forest_beetle_trail": ("sewer_beetle", True), "forest_frog_east": ("frog", True),
            "forest_fern": ("sewer_beetle", True), "forest_brook": ("frog", True),
            "forest_ridge": ("sewer_beetle", True), "forest_orchard": ("frog", True)}
        assert authored["forest_frog_hollow"].position == (1100, 565)
        assert all(row.depth != 0 for row in authored.values())
        assert all(row.depth is not None for row in draft.design.gather_points)
        platforms = [item for item in draft.objects if item.type == "platform"]
        decorations = [item for item in draft.objects if item.type == "decoration"]
        assert len(platforms) == 33 and len(decorations) == 25, (len(platforms), len(decorations))
        assert {item.properties.terrain.theme_id for item in platforms} == THEMES
        assert all(item.properties.terrain == themes[item.properties.terrain.theme_id] for item in platforms)
        assert sum(item.properties.one_way for item in platforms) == 18
        assert {item.properties.texture_path for item in decorations} == {
            "assets/decorations/forest/bush.png", "assets/decorations/forest/mushroom.png"}
        points = {(item.kind, item.point_id) for item in draft.design.region_points}
        assert points == {("ENTRY", "forest_trail"), ("ESCAPE", "forest_trail"), ("ESCAPE", "forest_overlook"),
                          ("ESCAPE", "mouse_village")}
        assert sorted(item.spawn_index for item in draft.design.spawn_points) == [0, 1, 2, 3]
        assert draft.design.environment.path == "res://world/environment/presets/forest_environment.tres"
        before = enemy_spawns(original)
        assert {path: enemy for path, (enemy, _) in before.items()} == ENEMY_SPAWNS, before

        # Saving an untouched draft must leave both files byte-identical.
        _, unchanged = session.stage_design(draft)
        for field in ("scene_hash", "region_hash", "scene_state", "scene_uid", "region_uid", "definition_state"):
            assert original[field] == unchanged[field], field

        # Omitting managed groups must preserve their authored depths. Decorations
        # still carry Z, so even a terrain-only edit now uses V8.
        gather_ids = {row.id for row in draft.design.gather_points}
        assert len(gather_ids) == 19
        source = replace(draft.source, bindings=tuple(b for b in draft.source.bindings if b.id not in gather_ids))
        without_gathers = replace(draft, source=source, design=replace(draft.design, gather_points=None))
        _, receipt = session.stage_design(without_gathers)
        assert receipt["scene_hash"] == original["scene_hash"]
        # Reconstruct the pre-depth V6 encoding separately.
        defaults = tuple(replace(item, depth=None) for item in draft.objects)
        spawns = tuple(replace(row, depth=0) for row in draft.design.enemy_spawns)
        v6 = replace(without_gathers, objects=defaults, design=replace(without_gathers.design, enemy_spawns=spawns))
        assert json.loads(encode(v6))["schema_version"] == 6 and decode(encode(v6)) == v6
        enemy_ids = {row.id for row in draft.design.enemy_spawns} | gather_ids
        legacy_source = replace(draft.source, bindings=tuple(item for item in draft.source.bindings if item.id not in enemy_ids))
        legacy = replace(draft, source=legacy_source, design=replace(draft.design, enemy_spawns=None, gather_points=None))
        assert json.loads(encode(legacy))["schema_version"] == 8 and b"enemy_spawns" not in encode(legacy)
        v5 = replace(legacy, objects=defaults)
        assert json.loads(encode(v5))["schema_version"] == 5 and decode(encode(v5)) == v5
        staged_legacy, legacy_receipt = session.stage_design(legacy)
        assert staged_legacy.design.enemy_spawns is None
        for field in ("scene_hash", "region_hash", "scene_state", "definition_state"):
            assert original[field] == legacy_receipt[field], field

        # Edit terrain, decoration and a marker without touching the enemy list.
        log = next(item for item in platforms if item.properties.terrain.theme_id == "forest_fallen_log")
        bush = next(item for item in decorations if item.properties.texture_path.endswith("bush.png"))
        overlook = next(item for item in draft.design.region_points if item.point_id == "forest_overlook")
        moved_log = replace(log, position=(log.position[0] + 16, log.position[1]), size=(log.size[0] + 32, log.size[1]))
        moved_bush = replace(bush, position=(bush.position[0] + 24, bush.position[1]))
        moved_point = replace(overlook, position=(overlook.position[0] - 20, overlook.position[1]))
        objects = tuple({log.id: moved_log, bush.id: moved_bush}.get(item.id, item) for item in draft.objects)
        design = replace(draft.design, region_points=tuple(moved_point if item.id == overlook.id else item
                                                           for item in draft.design.region_points))
        edited, receipt = session.stage_design(replace(draft, objects=objects, design=design))
        assert receipt["runtime"]["overall"] in ("PASS", "PASS_WITH_WARNINGS"), receipt["runtime"]
        assert receipt["scene_hash"] != original["scene_hash"] and receipt["node_count"] == original["node_count"]
        assert receipt["scene_uid"] == draft.source.scene_uid and receipt["region_uid"] == draft.source.region_uid
        after = enemy_spawns(receipt)
        assert {path: node for path, (_, node) in after.items()} == {path: node for path, (_, node) in before.items()}
        assert edited.design.enemy_spawns == draft.design.enemy_spawns
        reloaded = {item.id: item for item in edited.objects}
        assert reloaded[log.id].size == moved_log.size and reloaded[log.id].position == moved_log.position
        assert reloaded[log.id].properties.terrain == log.properties.terrain
        assert reloaded[bush.id].position == moved_bush.position
        assert decode(encode(edited)) == edited

        session.assert_source_unchanged()

    # Schema V6: move, retype, disable, remove and add enemy spawns from the Python document.
    # One session stages one edit of its import, so this starts from a fresh snapshot.
    with GodotSession(settings, Event(), print) as session:
        draft, original = session.import_region(FOREST, design=True)
        authored = {row.spawn_id: row for row in draft.design.enemy_spawns}
        hollow, ledge, trail, east = (authored[key] for key in
                                      ("forest_frog_hollow", "forest_beetle_ledge", "forest_beetle_trail", "forest_frog_east"))
        # Invalid enemy lists are refused by Godot before anything is written.
        for bad, code in (((replace(hollow, enemy_id="dragon"), ledge, trail, east), "RESOURCE_MISSING"),
                          ((hollow, replace(ledge, spawn_id=hollow.spawn_id), trail, east), "INVALID_DOCUMENT")):
            try:
                session.stage_design(replace(draft, design=replace(draft.design, enemy_spawns=bad)))
            except BridgeError as error:
                assert error.code == code, error
            else:
                raise AssertionError(f"bridge accepted an invalid enemy spawn list: {code}")
        added = EnemySpawn("enemy_python_added", "forest_beetle_west", "sewer_beetle", (480, 525))
        wanted = (replace(hollow, position=(1160, 565)), replace(ledge, enemy_id="frog", spawn_id="forest_frog_ledge"),
                  replace(trail, enabled=False), added, *(authored[key] for key in
                  ("forest_fern", "forest_brook", "forest_ridge", "forest_orchard")))
        spawned, receipt = session.stage_design(replace(draft, design=replace(draft.design, enemy_spawns=wanted)))
        assert receipt["runtime"]["overall"] in ("PASS", "PASS_WITH_WARNINGS"), receipt["runtime"]
        assert {row.id: row for row in spawned.design.enemy_spawns} == {row.id: row for row in wanted}
        nodes = set(enemy_spawns(receipt))
        assert nodes == {"SpawnPoints/HollowFrog", "SpawnPoints/LedgeBeetle", "SpawnPoints/TrailBeetle",
                         "SpawnPoints/RTC_enemy_python_added", "SpawnPoints/FernBeetle", "SpawnPoints/BrookFrog",
                         "SpawnPoints/RidgeBeetle", "SpawnPoints/OrchardFrog"}, sorted(nodes)
        assert receipt["node_count"] == original["node_count"]
        assert receipt["scene_uid"] == draft.source.scene_uid and receipt["region_uid"] == draft.source.region_uid
        assert spawned.objects == draft.objects and spawned.design.region_points == draft.design.region_points
        assert json.loads(encode(spawned))["schema_version"] == 8 and decode(encode(spawned)) == spawned
        session.assert_source_unchanged()
    # Exercise the scripted GatherPoints parent, preserving flipped and scaled markers.
    with GodotSession(settings, Event(), print) as session:
        draft, original = session.import_region(FOREST, design=True)
        rows = {p.interaction_id: p for p in draft.design.gather_points}
        oak = rows["forest_bark_hollow"]
        assert oak.item_id == "tree_bark" and oak.amount == 2
        for bad, code in ((replace(oak, item_id="nonexistent_resource"), "RESOURCE_MISSING"),
                          (replace(oak, interaction_id="forest_trail"), "INVALID_DOCUMENT")):
            try:
                session.stage_design(replace(draft, design=replace(draft.design, gather_points=(bad,))))
            except BridgeError as error:
                assert error.code == code, error
            else:
                raise AssertionError(f"accepted invalid gather point: {bad}")
        rows.pop("forest_pebbles_east")
        rows[oak.interaction_id] = replace(oak, interaction_id="edited_oak", position=(1050, 545),
                                           amount=5, item_id="clean_pebble", enabled=False)
        added = GatherPoint("gather_added", "new_bark", "tree_bark", (1880, 505), 3)
        wanted = (*rows.values(), added)
        staged, receipt = session.stage_design(replace(draft, design=replace(draft.design, gather_points=wanted)))
        assert {p.id: p for p in staged.design.gather_points} == {p.id: p for p in wanted}
        assert staged.design.enemy_spawns == draft.design.enemy_spawns
        assert receipt["node_count"] == original["node_count"]
        assert decode(encode(staged)) == staged
        assert receipt["runtime"]["overall"] in ("PASS", "PASS_WITH_WARNINGS")
        session.assert_source_unchanged()
    print("FOREST REGION BRIDGE PASS")


if __name__ == "__main__":
    main()
