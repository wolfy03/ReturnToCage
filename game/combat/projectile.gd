class_name Projectile
extends Node3D
## A pebble or a web in flight. Every player flies its own copy; only the
## host's copy asks whether it hit someone.

const LIFE := 2.2
var kind: StringName
var velocity := Vector3.ZERO
var judge := Callable()          ## (shot, from, to) -> true when it hit; empty on a guest
var owner_slot := -1
var damage := 0.0
var push := 0.0
var _left := LIFE

static func create(p_kind: StringName, from: Vector3, p_velocity: Vector3, visuals: bool) -> Projectile:
	var shot := Projectile.new()
	shot.kind = p_kind
	shot.velocity = p_velocity
	shot.position = from
	if visuals:
		var view := GameArt.model("shot_" + p_kind)
		view.scale = Vector3.ONE * (1.5 if p_kind == &"web" else 1.2)
		shot.add_child(view)
	return shot

func _physics_process(delta: float) -> void:
	_left -= delta
	var from := global_position
	velocity.y -= (3.0 if kind == &"web" else 6.0) * delta
	var to := from + velocity * delta
	var wall := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1))
	if not wall.is_empty():
		to = wall.position
	if judge.is_valid() and judge.call(self, from, to) or not wall.is_empty() or _left <= 0.0:
		queue_free()
		return
	global_position = to
	rotate_y(delta * 9.0)
