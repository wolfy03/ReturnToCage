extends RefCounted
## Stage-10 sprite asset pipeline. Covers the path from an authored manifest to
## the SpriteFrames the game ships, and the rules that keep art swaps from
## reaching gameplay.
##
## Synthetic sheets keep the builder contract deterministic, while the shipped
## manifest/profile assertions lock the active production hamster resources.

const PLAYER_ANIMATION_PROFILE := preload("res://presentation/player/player_animation_profile.tres")
const PLAYER_SPRITE_MANIFEST := preload("res://assets/characters/player_hamster/player_hamster_sprite_manifest.tres")
const PLAYER_SPRITE_FRAMES := preload("res://assets/characters/player_hamster/player_hamster_sprite_frames.tres")
const CELL := 16

func run(t: Node) -> void:
	_test_entry_validation(t)
	_test_manifest_validation(t)
	_test_builder_slicing(t)
	_test_builder_metadata(t)
	_test_determinism(t)
	_test_production_signature(t)
	_test_build_policy(t)
	_test_canonical_paths(t)
	_test_error_aggregation(t)
	_test_pipeline_states(t)
	_test_save_round_trip(t)
	_test_frame_integrity(t)
	_test_shipped_profile_state(t)
	await _test_presentation_transform(t)

## A sheet whose cells are each a flat, distinct colour, so a frame landing in
## the wrong cell is visible as a wrong colour rather than as a subtle offset.
func _sheet_texture(columns: int, rows: int) -> ImageTexture:
	var image := Image.create(columns * CELL, rows * CELL, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	for row in rows:
		for column in columns:
			var index := row * columns + column
			image.fill_rect(
				Rect2i(column * CELL, row * CELL, CELL, CELL),
				_cell_color(index)
			)
	return ImageTexture.create_from_image(image)

## Exact 8-bit channel values, so a colour survives the round trip through an
## RGBA8 image without the comparison having to allow for rounding.
func _cell_color(index: int) -> Color:
	return Color8(16 * index + 8, 64, 128, 255)

func _entry(semantic: StringName, columns: int = 4, rows: int = 2, frame_count: int = 8) -> PlayerSpriteAnimationEntry:
	var entry := PlayerSpriteAnimationEntry.new()
	entry.semantic_name = semantic
	entry.texture = _sheet_texture(columns, rows)
	entry.columns = columns
	entry.rows = rows
	entry.frame_count = frame_count
	entry.fps = 12.0
	entry.loop = true
	return entry

func _complete_manifest() -> PlayerSpriteManifest:
	var manifest := PlayerSpriteManifest.new()
	var entries: Array[PlayerSpriteAnimationEntry] = []
	for semantic in PlayerSpriteManifest.REQUIRED_SEMANTICS:
		var entry := _entry(semantic)
		entry.loop = not String(semantic).begins_with("attack_")
		entries.append(entry)
	manifest.animations = entries
	return manifest

func _has(errors: PackedStringArray, needle: String) -> bool:
	for error in errors:
		if error.findn(needle) >= 0:
			return true
	return false

func _test_entry_validation(t: Node) -> void:
	var entry := _entry(&"run")
	t.assert_true(entry.validation_errors().is_empty(), "a 4x2 eight-frame entry validates")
	t.assert_equal(entry.frame_size(), Vector2i(CELL, CELL), "frame size divides the sheet evenly")
	t.assert_true(not "id" in entry, "PlayerSpriteAnimationEntry is a plain Resource, not registry content")

	var unnamed := _entry(&"run")
	unnamed.semantic_name = &""
	t.assert_true(_has(unnamed.validation_errors(), "semantic_name"), "an unnamed entry is rejected")

	var textureless := _entry(&"run")
	textureless.texture = null
	t.assert_true(_has(textureless.validation_errors(), "texture is missing"), "an entry without a texture is rejected")

	var overflowing := _entry(&"run")
	overflowing.frame_count = 9
	t.assert_true(_has(overflowing.validation_errors(), "exceeds"), "more frames than grid cells is rejected")

	# An uneven grid would silently shift every frame after the first.
	var ragged := PlayerSpriteAnimationEntry.new()
	ragged.semantic_name = &"run"
	var ragged_image := Image.create(63, 32, false, Image.FORMAT_RGBA8)
	ragged_image.fill(Color.TRANSPARENT)
	ragged.texture = ImageTexture.create_from_image(ragged_image)
	ragged.columns = 4
	ragged.rows = 2
	ragged.frame_count = 8
	t.assert_true(_has(ragged.validation_errors(), "not divisible by 4 columns"), "a width the columns do not divide is rejected")
	t.assert_equal(ragged.frame_size(), Vector2i.ZERO, "an uneven sheet reports no frame size")
	ragged.columns = 3
	t.assert_true(_has(ragged.validation_errors(), "not divisible by 2 rows") == false, "63x32 divides into 3 columns and 2 rows")

	for invalid_fps in [0.0, -4.0, NAN, INF]:
		var broken := _entry(&"run")
		broken.fps = invalid_fps
		t.assert_true(_has(broken.validation_errors(), "fps"), "fps %s is rejected" % invalid_fps)

	# Fewer frames than cells is normal authoring, not an error.
	var partial := _entry(&"jump", 4, 2, 6)
	t.assert_true(partial.validation_errors().is_empty(), "a six-frame clip on a 4x2 sheet validates")
	t.assert_equal(partial.region_for(5), Rect2(CELL, CELL, CELL, CELL), "frame 5 is the second cell of the second row")
	t.assert_equal(partial.region_for(6), Rect2(), "cells past frame_count have no region")

	# The production canvas is advisory: a different one warns, it does not fail.
	t.assert_true(not partial.preferred_layout_warnings().is_empty(), "a non-production frame canvas warns")
	var production := PlayerSpriteAnimationEntry.new()
	production.semantic_name = &"idle"
	var production_image := Image.create(
		PlayerSpriteAnimationEntry.PREFERRED_SHEET_SIZE.x,
		PlayerSpriteAnimationEntry.PREFERRED_SHEET_SIZE.y,
		false,
		Image.FORMAT_RGBA8
	)
	production_image.fill(Color.TRANSPARENT)
	production.texture = ImageTexture.create_from_image(production_image)
	t.assert_true(production.validation_errors().is_empty(), "the canonical 1024x512 4x2 sheet validates")
	t.assert_equal(production.frame_size(), PlayerSpriteAnimationEntry.PREFERRED_FRAME_SIZE, "the canonical sheet cuts into 256x256 frames")
	t.assert_true(production.preferred_layout_warnings().is_empty(), "the canonical sheet raises no warning")

func _test_manifest_validation(t: Node) -> void:
	var empty := PlayerSpriteManifest.new()
	t.assert_true(_has(empty.validation_errors(), "at least one"), "an empty manifest is rejected")

	var manifest := _complete_manifest()
	t.assert_true(manifest.validation_errors().is_empty(), "a complete manifest validates")
	t.assert_true(manifest.production_readiness_errors().is_empty(), "a complete manifest is production ready")
	t.assert_true(manifest.missing_required_semantics().is_empty(), "a complete manifest is missing no clip")
	t.assert_equal(manifest.entry(&"idle").semantic_name, &"idle", "entries are found by semantic name")
	t.assert_true(manifest.entry(&"nonexistent") == null, "an unknown semantic has no entry")
	t.assert_true(not "id" in manifest, "PlayerSpriteManifest is a plain Resource, not registry content")

	var duplicated := _complete_manifest()
	duplicated.animations.append(_entry(&"idle"))
	t.assert_true(_has(duplicated.validation_errors(), "duplicate"), "a duplicated semantic is rejected")

	var with_null := _complete_manifest()
	with_null.animations.append(null)
	t.assert_true(_has(with_null.validation_errors(), "is null"), "a null entry is rejected")

	# Partial art is structurally fine; it simply is not ready to ship. Keeping
	# these separate is what lets the placeholder stay until every clip exists.
	var partial := PlayerSpriteManifest.new()
	partial.animations = [_entry(&"idle"), _entry(&"run"), _entry(&"attack_1")] as Array[PlayerSpriteAnimationEntry]
	t.assert_true(partial.validation_errors().is_empty(), "a partial manifest is still buildable")
	t.assert_true(not partial.production_readiness_errors().is_empty(), "a partial manifest is not production ready")
	var missing := partial.missing_required_semantics()
	t.assert_equal(missing.size(), PlayerSpriteManifest.REQUIRED_SEMANTICS.size() - 3, "every absent required clip is reported")
	t.assert_true(missing.has(&"death") and missing.has(&"attack_3"), "the report names the clips that are absent")

	# The manifest's authority stops at the sheet. Facing and visual transform are
	# runtime presentation and live in exactly one place, so nobody can tune a
	# value here that never reaches the screen.
	for absent: String in ["faces_right_by_default", "visual_scale", "visual_position", "visual_offset"]:
		t.assert_true(not absent in manifest, "the manifest does not own '%s'" % absent)
	var profile := CharacterAnimationProfile.new()
	for owned: String in ["faces_right_by_default", "visual_scale", "visual_offset"]:
		t.assert_true(owned in profile, "the animation profile owns '%s'" % owned)
	for invalid_scale: Vector2 in [Vector2.ZERO, Vector2(-1.0, 1.0), Vector2(1.0, NAN), Vector2(INF, 1.0)]:
		var scaled := CharacterAnimationProfile.new()
		scaled.visual_scale = invalid_scale
		t.assert_true(_has(scaled.validation_errors(), "visual_scale"), "profile visual_scale %s is rejected" % invalid_scale)
	var offset_profile := CharacterAnimationProfile.new()
	offset_profile.visual_offset = Vector2(NAN, 0.0)
	t.assert_true(_has(offset_profile.validation_errors(), "visual_offset"), "a non-finite profile visual_offset is rejected")

func _test_builder_slicing(t: Node) -> void:
	var manifest := PlayerSpriteManifest.new()
	manifest.animations = [_entry(&"run")] as Array[PlayerSpriteAnimationEntry]
	var frames := PlayerSpriteFramesBuilder.build(manifest)
	t.assert_true(frames != null, "a valid manifest builds")
	t.assert_true(not frames.has_animation(&"default"), "the builder drops SpriteFrames' default clip")
	t.assert_equal(frames.get_frame_count(&"run"), 8, "every authored frame is added")

	# Row-major, explicitly: the top-right cell is frame 3 and the second row
	# starts at frame 4. Nothing infers snake ordering from the sheet.
	var expected := [
		Rect2(0, 0, CELL, CELL), Rect2(CELL, 0, CELL, CELL),
		Rect2(CELL * 2, 0, CELL, CELL), Rect2(CELL * 3, 0, CELL, CELL),
		Rect2(0, CELL, CELL, CELL), Rect2(CELL, CELL, CELL, CELL),
		Rect2(CELL * 2, CELL, CELL, CELL), Rect2(CELL * 3, CELL, CELL, CELL),
	]
	var atlas_image := (manifest.animations[0].texture as ImageTexture).get_image()
	for index in 8:
		var texture := frames.get_frame_texture(&"run", index) as AtlasTexture
		t.assert_true(texture != null, "frame %d is an AtlasTexture" % index)
		t.assert_equal(texture.region, expected[index], "frame %d is cut from its row-major cell" % index)
		t.assert_true(texture.atlas == manifest.animations[0].texture, "frame %d shares the one sheet texture" % index)
		var sampled := atlas_image.get_pixelv(Vector2i(texture.region.position) + Vector2i(CELL / 2, CELL / 2))
		t.assert_true(sampled.is_equal_approx(_cell_color(index)), "frame %d carries its own cell's pixels" % index)

	var partial := PlayerSpriteManifest.new()
	partial.animations = [_entry(&"jump", 4, 2, 6)] as Array[PlayerSpriteAnimationEntry]
	var partial_frames := PlayerSpriteFramesBuilder.build(partial)
	t.assert_equal(partial_frames.get_frame_count(&"jump"), 6, "unused grid cells produce no frames")

	var invalid := PlayerSpriteManifest.new()
	invalid.animations = [_entry(&"run")] as Array[PlayerSpriteAnimationEntry]
	invalid.animations[0].texture = null
	t.assert_true(PlayerSpriteFramesBuilder.build(invalid) == null, "an invalid manifest builds nothing")
	t.assert_true(PlayerSpriteFramesBuilder.build(null) == null, "a null manifest builds nothing")

func _test_builder_metadata(t: Node) -> void:
	var manifest := _complete_manifest()
	manifest.animations.append(_entry(&"shoot"))
	manifest.entry(&"run").fps = 14.0
	manifest.entry(&"idle").fps = 9.0
	manifest.entry(&"death").loop = false
	var frames := PlayerSpriteFramesBuilder.build(manifest)
	t.assert_true(frames != null, "the complete manifest builds")

	var names := frames.get_animation_names()
	t.assert_equal(names.size(), manifest.animations.size(), "every authored clip reaches the SpriteFrames")
	for semantic in PlayerSpriteManifest.REQUIRED_SEMANTICS:
		t.assert_true(frames.has_animation(semantic), "clip '%s' exists" % semantic)
		t.assert_true(frames.get_frame_count(semantic) > 0, "clip '%s' has frames" % semantic)
	t.assert_true(is_equal_approx(frames.get_animation_speed(&"run"), 14.0), "authored fps reaches the clip")
	t.assert_true(is_equal_approx(frames.get_animation_speed(&"idle"), 9.0), "each clip keeps its own fps")
	t.assert_true(frames.get_animation_loop(&"run"), "a looping clip stays looping")
	t.assert_true(not frames.get_animation_loop(&"death"), "a one-shot clip does not loop")
	t.assert_true(not frames.get_animation_loop(&"attack_1"), "attack clips are one-shot")

	# The generated clip names are exactly what the shipped profile maps.
	var profile := PLAYER_ANIMATION_PROFILE as CharacterAnimationProfile
	for semantic: StringName in [
		profile.idle_animation, profile.run_animation, profile.jump_animation,
		profile.fall_animation, profile.climb_animation, profile.climb_idle_animation,
		profile.dodge_animation, profile.hurt_animation, profile.death_animation,
	]:
		t.assert_true(frames.has_animation(semantic), "the profile's '%s' name exists in a built SpriteFrames" % semantic)
	for binding in profile.attack_bindings:
		t.assert_true(frames.has_animation(binding.animation_name), "the profile's '%s' attack clip exists in a built SpriteFrames" % binding.animation_name)

func _test_determinism(t: Node) -> void:
	var manifest := _complete_manifest()
	var first := PlayerSpriteFramesBuilder.build(manifest)
	var second := PlayerSpriteFramesBuilder.build(manifest)
	t.assert_true(first != null and second != null, "the determinism fixture builds twice")
	t.assert_true(first != second, "each build produces its own resource")
	t.assert_equal(
		PlayerSpriteFramesBuilder.describe(first),
		PlayerSpriteFramesBuilder.describe(second),
		"the same manifest always produces the same clips, order, regions, fps and loops"
	)

	# Reordering the manifest is an authoring change and must be visible.
	var reordered := _complete_manifest()
	reordered.entry(&"idle").fps = 30.0
	t.assert_true(
		PlayerSpriteFramesBuilder.describe(first) != PlayerSpriteFramesBuilder.describe(PlayerSpriteFramesBuilder.build(reordered)),
		"a changed manifest produces a different build"
	)

## A partial manifest with a named subset of clips, for the states and policies
## that only exist because production art can arrive in pieces.
func _partial_manifest() -> PlayerSpriteManifest:
	var manifest := PlayerSpriteManifest.new()
	manifest.animations = [_entry(&"idle"), _entry(&"run"), _entry(&"attack_1")] as Array[PlayerSpriteAnimationEntry]
	return manifest

func _test_production_signature(t: Node) -> void:
	var manifest := _complete_manifest()
	var first := PlayerSpriteFramesBuilder.build(manifest)
	t.assert_equal(
		PlayerSpriteFramesBuilder.production_signature(first),
		PlayerSpriteFramesBuilder.production_signature(PlayerSpriteFramesBuilder.build(manifest)),
		"the production signature of two builds of one manifest matches"
	)

	# describe() compares regions and playback, which cannot tell one sheet from
	# another of the same size. The production signature records which texture
	# each frame came from, so a swapped source sheet is visible.
	var swapped := _complete_manifest()
	var replacement := _sheet_texture(4, 2)
	replacement.take_over_path("res://test_swapped_run_sheet.tres")
	swapped.entry(&"run").texture = replacement
	var swapped_frames := PlayerSpriteFramesBuilder.build(swapped)
	t.assert_equal(
		PlayerSpriteFramesBuilder.describe(first),
		PlayerSpriteFramesBuilder.describe(swapped_frames),
		"describe() cannot tell two same-sized source sheets apart"
	)
	t.assert_true(
		PlayerSpriteFramesBuilder.production_signature(first)
			!= PlayerSpriteFramesBuilder.production_signature(swapped_frames),
		"the production signature catches a swapped source sheet"
	)

	var retimed := _complete_manifest()
	retimed.entry(&"idle").fps = 30.0
	t.assert_true(
		PlayerSpriteFramesBuilder.production_signature(first)
			!= PlayerSpriteFramesBuilder.production_signature(PlayerSpriteFramesBuilder.build(retimed)),
		"the production signature catches a changed fps"
	)

	# fps belongs to the clip, but Godot also stores a per-frame multiplier that
	# the editor lets someone change on a single frame. Nothing in the manifest
	# produces that, so a rebuild would not reproduce it: the signature has to
	# see it, or a hand-retimed generated resource passes the repository check.
	var hand_edited := PlayerSpriteFramesBuilder.build(_complete_manifest())
	t.assert_equal(
		PlayerSpriteFramesBuilder.production_signature(first),
		PlayerSpriteFramesBuilder.production_signature(hand_edited),
		"an untouched rebuild still matches before the hand edit"
	)
	hand_edited.set_frame(&"idle", 2, hand_edited.get_frame_texture(&"idle", 2), 2.5)
	t.assert_true(
		PlayerSpriteFramesBuilder.production_signature(first)
			!= PlayerSpriteFramesBuilder.production_signature(hand_edited),
		"the production signature catches a hand-edited frame duration"
	)
	t.assert_equal(
		PlayerSpriteFramesBuilder.describe(first),
		PlayerSpriteFramesBuilder.describe(hand_edited),
		"describe() cannot see a per-frame duration edit"
	)

func _test_build_policy(t: Node) -> void:
	var preview_output := "user://player_hamster_preview_frames.tres"
	var production_output := PlayerSpriteBuildPolicy.DEFAULT_OUTPUT
	var production_manifest := PlayerSpriteBuildPolicy.DEFAULT_MANIFEST
	var other_manifest := "res://sandbox/experiment_manifest.tres"

	# No manifest is the state the project is in, and it is not a failure.
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(null, production_manifest, production_output, false).is_skip(),
		"no manifest skips the build"
	)
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(null, production_manifest, preview_output, true).is_skip(),
		"no manifest skips a preview build too"
	)

	# "Nothing is committed there yet" and "that is not a path this tool can
	# use" are different answers, and with no art committed every unusable path
	# loads nothing. If existence were checked first, a mistyped argument would
	# come back as a clean skip and exit 0.
	for bad_manifest in ["", "C:/invalid_manifest.tres", "/tmp/manifest.tres", "manifest.tres"]:
		var verdict := PlayerSpriteBuildPolicy.decide(null, bad_manifest, production_output, false)
		t.assert_true(verdict.is_reject(), "'%s' is refused even with no manifest committed" % bad_manifest)
		t.assert_true(verdict.reason.findn("--manifest") >= 0, "the refusal names the argument at fault")
	for bad_output in ["", "/tmp/frames.tres", "C:/frames.tres", "frames.tres"]:
		var verdict := PlayerSpriteBuildPolicy.decide(null, production_manifest, bad_output, false)
		t.assert_true(verdict.is_reject(), "output '%s' is refused even with no manifest committed" % bad_output)
		t.assert_true(verdict.reason.findn("--output") >= 0, "the refusal names the argument at fault")

	# An equivalent spelling of a usable path is still a usable path, so the
	# repository's real state — valid defaults, nothing committed yet — stays a
	# skip rather than becoming a refusal.
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(
			null,
			"res://assets/characters/player_hamster/tmp/../player_hamster_sprite_manifest.tres",
			"res://assets/characters/player_hamster/./player_hamster_sprite_frames.tres",
			false
		).is_skip(),
		"equivalent spellings of the default paths still skip when nothing is committed"
	)

	var complete := _complete_manifest()
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(complete, production_manifest, production_output, false).is_build(),
		"the production manifest builds to the production path"
	)

	# The shipped resource is what CI regenerates from the shipped manifest and
	# diffs. A build from anywhere else may be perfectly valid and still must
	# not become that file, or the next check calls it stale.
	var foreign := PlayerSpriteBuildPolicy.decide(complete, other_manifest, production_output, false)
	t.assert_true(foreign.is_reject(), "a non-default manifest may not write the production path")
	t.assert_true(foreign.reason.findn(other_manifest) >= 0, "the refusal names the manifest that was refused")
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(complete, other_manifest, production_output, true).is_reject(),
		"a non-default manifest is refused the production path as a preview too"
	)
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(complete, other_manifest, preview_output, false).is_build(),
		"a complete non-default manifest builds to its own output"
	)
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(_partial_manifest(), other_manifest, preview_output, true).is_build(),
		"an incomplete non-default manifest previews to its own output"
	)

	# The rule that matters: an incomplete manifest must never become the shipped
	# resource, because the repository would then claim art it does not have.
	var partial := _partial_manifest()
	var rejected := PlayerSpriteBuildPolicy.decide(partial, production_manifest, production_output, false)
	t.assert_true(rejected.is_reject(), "a production build refuses an incomplete manifest")
	t.assert_true(rejected.reason.findn("missing") >= 0, "the refusal names what is missing")
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(partial, production_manifest, preview_output, true).is_build(),
		"an incomplete manifest previews to its own output"
	)
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(partial, production_manifest, production_output, true).is_reject(),
		"a preview build may not write the production path"
	)
	# Even a complete manifest loses the shipped path once the build is declared
	# a preview: the flag is how someone says this output is not the real thing.
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(complete, production_manifest, production_output, true).is_reject(),
		"the preview flag never writes the production path, complete or not"
	)
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(complete, production_manifest, preview_output, true).is_build(),
		"a complete manifest may still be previewed elsewhere"
	)

	var broken := _complete_manifest()
	broken.animations[0].texture = null
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(broken, production_manifest, preview_output, true).is_reject(),
		"a structurally invalid manifest never builds"
	)

## Two spellings of one file must not be two files to the policy, or every rule
## about which build may write the shipped resource is one `../` from useless.
func _test_canonical_paths(t: Node) -> void:
	var production := PlayerSpriteBuildPolicy.DEFAULT_OUTPUT
	var canonical := PlayerSpriteBuildPolicy.canonical_resource_path(production)
	t.assert_equal(canonical, production, "the shipped output constant is already canonical")
	t.assert_equal(
		PlayerSpriteBuildPolicy.canonical_resource_path(PlayerSpriteBuildPolicy.DEFAULT_MANIFEST),
		PlayerSpriteBuildPolicy.DEFAULT_MANIFEST,
		"the shipped manifest constant is already canonical"
	)

	var directory := "res://assets/characters/player_hamster"
	var equivalents: Array[String] = [
		production,
		"%s/./player_hamster_sprite_frames.tres" % directory,
		"%s/tmp/../player_hamster_sprite_frames.tres" % directory,
		"%s/a/b/../../player_hamster_sprite_frames.tres" % directory,
		"res://assets//characters/player_hamster/player_hamster_sprite_frames.tres",
		"res://./assets/characters/player_hamster//./player_hamster_sprite_frames.tres",
	]
	for spelling in equivalents:
		t.assert_equal(
			PlayerSpriteBuildPolicy.canonical_resource_path(spelling),
			canonical,
			"'%s' resolves to the shipped output" % spelling
		)
		t.assert_true(
			PlayerSpriteBuildPolicy.is_production_output(spelling),
			"'%s' is recognised as the production output" % spelling
		)

	# Nearby paths that genuinely are not the shipped resource.
	for spelling in [
		"user://player_hamster_sprite_frames.tres",
		"res://assets/characters/player_hamster/tmp/player_hamster_sprite_frames.tres",
		"res://assets/characters/player_hamster/player_hamster_sprite_frames_v2.tres",
	]:
		t.assert_true(
			not PlayerSpriteBuildPolicy.is_production_output(spelling),
			"'%s' is not the production output" % spelling
		)
	# res:// and user:// are different roots and must never collapse together.
	t.assert_true(
		PlayerSpriteBuildPolicy.canonical_resource_path("res://a/b.tres")
			!= PlayerSpriteBuildPolicy.canonical_resource_path("user://a/b.tres"),
		"res:// and user:// stay distinct roots"
	)

	# Anything that is not a usable project path is refused rather than guessed
	# at: this tool writes resources, not arbitrary files on the machine.
	for rejected in ["", "player_hamster_sprite_frames.tres", "/etc/passwd", "C:/frames.tres",
			"http://example.com/frames.tres", "res://", "res://../outside.tres"]:
		t.assert_equal(
			PlayerSpriteBuildPolicy.canonical_resource_path(rejected),
			"",
			"'%s' is not a usable project path" % rejected
		)

	var complete := _complete_manifest()
	var production_manifest := PlayerSpriteBuildPolicy.DEFAULT_MANIFEST

	# The bypass this exists to stop: a manifest that is not the shipped one
	# reaching the shipped output by spelling it differently.
	var detour := "res://assets/characters/player_hamster/tmp/../player_hamster_sprite_frames.tres"
	var bypass := PlayerSpriteBuildPolicy.decide(complete, "res://sandbox/experiment_manifest.tres", detour, false)
	t.assert_true(bypass.is_reject(), "a custom manifest cannot reach the shipped output through ../")
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(_partial_manifest(), production_manifest, detour, true).is_reject(),
		"a preview build cannot reach the shipped output through ../ either"
	)

	# And the other direction: the shipped manifest spelled differently is still
	# the shipped manifest, so it keeps the shipped output.
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(
			complete,
			"res://assets/characters/player_hamster/./player_hamster_sprite_manifest.tres",
			detour,
			false
		).is_build(),
		"an equivalent spelling of the shipped manifest still owns the shipped output"
	)

	# A path the tool cannot own is refused before anything is written.
	var unusable := PlayerSpriteBuildPolicy.decide(complete, production_manifest, "/tmp/frames.tres", false)
	t.assert_true(unusable.is_reject(), "a bare filesystem output path is refused")
	t.assert_true(unusable.reason.findn("project path") >= 0, "the refusal says what kind of path is wanted")
	t.assert_true(
		PlayerSpriteBuildPolicy.decide(complete, "sandbox/manifest.tres", "user://frames.tres", false).is_reject(),
		"a manifest path outside the project schemes is refused"
	)

	# The repository check has to resolve paths the same way, or a profile that
	# reaches the generated resource by an equivalent spelling reads as pointing
	# at something else entirely.
	var manifest := _complete_manifest()
	var frames := PlayerSpriteFramesBuilder.build(manifest)
	frames.take_over_path("res://canonical_generated_frames.tres")
	var activated := _production_profile()
	activated.sprite_frames = frames
	t.assert_true(
		PlayerSpritePipelineValidator.state_errors(
			manifest, frames, "res://tmp/../canonical_generated_frames.tres", activated
		).is_empty(),
		"the validator accepts the generated resource reached by an equivalent path"
	)
	var elsewhere := PlayerSpritePipelineValidator.state_errors(
		manifest, frames, "res://a_different_frames.tres", activated
	)
	t.assert_true(
		_has(elsewhere, "instead of the generated"),
		"the validator still reports a profile pointing at a genuinely different resource"
	)

## An author fixing sheets should see every authoring fault in one run, not the
## first one and then the next one after each rebuild.
func _test_error_aggregation(t: Node) -> void:
	var broken := PlayerSpriteManifest.new()
	var duplicate := _entry(&"idle")
	var untextured := _entry(&"run")
	untextured.texture = null
	var mistimed := _entry(&"jump")
	mistimed.fps = 0.0
	broken.animations = [_entry(&"idle"), duplicate, untextured, mistimed] as Array[PlayerSpriteAnimationEntry]

	var errors := broken.validation_errors()
	t.assert_true(_has(errors, "duplicate"), "the duplicate semantic is reported")
	t.assert_true(_has(errors, "run"), "the entry with no texture is reported")
	t.assert_true(_has(errors, "jump"), "the entry with an invalid fps is reported")
	t.assert_true(errors.size() >= 3, "all three authoring faults are reported together")

	# And they survive the trip through the repository check rather than being
	# collapsed into whichever one happened to come first.
	var placeholder := CharacterAnimationProfile.new()
	var state := PlayerSpritePipelineValidator.state_errors(broken, null, "res://generated_frames.tres", placeholder)
	t.assert_true(_has(state, "duplicate"), "the validator reports the duplicate semantic")
	t.assert_true(_has(state, "run"), "the validator reports the untextured entry")
	t.assert_true(_has(state, "jump"), "the validator reports the invalid fps")
	for error in state:
		t.assert_true(error.begins_with("manifest: "), "a broken manifest reports only manifest faults")

	# A manifest missing several clips names all of them, not just the first.
	var missing := _partial_manifest().missing_required_semantics()
	t.assert_equal(missing.size(), 9, "every missing required clip is listed")
	t.assert_true(missing.has(&"death") and missing.has(&"climb"), "the list is the real set of gaps")

	# The same for a profile: a production profile with two bad bindings and a
	# clip that is not there reports all of it.
	var frames := PlayerSpriteFramesBuilder.build(_complete_manifest())
	var profile := _production_profile()
	profile.sprite_frames = frames
	profile.death_animation = &"not_a_clip"
	profile.attack_bindings[0].active_end_frame = profile.attack_bindings[0].startup_end_frame
	profile.attack_bindings[1].animation_name = &"also_not_a_clip"
	var profile_errors := profile.validation_errors()
	t.assert_true(_has(profile_errors, "not_a_clip"), "the missing death clip is reported")
	t.assert_true(_has(profile_errors, "also_not_a_clip"), "the binding pointing at nothing is reported")
	t.assert_true(_has(profile_errors, "active frame range"), "the empty ACTIVE range is reported")
	t.assert_true(profile_errors.size() >= 3, "profile faults are reported together")

## The repository can hold each of the three artefacts independently, and most
## of those combinations are mistakes. Every state is exercised in memory so
## none of this needs committed art.
func _test_pipeline_states(t: Node) -> void:
	var path := "res://generated_frames.tres"

	# A: nothing authored yet. This is where the project is.
	var placeholder := CharacterAnimationProfile.new()
	t.assert_true(
		PlayerSpritePipelineValidator.state_errors(null, null, path, placeholder).is_empty(),
		"state A: no art with a placeholder profile passes"
	)

	# B: art arriving, nothing generated, placeholder still on.
	t.assert_true(
		PlayerSpritePipelineValidator.state_errors(_partial_manifest(), null, path, placeholder).is_empty(),
		"state B: a partial manifest with no generated resource passes"
	)

	# C: a preview artefact parked on the shipped path.
	var partial_frames := PlayerSpriteFramesBuilder.build(_partial_manifest())
	t.assert_true(
		_has(PlayerSpritePipelineValidator.state_errors(_partial_manifest(), partial_frames, path, placeholder), "incomplete"),
		"state C: generated frames from an incomplete manifest fail"
	)

	# D: generated art nobody can rebuild.
	var complete_frames := PlayerSpriteFramesBuilder.build(_complete_manifest())
	t.assert_true(
		_has(PlayerSpritePipelineValidator.state_errors(null, complete_frames, path, placeholder), "no manifest"),
		"state D: generated frames without a manifest fail"
	)

	# E: finished source that was never baked.
	t.assert_true(
		_has(PlayerSpritePipelineValidator.state_errors(_complete_manifest(), null, path, placeholder), "not regenerated"),
		"state E: a complete manifest with no generated resource fails"
	)

	# F: everything built, nobody turned it on.
	var manifest := _complete_manifest()
	var frames := PlayerSpriteFramesBuilder.build(manifest)
	t.assert_true(
		_has(PlayerSpritePipelineValidator.state_errors(manifest, frames, "", placeholder), "still has no sprite_frames"),
		"state F: production art with a placeholder profile fails"
	)
	var half_activated := _production_profile()
	half_activated.sprite_frames = frames
	half_activated.allow_placeholder = true
	t.assert_true(
		_has(PlayerSpritePipelineValidator.state_errors(manifest, frames, "", half_activated), "still allows the placeholder"),
		"state F: art wired up but the placeholder left enabled fails"
	)

	# G: the one legal production state.
	var activated := _production_profile()
	activated.sprite_frames = frames
	t.assert_true(
		PlayerSpritePipelineValidator.state_errors(manifest, frames, "", activated).is_empty(),
		"state G: a complete, regenerated, activated pipeline passes"
	)

	# A profile switched on with nothing behind it.
	t.assert_true(
		_has(PlayerSpritePipelineValidator.state_errors(null, null, path, activated), "without a complete manifest"),
		"a profile referencing frames with no sources behind it fails"
	)

	# The shipped profile must use the generated resource, not a lookalike.
	var lookalike := _production_profile()
	lookalike.sprite_frames = PlayerSpriteFramesBuilder.build(_complete_manifest())
	t.assert_true(
		_has(PlayerSpritePipelineValidator.state_errors(manifest, frames, path, lookalike), "points at"),
		"a profile pointing at a different SpriteFrames resource fails"
	)

	# Stale generated resource: the manifest moved on, the committed frames did not.
	var moved_on := _complete_manifest()
	moved_on.entry(&"run").fps = 30.0
	t.assert_true(
		_has(PlayerSpritePipelineValidator.state_errors(moved_on, frames, "", activated), "stale"),
		"a generated resource that no longer matches its manifest fails"
	)
	var swapped := _complete_manifest()
	var replacement := _sheet_texture(4, 2)
	replacement.take_over_path("res://test_state_swapped_sheet.tres")
	swapped.entry(&"run").texture = replacement
	t.assert_true(
		_has(PlayerSpritePipelineValidator.state_errors(swapped, frames, "", activated), "stale"),
		"a swapped source sheet makes the committed resource stale"
	)

	# The repository as it actually stands must pass.
	t.assert_true(PlayerSpritePipelineValidator.validate_repository().is_empty(), "the repository's real sprite pipeline state is legal")

## The generated resource is what gets committed, so it has to survive being
## written and read back unchanged — otherwise "regenerate and diff" compares
## the build against a file that never matched it.
func _test_save_round_trip(t: Node) -> void:
	var frames := PlayerSpriteFramesBuilder.build(_complete_manifest())
	var path := "user://test_player_sprite_frames.tres"
	t.assert_equal(ResourceSaver.save(frames, path), OK, "a built SpriteFrames saves as a resource")
	var reloaded := ResourceLoader.load(path, "SpriteFrames", ResourceLoader.CACHE_MODE_IGNORE) as SpriteFrames
	t.assert_true(reloaded != null, "the saved SpriteFrames loads back")
	t.assert_equal(
		PlayerSpriteFramesBuilder.describe(reloaded),
		PlayerSpriteFramesBuilder.describe(frames),
		"a saved and reloaded build keeps its clips, regions, fps and loops"
	)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

## The checks a regenerated or hand-edited SpriteFrames must survive, applied
## here to a synthetic build and below to the shipped profile when it has art.
func _assert_frames_integrity(t: Node, frames: SpriteFrames, label: String) -> void:
	var expected_size := Vector2.ZERO
	for name in frames.get_animation_names():
		var animation := StringName(name)
		var count := frames.get_frame_count(animation)
		t.assert_true(count > 0, "%s: clip '%s' has frames" % [label, animation])
		for index in count:
			var texture := frames.get_frame_texture(animation, index)
			t.assert_true(texture != null, "%s: '%s' frame %d has a texture" % [label, animation, index])
			var atlas := texture as AtlasTexture
			if atlas == null:
				continue
			t.assert_true(atlas.atlas != null, "%s: '%s' frame %d has a source sheet" % [label, animation, index])
			t.assert_true(atlas.region.size.x > 0.0 and atlas.region.size.y > 0.0, "%s: '%s' frame %d has a real region" % [label, animation, index])
			t.assert_true(
				atlas.region.position.x >= 0.0 and atlas.region.position.y >= 0.0
					and atlas.region.end.x <= float(atlas.atlas.get_width())
					and atlas.region.end.y <= float(atlas.atlas.get_height()),
				"%s: '%s' frame %d stays inside its sheet" % [label, animation, index]
			)
			if expected_size == Vector2.ZERO:
				expected_size = atlas.region.size
			t.assert_equal(atlas.region.size, expected_size, "%s: '%s' frame %d shares the one frame canvas" % [label, animation, index])

func _test_frame_integrity(t: Node) -> void:
	var frames := PlayerSpriteFramesBuilder.build(_complete_manifest())
	_assert_frames_integrity(t, frames, "built frames")

func _test_shipped_profile_state(t: Node) -> void:
	var profile := PLAYER_ANIMATION_PROFILE as CharacterAnimationProfile
	var manifest := PLAYER_SPRITE_MANIFEST as PlayerSpriteManifest
	var frames := PLAYER_SPRITE_FRAMES as SpriteFrames
	t.assert_true(manifest != null, "the production player sprite manifest loads")
	t.assert_true(manifest.validation_errors().is_empty(), "the production player sprite manifest validates")
	t.assert_true(manifest.production_readiness_errors().is_empty(), "the production manifest provides all required semantics")
	t.assert_true(frames != null, "the generated production SpriteFrames resource loads")
	t.assert_true(profile != null, "the shipped player animation profile loads")
	t.assert_true(profile.validation_errors().is_empty(), "the active production animation profile validates")
	t.assert_true(profile.sprite_frames == frames, "the shipped profile uses the generated production SpriteFrames")
	t.assert_true(not profile.allow_placeholder, "the production profile disables the placeholder")
	t.assert_equal(profile.visual_scale, Vector2(0.35, 0.35), "the production profile owns the tuned visual scale")
	t.assert_equal(profile.visual_offset, Vector2(0.0, -72.0), "the production profile owns the tuned feet offset")

	var expected := {
		&"idle": [4, 2, 8, 9.0, true, "hamster_idle.png"],
		&"run": [4, 2, 8, 14.0, true, "hamster_walk.png"],
		&"jump": [3, 2, 6, 11.0, false, "hamster_jump_jump.png"],
		&"fall": [3, 2, 6, 9.0, true, "hamster_fall.png"],
		&"land": [3, 2, 6, 20.0, false, "hamster_land.png"],
		&"climb": [4, 2, 8, 10.0, true, "hamster_climb_ladder.png"],
		&"climb_idle": [4, 2, 8, 6.7, true, "hamster_climb_idle.png"],
		&"dodge": [4, 2, 8, 12.0, false, "hamster_dodge.png"],
		&"hurt": [4, 2, 8, 12.0, false, "hamster_hurt.png"],
		&"death": [4, 2, 8, 10.0, false, "hamster_death.png"],
		&"attack_1": [4, 2, 8, 12.0, false, "hamster_attack_one_handed.png"],
		&"attack_2": [4, 2, 8, 12.0, false, "hamster_attack_2.png"],
		&"attack_3": [4, 2, 8, 12.0, false, "hamster_attack_3.png"],
		&"shoot": [4, 2, 8, 12.0, false, "hamster_shoot.png"],
		&"save_sleep": [4, 2, 8, 10.0, false, "hamster_save_sleep.png"],
	}
	t.assert_equal(manifest.animations.size(), expected.size(), "the production manifest contains every expected clip")
	t.assert_equal(frames.get_animation_names().size(), expected.size(), "the generated resource contains every expected clip")
	for semantic: StringName in expected:
		var entry := manifest.entry(semantic)
		var authored: Array = expected[semantic]
		t.assert_true(entry != null, "the production manifest authors '%s'" % semantic)
		t.assert_equal([entry.columns, entry.rows, entry.frame_count], [authored[0], authored[1], authored[2]], "'%s' uses its inspected grid and frame count" % semantic)
		t.assert_true(is_equal_approx(entry.fps, authored[3]), "'%s' uses its authored playback rate" % semantic)
		t.assert_equal(entry.loop, authored[4], "'%s' uses its authored loop policy" % semantic)
		t.assert_true(entry.texture.resource_path.ends_with(authored[5]), "'%s' maps to its intended source sheet" % semantic)

	t.assert_true(is_equal_approx(frames.get_frame_duration(&"save_sleep", 0), 1.3), "save settle frame keeps its hold")
	t.assert_true(is_equal_approx(frames.get_frame_duration(&"save_sleep", 4), 2.5), "save sleep frame keeps its longer hold")

	# The player profile specifically needs all three combo clips bound. That is
	# a player rule, not a rule for every character, so it lives here rather than
	# in CharacterAnimationProfile.
	for key: StringName in [&"attack_1", &"attack_2", &"attack_3"]:
		var binding := profile.attack_binding(key)
		t.assert_true(binding != null, "the player profile binds '%s'" % key)
		t.assert_true(binding != null and not binding.animation_name.is_empty(), "'%s' names a clip" % key)

	# Everything the presenter can ask for must be there.
	for semantic: StringName in expected:
		t.assert_true(profile.sprite_frames.has_animation(semantic), "production art provides the '%s' clip" % semantic)
		t.assert_true(profile.sprite_frames.get_frame_count(semantic) > 0, "production clip '%s' has frames" % semantic)
	for binding in profile.attack_bindings:
		var count := profile.sprite_frames.get_frame_count(binding.animation_name)
		t.assert_true(binding.startup_end_frame < binding.active_end_frame, "'%s' keeps a real ACTIVE range" % binding.presentation_key)
		t.assert_true(binding.active_end_frame < count, "'%s' keeps a real RECOVERY range inside %d frames" % [binding.presentation_key, count])
	_assert_frames_integrity(t, profile.sprite_frames, "shipped frames")

func _test_presentation_transform(t: Node) -> void:
	GameSession.start_new_game()
	var layer := Node2D.new()
	t.add_child(layer)
	SceneRouter.register_world_layer(layer)
	t.assert_true(SceneRouter.go_to_settlement(), "the sprite transform fixture loads the settlement")
	await t.get_tree().process_frame
	var actor := t.get_tree().get_first_node_in_group(&"player") as PlayerActor
	var visual := actor.player_visual()
	t.assert_true(visual != null, "a presentation actor builds its visual")
	var presenter := visual.get_node("%PlayerAnimationPresenter") as PlayerAnimationPresenter
	var sprite := visual.get_node("%Sprite") as AnimatedSprite2D
	var placeholder := visual.get_node("%PlaceholderVisual") as Node2D
	t.assert_true(presenter != null and sprite != null and placeholder != null, "the visual exposes its presenter and both visual modes")

	var actor_scale := actor.scale
	var collision := actor.get_node("CollisionShape2D") as CollisionShape2D
	var hitbox := actor.get_node("Hitbox") as Area2D
	var hurtbox := actor.get_node("Hurtbox") as Area2D
	var collision_shape := collision.shape
	var hitbox_position := hitbox.position
	var hurtbox_position := hurtbox.position

	# A profile with art shows the sprite; one without shows the polygon. The
	# choice is all-or-nothing, never mixed per clip.
	var placeholder_profile := CharacterAnimationProfile.new()
	presenter.profile = placeholder_profile
	presenter.configure(actor)
	t.assert_true(not sprite.visible and placeholder.visible, "a profile without art keeps the placeholder visible")

	var production_profile := _production_profile()
	presenter.profile = production_profile
	presenter.configure(actor)
	t.assert_true(sprite.visible and not placeholder.visible, "a profile with art shows the sprite and hides the placeholder")
	t.assert_true(sprite.sprite_frames == production_profile.sprite_frames, "the presenter adopts the profile's frames")

	# Visual scale and offset belong to the presentation child alone.
	production_profile.visual_scale = Vector2(2.5, 2.5)
	production_profile.visual_offset = Vector2(0.0, -12.0)
	presenter.configure(actor)
	t.assert_equal(presenter.scale, Vector2(2.5, 2.5), "authored visual scale reaches the presenter")
	t.assert_equal(sprite.position, Vector2(0.0, -12.0), "authored visual offset reaches the sprite")
	t.assert_equal(actor.scale, actor_scale, "the actor root keeps its own scale")
	t.assert_true(collision.shape == collision_shape, "collision geometry is untouched by visual scale")
	t.assert_equal(hitbox.position, hitbox_position, "hitbox placement is untouched by visual scale")
	t.assert_equal(hurtbox.position, hurtbox_position, "hurtbox placement is untouched by visual scale")

	# Facing flips the sign around the authored magnitude rather than replacing it.
	actor.facing = -1.0
	presenter.refresh()
	t.assert_equal(presenter.scale, Vector2(-2.5, 2.5), "facing left mirrors the authored scale")
	t.assert_equal(actor.scale, actor_scale, "facing never touches the actor root")
	actor.facing = 1.0
	presenter.refresh()
	t.assert_equal(presenter.scale, Vector2(2.5, 2.5), "facing right restores the authored scale")

	# Reconfiguring while mirrored keeps the mirror rather than snapping back.
	actor.facing = -1.0
	presenter.refresh()
	presenter.configure(actor)
	t.assert_true(presenter.scale.x < 0.0 and is_equal_approx(absf(presenter.scale.x), 2.5), "reconfiguring preserves the current facing")

	presenter.profile = PLAYER_ANIMATION_PROFILE
	presenter.configure(actor)
	layer.queue_free()
	await t.get_tree().process_frame
	await t.get_tree().process_frame
	GameSession.start_new_game()

## A profile whose frames came through the real builder, so the presentation
## checks above run against a genuinely generated resource.
func _production_profile() -> CharacterAnimationProfile:
	var profile := CharacterAnimationProfile.new()
	profile.sprite_frames = PlayerSpriteFramesBuilder.build(_complete_manifest())
	profile.allow_placeholder = false
	var bindings: Array[AttackAnimationBinding] = []
	for key: StringName in [&"attack_1", &"attack_2", &"attack_3"]:
		var binding := AttackAnimationBinding.new()
		binding.presentation_key = key
		binding.animation_name = key
		binding.startup_end_frame = 2
		binding.active_end_frame = 4
		bindings.append(binding)
	profile.attack_bindings = bindings
	return profile
