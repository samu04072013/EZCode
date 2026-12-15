extends Control
## P6 - real-time preview and testing mode with hot reload.
##
## Full-screen overlay mounted by the editor shell. It owns the game
## viewport (640x360 logical, integer-scaled), the runner toolbar, the
## performance HUD and the error console. The Lua VM itself lives in
## App.lua (LuaHost contract); PreviewRunner drives it and this script
## supplies the game API + draw buffer.

const Runner := preload("res://src/preview/preview_runner.gd")
const DrawBuffer := preload("res://src/preview/draw_buffer.gd")
const GameAPI := preload("res://src/preview/game_api.gd")
const CanvasNode := preload("res://src/preview/game_canvas.gd")
const GraphCompiler := preload("res://src/preview/graph_compiler.gd")

const FRAME_STEP := 1.0 / 60.0
const CONSOLE_MAX_LINES := 200
const HUD_REFRESH := 0.12
## Integer zoom steps offered by the Zoom button: auto-fit then 1x..6x.
const ZOOM_STEPS: Array[int] = [0, 1, 2, 3, 4, 6]

var _runner
var _buffer
var _api
var _audio: AudioStreamPlayer
var _canvas

var _panel: PanelContainer
var _panel_margin: MarginContainer
var _header: Control
var _side: Control
var _footer: Control
var _game_frame: PanelContainer
var _caption: HBoxContainer
var _caption_left: Label
var _main_row: HBoxContainer
var _full_hint: Label
var _title: Label
var _mode_label: Label
var _status_chip: Label

var _run_button: Button
var _stop_button: Button
var _pause_button: Button
var _step_button: Button
var _reload_button: Button
var _full_button: Button
var _auto_button: Button
var _zoom_button: Button
var _zoom_index := 0
var _hot_label: Label
var _hud_labels := {}
var _perf_note: Label

var _console: RichTextLabel
var _console_meta: Label
var _console_entries: Array[String] = []

var _hot_timer: Timer
var _accum := 0.0
var _hud_timer := 0.0
var _fullscreen := false


func _ready() -> void:
	theme = App.theme
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	_buffer = DrawBuffer.new()
	_audio = AudioStreamPlayer.new()
	_audio.name = "GameAudio"
	add_child(_audio)
	_build()
	_setup_runner()
	_connect_app()
	_update_status_chip()
	_update_buttons()
	if String(App.debug_flags.get("extra", "")) == "preview":
		call_deferred("_start_preview")


func _exit_tree() -> void:
	if _runner != null:
		_runner.stop()
		_runner.dispose()


# --------------------------------------------------------------------------
# Wiring
# --------------------------------------------------------------------------

func _setup_runner() -> void:
	_runner = Runner.new(App.lua)
	_runner.api_provider = _build_api
	_runner.source_provider = _collect_sources
	_runner.state_changed.connect(_on_state_changed)
	_runner.error_reported.connect(_on_error_reported)
	_runner.reloaded.connect(_on_reloaded)


func _connect_app() -> void:
	App.run_requested.connect(_on_run_requested)
	App.stop_requested.connect(_on_stop_requested)
	App.lua_output.connect(_on_lua_output)
	App.project_changed.connect(_on_project_changed)
	App.mode_changed.connect(func(_m: StringName) -> void: _refresh_mode_label())


func _build_api() -> Dictionary:
	_buffer.clear()
	_api = GameAPI.new(_buffer, App.project, _audio)
	return _api.build_api()


## Compatibility shim, loaded before the project's own scripts.
## The Godot->Lua bridge returns a single value per call, but the shared
## demo API expects `local ax, ay = btn("left")`. If btn() hands back a
## Vector2-style table, unpack it into two numbers; if a future bridge
## already returns two values, pass them through untouched.
const BOOT_SHIM := """local _preview_btn = btn
if _preview_btn then
  function btn(name)
    local a, b = _preview_btn(name)
    if b ~= nil then return a, b end
    if type(a) == "table" and a.x ~= nil then return a.x, a.y end
    return a
  end
end
"""


## Every Lua source the preview should load: a small boot shim, project
## scripts, and one generated chunk per logic graph.
func _collect_sources() -> Dictionary:
	var sources := {}
	if App.project == null:
		return sources
	sources["__preview_boot.lua"] = BOOT_SHIM
	for name in App.project.scripts:
		sources[String(name)] = String(App.project.scripts[name])
	for graph_name in App.project.graphs:
		var code: String = GraphCompiler.compile(App.project.graphs[graph_name], String(graph_name))
		if code.strip_edges() != "":
			sources["graph_%s.lua" % String(graph_name)] = code
	return sources


# --------------------------------------------------------------------------
# Layout
# --------------------------------------------------------------------------

func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(ThemeFactory.BG_DEEP, 0.88)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	_panel_margin = MarginContainer.new()
	_panel_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_apply_margins()
	add_child(_panel_margin)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", _box(ThemeFactory.PANEL, 16,
			ThemeFactory.LINE, 1, 18, 16))
	_panel_margin.add_child(_panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_panel.add_child(column)

	_header = _build_header()
	column.add_child(_header)

	_main_row = HBoxContainer.new()
	_main_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_main_row.add_theme_constant_override("separation", 18)
	column.add_child(_main_row)

	_game_frame = _build_game_area()
	_main_row.add_child(_game_frame)

	_side = _build_side()
	_main_row.add_child(_side)

	_footer = _build_footer()
	column.add_child(_footer)

	_full_hint = Label.new()
	_full_hint.text = "B / Esc  exit fullscreen      F11  windowed"
	_full_hint.theme_type_variation = "Faint"
	_full_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_full_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_full_hint.offset_top = -36
	_full_hint.offset_bottom = -10
	_full_hint.visible = false
	add_child(_full_hint)

	_hot_timer = Timer.new()
	_hot_timer.wait_time = 0.25
	_hot_timer.autostart = true
	_hot_timer.timeout.connect(_on_hot_timer_timeout)
	add_child(_hot_timer)


func _apply_margins() -> void:
	var pad := 16 if App.mode == App.MODE_HANDHELD else 28
	_panel_margin.add_theme_constant_override("margin_left", pad)
	_panel_margin.add_theme_constant_override("margin_right", pad)
	_panel_margin.add_theme_constant_override("margin_top", 20)
	_panel_margin.add_theme_constant_override("margin_bottom", 18)


func _build_header() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var badge := PanelContainer.new()
	badge.theme_type_variation = "Chip"
	var badge_label := Label.new()
	badge_label.text = "PREVIEW"
	badge_label.add_theme_color_override("font_color", ThemeFactory.MINT)
	badge_label.add_theme_font_size_override("font_size", 12)
	badge.add_child(badge_label)
	row.add_child(badge)

	_title = Label.new()
	_title.theme_type_variation = "Dim"
	_title.text = App.project.project_name if App.project != null else "Project"
	row.add_child(_title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_mode_label = Label.new()
	_mode_label.theme_type_variation = "Faint"
	row.add_child(_mode_label)
	_refresh_mode_label()

	var chip := PanelContainer.new()
	chip.theme_type_variation = "Chip"
	_status_chip = Label.new()
	_status_chip.text = "READY"
	_status_chip.add_theme_font_size_override("font_size", 12)
	_status_chip.add_theme_color_override("font_color", ThemeFactory.TEXT_DIM)
	chip.add_child(_status_chip)
	row.add_child(chip)
	return row


func _refresh_mode_label() -> void:
	if _mode_label == null:
		return
	# Always derive the size from the live viewport - the app may run at
	# 720p, 1080p or 4K, so no resolution is ever hardcoded.
	var mode_text := "HANDHELD" if App.mode == App.MODE_HANDHELD else "TV"
	_mode_label.text = "%s · %s" % [mode_text, _viewport_text()]


func _viewport_text() -> String:
	var vp := get_viewport_rect().size
	return "%d×%d" % [int(vp.x), int(vp.y)]


func _build_game_area() -> PanelContainer:
	var frame := PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_theme_stylebox_override("panel", _neon_box(2, 12))

	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	frame.add_child(inner)

	_canvas = CanvasNode.new()
	_canvas.buffer = _buffer
	_canvas.project = App.project
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.custom_minimum_size = Vector2(320, 180)
	inner.add_child(_canvas)

	_caption = HBoxContainer.new()
	_caption_left = Label.new()
	_caption_left.theme_type_variation = "Faint"
	_caption.add_child(_caption_left)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_caption.add_child(gap)
	var right := Label.new()
	right.text = "60 fps cap"
	right.theme_type_variation = "Faint"
	_caption.add_child(right)
	inner.add_child(_caption)
	_update_caption()
	return frame


## The 640x360 logical screen is always integer-scaled; the caption reports
## the scale actually in use so it stays truthful at 720p, 1080p and 4K.
func _update_caption() -> void:
	if _caption_left == null or _canvas == null:
		return
	var factor: int = _canvas.scale_factor()
	var mode := "auto" if _canvas.fixed_scale == 0 else "locked"
	_caption_left.text = "640×360 logical · %dx %s · pixel-perfect" % [factor, mode]


func _build_side() -> Control:
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(372, 0)
	side.add_theme_constant_override("separation", 12)
	side.add_child(_build_toolbar())
	side.add_child(_build_hud())
	side.add_child(_build_console())
	return side


func _build_toolbar() -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Raised"
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)

	var head := HBoxContainer.new()
	var tag := Label.new()
	tag.text = "RUNNER"
	tag.theme_type_variation = "Badge"
	head.add_child(tag)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(gap)
	_hot_label = Label.new()
	_hot_label.text = "auto reload"
	_hot_label.theme_type_variation = "Faint"
	head.add_child(_hot_label)
	v.add_child(head)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	_run_button = _tool_button("Run", "PrimaryButton", _start_preview)
	_stop_button = _tool_button("Stop", "GhostButton", _close_preview)
	_pause_button = _tool_button("Pause", "GhostButton", _toggle_pause)
	_step_button = _tool_button("Step", "GhostButton", _step_frame)
	_reload_button = _tool_button("Reload", "GhostButton", _reload)
	_full_button = _tool_button("Full", "GhostButton", _toggle_fullscreen)
	for b in [_run_button, _stop_button, _pause_button, _step_button, _reload_button, _full_button]:
		grid.add_child(b)
	v.add_child(grid)

	var auto_row := HBoxContainer.new()
	auto_row.add_theme_constant_override("separation", 8)
	_auto_button = Button.new()
	_auto_button.text = "Auto ⟳"
	_auto_button.toggle_mode = true
	_auto_button.button_pressed = true
	_auto_button.theme_type_variation = "GhostButton"
	_auto_button.focus_mode = Control.FOCUS_ALL
	_auto_button.toggled.connect(_on_auto_toggled)
	auto_row.add_child(_auto_button)
	_zoom_button = _tool_button("Zoom auto", "GhostButton", _cycle_zoom)
	auto_row.add_child(_zoom_button)
	v.add_child(auto_row)
	return panel


func _tool_button(text: String, variation: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = variation
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(0, 38)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	return b


func _build_hud() -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Raised"
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)

	var head := HBoxContainer.new()
	var tag := Label.new()
	tag.text = "PERFORMANCE"
	tag.theme_type_variation = "Badge"
	head.add_child(tag)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(gap)
	var target := Label.new()
	target.text = "16.7 ms budget"
	target.theme_type_variation = "Faint"
	head.add_child(target)
	v.add_child(head)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 2)
	for pair in [["FPS", "fps"], ["FRAME", "frame"], ["LUA", "lua"], ["MEM", "mem"],
			["VIEW", "view"], ["ZOOM", "zoom"]]:
		var key := Label.new()
		key.text = String(pair[0])
		key.theme_type_variation = "Faint"
		grid.add_child(key)
		var value := Label.new()
		value.text = "--"
		value.theme_type_variation = "MonoSmall"
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(value)
		_hud_labels[String(pair[1])] = value
	v.add_child(grid)

	_perf_note = Label.new()
	_perf_note.text = "idle · waiting for a run"
	_perf_note.theme_type_variation = "Faint"
	v.add_child(_perf_note)
	return panel


func _build_console() -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _box(Color("#06080f"), 10,
			ThemeFactory.LINE, 1, 12, 10))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)

	var head := HBoxContainer.new()
	var tag := Label.new()
	tag.text = "CONSOLE"
	tag.theme_type_variation = "Badge"
	head.add_child(tag)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(gap)
	_console_meta = Label.new()
	_console_meta.text = "0 lines"
	_console_meta.theme_type_variation = "Faint"
	head.add_child(_console_meta)
	v.add_child(head)

	_console = RichTextLabel.new()
	_console.bbcode_enabled = true
	_console.scroll_following = true
	_console.selection_enabled = true
	_console.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_console.custom_minimum_size = Vector2(0, 150)
	_console.add_theme_font_size_override("normal_font_size", 13)
	var mono := ThemeFactory.mono_font()
	if mono != null:
		_console.add_theme_font_override("normal_font", mono)
	v.add_child(_console)
	return panel


func _build_footer() -> Control:
	var row := HBoxContainer.new()
	var hint := Label.new()
	hint.text = "F5 Run · F6 Stop · P Pause · N Step · R Reload · Z Zoom · F11 Fullscreen"
	hint.theme_type_variation = "Faint"
	row.add_child(hint)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)
	var right := Label.new()
	right.text = "L/R tools keep working · Ctrl+S saves"
	right.theme_type_variation = "Faint"
	row.add_child(right)
	return row


# --------------------------------------------------------------------------
# Run control
# --------------------------------------------------------------------------


func _start_preview() -> void:
	_show_overlay()
	if _runner.is_active():
		_reload("run")
		return
	_console_clear()
	_buffer.clear()
	_canvas.placeholder_text = ""
	_canvas.placeholder_hint = ""
	if App.project != null:
		_runner.entry_name = App.project.entry_script
		_title.text = App.project.project_name
	_append_console("[color=#5b657f]run[/color] %s · %d script(s)" % [
		_runner.entry_name, _collect_sources().size()])
	_runner.start()
	_update_buttons()
	_update_status_chip()


func _close_preview() -> void:
	if _runner != null:
		_runner.stop()
	App.set_preview_state({"running": false, "state": "idle"})
	_hide_overlay()
	_update_buttons()
	_update_status_chip()


func _reload(reason := "manual") -> void:
	if _runner == null:
		return
	if not _runner.is_active():
		_start_preview()
		return
	_runner.reload(reason)
	_update_buttons()


func _toggle_pause() -> void:
	if _runner == null:
		return
	_runner.toggle_pause()
	_update_buttons()
	_update_status_chip()


func _step_frame() -> void:
	if _runner == null:
		return
	if _runner.step(FRAME_STEP):
		_canvas.queue_redraw()
		_update_hud()


func _cycle_zoom() -> void:
	_zoom_index = (_zoom_index + 1) % ZOOM_STEPS.size()
	_canvas.fixed_scale = ZOOM_STEPS[_zoom_index]
	_zoom_button.text = "Zoom %s" % _zoom_label()
	_update_caption()
	_canvas.queue_redraw()
	_update_hud()


func _zoom_label() -> String:
	var step: int = ZOOM_STEPS[_zoom_index]
	return "auto" if step == 0 else "%dx" % step


func _on_auto_toggled(on: bool) -> void:
	if _runner == null:
		return
	_runner.hot_reload_enabled = on
	_runner.manual_reload = not on
	_auto_button.text = "Auto ⟳" if on else "Manual ⟳"
	_hot_label.text = "watching scripts" if on else "press Reload to apply"


# --------------------------------------------------------------------------
# App signals
# --------------------------------------------------------------------------

func _on_run_requested() -> void:
	_start_preview()


func _on_stop_requested() -> void:
	_close_preview()


func _on_lua_output(text: String) -> void:
	_append_console(_escape_bbcode(text.strip_edges()))


func _on_project_changed() -> void:
	if App.project == null:
		return
	_title.text = App.project.project_name
	_canvas.project = App.project
	if _runner != null:
		_runner.entry_name = App.project.entry_script


# --------------------------------------------------------------------------
# Runner signals
# --------------------------------------------------------------------------

func _on_state_changed(state: StringName) -> void:
	App.set_preview_state({
		"running": _runner.is_active(),
		"state": String(state),
		"paused": _runner.is_paused(),
		"error": _runner.has_error(),
		"offline": _runner.offline,
	})
	_update_buttons()
	_update_status_chip()
	_canvas.queue_redraw()
	if state == Runner.STATE_RUNNING:
		_set_run_error(false)
		_canvas.placeholder_text = ""
		_canvas.placeholder_hint = ""


func _on_error_reported(message: String, line: int) -> void:
	if _runner.offline:
		_canvas.placeholder_text = "LUA RUNTIME OFFLINE"
		_canvas.placeholder_hint = "The preview lights up when the Lua runtime is installed."
		_canvas.queue_redraw()
		_append_console("[color=#ffc857]OFF[/color] %s" % _escape_bbcode(message))
		_status_chip.text = "OFFLINE"
		_status_chip.add_theme_color_override("font_color", ThemeFactory.AMBER)
		_set_run_error(false)
		_perf_note.text = "offline · UI still live"
		return

	var where := ""
	if line > 0:
		var script_name: String = _runner.current_script
		if script_name == "":
			script_name = _runner.entry_name
		where = "%s:%d: " % [script_name, line]
	_append_console("[color=#ff5c5c]ERR[/color] %s%s" % [where, _escape_bbcode(message)])
	_status_chip.text = "ERROR"
	_status_chip.add_theme_color_override("font_color", ThemeFactory.RED)
	_set_run_error(true)
	_perf_note.text = "error · editor stays responsive"


func _on_reloaded(elapsed_ms: int, reason: String) -> void:
	_hot_label.text = "reloaded in %d ms" % elapsed_ms
	_accum = 0.0
	_append_console("[color=#20e3b2]RELOAD[/color] %d ms (%s)" % [elapsed_ms, reason])
	_update_hud()


# --------------------------------------------------------------------------
# Per-frame
# --------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not visible or _runner == null:
		return
	if _runner.is_running():
		_accum += minf(delta, 0.25)
		var steps := 0
		while _accum >= FRAME_STEP and steps < 4:
			_runner.tick(FRAME_STEP)
			_accum -= FRAME_STEP
			steps += 1
		if steps == 4:
			_accum = 0.0
		_canvas.queue_redraw()
	_hud_timer -= delta
	if _hud_timer <= 0.0:
		_hud_timer = HUD_REFRESH
		_update_hud()


func _update_hud() -> void:
	if _runner == null:
		return
	var st: Dictionary = _runner.stats()
	_set_hud("fps", "%d" % int(round(float(st.get("fps", 0.0)))))
	_set_hud("frame", "%.1f ms" % float(st.get("frame_ms", 0.0)))
	var lua_ms := float(st.get("lua_ms", 0.0))
	_set_hud("lua", "%.2f ms" % lua_ms)
	_set_hud("mem", "%d KB" % int(st.get("memory_kb", 0)))
	_set_hud("view", _viewport_text())
	var factor: int = _canvas.scale_factor() if _canvas != null else 1
	var zoom_mode := " auto" if _canvas != null and _canvas.fixed_scale == 0 else ""
	_set_hud("zoom", "%dx%s" % [factor, zoom_mode])
	_refresh_mode_label()
	if _hud_labels.has("lua"):
		var color := ThemeFactory.MINT
		if lua_ms > 12.0:
			color = ThemeFactory.RED
		elif lua_ms > 8.0:
			color = ThemeFactory.AMBER
		(_hud_labels["lua"] as Label).add_theme_color_override("font_color", color)
	if _runner.is_running() and _perf_note.text.begins_with("idle"):
		_perf_note.text = "live · 60 fps cap"


func _set_hud(id: String, text: String) -> void:
	if _hud_labels.has(id):
		(_hud_labels[id] as Label).text = text


func _update_buttons() -> void:
	if _runner == null or _run_button == null:
		return
	var active: bool = _runner.is_active()
	var running: bool = _runner.is_running()
	var paused: bool = _runner.is_paused()
	_run_button.disabled = running
	_stop_button.disabled = not active
	_pause_button.disabled = not active or _runner.has_error()
	_pause_button.text = "Resume" if paused else "Pause"
	_step_button.disabled = not paused
	_reload_button.disabled = not active


func _update_status_chip() -> void:
	if _status_chip == null or _runner == null:
		return
	if _runner.offline:
		_status_chip.text = "OFFLINE"
		_status_chip.add_theme_color_override("font_color", ThemeFactory.AMBER)
		return
	match _runner.state:
		Runner.STATE_RUNNING:
			_status_chip.text = "RUNNING"
			_status_chip.add_theme_color_override("font_color", ThemeFactory.MINT)
		Runner.STATE_PAUSED:
			_status_chip.text = "PAUSED"
			_status_chip.add_theme_color_override("font_color", ThemeFactory.AMBER)
		Runner.STATE_ERROR:
			_status_chip.text = "ERROR"
			_status_chip.add_theme_color_override("font_color", ThemeFactory.RED)
		_:
			_status_chip.text = "READY"
			_status_chip.add_theme_color_override("font_color", ThemeFactory.TEXT_DIM)


func _set_run_error(on: bool) -> void:
	if _run_button == null:
		return
	if on:
		_run_button.add_theme_stylebox_override("normal",
				_box(ThemeFactory.RED, 10, ThemeFactory.RED, 1, 18, 9))
		_run_button.add_theme_stylebox_override("hover",
				_box(ThemeFactory.RED.lightened(0.12), 10, ThemeFactory.RED.lightened(0.12), 1, 18, 9))
		_run_button.add_theme_stylebox_override("pressed",
				_box(ThemeFactory.RED.darkened(0.15), 10, ThemeFactory.RED.darkened(0.15), 1, 18, 9))
		_run_button.add_theme_color_override("font_color", ThemeFactory.INK)
		_run_button.text = "Retry"
	else:
		_run_button.remove_theme_stylebox_override("normal")
		_run_button.remove_theme_stylebox_override("hover")
		_run_button.remove_theme_stylebox_override("pressed")
		_run_button.remove_theme_color_override("font_color")
		_run_button.text = "Run"


# --------------------------------------------------------------------------
# Hot reload polling
# --------------------------------------------------------------------------

func _on_hot_timer_timeout() -> void:
	if not visible or _runner == null or App.project == null:
		return
	if not _runner.is_active():
		return
	_runner.check_hot_reload(_collect_sources())


# --------------------------------------------------------------------------
# Console
# --------------------------------------------------------------------------

func _append_console(bbcode: String) -> void:
	_console_entries.append(bbcode)
	while _console_entries.size() > CONSOLE_MAX_LINES:
		_console_entries.pop_front()
	_render_console()


func _console_clear() -> void:
	_console_entries.clear()
	_render_console()


func _render_console() -> void:
	if _console == null:
		return
	var lines := PackedStringArray()
	for i in _console_entries.size():
		lines.append("[color=#5b657f]%03d[/color]  %s" % [i + 1, _console_entries[i]])
	_console.clear()
	_console.append_text("\n".join(lines))
	if _console_meta != null:
		_console_meta.text = "%d line(s)" % _console_entries.size()


func _escape_bbcode(text: String) -> String:
	return text.replace("[", "[lb]")


# --------------------------------------------------------------------------
# Fullscreen
# --------------------------------------------------------------------------

func _toggle_fullscreen() -> void:
	_set_fullscreen(not _fullscreen)


func _set_fullscreen(on: bool) -> void:
	if on == _fullscreen:
		return
	_fullscreen = on
	_apply_fullscreen()
	if on:
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null:
			focused.release_focus()
	elif visible:
		_run_button.grab_focus()


func _apply_fullscreen() -> void:
	var on := _fullscreen
	if _header != null:
		_header.visible = not on
	if _side != null:
		_side.visible = not on
	if _footer != null:
		_footer.visible = not on
	if _caption != null:
		_caption.visible = not on
	if _full_hint != null:
		_full_hint.visible = on
	if _full_button != null:
		_full_button.text = "Window" if on else "Full"
	if _panel_margin != null:
		if on:
			for side_name in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
				_panel_margin.add_theme_constant_override(side_name, 0)
		else:
			_apply_margins()
	if _panel != null:
		if on:
			_panel.add_theme_stylebox_override("panel",
					_box(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0, 0))
		else:
			_panel.add_theme_stylebox_override("panel",
					_box(ThemeFactory.PANEL, 16, ThemeFactory.LINE, 1, 18, 16))
	if _game_frame != null:
		_game_frame.add_theme_stylebox_override("panel",
				_neon_box(0, 0) if on else _neon_box(2, 12))
	_update_caption()


# --------------------------------------------------------------------------
# Visibility & input
# --------------------------------------------------------------------------


func _show_overlay() -> void:
	if not visible:
		visible = true
	_accum = 0.0
	_hud_timer = 0.0
	if _run_button != null and not _run_button.disabled:
		_run_button.grab_focus()


func _hide_overlay() -> void:
	if _fullscreen:
		_fullscreen = false
		_apply_fullscreen()
	visible = false
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and is_ancestor_of(focused):
		focused.release_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"btn_stop") or event.is_action_pressed(&"ui_cancel") \
			or event.is_action_pressed(&"btn_cancel"):
		if _fullscreen:
			_set_fullscreen(false)
		else:
			_close_preview()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"btn_run"):
		_start_preview()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		match key_event.physical_keycode:
			KEY_P:
				_toggle_pause()
				get_viewport().set_input_as_handled()
			KEY_N:
				_step_frame()
				get_viewport().set_input_as_handled()
			KEY_R:
				_reload()
				get_viewport().set_input_as_handled()
			KEY_F11:
				_toggle_fullscreen()
				get_viewport().set_input_as_handled()
			KEY_Z:
				_cycle_zoom()
				get_viewport().set_input_as_handled()


# --------------------------------------------------------------------------
# Small style helpers
# --------------------------------------------------------------------------

func _box(bg: Color, radius := 10, border := Color.TRANSPARENT, border_w := 0,
		pad_h := 12, pad_v := 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_border_width_all(border_w)
	s.border_color = border
	s.content_margin_left = pad_h
	s.content_margin_right = pad_h
	s.content_margin_top = pad_v
	s.content_margin_bottom = pad_v
	s.anti_aliasing = true
	return s


func _neon_box(border := 2, margin := 12) -> StyleBoxFlat:
	var s := _box(Color("#04060c"), 12, ThemeFactory.MINT, border, margin, margin)
	s.shadow_color = Color(ThemeFactory.MINT, 0.22)
	s.shadow_size = 16
	return s
