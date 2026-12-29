extends McpTestSuite

## WP-0 smoke suite (PLAN: "One smoke test that the app boots headless and exits 0").
## Shape only: project settings, the four GameMode stubs, the launch window floor.

const EXPECTED_MAIN_SCENE := "res://src/main.tscn"
const MODE_KEYS := ["title", "play", "editor", "settings", "quit"]


func suite_name() -> String:
	return "boot"


func test_boot_main_scene_is_main() -> void:
	var value: String = String(ProjectSettings.get_setting("application/run/main_scene", ""))
	# The editor is free to persist this as a uid (`uid://...`), so resolve it before comparing.
	if value.begins_with("uid://"):
		value = ResourceUID.uid_to_path(value)
	assert_eq(value, EXPECTED_MAIN_SCENE, "main scene should be src/main.tscn (WP-0)")


func test_boot_stretch_settings() -> void:
	var mode: String = String(ProjectSettings.get_setting("display/window/stretch/mode", ""))
	var aspect: String = String(ProjectSettings.get_setting("display/window/stretch/aspect", ""))
	assert_eq(mode, "viewport", "A8: stretch/mode must be 'viewport'")
	assert_eq(aspect, "keep", "A8: stretch/aspect must be 'keep'")
	assert_false(
		ProjectSettings.has_setting("display/window/scale_mode"),
		"A8: display/window/scale_mode does not exist in Godot 4.8"
	)


func test_boot_four_game_mode_stubs() -> void:
	# The mode vocabulary is ShroomMain.MODE_OF; a missing key means a dead menu route.
	var modes: Dictionary = ShroomMain.MODE_OF
	assert_false(modes.is_empty(), "MODE_OF readable from res://src/main.gd")
	for key: String in MODE_KEYS:
		assert_has_key(modes, key, "MODE_OF missing mode '" + key + "'")


func test_boot_window_floor_is_set() -> void:
	# SCREENS Q20: ShroomMain applies Window.min_size = (672, 736) at launch.
	var floor_value: Variant = ShroomMain.WINDOW_MIN_SIZE
	assert_eq(floor_value, Vector2i(672, 736), "Q20: launch window floor")
