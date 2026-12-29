extends McpTestSuite

## SCREENS.md §2 "Title / Menu" smoke suite. The menu is what a player — and the developer
## testing rooms — navigates the project with; deleting it leaves a grey window, so these
## assertions pin the structure, the route words and the refusal line.

const MENU_SCENE := "res://src/ui/main_menu.tscn"
const MAIN_SCENE := "res://src/main.tscn"
const BUTTON_WORDS := ["Play", "Create", "Settings", "Exit"]


func suite_name() -> String:
	return "menu"


func _make_menu() -> MainMenu:
	# Left detached: every assertion drives `press()` directly, and the two labels the menu
	# writes to are looked up on demand (not cached in `_ready()`), so no tree entry is needed.
	return load(MENU_SCENE).instantiate() as MainMenu


func _status_of(menu: MainMenu) -> String:
	return menu.get_node("MenuBody/StatusLine").text


func test_menu_instance_is_in_main() -> void:
	# WP-0 guard: this is the exact regression that produced a grey window.
	var main_scene: Node = load(MAIN_SCENE).instantiate()
	assert_true(main_scene.has_node("Menu"), "src/main.tscn must instance src/ui/main_menu.tscn")
	main_scene.free()


func test_menu_route_words_are_modes() -> void:
	var menu := _make_menu()
	var modes: Dictionary = ShroomMain.MODE_OF
	var labels: Array[String] = []
	for button: Button in menu.get_button_stack():
		labels.append(button.text)
	for word: String in BUTTON_WORDS:
		assert_true(labels.has(word), "no button labelled '" + word + "'")
		var mode: String = String(MainMenu.ROUTES.get(word, ""))
		assert_ne(mode, "", "ROUTES has no entry for '" + word + "'")
		assert_has_key(modes, mode, "'" + word + "' routes to a mode MODE_OF does not know")
	menu.free()


func test_menu_unknown_label_is_refused() -> void:
	var menu := _make_menu()
	menu.press("Pack")
	assert_contains(_status_of(menu), "is not a menu route", "unknown route must land on the status line")
	menu.free()


func test_menu_unassigned_target_is_refused() -> void:
	var menu := _make_menu()
	menu.press("Play")
	assert_contains(_status_of(menu), "has no scene assigned yet", "an unassigned target must be refused, not crash")
	menu.free()


func test_menu_assigned_target_routes() -> void:
	var menu := _make_menu()
	var seen: Array[String] = []
	var capture := func(mode: String, target: String) -> void:
		seen.append(mode)
		seen.append(target)
	menu.mode_selected.connect(capture)
	menu.play_target = "res://src/rooms/sample.tscn"
	menu.press("Play")
	assert_eq(seen, ["play", "res://src/rooms/sample.tscn"], "Play must emit mode + target untouched")
	menu.free()
