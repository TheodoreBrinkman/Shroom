extends Node
class_name ShroomMain

## M0 / WP-0 (DESIGN 14.1): the app's single entry point, holding the GameMode
## vocabulary, the launch-time window floor and the menu route wiring in one place (SCREENS
## Q20). Shape only — no game logic. The `Menu` child is src/ui/main_menu.tscn; every
## navigation the player or the developer does starts there.

enum MODE { TITLE, PLAY, EDITOR, SETTINGS, QUIT }

const MODE_OF: Dictionary[String, MODE] = {
	"title": MODE.TITLE,
	"play": MODE.PLAY,
	"editor": MODE.EDITOR,
	"settings": MODE.SETTINGS,
	"quit": MODE.QUIT,
}

# SCREENS Q20: smallest K=2 fit for a 19x19 room + HUD band
# (19+2)*16*2 = 672 wide; (19+2)*16*2 = 672 tall + band -> 736.
const WINDOW_MIN_SIZE := Vector2i(672, 736)

signal mode_changed(mode: MODE)

var current_mode: MODE = MODE.TITLE

@onready var _menu: MainMenu = get_node_or_null("Menu")


func _ready() -> void:
	_apply_window_floor()
	current_mode = MODE.TITLE
	mode_changed.emit(current_mode)
	if _menu == null:
		# A silent menu is a grey window, which is exactly the failure this guards.
		push_error("ShroomMain: Menu child missing in src/main.tscn — nothing can navigate the project")
		return
	_menu.mode_selected.connect(_on_mode_selected)
	_menu.exit_pressed.connect(_on_exit_pressed)


func _on_mode_selected(mode: String, target_scene: String) -> void:
	## The menu knows which button was pressed; the shell owns the mode vocabulary, so the
	## mode flips here and the scene swap follows. An unknown word is refused, not guessed.
	if not set_mode(mode):
		return
	if target_scene != "":
		get_tree().change_scene_to_file(target_scene)


func _on_exit_pressed() -> void:
	enter_quit_mode()
	get_tree().quit()


func _apply_window_floor() -> void:
	var window: Window = get_window()
	if window == null:
		return  # headless without a window: nothing to clamp
	window.min_size = WINDOW_MIN_SIZE


func set_mode(mode: String) -> bool:
	## The route contract a real menu will call. Returns false for a word outside
	## MODE_OF, so an unwired route is a visible bug rather than a silent mode change.
	if not MODE_OF.has(mode):
		push_warning("ShroomMain: unknown mode '" + mode + "'")
		return false
	current_mode = MODE_OF[mode]
	mode_changed.emit(current_mode)
	return true


func enter_quit_mode() -> void:
	current_mode = MODE.QUIT
	mode_changed.emit(current_mode)
