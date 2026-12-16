class_name PreviewPlayers
extends RefCounted
## Local multiplayer device assignment and per-player input for the preview.
##
## One joypad per player, in the order the system reports them. The keyboard
## is player 1 when no pad is assigned. Devices are polled individually
## (Input.is_joy_button_pressed(device, ...) / Input.get_joy_axis(device, ...))
## so every player reads their own controller. Input providers are injectable
## so tests can fake device states without hardware.

const MAX_PLAYERS := 4
const KEYBOARD := -1
## Palette indexes for P1..P4 (mint, pink, amber, cyan).
const COLORS: Array[int] = [6, 11, 13, 8]
const DEADZONE := 0.2

## One entry per active player: KEYBOARD (-1) or a joypad device id.
var devices: Array[int] = []

# Injectable providers; empty means use the Input singleton.
var joy_button := Callable()
var joy_axis := Callable()
var key_down := Callable()

var _pads: Array[int] = []


# --------------------------------------------------------------------------
# Assignment
# --------------------------------------------------------------------------

## Replace the connected pad list (hotplug / tests) and rebuild players.
func set_pads(pad_ids: Array) -> void:
	_pads.clear()
	for id in pad_ids:
		_pads.append(int(id))
	_rebuild()


func pad_ids() -> Array:
	return _pads.duplicate()


func _rebuild() -> void:
	devices.clear()
	if _pads.is_empty():
		devices.append(KEYBOARD)
		return
	for i in mini(MAX_PLAYERS, _pads.size()):
		devices.append(_pads[i])


func count() -> int:
	return devices.size()


func has_player(player: int) -> bool:
	return player >= 1 and player <= devices.size()


## Joypad device id for a 1-based player, or KEYBOARD (-1).
func device_for(player: int) -> int:
	if not has_player(player):
		return KEYBOARD
	return devices[player - 1]


func is_keyboard(player: int) -> bool:
	return has_player(player) and devices[player - 1] == KEYBOARD


## "P1 pad 0 · P2 pad 1" (or "P1 keyboard"), shown in the preview HUD.
func mapping_text() -> String:
	var parts := PackedStringArray()
	for i in devices.size():
		if devices[i] == KEYBOARD:
			parts.append("P%d keyboard" % (i + 1))
		else:
			parts.append("P%d pad %d" % [i + 1, devices[i]])
	return " · ".join(parts)


# --------------------------------------------------------------------------
# Per-player input
# --------------------------------------------------------------------------

## Direction vector for a player: pad left stick / d-pad, or arrows + WASD.
func direction(player: int) -> Vector2:
	if not has_player(player):
		return Vector2.ZERO
	if devices[player - 1] == KEYBOARD:
		return _keyboard_direction()
	return _pad_direction(devices[player - 1])


func button(player: int, name: String) -> bool:
	if not has_player(player):
		return false
	var n := name.to_lower()
	if devices[player - 1] == KEYBOARD:
		return _keyboard_button(n)
	return _pad_button(devices[player - 1], n)


## Physical key query for the keyboard player; on a pad it falls back to
## the matching face button so `key()` works for every player.
func key(player: int, name: String) -> bool:
	if not has_player(player):
		return false
	if devices[player - 1] == KEYBOARD:
		var code := key_code(name.to_lower())
		return code != KEY_NONE and _key(code)
	return _pad_button(devices[player - 1], name.to_lower())


## Palette index for a player slot (clamped to P1..P4).
func color_index(player: int) -> int:
	return COLORS[clampi(player, 1, MAX_PLAYERS) - 1]


# --------------------------------------------------------------------------
# Devices
# --------------------------------------------------------------------------

func _keyboard_direction() -> Vector2:
	var v := Vector2.ZERO
	if _key(KEY_LEFT) or _key(KEY_A):
		v.x -= 1.0
	if _key(KEY_RIGHT) or _key(KEY_D):
		v.x += 1.0
	if _key(KEY_UP) or _key(KEY_W):
		v.y -= 1.0
	if _key(KEY_DOWN) or _key(KEY_S):
		v.y += 1.0
	return v.limit_length(1.0)


func _pad_direction(device: int) -> Vector2:
	var x := _axis(device, JOY_AXIS_LEFT_X)
	var y := _axis(device, JOY_AXIS_LEFT_Y)
	var v := Vector2.ZERO
	if absf(x) > DEADZONE or absf(y) > DEADZONE:
		v = Vector2(x, y)
	if _button(device, JOY_BUTTON_DPAD_LEFT):
		v.x -= 1.0
	if _button(device, JOY_BUTTON_DPAD_RIGHT):
		v.x += 1.0
	if _button(device, JOY_BUTTON_DPAD_UP):
		v.y -= 1.0
	if _button(device, JOY_BUTTON_DPAD_DOWN):
		v.y += 1.0
	return v.limit_length(1.0)


func _keyboard_button(n: String) -> bool:
	match n:
		"a", "accept", "fire", "jump":
			return _key(KEY_SPACE) or _key(KEY_ENTER)
		"b", "cancel", "dash":
			return _key(KEY_SHIFT)
		"x", "run", "start":
			return _key(KEY_F)
		"up":
			return _key(KEY_UP) or _key(KEY_W)
		"down":
			return _key(KEY_DOWN) or _key(KEY_S)
		"left":
			return _key(KEY_LEFT) or _key(KEY_A)
		"right":
			return _key(KEY_RIGHT) or _key(KEY_D)
	return false


func _pad_button(device: int, n: String) -> bool:
	match n:
		"a", "accept", "fire", "jump":
			# Right face button, matching the app's ui_accept mapping.
			return _button(device, JOY_BUTTON_B)
		"b", "cancel", "dash":
			return _button(device, JOY_BUTTON_A)
		"x":
			return _button(device, JOY_BUTTON_X)
		"y":
			return _button(device, JOY_BUTTON_Y)
		"run", "start", "pause":
			return _button(device, JOY_BUTTON_START)
		"up":
			return _button(device, JOY_BUTTON_DPAD_UP) or _axis(device, JOY_AXIS_LEFT_Y) < -0.5
		"down":
			return _button(device, JOY_BUTTON_DPAD_DOWN) or _axis(device, JOY_AXIS_LEFT_Y) > 0.5
		"left":
			return _button(device, JOY_BUTTON_DPAD_LEFT) or _axis(device, JOY_AXIS_LEFT_X) < -0.5
		"right":
			return _button(device, JOY_BUTTON_DPAD_RIGHT) or _axis(device, JOY_AXIS_LEFT_X) > 0.5
	return false


static func key_code(name: String) -> int:
	match name:
		"left":
			return KEY_LEFT
		"right":
			return KEY_RIGHT
		"up":
			return KEY_UP
		"down":
			return KEY_DOWN
		"space":
			return KEY_SPACE
		"enter", "return":
			return KEY_ENTER
		"escape", "esc":
			return KEY_ESCAPE
		"tab":
			return KEY_TAB
		"shift":
			return KEY_SHIFT
		"ctrl":
			return KEY_CTRL
	if name.length() == 1:
		var ch := name.to_upper()
		if ch >= "A" and ch <= "Z":
			return KEY_A + (ch.unicode_at(0) - "A".unicode_at(0))
		if ch >= "0" and ch <= "9":
			return KEY_0 + int(ch)
	return KEY_NONE


# --------------------------------------------------------------------------
# Provider indirection
# --------------------------------------------------------------------------

func _button(device: int, button_index: int) -> bool:
	if joy_button.is_valid():
		return bool(joy_button.call(device, button_index))
	return Input.is_joy_button_pressed(device, button_index)


func _axis(device: int, axis: int) -> float:
	if joy_axis.is_valid():
		return float(joy_axis.call(device, axis))
	return Input.get_joy_axis(device, axis)


func _key(code: int) -> bool:
	if key_down.is_valid():
		return bool(key_down.call(code))
	return Input.is_key_pressed(code)
