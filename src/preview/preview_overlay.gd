extends Control
## P6 - real-time preview and testing mode with hot reload.
##
## The 640x360 game screen is integer-scaled to the whole viewport (2x at
## 720p, 3x at 1080p, 6x at 4K) and the dev chrome floats above it: a
## status/run bar on top, a hint + performance strip at the bottom and a
## log/source drawer on the right. The game is always the dominant surface,
## the RUNNING/PAUSED/ERROR state is readable from the couch, and every log
## error jumps to its source line without leaving the screen.

const Runner := preload("res://src/preview/preview_runner.gd")
const DrawBuffer := preload("res://src/preview/draw_buffer.gd")
const GameAPI := preload("res://src/preview/game_api.gd")
const CanvasNode := preload("res://src/preview/game_canvas.gd")
const GraphCompiler := preload("res://src/preview/graph_compiler.gd")
const LogModel := preload("res://src/preview/log_model.gd")
const Style := preload("res://src/preview/preview_style.gd")
const Players := preload("res://src/preview/players.gd")
const Boot := preload("res://src/preview/preview_boot.gd")

const FRAME_STEP := 1.0 / 60.0
const HUD_REFRESH := 0.12
## Integer zoom steps offered by the Zoom button: auto-fit then 1x..6x.
const ZOOM_STEPS: Array[int] = [0, 1, 2, 3, 4, 6]

## Samples shipped with the preview, loaded through the drawer picker.
const SAMPLES := {
	"split_duel": {"label": "Split Duel (2P)", "path": "res://src/preview/samples/split_duel.lua"},
	"arena_brawl": {"label": "Arena Brawl (4P)", "path": "res://src/preview/samples/arena_brawl.lua"},
}

var _runner
var _buffer
var _api
var _audio: AudioStreamPlayer
var _canvas
var _log
var _players
var _hot_timer: Timer
var _project_entry := ""
var _samples_popup: PopupMenu

# Chrome -------------------------------------------------------------------
var _top_bar: PanelContainer
var _bottom_bar: PanelContainer
var _drawer: PanelContainer
var _state_strip: ColorRect
var _title: Label
var _mode_label: Label
var _status_panel: PanelContainer
var _status_dot: ColorRect
var _status_chip: Label
var _run_button: Button
var _restart_button: Button
var _stop_button: Button
var _pause_button: Button
var _step_button: Button
var _reload_button: Button
var _jump_button: Button
var _log_button: Button
var _zoom_button: Button
var _full_button: Button
var _auto_button: Button
var _hot_label: Label
var _players_label: Label
var _samples_button: Button
var _hud_labels := {}
var _log_list: ItemList
var _log_meta: Label
var _detail: RichTextLabel
var _source_view: RichTextLabel
var _source_path: Label
var _source_hint: Label
var _full_hint: Label

var _cinema := false
var _drawer_open := true
## Set when the user toggles the log manually; stops the auto-close below.
var _drawer_pinned := false
var _last_split := "none"
var _last_players := 1
var _zoom_index := 0
var _accum := 0.0
var _hud_timer := 0.0
var _last_source := ""
var _last_line := 0


func _ready() -> void:
	theme = App.theme
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	_buffer = DrawBuffer.new()
	_log = LogModel.new()
	_players = Players.new()
	_players.set_pads(Input.get_connected_joypads())
	_project_entry = App.project.entry_script if App.project != null else "main.lua"
	_audio = AudioStreamPlayer.new()
	_audio.name = "GameAudio"
	add_child(_audio)
	_build()
	_setup_runner()
	_connect_app()
	_update_status_chip()
	_update_buttons()
	_render_source(App.project.entry_script if App.project != null else "main.lua", 1)
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	var extra := String(App.debug_flags.get("extra", ""))
	if extra == "preview":
		call_deferred("_start_preview")
	elif extra == "splitscreen_2p" or extra == "preview_2p":
		call_deferred("_capture_multiplayer", 2)
	elif extra == "arena_4p" or extra == "preview_4p":
		call_deferred("_capture_multiplayer", 4)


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
	_api = GameAPI.new(_buffer, App.project, _audio, _players, _canvas)
	return _api.build_api()


## Every Lua source the preview should load: a small boot shim, project
## scripts, and one generated chunk per logic graph.
func _collect_sources() -> Dictionary:
	var sources := {}
	if App.project == null:
		return sources
	sources["__preview_boot.lua"] = Boot.BTN_SHIM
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
	# The game fills the viewport at an integer scale; chrome floats above.
	_canvas = CanvasNode.new()
	_canvas.buffer = _buffer
	_canvas.project = App.project
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_canvas)

	_top_bar = _build_top_bar()
	_anchor_top_wide(_top_bar, 46.0)
	add_child(_top_bar)

	_state_strip = ColorRect.new()
	_state_strip.color = Style.TEXT_LO
	_state_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_anchor_top_wide(_state_strip, 3.0)
	add_child(_state_strip)

	_drawer = _build_drawer()
	add_child(_drawer)

	_bottom_bar = _build_bottom_bar()
	_anchor_bottom_wide(_bottom_bar, 32.0)
	add_child(_bottom_bar)

	_full_hint = Label.new()
	_full_hint.text = "A  exit      B  jump      L  log"
	_full_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_full_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full_hint.add_theme_font_size_override("font_size", 13)
	_full_hint.add_theme_color_override("font_color", Style.TEXT_MID)
	_full_hint.anchor_left = 0.0
	_full_hint.anchor_right = 1.0
	_full_hint.anchor_top = 1.0
	_full_hint.anchor_bottom = 1.0
	_full_hint.offset_top = -30
	_full_hint.offset_bottom = -8
	_full_hint.offset_left = 0
	_full_hint.offset_right = -16
	_full_hint.visible = false
	add_child(_full_hint)

	_hot_timer = Timer.new()
	_hot_timer.wait_time = 0.25
	_hot_timer.autostart = true
	_hot_timer.timeout.connect(_on_hot_timer_timeout)
	add_child(_hot_timer)

	_apply_layout()
	_update_caption()
	get_viewport().size_changed.connect(_on_viewport_resized)


func _anchor_top_wide(c: Control, height: float) -> void:
	c.anchor_left = 0.0
	c.anchor_right = 1.0
	c.anchor_top = 0.0
	c.anchor_bottom = 0.0
	c.offset_left = 0.0
	c.offset_right = 0.0
	c.offset_top = 0.0
	c.offset_bottom = height


func _anchor_bottom_wide(c: Control, height: float) -> void:
	c.anchor_left = 0.0
	c.anchor_right = 1.0
	c.anchor_top = 1.0
	c.anchor_bottom = 1.0
	c.offset_left = 0.0
	c.offset_right = 0.0
	c.offset_top = -height
	c.offset_bottom = 0.0


func _build_top_bar() -> PanelContainer:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _bar_box(false))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	bar.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	margin.add_child(row)

	var badge := PanelContainer.new()
	badge.theme_type_variation = "Chip"
	var badge_label := Label.new()
	badge_label.text = "PREVIEW"
	badge_label.add_theme_color_override("font_color", ThemeFactory.MINT)
	badge_label.add_theme_font_size_override("font_size", 12)
	badge.add_child(badge_label)
	row.add_child(badge)

	_title = Label.new()
	_title.text = App.project.project_name if App.project != null else "Project"
	_title.add_theme_font_size_override("font_size", 15)
	_title.add_theme_color_override("font_color", Style.TEXT_HI)
	row.add_child(_title)

	_mode_label = Label.new()
	_mode_label.add_theme_font_size_override("font_size", 12)
	_mode_label.add_theme_color_override("font_color", Style.TEXT_LO)
	row.add_child(_mode_label)
	_refresh_mode_label()

	_status_panel = PanelContainer.new()
	_status_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 6)
	_status_dot = ColorRect.new()
	_status_dot.color = Style.TEXT_LO
	_status_dot.custom_minimum_size = Vector2(9, 9)
	_status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_row.add_child(_status_dot)
	_status_chip = Label.new()
	_status_chip.text = "READY"
	_status_chip.add_theme_font_size_override("font_size", 13)
	_status_chip.add_theme_color_override("font_color", Style.TEXT_LO)
	status_row.add_child(_status_chip)
	_status_panel.add_child(status_row)
	row.add_child(_status_panel)

	_players_label = Label.new()
	_players_label.text = _players.mapping_text()
	_players_label.add_theme_font_size_override("font_size", 12)
	_players_label.add_theme_color_override("font_color", ThemeFactory.MINT)
	_players_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_players_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_run_button = _bar_button("Run", "PrimaryButton", _start_preview)
	_restart_button = _bar_button("Restart", "GhostButton", _restart)
	_stop_button = _bar_button("Stop", "GhostButton", _stop_game)
	_pause_button = _bar_button("Pause", "GhostButton", _toggle_pause)
	_step_button = _bar_button("Step", "GhostButton", _step_frame)
	_reload_button = _bar_button("Reload", "GhostButton", _reload)
	_jump_button = _bar_button("Jump", "GhostButton", _on_jump_pressed)
	for b in [_run_button, _restart_button, _stop_button, _pause_button,
			_step_button, _reload_button, _jump_button]:
		row.add_child(b)
	return bar


func _bar_button(text: String, variation: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = variation
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(62, 32)
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(cb)
	return b


func _build_bottom_bar() -> PanelContainer:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _bar_box(true))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 3)
	margin.add_theme_constant_override("margin_bottom", 3)
	bar.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	margin.add_child(row)

	var hint := Label.new()
	hint.text = "Y Run  X Stop  Start Pause  B Jump  A Back  L Log"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Style.TEXT_MID)
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(hint)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	for pair in [["FPS", "fps"], ["MS", "frame"], ["LUA", "lua"], ["MEM", "mem"],
			["VIEW", "view"], ["ZOOM", "zoom"]]:
		var key := Label.new()
		key.text = String(pair[0])
		key.add_theme_font_size_override("font_size", 11)
		key.add_theme_color_override("font_color", Style.TEXT_LO)
		key.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(key)
		var value := Label.new()
		value.text = "--"
		value.add_theme_font_size_override("font_size", 13)
		value.add_theme_color_override("font_color", Style.TEXT_HI)
		value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(value)
		_hud_labels[String(pair[1])] = value

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(8, 0)
	row.add_child(gap)

	_log_button = _bar_button("Log", "GhostButton", _toggle_drawer)
	_zoom_button = _bar_button("Zoom auto", "GhostButton", _cycle_zoom)
	_full_button = _bar_button("Full", "GhostButton", _toggle_cinema)
	for b in [_log_button, _zoom_button, _full_button]:
		b.custom_minimum_size = Vector2(0, 25)
		b.add_theme_font_size_override("font_size", 12)
		row.add_child(b)
	return bar


func _build_drawer() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -384.0
	panel.offset_right = -12.0
	panel.offset_top = 54.0
	panel.offset_bottom = -42.0
	panel.add_theme_stylebox_override("panel",
			_box(Style.DRAWER_BG, 12, ThemeFactory.LINE, 1, 12, 10))

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)

	# Log header --------------------------------------------------------------
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	var tag := Label.new()
	tag.text = "LOG"
	tag.add_theme_font_size_override("font_size", 12)
	tag.add_theme_color_override("font_color", Style.TEXT_MID)
	head.add_child(tag)
	_log_meta = Label.new()
	_log_meta.text = "0 entries"
	_log_meta.add_theme_font_size_override("font_size", 12)
	_log_meta.add_theme_color_override("font_color", Style.TEXT_LO)
	head.add_child(_log_meta)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(gap)
	_samples_button = Button.new()
	_samples_button.text = "Samples"
	_samples_button.theme_type_variation = "GhostButton"
	_samples_button.focus_mode = Control.FOCUS_ALL
	_samples_button.custom_minimum_size = Vector2(0, 24)
	_samples_button.add_theme_font_size_override("font_size", 11)
	_samples_button.pressed.connect(_open_samples)
	head.add_child(_samples_button)
	_hot_label = Label.new()
	_hot_label.text = "auto"
	_hot_label.add_theme_font_size_override("font_size", 11)
	_hot_label.add_theme_color_override("font_color", Style.TEXT_LO)
	_hot_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hot_label.clip_text = true
	head.add_child(_hot_label)
	_auto_button = Button.new()
	_auto_button.text = "Auto"
	_auto_button.toggle_mode = true
	_auto_button.button_pressed = true
	_auto_button.theme_type_variation = "GhostButton"
	_auto_button.focus_mode = Control.FOCUS_ALL
	_auto_button.custom_minimum_size = Vector2(0, 24)
	_auto_button.add_theme_font_size_override("font_size", 11)
	_auto_button.toggled.connect(_on_auto_toggled)
	head.add_child(_auto_button)
	v.add_child(head)

	# Severity-colored log list ------------------------------------------------
	_log_list = ItemList.new()
	_log_list.custom_minimum_size = Vector2(0, 168)
	_log_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_list.size_flags_stretch_ratio = 0.42
	_log_list.focus_mode = Control.FOCUS_ALL
	_log_list.allow_reselect = true
	_log_list.add_theme_font_size_override("font_size", 13)
	_log_list.add_theme_stylebox_override("panel", _box(Color("#06080f"), 8,
			ThemeFactory.LINE, 1, 6, 4))
	_log_list.add_theme_stylebox_override("selected", _box(Color(ThemeFactory.MINT, 0.20),
			6, ThemeFactory.MINT, 1, 4, 1))
	_log_list.add_theme_stylebox_override("selected_focus", _box(Color(ThemeFactory.MINT, 0.28),
			6, ThemeFactory.MINT, 1, 4, 1))
	_log_list.add_theme_stylebox_override("focus", _box(Color(0, 0, 0, 0), 8,
			ThemeFactory.CYAN, 1, 0, 0))
	_log_list.add_theme_color_override("font_color", Style.TEXT_MID)
	_log_list.add_theme_color_override("font_selected_color", Style.TEXT_HI)
	_log_list.add_theme_color_override("guide_color", ThemeFactory.LINE_SOFT)
	_log_list.item_selected.connect(_on_log_selected)
	_log_list.item_activated.connect(_on_log_activated)
	v.add_child(_log_list)

	# Detail strip -------------------------------------------------------------
	_detail = RichTextLabel.new()
	_detail.bbcode_enabled = true
	_detail.fit_content = false
	_detail.scroll_active = true
	_detail.custom_minimum_size = Vector2(0, 52)
	_detail.add_theme_font_size_override("normal_font_size", 12)
	var mono := ThemeFactory.mono_font()
	if mono != null:
		_detail.add_theme_font_override("normal_font", mono)
	v.add_child(_detail)

	var sep := HSeparator.new()
	v.add_child(sep)

	# Source header ------------------------------------------------------------
	var shead := HBoxContainer.new()
	shead.add_theme_constant_override("separation", 8)
	var stag := Label.new()
	stag.text = "SOURCE"
	stag.add_theme_font_size_override("font_size", 12)
	stag.add_theme_color_override("font_color", Style.TEXT_MID)
	shead.add_child(stag)
	_source_path = Label.new()
	_source_path.text = "main.lua:1"
	_source_path.add_theme_font_size_override("font_size", 12)
	_source_path.add_theme_color_override("font_color", ThemeFactory.MINT)
	shead.add_child(_source_path)
	var sgap := Control.new()
	sgap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shead.add_child(sgap)
	_source_hint = Label.new()
	_source_hint.text = "B jump"
	_source_hint.add_theme_font_size_override("font_size", 11)
	_source_hint.add_theme_color_override("font_color", Style.TEXT_LO)
	shead.add_child(_source_hint)
	v.add_child(shead)

	_source_view = RichTextLabel.new()
	_source_view.bbcode_enabled = true
	_source_view.scroll_following = true
	_source_view.selection_enabled = true
	_source_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_source_view.size_flags_stretch_ratio = 0.58
	_source_view.custom_minimum_size = Vector2(0, 150)
	_source_view.add_theme_font_size_override("normal_font_size", 13)
	if mono != null:
		_source_view.add_theme_font_override("normal_font", mono)
	v.add_child(_source_view)

	_samples_popup = PopupMenu.new()
	_samples_popup.add_item("Project entry", 0)
	_samples_popup.add_separator()
	_samples_popup.add_item(String(SAMPLES["split_duel"].label), 1)
	_samples_popup.add_item(String(SAMPLES["arena_brawl"].label), 2)
	_samples_popup.id_pressed.connect(_on_sample_chosen)
	add_child(_samples_popup)
	return panel


func _bar_box(bottom: bool) -> StyleBoxFlat:
	var s := _box(Color(ThemeFactory.BG, 0.94), 0, ThemeFactory.LINE, 1, 0, 0)
	if bottom:
		s.border_width_top = 1
		s.border_width_bottom = 0
	else:
		s.border_width_bottom = 1
		s.border_width_top = 0
	return s


func _on_viewport_resized() -> void:
	if _canvas != null:
		_canvas.refresh()
	_update_caption()
	_update_hud()


func _refresh_mode_label() -> void:
	if _mode_label == null:
		return
	var mode_text := "HANDHELD" if App.mode == App.MODE_HANDHELD else "TV"
	_mode_label.text = "%s · %s" % [mode_text, _viewport_text()]


func _viewport_text() -> String:
	var vp := get_viewport_rect().size
	return "%d×%d" % [int(vp.x), int(vp.y)]


## The 640x360 logical screen is always integer-scaled; the caption reports
## the scale actually in use so it stays truthful at 720p, 1080p and 4K.
func _update_caption() -> void:
	if _canvas == null:
		return
	var factor: int = _canvas.scale_factor()
	var mode := "auto" if _canvas.fixed_scale == 0 else "locked"
	if _source_hint != null:
		_source_hint.text = "B jump · %dx %s" % [factor, mode]


# --------------------------------------------------------------------------
# Run control
# --------------------------------------------------------------------------

func _start_preview() -> void:
	_show_overlay()
	if _runner.is_active():
		_reload("run")
		return
	_log.clear()
	_refresh_log_list()
	_buffer.clear()
	_canvas.set_placeholder("", "")
	_canvas.set_players(_players.count())
	_update_players_label()
	if App.project != null:
		_runner.entry_name = App.project.entry_script
		_title.text = App.project.project_name
	_log_add(LogModel.INFO, "run %s · %d script(s)" % [
		_runner.entry_name, _collect_sources().size()])
	_runner.start()
	_update_buttons()
	_update_status_chip()
	if not _runner.is_active():
		_render_source(_runner.entry_name, 1)


func _restart() -> void:
	if _runner == null:
		return
	if not _runner.is_active():
		_start_preview()
		return
	_log.clear()
	_refresh_log_list()
	_log_add(LogModel.INFO, "restart %s" % _runner.entry_name)
	_runner.reload("restart")
	_update_buttons()
	_update_status_chip()


## Stop the game but keep the overlay, the last frame and the log on screen -
## debugging continues in place instead of bouncing back to the editor.
func _stop_game() -> void:
	if _runner != null and _runner.is_active():
		_runner.stop()
		_log_add(LogModel.INFO, "stopped · last frame kept")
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
		_canvas.redraw()
		_update_hud()


func _on_auto_toggled(on: bool) -> void:
	if _runner == null:
		return
	_runner.hot_reload_enabled = on
	_runner.manual_reload = not on
	_auto_button.text = "Auto" if on else "Manual"
	_hot_label.text = "auto" if on else "manual"


func _cycle_zoom() -> void:
	_zoom_index = (_zoom_index + 1) % ZOOM_STEPS.size()
	_canvas.fixed_scale = ZOOM_STEPS[_zoom_index]
	_zoom_button.text = "Zoom %s" % _zoom_label()
	_update_caption()
	_canvas.refresh()
	_update_hud()


func _zoom_label() -> String:
	var step: int = ZOOM_STEPS[_zoom_index]
	return "auto" if step == 0 else "%dx" % step


# --------------------------------------------------------------------------
# Local multiplayer
# --------------------------------------------------------------------------

func _update_players_label() -> void:
	if _players_label != null and _players != null:
		_players_label.text = _players.mapping_text()


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if _players == null:
		return
	_players.set_pads(Input.get_connected_joypads())
	_canvas.set_players(_players.count())
	_update_players_label()
	_log_add(LogModel.INFO, "pad %d %s · %d player(s)" % [
		device, "connected" if connected else "disconnected", _players.count()])


## Fake pads + deterministic stick input for the capture harness
## (--extra=splitscreen_2p / arena_4p).
func _simulate_pads(n: int) -> void:
	var pads: Array = []
	for i in n:
		pads.append(i)
	_players.set_pads(pads)
	_players.joy_axis = func(device: int, axis: int) -> float:
		if axis == JOY_AXIS_LEFT_X:
			return [-0.8, 0.8, 0.0, 0.0][clampi(device, 0, 3)]
		if axis == JOY_AXIS_LEFT_Y:
			return [0.0, 0.0, -0.8, 0.8][clampi(device, 0, 3)]
		return 0.0
	_players.joy_button = func(_device: int, _button: int) -> bool:
		return false
	_canvas.set_players(_players.count())
	_update_players_label()


func _capture_multiplayer(n: int) -> void:
	_simulate_pads(n)
	_load_sample("split_duel" if n == 2 else "arena_brawl")


# --------------------------------------------------------------------------
# Samples
# --------------------------------------------------------------------------

func _open_samples() -> void:
	if _samples_popup == null:
		return
	var pos := _samples_button.get_screen_position() + Vector2(0, _samples_button.size.y)
	_samples_popup.position = Vector2i(pos)
	_samples_popup.reset_size()
	_samples_popup.popup()


func _on_sample_chosen(id: int) -> void:
	match id:
		0:
			_run_project_entry()
		1:
			_load_sample("split_duel")
		2:
			_load_sample("arena_brawl")


## Load a sample into the project and run it (entry = samples/<name>.lua).
func _load_sample(sample_name: String) -> void:
	if App.project == null or not SAMPLES.has(sample_name):
		return
	var def: Dictionary = SAMPLES[sample_name]
	var source := FileAccess.get_file_as_string(String(def.path))
	if source.strip_edges() == "":
		_log_add(LogModel.WARN, "sample not found: %s" % String(def.path))
		return
	var script_path := "samples/%s.lua" % sample_name
	App.project.scripts[script_path] = source
	App.project.entry_script = script_path
	_log_add(LogModel.INFO, "sample loaded: %s" % String(def.label))
	_start_preview()


func _run_project_entry() -> void:
	if App.project == null:
		return
	App.project.entry_script = _project_entry
	_start_preview()


# --------------------------------------------------------------------------
# App signals
# --------------------------------------------------------------------------

func _on_run_requested() -> void:
	_start_preview()


func _on_stop_requested() -> void:
	_stop_game()


func _on_lua_output(text: String) -> void:
	_log_add(LogModel.OUT, text.strip_edges())


func _on_project_changed() -> void:
	if App.project == null:
		return
	_title.text = App.project.project_name
	_canvas.project = App.project
	_canvas.refresh()
	if not App.project.entry_script.begins_with("samples/"):
		_project_entry = App.project.entry_script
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
	_canvas.redraw()
	if state == Runner.STATE_RUNNING:
		_set_run_error(false)
		_canvas.set_placeholder("", "")


func _on_error_reported(message: String, line: int) -> void:
	if _runner.offline:
		_canvas.set_placeholder("LUA RUNTIME OFFLINE",
				"The preview lights up when the Lua runtime is installed.")
		_log_add(LogModel.WARN, message, "The preview UI keeps working without the runtime.")
		_set_status("OFFLINE", ThemeFactory.AMBER)
		_set_run_error(false)
		return
	var script_name: String = _runner.current_script
	if script_name == "":
		script_name = _runner.entry_name
	_log_add(LogModel.ERROR, message, "Press B or Jump to open this line.", script_name, line)
	_set_status("ERROR", ThemeFactory.RED)
	_set_run_error(true)
	_jump_to(script_name, line)


func _on_reloaded(elapsed_ms: int, reason: String) -> void:
	_hot_label.text = "reloaded in %d ms" % elapsed_ms
	_accum = 0.0
	_log_add(LogModel.INFO, "reloaded in %d ms (%s)" % [elapsed_ms, reason])
	_update_hud()


# --------------------------------------------------------------------------
# Per-frame
# --------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not visible or _runner == null:
		return
	# Splitscreen / multiplayer needs the room: collapse the drawer once,
	# unless the player pinned it open.
	var split_now: String = _canvas.split_mode
	var players_now: int = _players.count()
	if split_now != _last_split or players_now != _last_players:
		_last_split = split_now
		_last_players = players_now
		if not _drawer_pinned and _drawer_open and (split_now != "none" or players_now > 1):
			_drawer_open = false
			_apply_layout()
	if _runner.is_running():
		_accum += minf(delta, 0.25)
		var steps := 0
		while _accum >= FRAME_STEP and steps < 4:
			_runner.tick(FRAME_STEP)
			_accum -= FRAME_STEP
			steps += 1
		if steps == 4:
			_accum = 0.0
		_canvas.redraw()
	_hud_timer -= delta
	if _hud_timer <= 0.0:
		_hud_timer = HUD_REFRESH
		_update_hud()


func _update_hud() -> void:
	if _runner == null:
		return
	var st: Dictionary = _runner.stats()
	_set_hud("fps", "%d" % int(round(float(st.get("fps", 0.0)))))
	_set_hud("frame", "%.1fms" % float(st.get("frame_ms", 0.0)))
	var lua_ms := float(st.get("lua_ms", 0.0))
	_set_hud("lua", "%.2fms" % lua_ms)
	_set_hud("mem", "%dKB" % int(st.get("memory_kb", 0)))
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


func _set_hud(id: String, text: String) -> void:
	if _hud_labels.has(id):
		(_hud_labels[id] as Label).text = text


func _update_buttons() -> void:
	if _runner == null or _run_button == null:
		return
	var active: bool = _runner.is_active()
	var paused: bool = _runner.is_paused()
	_run_button.disabled = active
	_restart_button.disabled = not active
	_stop_button.disabled = not active
	_pause_button.disabled = not active or _runner.has_error()
	_pause_button.text = "Resume" if paused else "Pause"
	_step_button.disabled = not paused
	_reload_button.disabled = not active
	_jump_button.disabled = _log == null or not _log.has_error()


func _update_status_chip() -> void:
	if _status_chip == null or _runner == null:
		return
	if _runner.offline:
		_set_status("OFFLINE", ThemeFactory.AMBER)
		return
	match _runner.state:
		Runner.STATE_RUNNING:
			_set_status("RUNNING", ThemeFactory.MINT)
		Runner.STATE_PAUSED:
			_set_status("PAUSED", ThemeFactory.AMBER)
		Runner.STATE_ERROR:
			_set_status("ERROR", ThemeFactory.RED)
		_:
			_set_status("READY", Style.TEXT_LO)


## One status chip + the 3px state strip: the state is readable from a couch.
func _set_status(text: String, color: Color) -> void:
	_status_chip.text = text
	_status_chip.add_theme_color_override("font_color", color)
	_status_dot.color = color
	_status_panel.add_theme_stylebox_override("panel",
			_box(Color(color.r, color.g, color.b, 0.16), 8,
					Color(color.r, color.g, color.b, 0.7), 1, 10, 4))
	if _state_strip != null:
		_state_strip.color = color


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
# Log + source
# --------------------------------------------------------------------------

func _log_add(severity: String, text: String, detail := "",
		script_name := "", line := 0) -> Dictionary:
	if _log == null:
		return {}
	var entry: Dictionary = _log.add(severity, text, detail, script_name, line)
	_refresh_log_list()
	return entry


func _refresh_log_list() -> void:
	if _log_list == null or _log == null:
		return
	_log_list.clear()
	for i in _log.entries.size():
		var e: Dictionary = _log.entries[i]
		var first := String(e.text).split("\n")[0]
		_log_list.add_item("%s  %s" % [LogModel.severity_tag(String(e.severity)), first])
		_log_list.set_item_custom_fg_color(i, LogModel.severity_color(String(e.severity)))
	var count := _log_list.item_count
	if count > 0:
		# Console behaviour: follow the newest line.
		_log_list.select(count - 1)
		_on_log_selected(count - 1)
	if _log_meta != null:
		_log_meta.text = "%d lines · %d errors" % [_log.count(), _log.count_of(LogModel.ERROR)]


func _on_log_selected(index: int) -> void:
	var e: Dictionary = _log.entry_at(index)
	if e.is_empty() or _detail == null:
		return
	var severity := String(e.severity)
	var color := LogModel.severity_color(severity).to_html(false)
	var where := ""
	if String(e.script) != "":
		where = "  [color=#8d97b0]%s:%d[/color]" % [String(e.script), int(e.line)]
	var text := "[color=#%s]%s[/color]  %s%s" % [
		color, LogModel.severity_label(severity), _escape(String(e.text)), where]
	if String(e.detail) != "":
		text += "\n[color=#aab6cf]%s[/color]" % _escape(String(e.detail))
	_detail.clear()
	_detail.append_text(text)


func _on_log_activated(index: int) -> void:
	var e: Dictionary = _log.entry_at(index)
	if e.is_empty():
		return
	if String(e.script) != "":
		_jump_to(String(e.script), int(e.line))
	else:
		_on_log_selected(index)


## Jump to the newest error (or the selected entry when it has a source).
func _on_jump_pressed() -> void:
	var target := _selected_log_entry()
	if target.is_empty() or String(target.get("script", "")) == "":
		target = _log.last_error()
	if target.is_empty():
		return
	if String(target.get("script", "")) == "":
		_on_log_selected(_log.entries.find(target))
		return
	_jump_to(String(target.script), int(target.line))


func _selected_log_entry() -> Dictionary:
	if _log_list == null:
		return {}
	var sel := _log_list.get_selected_items()
	if sel.size() == 0:
		return {}
	return _log.entry_at(int(sel[0]))


## Open the source pane on a script line and highlight it.
func _jump_to(script_name: String, line: int) -> void:
	if script_name == "":
		return
	_last_source = script_name
	_last_line = line
	_drawer_open = true
	_apply_layout()
	if _source_path != null:
		_source_path.text = "%s:%d" % [script_name, line]
	_render_source(script_name, line)


func _render_source(script_name: String, line: int) -> void:
	if _source_view == null:
		return
	_source_view.clear()
	if App.project == null:
		return
	var ctx: Array = LogModel.source_context(App.project.scripts, script_name, line, 9)
	if ctx.is_empty():
		_source_view.append_text("[color=#8d97b0](no source for %s)[/color]" % script_name)
		return
	var out := PackedStringArray()
	for e in ctx:
		var n := int(e.number)
		var text := _escape(String(e.text))
		if bool(e.is_error):
			out.append("[bgcolor=#3a1620][color=#ff9a9a]> %3d  %s[/color][/bgcolor]" % [n, text])
		elif bool(e.is_blank):
			out.append("[color=#5e6980]%3d[/color]" % n)
		else:
			out.append("[color=#7d89a3]%3d[/color]  [color=#cdd5e6]%s[/color]" % [n, text])
	_source_view.append_text("\n".join(out))


func _escape(text: String) -> String:
	return text.replace("[", "[lb]")


# --------------------------------------------------------------------------
# Chrome state
# --------------------------------------------------------------------------

func _show_overlay() -> void:
	if not visible:
		visible = true
	_accum = 0.0
	_hud_timer = 0.0
	_apply_layout()
	if _log_list != null and _log_list.item_count > 0:
		_log_list.grab_focus()
	elif _run_button != null:
		_run_button.grab_focus()


func _hide_overlay() -> void:
	_cinema = false
	_apply_layout()
	visible = false
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and is_ancestor_of(focused):
		focused.release_focus()


func _toggle_drawer() -> void:
	_drawer_open = not _drawer_open
	_drawer_pinned = true
	_apply_layout()


func _toggle_cinema() -> void:
	_set_cinema(not _cinema)


func _set_cinema(on: bool) -> void:
	_cinema = on
	_apply_layout()
	if not on and _run_button != null:
		_run_button.grab_focus()


func _apply_layout() -> void:
	if _drawer != null:
		_drawer.visible = _drawer_open and not _cinema
	if _top_bar != null:
		_top_bar.visible = not _cinema
	if _bottom_bar != null:
		_bottom_bar.visible = not _cinema
	if _state_strip != null:
		_state_strip.visible = not _cinema
	if _full_hint != null:
		_full_hint.visible = _cinema
	if _full_button != null:
		_full_button.text = "Exit" if _cinema else "Full"
	if _log_button != null:
		_log_button.text = "Hide Log" if _drawer_open else "Log"


# --------------------------------------------------------------------------
# Input
# --------------------------------------------------------------------------

## Face-button actions run before GUI focus so the hint bar is always true:
## B jumps to the error, Start pauses, Y/X run/stop, A backs out, L logs.
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventJoypadButton and event.pressed:
		var button := (event as InputEventJoypadButton).button_index
		match button:
			JOY_BUTTON_B:
				_on_jump_pressed()
				get_viewport().set_input_as_handled()
			JOY_BUTTON_START:
				_toggle_pause()
				get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"btn_cancel"):
		if _cinema:
			_set_cinema(false)
		else:
			_close_preview()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"btn_run"):
		_start_preview()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"btn_stop"):
		_stop_game()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"tab_prev"):
		if _cinema:
			_set_cinema(false)
		else:
			_toggle_drawer()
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
			KEY_Z:
				_cycle_zoom()
				get_viewport().set_input_as_handled()
			KEY_L:
				_toggle_drawer()
				get_viewport().set_input_as_handled()
			KEY_J:
				_on_jump_pressed()
				get_viewport().set_input_as_handled()
			KEY_F11:
				_toggle_cinema()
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
