extends "res://tests/visual_smoke.gd"

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	for area in ["park", "forest"]:
		if area == "forest":
			SceneRouter.go_to_adventure(GameSession.request_adventure_from_exit(&"forest_gate", &"forest_region"))
			await frames(16)
		var region := boot.get_node("%WorldLayer").get_child(0)
		await wait_for_environment(region)
		var background := region.get_node("EnvironmentPresenter") as EnvironmentPresenter
		var sun := region.get_node("Diorama/Stage/Sun") as DirectionalLight3D
		if area == "forest":
			check(background.night == 1.0, "night survives the map transition")
		for hour in [12, 18, 22]:
			GameSession.play_time_seconds = (hour - 10) * 20.0
			await frames(5)
			if hour == 12:
				check(background.modulate == Color.WHITE and sun.light_energy > 1.0, "daylight")
			elif hour == 18:
				check(background.twilight > 0.9 and sun.light_color.g < 0.7, "sunset")
			else:
				check(background.night == 1.0 and sun.light_energy < 0.7, "moonlight")
			await capture("%s_%d" % [area, hour])
	print("DAY CYCLE failures: ", failures)
	get_tree().quit(int(failures > 0))
