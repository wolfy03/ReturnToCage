class_name ParkSave
extends RefCounted
## One JSON file for the 3D park. The 2.5D game's saves are never opened here.

const PATH := "user://park3d_save.json"

static func exists(path: String = PATH) -> bool:
	return FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")

## Writes beside the old file first, so an interrupted save keeps the last good one.
static func store(state: ParkState, path: String = PATH) -> bool:
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_string(JSON.stringify(state.to_dict(), "\t"))
	file.close()
	if not written:
		return false
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(path + ".bak"):
			DirAccess.remove_absolute(path + ".bak")
		if DirAccess.rename_absolute(path, path + ".bak") != OK:
			return false
	return DirAccess.rename_absolute(path + ".tmp", path) == OK

## The save, or the previous one when the newest cannot be read. Null if neither can.
static func load_state(layout: ParkLayout, path: String = PATH) -> ParkState:
	for candidate: String in [path, path + ".bak"]:
		if FileAccess.file_exists(candidate):
			var json := JSON.new()
			if json.parse(FileAccess.get_file_as_string(candidate)) == OK:
				var state := ParkState.from_dict(json.data, layout)
				if state != null:
					return state
	return null
