extends Control
class_name MainMenu

## WP-0 / WP-10 pass 1 (SCREENS.md §2 "Title / Menu"): the launch screen the player and
## the developer use to navigate the project. Four literal buttons, one reusable status
## line for refusals, and the version line read from `[shroom] version`.
##
## This is deliberately NOT a placeholder: the button words, the refusal behaviour and the
## route contract are the spec. Only the target scenes arrive later (WP-10/WP-5), and until
## they exist the button is refused on the status line instead of crashing.

## Emitted instead of changing the scene: the shell decides the mode, then swaps scenes.
signal mode_selected(mode: String, target_scene: String)
signal exit_pressed

## Label -> mode word, in the literal order of §2. The words are the spec, not guesses:
## `Play` enters a room, `Create` opens the editor, `Settings` opens settings, `Exit` quits.
const ROUTES: Dictionary[String, String] = {
	"Play": "play",
	"Create": "editor",
	"Settings": "settings",
	"Exit": "quit",
}

# Assign when the scene milestone creates them; empty means "refuse on the status line".
@export var play_target: String = ""
@export var create_target: String = ""
@export var settings_target: String = ""
@export var version_key: String = "application/config/version"


func _ready() -> void:
	# A Control whose parent is not a Control (here: `Main`) anchors against the viewport, so
	# the presets below follow the window instead of baked-in pixel offsets (A4: letterbox,
	# not rescale). Done in code because the .tscn stays readable and the same screen must
	# also work when the demo/logo pass nests it under a Control later.
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	$MenuBody.set_anchors_and_offsets_preset(PRESET_CENTER)
	$VersionLine.set_anchors_and_offsets_preset(PRESET_BOTTOM_LEFT)
	$MenuBody/OptionList.add_theme_constant_override("separation", 6)
	_refresh_version()
	for button: Button in get_button_stack():
		var label: String = button.text
		button.pressed.connect(func() -> void: press(label))


func get_button_stack() -> Array[Button]:
	return [$MenuBody/OptionList/Play, $MenuBody/OptionList/Create, $MenuBody/OptionList/Settings, $MenuBody/OptionList/Exit]


func press(label: String) -> void:
	## The button handler, exposed so a headless test (and the title DemoRoom, which reuses
	## this input path) can drive it without a mouse.
	var mode: String = String(ROUTES.get(label, ""))
	if mode == "":
		_refuse("'" + label + "' is not a menu route")
		return
	if mode == "quit":
		exit_pressed.emit()
		return
	var target: String = _target_for(mode)
	if target == "":
		_refuse("'" + label + "' has no scene assigned yet")
		return
	mode_selected.emit(mode, target)


func _target_for(mode: String) -> String:
	match mode:
		"play":
			return play_target
		"editor":
			return create_target
		"settings":
			return settings_target
	return ""


func _refuse(reason: String) -> void:
	# Looked up here rather than cached in `_ready()`: the status line is written from
	# `press()`, which a headless test (and the title DemoRoom) can call before any ready
	# pass has run.
	$MenuBody/StatusLine.text = reason


func _refresh_version() -> void:
	$VersionLine.text = String(ProjectSettings.get_setting(version_key, ""))
