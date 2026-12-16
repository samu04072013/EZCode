class_name PreviewGameAPI
extends RefCounted
## Godot-side implementation of the Lua game API used by the preview.
##
## Every callable writes into the shared draw buffer, reads the Input
## singleton or plays a short chip beep - Lua never touches the scene tree.
## The dictionary built by build_api() is what the runner hands to
## LuaHost.start(api).
##
## --------------------------------------------------------------------------
## Game API (Lua global name -> Godot Callable)
## --------------------------------------------------------------------------
## Drawing, sound and time (single player and multiplayer):
##   cls(c)                    clear the screen to a palette index
##   rectfill(x, y, w, h, c)    filled rect
##   circfill(x, y, r, c)       filled circle
##   print(text, x, y, c)      text (no x/y = terminal cursor)
##   spr(id, x, y) / sprite(...) draw a project sprite
##   sfx(id)                   play a project sound as a chip beep
##   time()                    seconds since the preview started
##
## Local multiplayer (1-4 players, see PreviewPlayers):
##   players()                 number of active local players (1-4)
##   btn(player, name)         direction -> dx, dy ; face button -> bool.
##                             btn("left") means player 1 (backwards compatible)
##   key(player, name)         keyboard key for the keyboard player; pads fall
##                             back to the matching face button
##   player_color(player)      palette index for that player (6, 11, 13, 8)
##   split(mode)               "none" | "vertical" | "horizontal"
##   camera(player, x, y)      per-player camera offset; each player viewport is
##                             clipped to its share of the 640x360 canvas
## --------------------------------------------------------------------------

const PlayersScript := preload("res://src/preview/players.gd")

const FONT_LINE := 18.0

var buffer
var project
var audio: AudioStreamPlayer
## Optional PreviewPlayers / PreviewCanvas for local multiplayer.
var player_input
var screen
var start_ms := 0

var _cursor := Vector2.ZERO
var _beep_cache := {}


func _init(draw_buffer, project_data = null, audio_player: AudioStreamPlayer = null,
		player_manager = null, game_screen = null) -> void:
	buffer = draw_buffer
	project = project_data
	audio = audio_player
	player_input = player_manager
	screen = game_screen
	start_ms = Time.get_ticks_msec()


## Lua global name -> Godot Callable, matching the shared contract set
## (print cls rectfill circfill sprite/spr sfx btn key time).
func build_api() -> Dictionary:
	var api := {}
	api["cls"] = Callable(self, "cls")
	api["rectfill"] = Callable(self, "rectfill")
	api["circfill"] = Callable(self, "circfill")
	api["print"] = Callable(self, "print_text")
	api["spr"] = Callable(self, "spr")
	api["sprite"] = Callable(self, "spr")
	api["sfx"] = Callable(self, "sfx")
	api["btn"] = Callable(self, "btn")
	api["key"] = Callable(self, "key")
	api["time"] = Callable(self, "time_seconds")
	api["players"] = Callable(self, "players")
	api["player_color"] = Callable(self, "player_color")
	api["split"] = Callable(self, "split")
	api["camera"] = Callable(self, "camera")
	return api


# --------------------------------------------------------------------------
# Drawing
# --------------------------------------------------------------------------

func cls(c: Variant = 0) -> void:
	_cursor = Vector2.ZERO
	buffer.cls(_as_int(c))


func rectfill(x: Variant = 0, y: Variant = 0, w: Variant = 0, h: Variant = 0, c: Variant = 5) -> void:
	buffer.rectfill(x, y, w, h, _as_int(c))


func circfill(x: Variant = 0, y: Variant = 0, r: Variant = 0, c: Variant = 5) -> void:
	buffer.circfill(x, y, r, _as_int(c))


## print(text, x, y, color): without coordinates it behaves like a terminal
## and advances a cursor, with coordinates it draws exactly where asked.
func print_text(text: Variant = "", x: Variant = null, y: Variant = null, c: Variant = 5) -> void:
	var px := _cursor.x if x == null else float(x)
	var py := _cursor.y if y == null else float(y)
	buffer.print_text(str(text), px, py, _as_int(c))
	if y == null:
		_cursor = Vector2(px, py + FONT_LINE)


func spr(id: Variant = "", x: Variant = 0, y: Variant = 0) -> void:
	buffer.spr(id, x, y)


# --------------------------------------------------------------------------
# Sound
# --------------------------------------------------------------------------

func sfx(id: Variant = "") -> void:
	if audio == null:
		return
	var freq := 660.0
	var duration := 0.09
	if project != null:
		var snd: Dictionary = project.sounds.get(String(id), {})
		if not snd.is_empty():
			var channels: Array = snd.get("channels", [])
			if not channels.is_empty():
				var notes: Array = channels[0].get("notes", [])
				if not notes.is_empty():
					var note: Dictionary = notes[0]
					freq = 440.0 * pow(2.0, (float(note.get("note", 69)) - 69.0) / 12.0)
					var step_seconds := 60.0 / maxf(30.0, float(snd.get("bpm", 120))) / 4.0
					duration = clampf(float(note.get("len", 1)) * step_seconds, 0.03, 0.5)
	audio.stream = _beep(freq, duration)
	audio.play()


func _beep(freq: float, duration: float) -> AudioStreamWAV:
	var key := "%d:%d" % [int(freq), int(duration * 1000.0)]
	if _beep_cache.has(key):
		return _beep_cache[key]
	var rate := 22050
	var count := maxi(1, int(rate * duration))
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		var t := float(i) / float(rate)
		var env := 1.0 - float(i) / float(count)
		env *= env
		var phase := fmod(t * freq, 1.0)
		var sample := 1.0 if phase < 0.5 else -1.0
		data.encode_s16(i * 2, int(sample * env * 0.22 * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	_beep_cache[key] = wav
	return wav


# --------------------------------------------------------------------------
# Input and time
# --------------------------------------------------------------------------

## players() -> number of active local players (always at least 1).
func players() -> int:
	if player_input != null:
		return maxi(1, player_input.count())
	return 1


## player_color(player) -> palette index for that player slot.
func player_color(player: Variant = 1) -> int:
	var i := clampi(_as_int(player), 1, 4)
	if player_input != null:
		return player_input.color_index(i)
	return PlayersScript.COLORS[i - 1]


## split("none" | "vertical" | "horizontal") -> the applied split mode.
func split(mode: Variant = "none") -> String:
	if screen == null:
		return String(mode)
	screen.set_split(String(mode))
	return screen.split_mode


## camera(player, x, y) -> per-player camera offset in world pixels.
func camera(player: Variant = 1, x: Variant = 0, y: Variant = 0) -> void:
	if screen == null:
		return
	screen.set_camera(_as_int(player), Vector2(float(x), float(y)))


## btn(player, name) -> dx, dy for directions, bool for face buttons.
## btn("left") addresses player 1, keeping the single-player API unchanged.
func btn(a: Variant = "", b: Variant = "") -> Variant:
	var player := 1
	var name := str(a)
	if b != null and str(b) != "":
		player = maxi(1, _as_int(a))
		name = str(b)
	var n := name.to_lower()
	if player_input != null:
		match n:
			"", "any", "dir", "dpad", "stick", "move", "left", "right", "up", "down":
				return player_input.direction(player)
			"a", "accept", "b", "cancel", "run", "pause", "start", "select", "x", "y":
				return player_input.button(player, n)
		return player_input.direction(player).length() > 0.0
	# No player manager: the original single-player input path.
	match n:
		"", "any", "dir", "dpad", "stick", "move", "left", "right", "up", "down":
			return _direction()
		"a", "accept", "b", "cancel", "run", "pause", "start", "select":
			return _button_pressed(n)
	return _direction().length() > 0.0


## key(player, name) -> bool. key("space") addresses player 1.
func key(a: Variant = "", b: Variant = "") -> bool:
	var player := 1
	var name := str(a)
	if b != null and str(b) != "":
		player = maxi(1, _as_int(a))
		name = str(b)
	if player_input != null:
		return player_input.key(player, name)
	var code := _key_code(name.to_lower())
	return code != KEY_NONE and Input.is_key_pressed(code)


func time_seconds() -> float:
	return float(Time.get_ticks_msec() - start_ms) / 1000.0


func _direction() -> Vector2:
	var v := Vector2.ZERO
	if InputMap.has_action(&"ui_left"):
		v = Input.get_vector(&"ui_left", &"ui_right", &"ui_up", &"ui_down")
	var jx := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
	var jy := Input.get_joy_axis(0, JOY_AXIS_LEFT_Y)
	if absf(jx) > 0.2 or absf(jy) > 0.2:
		v += Vector2(jx, jy)
	return v.limit_length(1.0)


func _button_pressed(n: String) -> bool:
	match n:
		"a", "accept":
			return _action(&"btn_accept") or _action(&"ui_accept")
		"b", "cancel":
			return _action(&"btn_cancel") or _action(&"ui_cancel")
		"run":
			return _action(&"btn_run")
		"pause", "start", "select":
			return _action(&"btn_stop") or Input.is_key_pressed(KEY_P)
	return false


func _action(name: StringName) -> bool:
	return InputMap.has_action(name) and Input.is_action_pressed(name)


static func _key_code(name: String) -> int:
	match name:
		"left": return KEY_LEFT
		"right": return KEY_RIGHT
		"up": return KEY_UP
		"down": return KEY_DOWN
		"space": return KEY_SPACE
		"enter", "return": return KEY_ENTER
		"escape", "esc": return KEY_ESCAPE
		"tab": return KEY_TAB
		"shift": return KEY_SHIFT
		"ctrl": return KEY_CTRL
	if name.length() == 1:
		var ch := name.to_upper()
		if ch >= "A" and ch <= "Z":
			return KEY_A + (ch.unicode_at(0) - "A".unicode_at(0))
		if ch >= "0" and ch <= "9":
			return KEY_0 + int(ch)
	return KEY_NONE


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

## Lua numbers arrive as floats; be forgiving about strings and bools too.
static func _as_int(value: Variant) -> int:
	match typeof(value):
		TYPE_INT:
			return int(value)
		TYPE_FLOAT:
			return int(value)
		TYPE_BOOL:
			return 1 if bool(value) else 0
		TYPE_STRING, TYPE_STRING_NAME:
			var text := String(value)
			if text.is_valid_int():
				return int(text)
			if text.is_valid_float():
				return int(float(text))
	return 0
