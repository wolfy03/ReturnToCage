extends "res://tests/visual_smoke.gd"

func _ready() -> void:
	var boot: Node = load("res://core/boot.tscn").instantiate()
	add_child(boot)
	await frames(3)
	boot.get_node("%NewGameButton").pressed.emit()
	await frames(12)
	var clock: PanelContainer = boot.get_node("%GameHUD").clock
	check(clock.is_visible_in_tree(), "clock is visible in gameplay")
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
			check(clock.readout.text == "%02d:00" % hour, "HUD matches the world hour")
			check(clock.icon.texture == (clock.MOON if hour == 22 else clock.SUN), "HUD matches the light")
			if hour == 12:
				check(background.modulate == Color.WHITE and sun.light_energy > 1.0, "daylight")
			elif hour == 18:
				check(background.twilight > 0.9 and sun.light_color.g < 0.7, "sunset")
			else:
				check(background.night == 1.0 and sun.light_energy < 0.7, "moonlight")
			await capture("%s_%d" % [area, hour])
	GameSession.play_time_seconds = 280.0
	await frames(4)
	check(clock.readout.text == "00:00" and clock.icon.texture == clock.MOON, "midnight rollover")
	GameSession.play_time_seconds = 402.4
	await frames(4)
	check(clock.readout.text == "06:07" and clock.icon.texture == clock.SUN, "morning and minute padding")
	var network := boot.get_node("%MultiplayerPanel") as MultiplayerPanel
	network.show()
	await frames(4)
	check(clock.get_global_rect().end.x < network.left_edge(), "clock clears multiplayer controls")
	network.hide()
	await frames(4)
	check(clock.get_global_rect().end.x > get_viewport().get_visible_rect().size.x - 40, "clock returns to right edge")
	print("DAY CYCLE failures: ", failures)
	get_tree().quit(int(failures > 0))
