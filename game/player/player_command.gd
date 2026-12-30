class_name PlayerCommand
extends RefCounted
## One physics tick of one player's wishes. The same object drives the local
## hero, the prediction of a guest and the host's copy of that guest.

const FIELDS := 7
const LIMIT := 6                 ## most commands one packet may carry
var seq := 0
var stick := Vector2.ZERO
var yaw := 0.0                   ## camera heading
var pitch := 0.0
var weapon := 0                  ## index into GameRules.WEAPONS
var run := false
var hold := false                ## jump held
var jump := false                ## these three are true for one tick
var attack := false
var roll := false

func pack(into: PackedFloat32Array) -> void:
	into.append_array([seq, stick.x, stick.y, yaw, pitch, weapon,
			int(run) | int(hold) << 1 | int(jump) << 2 | int(attack) << 3 | int(roll) << 4])

## Commands in a packet, oldest first. Anything malformed empties the answer.
static func unpack(data: PackedFloat32Array) -> Array[PlayerCommand]:
	var list: Array[PlayerCommand] = []
	@warning_ignore("integer_division")
	if data.size() % FIELDS != 0 or data.size() / FIELDS > LIMIT:
		return list
	for value in data:
		if not is_finite(value):
			return list
	for i in range(0, data.size(), FIELDS):
		var command := PlayerCommand.new()
		command.seq = int(data[i])
		command.stick = Vector2(data[i + 1], data[i + 2]).limit_length(1.0)
		command.yaw = wrapf(data[i + 3], -PI, PI)
		command.pitch = clampf(data[i + 4], -1.4, 1.4)
		command.weapon = clampi(int(data[i + 5]), 0, GameRules.WEAPONS.size() - 1)
		var flags := int(data[i + 6])
		command.run = flags & 1 != 0
		command.hold = flags & 2 != 0
		command.jump = flags & 4 != 0
		command.attack = flags & 8 != 0
		command.roll = flags & 16 != 0
		if command.seq <= 0 or (not list.is_empty() and command.seq <= list[-1].seq):
			return [] as Array[PlayerCommand]
		list.append(command)
	return list
