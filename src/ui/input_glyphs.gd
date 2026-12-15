class_name InputGlyph
extends Control
## Controller chip or keyboard keycap for a shell action, drawn with
## primitives (no font glyph dependency for the shapes).
##
## The controller chip always reflects the LIVE binding: if accept is
## remapped from the right face button to the top face button the chip shows
## that button's letter, because the letter comes from the assigned
## [enum JoyButton], never from a hardcoded A/B/X/Y.

const ThemeFactoryRef := preload("res://src/ui/theme_factory.gd")
const UiSettingsScript := preload("res://src/ui/ui_settings.gd")

## Face button -> (slot, letter). Xbox-style positional layout.
const FACE := {
	JOY_BUTTON_A: {"slot": "bottom", "label": "A"},
	JOY_BUTTON_B: {"slot": "right", "label": "B"},
	JOY_BUTTON_X: {"slot": "left", "label": "X"},
	JOY_BUTTON_Y: {"slot": "top", "label": "Y"},
}

const FACE_COLORS := {
	"bottom": ThemeFactoryRef.MINT,
	"right": ThemeFactoryRef.PINK,
	"left": ThemeFactoryRef.CYAN,
	"top": ThemeFactoryRef.AMBER,
}

const DPAD := {
	JOY_BUTTON_DPAD_UP: "Up",
	JOY_BUTTON_DPAD_DOWN: "Down",
	JOY_BUTTON_DPAD_LEFT: "Left",
	JOY_BUTTON_DPAD_RIGHT: "Right",
}

const SHORT_KEY_LABELS := {
	KEY_ESCAPE: "Esc",
	KEY_ENTER: "Enter",
	KEY_KP_ENTER: "Enter",
	KEY_TAB: "Tab",
	KEY_SPACE: "Space",
	KEY_BACKSPACE: "Bksp",
	KEY_DELETE: "Del",
	KEY_UP: "Up",
	KEY_DOWN: "Down",
	KEY_LEFT: "Left",
	KEY_RIGHT: "Right",
	KEY_SHIFT: "Shift",
	KEY_CTRL: "Ctrl",
	KEY_ALT: "Alt",
}

var settings
var action := "accept"
## "" derives from the settings, otherwise "controller" / "keyboard" / "both".
var style := ""
var compact := false


# --------------------------------------------------------------------------
# Static resolution (headless-testable, no scene tree needed)
# --------------------------------------------------------------------------

## Letter drawn on a face-button chip for [param joy], "" for other buttons.
static func face_label(joy: int) -> String:
	if FACE.has(joy):
		return String(FACE[joy]["label"])
	return ""


## Physical slot ("bottom"/"right"/"left"/"top") of a face button.
static func face_slot(joy: int) -> String:
	if FACE.has(joy):
		return String(FACE[joy]["slot"])
	return ""


## Short keycap label for a physical keycode (Enter, Esc, F5, Q, E, Tab ...).
static func key_label(key: int) -> String:
	if key < 0:
		return ""
	if SHORT_KEY_LABELS.has(key):
		return String(SHORT_KEY_LABELS[key])
	return OS.get_keycode_string(key)


## Semantic description of a joypad button: kind + label.
static func controller_glyph(joy: int) -> Dictionary:
	if FACE.has(joy):
		return {"kind": "face", "label": face_label(joy), "slot": face_slot(joy), "joy": joy}
	if DPAD.has(joy):
		return {"kind": "dpad", "label": String(DPAD[joy]), "joy": joy}
	match joy:
		JOY_BUTTON_LEFT_SHOULDER:
			return {"kind": "shoulder", "label": "L1", "joy": joy}
		JOY_BUTTON_RIGHT_SHOULDER:
			return {"kind": "shoulder", "label": "R1", "joy": joy}
		JOY_BUTTON_START:
			return {"kind": "start", "label": "Start", "joy": joy}
		JOY_BUTTON_BACK:
			return {"kind": "back", "label": "Back", "joy": joy}
		JOY_BUTTON_GUIDE:
			return {"kind": "guide", "label": "Guide", "joy": joy}
		JOY_BUTTON_LEFT_STICK:
			return {"kind": "stick", "label": "L3", "joy": joy}
		JOY_BUTTON_RIGHT_STICK:
			return {"kind": "stick", "label": "R3", "joy": joy}
	return {"kind": "generic", "label": "Btn %d" % joy, "joy": joy}


## Full resolution for one action under the current settings and connected
## devices. "neutral" means no input device is available at all.
static func resolve(p_settings, p_action: String) -> Dictionary:
	var joy: int = p_settings.joy_for(p_action)
	var key: int = p_settings.key_for(p_action)
	var primary: String = p_settings.primary_style()
	var show_controller: bool = p_settings.shows_controller()
	var show_keyboard: bool = p_settings.shows_keyboard()
	return {
		"action": p_action,
		"joy": joy,
		"key": key,
		"controller": controller_glyph(joy),
		"keyboard": {"kind": "key", "label": key_label(key), "key": key},
		"show_controller": show_controller,
		"show_keyboard": show_keyboard,
		"neutral": not show_controller and not show_keyboard,
		"primary": primary,
	}


# --------------------------------------------------------------------------
# Control
# --------------------------------------------------------------------------

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if settings != null:
		settings.binding_changed.connect(_on_binding_changed)
		settings.changed.connect(_on_settings_changed)
	queue_redraw()


func configure(p_settings, p_action: String, p_style := "") -> void:
	settings = p_settings
	action = p_action
	style = p_style
	custom_minimum_size = _measure()
	queue_redraw()


func _on_binding_changed(_action: String) -> void:
	custom_minimum_size = _measure()
	queue_redraw()


func _on_settings_changed() -> void:
	custom_minimum_size = _measure()
	queue_redraw()


## Device-aware: a controller chip only appears when a pad is connected and
## the mode allows it; same for the keycap. "both" ignores the mode but still
## respects connectivity.
func _shown_controller() -> bool:
	if settings == null:
		return style != "keyboard"
	if style == "keyboard":
		return false
	if style == "both":
		return settings.is_gamepad_connected()
	return settings.shows_controller()


func _shown_keyboard() -> bool:
	if settings == null:
		return style == "both"
	if style == "controller":
		return false
	if style == "both":
		return settings.is_keyboard_connected()
	return settings.shows_keyboard()


func _font_size() -> int:
	return maxi(10, get_theme_default_font_size() - 4)


func _chip_size() -> float:
	return float(_font_size() + 8)


func _measure() -> Vector2:
	var h := _chip_size()
	var w := 0.0
	var joy: int = settings.joy_for(action) if settings != null else JOY_BUTTON_B
	var key: int = settings.key_for(action) if settings != null else KEY_ENTER
	if _shown_controller():
		w += h
	if _shown_keyboard():
		if w > 0.0:
			w += 4.0
		var label := key_label(key)
		w += 8.0 + float(label.length()) * float(_font_size()) * 0.62
	return Vector2(ceilf(w), h)


func _draw() -> void:
	if settings == null:
		settings = UiSettingsScript.new()
	var joy: int = settings.joy_for(action)
	var key: int = settings.key_for(action)
	var h := _chip_size()
	var x := 0.0
	if _shown_controller():
		_draw_controller(Rect2(Vector2(x, (size.y - h) * 0.5), Vector2(h, h)), joy)
		x += h
	if _shown_keyboard():
		if x > 0.0:
			x += 4.0
		var label := key_label(key)
		var w := 8.0 + float(label.length()) * float(_font_size()) * 0.62
		_draw_keycap(Rect2(Vector2(x, (size.y - h) * 0.5), Vector2(w, h)), label)


# --------------------------------------------------------------------------
# Drawing
# --------------------------------------------------------------------------

func _font() -> Font:
	return ThemeFactoryRef.mono_font() if ThemeFactoryRef.mono_font() != null else get_theme_default_font()


func _draw_text(rect: Rect2, text: String, color: Color, font_size := -1) -> void:
	var font := _font()
	var fs := _font_size() if font_size < 0 else font_size
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var pos := Vector2(
		rect.position.x + (rect.size.x - text_size.x) * 0.5,
		rect.position.y + (rect.size.y + text_size.y * 0.64) * 0.5)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)


func _draw_controller(rect: Rect2, joy: int) -> void:
	var glyph := controller_glyph(joy)
	var center := rect.get_center()
	var radius := rect.size.x * 0.5
	var color := ThemeFactoryRef.TEXT_DIM
	match String(glyph["kind"]):
		"face":
			var slot := String(glyph["slot"])
			color = FACE_COLORS.get(slot, ThemeFactoryRef.TEXT_DIM)
			draw_circle(center, radius, Color(color, 0.16))
			draw_arc(center, radius - 1.0, 0.0, TAU, 28, Color(color, 0.75), 1.5, true)
			_draw_text(rect, String(glyph["label"]), color)
		"dpad":
			_draw_dpad(rect, String(glyph["label"]))
		"shoulder":
			var box := StyleBoxFlat.new()
			box.bg_color = Color(ThemeFactoryRef.PANEL_3, 0.9)
			box.border_color = ThemeFactoryRef.LINE
			box.set_border_width_all(1)
			box.set_corner_radius_all(4)
			draw_style_box(box, rect)
			_draw_text(rect, String(glyph["label"]), ThemeFactoryRef.TEXT_DIM)
		"start", "back", "guide":
			var box2 := StyleBoxFlat.new()
			box2.bg_color = Color(ThemeFactoryRef.PANEL_3, 0.9)
			box2.border_color = ThemeFactoryRef.LINE
			box2.set_border_width_all(1)
			box2.set_corner_radius_all(int(radius))
			draw_style_box(box2, rect)
			if glyph["kind"] == "start":
				for i in 3:
					var y := rect.position.y + radius * (0.6 + 0.4 * float(i))
					draw_line(Vector2(rect.position.x + radius * 0.45, y), Vector2(rect.end.x - radius * 0.45, y), ThemeFactoryRef.TEXT_DIM, 1.2)
			elif glyph["kind"] == "back":
				var pts := PackedVector2Array([
					Vector2(center.x + radius * 0.3, center.y - radius * 0.32),
					Vector2(center.x - radius * 0.3, center.y),
					Vector2(center.x + radius * 0.3, center.y + radius * 0.32),
				])
				draw_polyline(pts, ThemeFactoryRef.TEXT_DIM, 1.4, true)
			else:
				draw_arc(center, radius * 0.45, 0.0, TAU, 16, ThemeFactoryRef.TEXT_DIM, 1.2, true)
		"stick":
			draw_circle(center, radius * 0.72, Color(ThemeFactoryRef.PANEL_3, 0.9))
			draw_arc(center, radius * 0.72, 0.0, TAU, 20, ThemeFactoryRef.LINE, 1.2, true)
			draw_circle(center, radius * 0.34, ThemeFactoryRef.TEXT_DIM)
		_:
			var box3 := StyleBoxFlat.new()
			box3.bg_color = Color(ThemeFactoryRef.PANEL_3, 0.9)
			box3.border_color = ThemeFactoryRef.LINE
			box3.set_border_width_all(1)
			box3.set_corner_radius_all(4)
			draw_style_box(box3, rect)
			_draw_text(rect, String(glyph["label"]), ThemeFactoryRef.TEXT_DIM, maxi(8, _font_size() - 2))


func _draw_dpad(rect: Rect2, direction: String) -> void:
	var c := rect.get_center()
	var arm := rect.size.x * 0.30
	var thick := rect.size.x * 0.24
	var base := Color(ThemeFactoryRef.PANEL_3, 0.9)
	var hot := ThemeFactoryRef.MINT
	var up := Rect2(c.x - thick * 0.5, c.y - arm - thick * 0.5, thick, arm + thick * 0.5)
	var down := Rect2(c.x - thick * 0.5, c.y, thick, arm + thick * 0.5)
	var left := Rect2(c.x - arm - thick * 0.5, c.y - thick * 0.5, arm + thick * 0.5, thick)
	var right := Rect2(c.x, c.y - thick * 0.5, arm + thick * 0.5, thick)
	for part in [[up, "Up"], [down, "Down"], [left, "Left"], [right, "Right"]]:
		draw_rect(part[0], hot if direction == part[1] else base, true)


func _draw_keycap(rect: Rect2, label: String) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = ThemeFactoryRef.PANEL_2
	box.border_color = ThemeFactoryRef.LINE
	box.set_border_width_all(1)
	box.set_corner_radius_all(3)
	box.shadow_color = Color(0, 0, 0, 0.35)
	box.shadow_size = 1
	draw_style_box(box, rect)
	_draw_text(rect, label, ThemeFactoryRef.TEXT)
