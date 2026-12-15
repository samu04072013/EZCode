extends Control
## P4a - Sprite / pixel-art editor.
##
## Layout: tool bar on top, pixel canvas centre-left, palette + sprite list on
## the right, frame strip at the bottom. Edits are written straight into
## App.project.sprites with the shared schema (see SpriteModel).

const SIDEBAR_W := 252.0
const SIZES: Array[int] = [8, 16, 32]

var model: SpriteModel = null
var current_id := ""
var color_index := 6

var _playing := false
var _play_frame := 0
var _play_t := 0.0
var _updating_ui := false

# Canvas column.
var canvas: PixelCanvas
var _canvas_title: Label
var _coord_label: Label
# Sidebar.
var palette_grid: PaletteGrid
var _current_color_label: Label
var sprite_list: ItemList
var _sprite_count_label: Label
# Frames.
var frame_strip: FrameStrip
var _frame_label: Label
var _duration_spin: SpinBox
var _total_label: Label
var _onion_check: CheckBox
var _play_button: Button
var _frame_add_button: Button
# Toolbar.
var _tool_buttons: Array[Button] = []
var _size_option: OptionButton
var _zoom_label: Label
var _undo_button: Button
var _redo_button: Button
# Rename dialog.
var _rename_overlay: Control
var _rename_edit: LineEdit


func _ready() -> void:
	theme = App.theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	App.project_changed.connect(_on_project_changed)
	_reload_sprites(true)
	_apply_debug_flags()
	canvas.grab_focus.call_deferred()


func _process(delta: float) -> void:
	if not _playing or model == null or model.frame_count() == 0:
		return
	_play_t += delta
	var dur := maxf(0.016, model.frame_duration(_play_frame) / 1000.0)
	while _play_t >= dur:
		_play_t -= dur
		_play_frame = (_play_frame + 1) % model.frame_count()
		canvas.show_play_frame(_play_frame)
		frame_strip.playing_frame = _play_frame
		frame_strip.queue_redraw()
		dur = maxf(0.016, model.frame_duration(_play_frame) / 1000.0)


## The minus/select pad button cycles focus between the four work zones so
## everything is reachable with a controller alone.
func _input(event: InputEvent) -> void:
	if _rename_overlay != null and _rename_overlay.visible:
		return
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_BACK:
		var zones: Array[Control] = [canvas, palette_grid, frame_strip, sprite_list]
		var focused := get_viewport().gui_get_focus_owner()
		var idx := zones.find(focused)
		var next: Control = zones[(idx + 1) % zones.size()] if idx >= 0 else zones[0]
		next.grab_focus()
		get_viewport().set_input_as_handled()
		return
	# B/Esc anywhere in the view returns focus to the canvas (where B then
	# cancels or cycles tools).
	if event.is_action_pressed(&"btn_cancel"):
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null and focused != canvas and is_ancestor_of(focused):
			canvas.grab_focus()
			get_viewport().set_input_as_handled()


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _panel(pad_h := 12, pad_v := 10, bg := ThemeFactory.PANEL, radius := 12) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(1)
	sb.border_color = ThemeFactory.LINE
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	p.add_theme_stylebox_override("panel", sb)
	return p


func _badge(text: String, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", color)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return l


func _build() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	root.add_child(_build_toolbar())

	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 8)
	root.add_child(mid)
	mid.add_child(_build_canvas_column())
	mid.add_child(_build_sidebar())

	root.add_child(_build_frames_panel())
	_build_rename_dialog()


func _build_toolbar() -> Control:
	var bar := _panel(10, 6)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	bar.add_child(row)

	row.add_child(_badge("SPRITE", ThemeFactory.PINK))
	row.add_child(_vsep())

	var group := ButtonGroup.new()
	for i in PixelCanvas.TOOL_COUNT:
		var b := Button.new()
		b.theme_type_variation = "ModeButton"
		b.text = PixelCanvas.TOOL_LABELS[i]
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_ALL
		b.pressed.connect(_select_tool.bind(i))
		row.add_child(b)
		_tool_buttons.append(b)
	_tool_buttons[0].set_pressed_no_signal(true)

	row.add_child(_vsep())
	_size_option = OptionButton.new()
	_size_option.theme_type_variation = "ModeButton"
	for s in SIZES:
		_size_option.add_item("%d × %d" % [s, s])
	_size_option.item_selected.connect(_on_size_selected)
	row.add_child(_size_option)

	row.add_child(_vsep())
	var zoom_out := _ghost("−", "Zoom out")
	zoom_out.pressed.connect(func() -> void: canvas.zoom_by(1.0 / 1.2))
	row.add_child(zoom_out)
	_zoom_label = Label.new()
	_zoom_label.text = "16×"
	_zoom_label.custom_minimum_size = Vector2(38, 0)
	_zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zoom_label.add_theme_color_override("font_color", ThemeFactory.TEXT_DIM)
	row.add_child(_zoom_label)
	var zoom_in := _ghost("+", "Zoom in")
	zoom_in.pressed.connect(func() -> void: canvas.zoom_by(1.2))
	row.add_child(zoom_in)
	var fit := _ghost("Fit", "Fit to view")
	fit.pressed.connect(func() -> void: canvas.fit_zoom())
	row.add_child(fit)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_undo_button = _ghost("Undo", "Undo (Ctrl+Z)")
	_undo_button.pressed.connect(_undo)
	row.add_child(_undo_button)
	_redo_button = _ghost("Redo", "Redo (Ctrl+Y)")
	_redo_button.pressed.connect(_redo)
	row.add_child(_redo_button)
	return bar


func _ghost(text: String, tip := "") -> Button:
	var b := Button.new()
	b.theme_type_variation = "GhostButton"
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_ALL
	return b


func _vsep() -> VSeparator:
	var s := VSeparator.new()
	s.add_theme_constant_override("separation", 14)
	return s


func _build_canvas_column() -> Control:
	var panel := _panel(12, 10)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	v.add_child(header)
	header.add_child(_badge("CANVAS", ThemeFactory.MINT))
	_canvas_title = Label.new()
	_canvas_title.theme_type_variation = "Dim"
	_canvas_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_canvas_title)
	_coord_label = Label.new()
	_coord_label.theme_type_variation = "MonoSmall"
	_coord_label.text = "x 00  y 00  ·  #0"
	header.add_child(_coord_label)

	canvas = PixelCanvas.new()
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.custom_minimum_size = Vector2(0, 220)
	canvas.cursor_moved.connect(_on_cursor_moved)
	canvas.model_changed.connect(_on_model_changed)
	canvas.color_step_requested.connect(_cycle_color)
	canvas.color_picked.connect(_select_color)
	canvas.tool_step_requested.connect(_cycle_tool)
	canvas.tool_selected.connect(_select_tool)
	canvas.play_toggle_requested.connect(_toggle_play)
	canvas.onion_toggle_requested.connect(_toggle_onion)
	canvas.undo_requested.connect(_undo)
	canvas.redo_requested.connect(_redo)
	canvas.zoom_changed.connect(_on_zoom_changed)
	canvas.frame_step_requested.connect(_step_frame)
	v.add_child(canvas)

	var hint := Label.new()
	hint.theme_type_variation = "Faint"
	hint.text = "A Paint · B Tool · X Play · Start Onion · Minus Focus · L/R Fast · L3/R3 Undo · Stick Pan"
	hint.clip_text = true
	v.add_child(hint)
	return panel


func _build_sidebar() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(SIDEBAR_W, 0)
	col.add_theme_constant_override("separation", 8)

	# Palette --------------------------------------------------------------
	var pal_panel := _panel(10, 8)
	var pal_v := VBoxContainer.new()
	pal_v.add_theme_constant_override("separation", 6)
	pal_panel.add_child(pal_v)

	var pal_header := HBoxContainer.new()
	pal_v.add_child(pal_header)
	pal_header.add_child(_badge("PALETTE", ThemeFactory.AMBER))
	var pal_spacer := Control.new()
	pal_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pal_header.add_child(pal_spacer)
	_current_color_label = Label.new()
	_current_color_label.theme_type_variation = "MonoSmall"
	_current_color_label.text = "SLOT 06"
	pal_header.add_child(_current_color_label)

	palette_grid = PaletteGrid.new()
	palette_grid.custom_minimum_size = Vector2(0, 150)
	palette_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	palette_grid.color_selected.connect(_select_color)
	palette_grid.cancel_requested.connect(func() -> void: canvas.grab_focus())
	pal_v.add_child(palette_grid)
	col.add_child(pal_panel)

	# Sprite list ------------------------------------------------------------
	var list_panel := _panel(10, 8)
	list_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list_v := VBoxContainer.new()
	list_v.add_theme_constant_override("separation", 6)
	list_panel.add_child(list_v)

	var list_header := HBoxContainer.new()
	list_v.add_child(list_header)
	list_header.add_child(_badge("SPRITES", ThemeFactory.CYAN))
	var list_spacer := Control.new()
	list_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_header.add_child(list_spacer)
	_sprite_count_label = Label.new()
	_sprite_count_label.theme_type_variation = "MonoSmall"
	_sprite_count_label.text = "0"
	list_header.add_child(_sprite_count_label)

	sprite_list = ItemList.new()
	sprite_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sprite_list.custom_minimum_size = Vector2(0, 96)
	sprite_list.fixed_icon_size = Vector2i(28, 28)
	sprite_list.icon_mode = ItemList.ICON_MODE_LEFT
	_style_item_list(sprite_list)
	sprite_list.item_selected.connect(_on_sprite_selected)
	sprite_list.item_activated.connect(_on_sprite_selected)
	list_v.add_child(sprite_list)

	var ops := HBoxContainer.new()
	ops.add_theme_constant_override("separation", 4)
	list_v.add_child(ops)
	ops.add_child(_small("New", _new_sprite))
	ops.add_child(_small("Dup", _duplicate_sprite))
	ops.add_child(_small("Name", _open_rename))
	ops.add_child(_small("Del", _delete_sprite))
	col.add_child(list_panel)
	return col


func _small(text: String, cb: Callable) -> Button:
	var b := _ghost(text)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 13)
	b.pressed.connect(cb)
	return b


func _box(bg: Color, radius := 8, border := Color.TRANSPARENT, bw := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_border_width_all(bw)
	s.border_color = border
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 3
	s.content_margin_bottom = 3
	return s


func _style_item_list(list: ItemList) -> void:
	list.add_theme_stylebox_override("panel", _box(ThemeFactory.BG_DEEP, 8, ThemeFactory.LINE, 1))
	list.add_theme_stylebox_override("selected", _box(Color(ThemeFactory.MINT, 0.14), 6, ThemeFactory.MINT, 1))
	list.add_theme_stylebox_override("selected_focus", _box(Color(ThemeFactory.MINT, 0.2), 6, ThemeFactory.MINT, 2))
	list.add_theme_stylebox_override("hovered", _box(ThemeFactory.PANEL_2, 6))
	list.add_theme_stylebox_override("focus", _box(Color(0, 0, 0, 0), 8, ThemeFactory.PINK, 1))
	list.add_theme_color_override("font_color", ThemeFactory.TEXT_DIM)
	list.add_theme_color_override("font_selected_color", ThemeFactory.TEXT)
	list.add_theme_color_override("font_hovered_color", ThemeFactory.TEXT)
	list.add_theme_font_size_override("font_size", 14)
	list.add_theme_constant_override("v_separation", 2)


func _build_frames_panel() -> Control:
	var panel := _panel(10, 8)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)

	frame_strip = FrameStrip.new()
	frame_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame_strip.custom_minimum_size = Vector2(0, 82)
	frame_strip.frame_selected.connect(_on_frame_selected)
	frame_strip.cancel_requested.connect(func() -> void: canvas.grab_focus())
	frame_strip.focus_actions_requested.connect(func() -> void: _frame_add_button.grab_focus())
	row.add_child(frame_strip)

	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(228, 0)
	col.add_theme_constant_override("separation", 4)
	row.add_child(col)

	var head := HBoxContainer.new()
	col.add_child(head)
	_frame_label = Label.new()
	_frame_label.theme_type_variation = "Badge"
	_frame_label.text = "FRAME 1/1"
	head.add_child(_frame_label)
	var head_spacer := Control.new()
	head_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(head_spacer)
	_onion_check = CheckBox.new()
	_onion_check.text = "Onion"
	_onion_check.add_theme_font_size_override("font_size", 13)
	_onion_check.toggled.connect(_on_onion_toggled)
	head.add_child(_onion_check)
	_play_button = Button.new()
	_play_button.theme_type_variation = "GhostButton"
	_play_button.text = "Play"
	_play_button.toggle_mode = true
	_play_button.pressed.connect(_toggle_play)
	head.add_child(_play_button)

	var mid := HBoxContainer.new()
	mid.add_theme_constant_override("separation", 6)
	col.add_child(mid)
	var dur_label := Label.new()
	dur_label.theme_type_variation = "Faint"
	dur_label.text = "Duration"
	mid.add_child(dur_label)
	_duration_spin = SpinBox.new()
	_duration_spin.min_value = SpriteModel.MIN_DURATION_MS
	_duration_spin.max_value = SpriteModel.MAX_DURATION_MS
	_duration_spin.step = 10
	_duration_spin.suffix = "ms"
	_duration_spin.custom_minimum_size = Vector2(114, 0)
	_duration_spin.value_changed.connect(_on_duration_changed)
	mid.add_child(_duration_spin)
	_total_label = Label.new()
	_total_label.theme_type_variation = "Faint"
	_total_label.text = "total 100ms"
	mid.add_child(_total_label)

	var ops := HBoxContainer.new()
	ops.add_theme_constant_override("separation", 4)
	col.add_child(ops)
	_frame_add_button = _small("+ Add", _add_frame)
	ops.add_child(_frame_add_button)
	ops.add_child(_small("Dup", _duplicate_frame))
	ops.add_child(_small("Del", _delete_frame))
	ops.add_child(_small("◀", _move_frame_left))
	ops.add_child(_small("▶", _move_frame_right))
	return panel


func _build_rename_dialog() -> void:
	_rename_overlay = Control.new()
	_rename_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rename_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_rename_overlay.visible = false
	add_child(_rename_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rename_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rename_overlay.add_child(center)
	var card := _panel(18, 16, ThemeFactory.PANEL_2, 14)
	card.custom_minimum_size = Vector2(380, 0)
	center.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)
	var title := Label.new()
	title.text = "Rename sprite"
	title.theme_type_variation = "H2"
	v.add_child(title)
	_rename_edit = LineEdit.new()
	_rename_edit.placeholder_text = "sprite name"
	_rename_edit.text_submitted.connect(func(_t: String) -> void: _confirm_rename())
	_rename_edit.gui_input.connect(_on_rename_edit_input)
	v.add_child(_rename_edit)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var cancel := _ghost("Cancel")
	cancel.pressed.connect(_close_rename)
	row.add_child(cancel)
	var ok := Button.new()
	ok.theme_type_variation = "PrimaryButton"
	ok.text = "Rename"
	ok.pressed.connect(_confirm_rename)
	row.add_child(ok)


# --------------------------------------------------------------------------
# Sprite list / project sync
# --------------------------------------------------------------------------

func _reload_sprites(keep_selection := true) -> void:
	if App.project == null:
		return
	_stop_play()
	var ids := App.project.sprite_ids()
	_updating_ui = true
	sprite_list.clear()
	for id in ids:
		var d: Dictionary = App.project.sprites[id]
		var item := sprite_list.add_item(String(id), _sprite_icon(d))
		var frames: Array = d.get("frames", [])
		sprite_list.set_item_tooltip(item, "%d×%d · %d frame(s)" % [
			int(d.get("w", 0)), int(d.get("h", 0)), frames.size()])
	_updating_ui = false
	_sprite_count_label.text = str(ids.size())

	if ids.is_empty():
		current_id = ""
		model = null
		canvas.set_model(null)
		frame_strip.set_model(null)
		palette_grid.set_palette(PackedColorArray(), false)
		_canvas_title.text = "no sprites"
		_refresh_frame_ui()
		_refresh_undo_buttons()
		return

	var target := current_id
	if not keep_selection or target == "" or not ids.has(target):
		target = String(ids[0])
	sprite_list.select(ids.find(target))
	sprite_list.ensure_current_is_visible()
	_open_sprite(target)


func _on_project_changed() -> void:
	_reload_sprites(false)


func _open_sprite(id: String) -> void:
	if App.project == null or not App.project.sprites.has(id):
		return
	current_id = id
	var m := SpriteModel.new()
	if m.load_sprite(App.project.sprites[id]) != OK:
		m.new_sprite(16, 16)
	model = m
	_stop_play()
	palette_grid.set_palette(model.palette, true)
	color_index = clampi(color_index, 0, model.palette.size() - 1)
	palette_grid.set_selected(color_index)
	canvas.set_color_index(color_index)
	canvas.set_model(model)
	frame_strip.set_model(model)
	_size_option.select(SIZES.find(model.width) if SIZES.has(model.width) else 1)
	_refresh_all()


func _on_sprite_selected(index: int) -> void:
	if _updating_ui or App.project == null:
		return
	var ids := App.project.sprite_ids()
	if index < 0 or index >= ids.size():
		return
	var id := String(ids[index])
	if id == current_id:
		return
	_sync_project()
	_open_sprite(id)


func _sync_project() -> void:
	if model != null and current_id != "" and App.project != null:
		App.project.sprites[current_id] = model.to_dict()


func _sprite_icon(d: Dictionary) -> Texture2D:
	var w := maxi(1, int(d.get("w", 8)))
	var h := maxi(1, int(d.get("h", 8)))
	var pal := PackedColorArray(d.get("palette", ProjectData.DEFAULT_PALETTE))
	var frames: Array = d.get("frames", [])
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	if not frames.is_empty():
		var px: PackedByteArray = frames[0].get("pixels", PackedByteArray())
		for y in h:
			for x in w:
				var at := y * w + x
				if at >= px.size():
					continue
				var idx := int(px[at])
				if idx <= 0 or idx >= pal.size():
					continue
				img.set_pixel(x, y, pal[idx])
	var scale := maxi(1, int(28.0 / maxf(w, h)))
	img.resize(w * scale, h * scale, Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(img)


func _unique_id(base: String) -> String:
	if App.project == null:
		return base
	if not App.project.sprites.has(base):
		return base
	var i := 2
	while App.project.sprites.has("%s_%d" % [base, i]):
		i += 1
	return "%s_%d" % [base, i]


func _new_sprite() -> void:
	var m := SpriteModel.new(16, 16)
	var id := _unique_id("sprite")
	App.project.sprites[id] = m.to_dict()
	current_id = id
	_reload_sprites(true)
	App.toast("New sprite %s" % id)


func _duplicate_sprite() -> void:
	if current_id == "":
		return
	_sync_project()
	var id := _unique_id(current_id + "_copy")
	App.project.sprites[id] = (App.project.sprites[current_id] as Dictionary).duplicate(true)
	current_id = id
	_reload_sprites(true)
	App.toast("Duplicated to %s" % id)


func _delete_sprite() -> void:
	if current_id == "":
		return
	var gone := current_id
	App.project.sprites.erase(gone)
	current_id = ""
	_reload_sprites(false)
	App.toast("Deleted %s" % gone)


func _open_rename() -> void:
	if current_id == "":
		return
	_rename_edit.text = current_id
	_rename_overlay.visible = true
	_rename_edit.grab_focus()
	_rename_edit.select_all()


func _close_rename() -> void:
	_rename_overlay.visible = false
	canvas.grab_focus()


func _confirm_rename() -> void:
	if not _rename_overlay.visible or App.project == null:
		return
	var new_id := _rename_edit.text.strip_edges()
	if new_id == "" or new_id == current_id:
		_close_rename()
		return
	if App.project.sprites.has(new_id):
		App.toast("Sprite %s already exists" % new_id)
		return
	_sync_project()
	App.project.sprites[new_id] = App.project.sprites[current_id]
	App.project.sprites.erase(current_id)
	current_id = new_id
	_rename_overlay.visible = false
	_reload_sprites(true)
	App.toast("Renamed to %s" % new_id)


func _on_rename_edit_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"btn_cancel"):
		_close_rename()
		get_viewport().set_input_as_handled()


# --------------------------------------------------------------------------
# Tools / colours
# --------------------------------------------------------------------------

func _select_tool(tool: int) -> void:
	canvas.set_tool(tool)
	for i in _tool_buttons.size():
		_tool_buttons[i].set_pressed_no_signal(i == tool)
	canvas.grab_focus()


func _cycle_tool(delta: int) -> void:
	_select_tool(posmod(canvas.tool + delta, PixelCanvas.TOOL_COUNT))


func _select_color(index: int) -> void:
	if model == null:
		return
	color_index = clampi(index, 0, model.palette.size() - 1)
	palette_grid.set_selected(color_index)
	canvas.set_color_index(color_index)
	_current_color_label.text = "SLOT %02d" % color_index


func _cycle_color(delta: int) -> void:
	if model == null:
		return
	_select_color(posmod(color_index + delta, model.palette.size()))


func _on_zoom_changed(z: float) -> void:
	_zoom_label.text = "%d×" % int(round(z))


func _on_size_selected(index: int) -> void:
	if model == null or index < 0 or index >= SIZES.size():
		return
	var s := SIZES[index]
	if s == model.width and s == model.height:
		return
	model.resize(s, s)
	canvas.fit_zoom()
	_on_model_changed()
	App.toast("Canvas %d × %d" % [s, s])


func _step_frame(delta: int) -> void:
	if model == null:
		return
	var n := posmod(model.current_frame + delta, model.frame_count())
	_on_frame_selected(n)


# --------------------------------------------------------------------------
# Frames / playback
# --------------------------------------------------------------------------

func _on_frame_selected(index: int) -> void:
	if model == null:
		return
	_stop_play()
	model.set_current_frame(index)
	_refresh_frame_ui()
	frame_strip.queue_redraw()
	canvas.queue_redraw()


func _add_frame() -> void:
	if model == null:
		return
	_stop_play()
	model.add_frame()
	_after_frame_op()


func _duplicate_frame() -> void:
	if model == null:
		return
	_stop_play()
	model.duplicate_frame()
	_after_frame_op()


func _delete_frame() -> void:
	if model == null:
		return
	if not model.delete_frame():
		App.toast("A sprite needs at least one frame")
		return
	_stop_play()
	_after_frame_op()


func _move_frame_left() -> void:
	if model == null:
		return
	if model.move_frame(model.current_frame, model.current_frame - 1):
		_after_frame_op()


func _move_frame_right() -> void:
	if model == null:
		return
	if model.move_frame(model.current_frame, model.current_frame + 1):
		_after_frame_op()


func _after_frame_op() -> void:
	_refresh_frame_ui()
	frame_strip.queue_redraw()
	canvas.queue_redraw()
	_sync_project()
	_refresh_undo_buttons()


func _on_duration_changed(value: float) -> void:
	if _updating_ui or model == null:
		return
	model.set_frame_duration(int(value))
	_refresh_frame_ui()
	frame_strip.queue_redraw()
	_sync_project()
	_refresh_undo_buttons()


func _toggle_play() -> void:
	if _playing:
		_stop_play()
	else:
		_start_play()


func _start_play() -> void:
	if model == null or model.frame_count() == 0:
		return
	_playing = true
	_play_frame = model.current_frame
	_play_t = 0.0
	canvas.set_playing(true)
	canvas.show_play_frame(_play_frame)
	frame_strip.playing_frame = _play_frame
	frame_strip.queue_redraw()
	_play_button.set_pressed_no_signal(true)
	_play_button.text = "Stop"


func _stop_play() -> void:
	if not _playing:
		if _play_button != null:
			_play_button.set_pressed_no_signal(false)
			_play_button.text = "Play"
		return
	_playing = false
	canvas.set_playing(false)
	frame_strip.playing_frame = -1
	frame_strip.queue_redraw()
	_play_button.set_pressed_no_signal(false)
	_play_button.text = "Play"


func _on_onion_toggled(v: bool) -> void:
	canvas.set_onion(v)


func _toggle_onion() -> void:
	_onion_check.button_pressed = not _onion_check.button_pressed
	canvas.set_onion(_onion_check.button_pressed)


# --------------------------------------------------------------------------
# Undo / redo
# --------------------------------------------------------------------------

func _undo() -> void:
	if model == null:
		return
	if model.undo():
		_after_history()


func _redo() -> void:
	if model == null:
		return
	if model.redo():
		_after_history()


func _after_history() -> void:
	_stop_play()
	_sync_project()
	_refresh_all()


# --------------------------------------------------------------------------
# Refresh
# --------------------------------------------------------------------------

func _on_model_changed() -> void:
	_sync_project()
	_refresh_all()


func _on_cursor_moved(pos: Vector2i, idx: int) -> void:
	_coord_label.text = "x %02d  y %02d  ·  #%s" % [pos.x, pos.y, "T" if idx <= 0 else str(idx)]


func _refresh_all() -> void:
	_refresh_frame_ui()
	_refresh_undo_buttons()
	_refresh_canvas_header()
	frame_strip.queue_redraw()
	canvas.queue_redraw()


func _refresh_canvas_header() -> void:
	if model == null:
		_canvas_title.text = "no sprites"
		return
	_canvas_title.text = "%s  ·  %d × %d  ·  frame %d/%d" % [
		current_id, model.width, model.height, model.current_frame + 1, model.frame_count()]


func _refresh_frame_ui() -> void:
	if _duration_spin == null:
		return
	_updating_ui = true
	if model == null:
		_frame_label.text = "FRAME -"
		_duration_spin.value = SpriteModel.DEFAULT_DURATION_MS
		_total_label.text = "total -"
	else:
		_frame_label.text = "FRAME %d/%d" % [model.current_frame + 1, model.frame_count()]
		_duration_spin.value = model.frame_duration()
		_total_label.text = "total %dms" % model.total_duration_ms()
	_updating_ui = false


func _refresh_undo_buttons() -> void:
	if _undo_button == null:
		return
	_undo_button.disabled = model == null or not model.can_undo()
	_redo_button.disabled = model == null or not model.can_redo()


# --------------------------------------------------------------------------
# Capture hooks (--extra=...)
# --------------------------------------------------------------------------

func _apply_debug_flags() -> void:
	var extra := String(App.debug_flags.get("extra", ""))
	if extra == "":
		return
	for part in extra.split(",", false):
		match part:
			"play":
				_start_play()
			"onion":
				_onion_check.button_pressed = true
				canvas.set_onion(true)
				if model != null and model.frame_count() > 1:
					_on_frame_selected(mini(1, model.frame_count() - 1))
			"32":
				_size_option.select(2)
				_on_size_selected(2)
			"demo":
				_load_demo_hero()
			"frames":
				if model != null:
					model.add_frame()
					model.duplicate_frame()
					_after_frame_op()
			"onion_frames":
				if model != null:
					model.add_frame()
					model.duplicate_frame()
					_onion_check.button_pressed = true
					canvas.set_onion(true)
					_after_frame_op()
			"rename":
				_open_rename()


## A small animated mascot used only for screenshot evidence (never saved
## unless the user edits it). Three frames with a blink.
func _load_demo_hero() -> void:
	var rows := [
		"................",
		"................",
		".....666666.....",
		"....66666666....",
		"...6665555666...",
		"...6655555566...",
		"...6551551556...",
		"...6551551556...",
		"...6655555566...",
		"...6665555666...",
		"....66666666....",
		"....66666666....",
		"...6666666666...",
		"...66.6666.66...",
		"...66.6666.66...",
		"....6.6666.6....",
	]
	var m := SpriteModel.new(16, 16)
	_paint_rows(m, rows)
	m.duplicate_frame()
	# Closed eyes on frame 2.
	m.set_current_frame(1)
	for x in [5, 6, 9, 10]:
		m.paint(x, 6, 5)
		m.paint(x, 7, 5)
	m.duplicate_frame()
	m.set_current_frame(2)
	# Wink on frame 3.
	m.paint(6, 6, 5)
	m.paint(6, 7, 5)
	m.set_frame_duration(160, 0)
	m.set_frame_duration(110, 1)
	m.set_frame_duration(140, 2)
	m.set_current_frame(0)
	var id := _unique_id("hero")
	App.project.sprites[id] = m.to_dict()
	current_id = id
	_reload_sprites(true)


func _paint_rows(m: SpriteModel, rows: Array) -> void:
	var legend := {"6": 6, "5": 5, "1": 1}
	for y in mini(rows.size(), m.height):
		var row: String = rows[y]
		for x in mini(row.length(), m.width):
			var ch := row.substr(x, 1)
			if legend.has(ch):
				m.paint(x, y, int(legend[ch]))
