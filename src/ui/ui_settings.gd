class_name UISettings
extends RefCounted
## User-facing UI preferences: interface scale, layout, input mode and the
## controller/keyboard bindings for the shell actions.
##
## Owned by the editor shell. Every setter applies immediately and the whole
## state is persisted to `user://settings.cfg` with [ConfigFile] so it
## survives restarts. Bindings are written straight into [InputMap].

signal changed
signal binding_changed(action: String)

const DEFAULT_PATH := "user://settings.cfg"

## UI actions exposed in the settings menu, in display order.
const ACTIONS: Array[String] = [
	"accept", "cancel", "run", "stop", "tools", "menu", "tab_prev", "tab_next",
]

const ACTION_LABELS := {
	"accept": "Accept",
	"cancel": "Back",
	"run": "Run",
	"stop": "Stop",
	"tools": "Tools",
	"menu": "Menu",
	"tab_prev": "Prev tool",
	"tab_next": "Next tool",
}

## UI action -> engine InputMap action installed by the app core.
const ENGINE_ACTIONS := {
	"accept": &"btn_accept",
	"cancel": &"btn_cancel",
	"run": &"btn_run",
	"stop": &"btn_stop",
	"tools": &"btn_tools",
	"menu": &"palette_open",
	"tab_prev": &"tab_prev",
	"tab_next": &"tab_next",
}

## Built-in menu actions that mirror accept/cancel so d-pad menu navigation
## follows a remap too.
const MIRRORED_BUILTINS := {
	"accept": &"ui_accept",
	"cancel": &"ui_cancel",
}

const DEFAULTS := {
	"accept": {"joy": JOY_BUTTON_B, "key": KEY_ENTER},
	"cancel": {"joy": JOY_BUTTON_A, "key": KEY_ESCAPE},
	"run": {"joy": JOY_BUTTON_Y, "key": KEY_F5},
	"stop": {"joy": JOY_BUTTON_X, "key": KEY_F6},
	"tools": {"joy": JOY_BUTTON_X, "key": KEY_TAB},
	"menu": {"joy": JOY_BUTTON_START, "key": KEY_F10},
	"tab_prev": {"joy": JOY_BUTTON_LEFT_SHOULDER, "key": KEY_Q},
	"tab_next": {"joy": JOY_BUTTON_RIGHT_SHOULDER, "key": KEY_E},
}

const SCALES: Array[float] = [0.75, 1.0, 1.25, 1.5]

var path: String
var scale := 1.0
var layout := "wide"          # "wide" | "compact"
var input_mode := "auto"      # "auto" | "controller" | "keyboard"
var last_device := "controller"
var bindings := {}


func _init(config_path := DEFAULT_PATH) -> void:
	path = config_path
	_reset_bindings()


# --------------------------------------------------------------------------
# Bindings
# --------------------------------------------------------------------------

func joy_for(action: String) -> int:
	return int((bindings.get(action, {}) as Dictionary).get("joy", -1))


func key_for(action: String) -> int:
	return int((bindings.get(action, {}) as Dictionary).get("key", -1))


## Assign a joypad button and/or key to [param action]. Pass -1 to keep the
## current value of that device. Applies to InputMap and emits signals.
func set_binding(action: String, joy: int, key: int) -> void:
	if not bindings.has(action):
		return
	if joy >= 0:
		bindings[action]["joy"] = joy
	if key >= 0:
		bindings[action]["key"] = key
	_apply_action(action)
	binding_changed.emit(action)
	changed.emit()


func reset_bindings() -> void:
	_reset_bindings()
	for action in ACTIONS:
		_apply_action(action)
		binding_changed.emit(action)
	changed.emit()


func _reset_bindings() -> void:
	bindings = {}
	for action in ACTIONS:
		var d: Dictionary = DEFAULTS[action]
		bindings[action] = {"joy": int(d["joy"]), "key": int(d["key"])}


## Push every binding into the global InputMap.
func apply_bindings() -> void:
	for action in ACTIONS:
		_apply_action(action)


func _apply_action(action: String) -> void:
	var engine := StringName(ENGINE_ACTIONS.get(action, action))
	if not InputMap.has_action(engine):
		InputMap.add_action(engine)
	var joy := joy_for(action)
	var key := key_for(action)
	# Replace only the device events we manage; mouse events stay untouched.
	for event in InputMap.action_get_events(engine):
		if event is InputEventJoypadButton or event is InputEventKey:
			InputMap.action_erase_event(engine, event)
	if joy >= 0:
		var jb := InputEventJoypadButton.new()
		jb.button_index = joy
		InputMap.action_add_event(engine, jb)
	if key >= 0:
		var ke := InputEventKey.new()
		ke.physical_keycode = key
		InputMap.action_add_event(engine, ke)

	var mirror: StringName = MIRRORED_BUILTINS.get(action, &"")
	if mirror != &"" and InputMap.has_action(mirror):
		for event in InputMap.action_get_events(mirror):
			if event is InputEventJoypadButton:
				InputMap.action_erase_event(mirror, event)
		if joy >= 0:
			var mj := InputEventJoypadButton.new()
			mj.button_index = joy
			InputMap.action_add_event(mirror, mj)


# --------------------------------------------------------------------------
# Input mode
# --------------------------------------------------------------------------

func set_input_mode(mode: String) -> void:
	if mode not in ["auto", "controller", "keyboard"] or input_mode == mode:
		return
	input_mode = mode
	changed.emit()


func note_device(device: String) -> void:
	if device == last_device:
		return
	last_device = device
	if input_mode == "auto":
		changed.emit()


## Controller glyphs visible for the current input mode.
func shows_controller() -> bool:
	return input_mode != "keyboard"


## Keyboard keycaps visible for the current input mode.
func shows_keyboard() -> bool:
	return input_mode != "controller"


## Which device a single glyph should show in Auto mode.
func primary_style() -> String:
	if input_mode == "controller":
		return "controller"
	if input_mode == "keyboard":
		return "keyboard"
	return last_device


# --------------------------------------------------------------------------
# Display
# --------------------------------------------------------------------------

func set_scale(value: float) -> void:
	var clamped := clampf(value, 0.75, 1.5)
	if is_equal_approx(clamped, scale):
		return
	scale = clamped
	changed.emit()


func set_layout(value: String) -> void:
	if value not in ["wide", "compact"] or layout == value:
		return
	layout = value
	changed.emit()


# --------------------------------------------------------------------------
# Persistence
# --------------------------------------------------------------------------

func load() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return false
	scale = clampf(float(cfg.get_value("display", "scale", 1.0)), 0.75, 1.5)
	layout = String(cfg.get_value("display", "layout", "wide"))
	if layout not in ["wide", "compact"]:
		layout = "wide"
	input_mode = String(cfg.get_value("input", "mode", "auto"))
	if input_mode not in ["auto", "controller", "keyboard"]:
		input_mode = "auto"
	last_device = String(cfg.get_value("input", "last_device", "controller"))
	if last_device not in ["controller", "keyboard"]:
		last_device = "controller"
	for action in ACTIONS:
		var d: Dictionary = DEFAULTS[action]
		bindings[action] = {
			"joy": int(cfg.get_value("bindings", "%s_joy" % action, int(d["joy"]))),
			"key": int(cfg.get_value("bindings", "%s_key" % action, int(d["key"]))),
		}
	return true


func save() -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "scale", scale)
	cfg.set_value("display", "layout", layout)
	cfg.set_value("input", "mode", input_mode)
	cfg.set_value("input", "last_device", last_device)
	for action in ACTIONS:
		cfg.set_value("bindings", "%s_joy" % action, joy_for(action))
		cfg.set_value("bindings", "%s_key" % action, key_for(action))
	return cfg.save(path) == OK
