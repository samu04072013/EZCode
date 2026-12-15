extends TestCase
## P4a - sprite editor: pixel model, frames, undo/redo, project roundtrip.


func _model(w := 8, h := 8) -> SpriteModel:
	return SpriteModel.new(w, h)


# --------------------------------------------------------------------------
# Basics
# --------------------------------------------------------------------------

func test_new_sprite_defaults() -> void:
	var m := SpriteModel.new()
	assert_eq(m.width, 16)
	assert_eq(m.height, 16)
	assert_eq(m.frame_count(), 1)
	assert_eq(m.palette.size(), 16)
	assert_eq(m.palette[0].a, 0.0, "index 0 must be transparent")
	assert_eq(m.get_pixel(0, 0), 0)


func test_paint_and_erase() -> void:
	var m := _model()
	assert_true(m.paint(2, 3, 7))
	assert_eq(m.get_pixel(2, 3), 7)
	# Same colour again is a no-op (and must not add an undo step).
	assert_false(m.paint(2, 3, 7))
	assert_eq(m.undo_count(), 1)
	# Erase = paint transparent index.
	assert_true(m.paint(2, 3, 0))
	assert_eq(m.get_pixel(2, 3), 0)


func test_paint_out_of_bounds_ignored() -> void:
	var m := _model()
	assert_false(m.paint(-1, 0, 3))
	assert_false(m.paint(0, -1, 3))
	assert_false(m.paint(8, 0, 3))
	assert_false(m.paint(0, 8, 3))
	assert_eq(m.undo_count(), 0)


func test_fill_flood() -> void:
	var m := _model()
	# Wall around the interior so the fill cannot leak out.
	m.rect(0, 0, 4, 4, 5)
	var changed := m.fill(2, 2, 9)
	assert_eq(changed, 9, "3x3 interior")
	assert_eq(m.get_pixel(2, 2), 9)
	assert_eq(m.get_pixel(0, 0), 5, "wall untouched")
	assert_eq(m.get_pixel(7, 7), 0, "outside untouched")
	# Filling with the existing colour changes nothing.
	assert_eq(m.fill(2, 2, 9), 0)


func test_line_bresenham() -> void:
	var m := _model()
	m.line(0, 0, 4, 4, 6)
	for i in 5:
		assert_eq(m.get_pixel(i, i), 6)
	assert_eq(m.get_pixel(5, 5), 0)
	m.line(0, 7, 7, 7, 8)
	for x in 8:
		assert_eq(m.get_pixel(x, 7), 8)


func test_rect_outline_and_filled() -> void:
	var m := _model()
	m.rect(1, 1, 4, 4, 9)
	assert_eq(m.get_pixel(1, 1), 9)
	assert_eq(m.get_pixel(4, 4), 9)
	assert_eq(m.get_pixel(1, 4), 9)
	assert_eq(m.get_pixel(4, 1), 9)
	assert_eq(m.get_pixel(2, 2), 0, "outline leaves the middle empty")
	m.rect(1, 1, 4, 4, 3, true)
	assert_eq(m.get_pixel(2, 2), 3, "filled covers the middle")


func test_pick() -> void:
	var m := _model()
	m.paint(3, 1, 12)
	assert_eq(m.pick(3, 1), 12)
	assert_eq(m.pick(0, 0), 0)


# --------------------------------------------------------------------------
# Undo / redo
# --------------------------------------------------------------------------

func test_undo_redo_paint() -> void:
	var m := _model()
	m.paint(1, 1, 4)
	m.paint(2, 2, 5)
	assert_eq(m.undo_count(), 2)
	assert_true(m.undo())
	assert_eq(m.get_pixel(2, 2), 0)
	assert_eq(m.get_pixel(1, 1), 4)
	assert_true(m.redo())
	assert_eq(m.get_pixel(2, 2), 5)
	assert_false(m.redo())


func test_undo_stack_holds_50_plus_steps() -> void:
	var m := _model(16, 16)
	for i in 55:
		m.paint(i % 16, i / 16, (i % 14) + 1)
	assert_eq(m.undo_count(), 55)
	var undone := 0
	while m.undo():
		undone += 1
	assert_eq(undone, 55)
	assert_true(m.is_blank())


func test_undo_stack_is_capped() -> void:
	var m := _model(16, 16)
	for i in SpriteModel.MAX_UNDO + 10:
		m.paint(i % 16, i / 16, 6)
	assert_eq(m.undo_count(), SpriteModel.MAX_UNDO)


func test_stroke_groups_into_one_undo() -> void:
	var m := _model()
	m.begin_stroke()
	m.paint(0, 0, 6)
	m.paint(1, 0, 6)
	m.paint(2, 0, 6)
	m.end_stroke()
	assert_eq(m.undo_count(), 1)
	m.undo()
	assert_eq(m.get_pixel(0, 0), 0)
	assert_eq(m.get_pixel(2, 0), 0)


func test_undo_covers_fill_and_frames() -> void:
	var m := _model()
	m.fill(0, 0, 4)
	assert_eq(m.get_pixel(7, 7), 4)
	m.add_frame()
	assert_eq(m.frame_count(), 2)
	m.undo()
	assert_eq(m.frame_count(), 1)
	m.undo()
	assert_eq(m.get_pixel(7, 7), 0)


# --------------------------------------------------------------------------
# Frames
# --------------------------------------------------------------------------

func test_frames_add_duplicate_delete() -> void:
	var m := _model()
	m.paint(1, 1, 9)
	assert_eq(m.frame_count(), 1)
	m.add_frame()
	assert_eq(m.frame_count(), 2)
	assert_eq(m.current_frame, 1)
	assert_eq(m.get_pixel(1, 1), 0, "new frame is blank")
	m.set_current_frame(0)
	m.duplicate_frame()
	assert_eq(m.frame_count(), 3)
	assert_eq(m.current_frame, 1)
	assert_eq(m.get_pixel(1, 1), 9, "duplicate keeps pixels")
	assert_true(m.delete_frame())
	assert_eq(m.frame_count(), 2)


func test_last_frame_cannot_be_deleted() -> void:
	var m := _model()
	assert_false(m.delete_frame())
	assert_eq(m.frame_count(), 1)


func test_frame_reorder() -> void:
	var m := _model()
	m.add_frame()  # frame 1
	m.set_current_frame(1)
	m.paint(0, 0, 7)
	assert_true(m.move_frame(1, 0))
	assert_eq(m.current_frame, 0)
	assert_eq(m.get_pixel(0, 0, 0), 7)
	assert_eq(m.get_pixel(0, 0, 1), 0)


func test_frame_duration() -> void:
	var m := _model()
	m.set_frame_duration(250)
	assert_eq(m.frame_duration(), 250)
	m.set_frame_duration(1)
	assert_eq(m.frame_duration(), SpriteModel.MIN_DURATION_MS)
	m.set_frame_duration(99999)
	assert_eq(m.frame_duration(), SpriteModel.MAX_DURATION_MS)
	assert_eq(m.total_duration_ms(), SpriteModel.MAX_DURATION_MS)


func test_resize_keeps_pixels() -> void:
	var m := _model(8, 8)
	m.paint(1, 1, 5)
	m.resize(16, 16)
	assert_eq(m.width, 16)
	assert_eq(m.get_pixel(1, 1), 5)
	assert_eq(m.pixels().size(), 256)
	m.resize(4, 4)
	assert_eq(m.pixels().size(), 16)
	assert_eq(m.get_pixel(1, 1), 5)
	assert_eq(m.get_pixel(5, 5), -1, "out of bounds after shrink")


# --------------------------------------------------------------------------
# Schema roundtrip
# --------------------------------------------------------------------------

func test_schema_roundtrip() -> void:
	var m := _model(16, 16)
	m.paint(3, 4, 11)
	m.add_frame()
	m.set_frame_duration(180)
	m.paint(0, 0, 2)
	var d := m.to_dict()
	assert_eq(d["w"], 16)
	assert_eq(d["h"], 16)
	assert_true(d["palette"] is PackedColorArray)
	assert_eq(d["frames"].size(), 2)
	assert_true(d["frames"][0]["pixels"] is PackedByteArray)

	var n := SpriteModel.new()
	assert_eq(n.load_sprite(d), OK)
	assert_eq(n.width, 16)
	assert_eq(n.get_pixel(3, 4, 0), 11)
	assert_eq(n.get_pixel(0, 0, 1), 2)
	assert_eq(n.frame_duration(1), 180)


func test_load_demo_sprite() -> void:
	var p := ProjectData.new_demo()
	var m := SpriteModel.new()
	assert_eq(m.load_sprite(p.sprites["ball"]), OK)
	assert_eq(m.width, 8)
	assert_eq(m.height, 8)
	assert_eq(m.frame_count(), 1)
	assert_gt(m.palette.size(), 10)
	var opaque := 0
	for b in m.pixels():
		if b != 0:
			opaque += 1
	assert_gt(opaque, 10, "demo ball has visible pixels")


func test_load_rejects_garbage() -> void:
	var m := SpriteModel.new()
	assert_eq(m.load_sprite({}), ERR_INVALID_DATA)
	assert_eq(m.load_sprite({"w": 0, "h": 8}), ERR_INVALID_DATA)


func test_project_data_roundtrip_with_edited_sprite() -> void:
	var p := ProjectData.new_demo()
	var m := SpriteModel.new()
	m.load_sprite(p.sprites["ball"])
	m.paint(0, 0, 13)
	m.add_frame()
	m.set_frame_duration(320)
	p.sprites["ball"] = m.to_dict()

	var q := ProjectData.new()
	assert_eq(q.from_dict(p.to_dict()), OK)
	var n := SpriteModel.new()
	assert_eq(n.load_sprite(q.sprites["ball"]), OK)
	assert_eq(n.get_pixel(0, 0, 0), 13)
	assert_eq(n.frame_count(), 2)
	assert_eq(n.frame_duration(1), 320)


func test_duration_clamped_on_load() -> void:
	var m := SpriteModel.new()
	var d := {
		"w": 8, "h": 8,
		"palette": ProjectData.DEFAULT_PALETTE,
		"frames": [{"pixels": PackedByteArray(), "duration_ms": -5}],
	}
	assert_eq(m.load_sprite(d), OK)
	assert_eq(m.frame_duration(), SpriteModel.MIN_DURATION_MS)
	assert_eq(m.pixels().size(), 64, "missing pixels padded to w*h")


# --------------------------------------------------------------------------
# View integration (the real scene, mounted headlessly)
# --------------------------------------------------------------------------

func test_view_scene_edits_project() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	assert_not_null(tree, "expected a SceneTree")
	if tree == null:
		return
	if App.project == null:
		return
	var saved_sprites: Dictionary = App.project.sprites.duplicate(true)

	var packed: Resource = load("res://src/assets/sprite_view.tscn")
	assert_true(packed is PackedScene)
	if not (packed is PackedScene):
		return
	var view: Control = (packed as PackedScene).instantiate()
	tree.root.add_child(view)

	assert_not_null(view.model, "view loads a sprite from the project")
	if view.model == null:
		tree.root.remove_child(view)
		view.free()
		return
	var m: SpriteModel = view.model

	# Paint one pixel through the canvas, then undo it through the view.
	view.canvas.cursor = Vector2i(0, 0)
	var before := m.get_pixel(0, 0)
	view.canvas.color_index = 6
	view.canvas._press()
	view.canvas._release()
	assert_eq(m.get_pixel(0, 0), 6, "canvas press paints")
	view._undo()
	assert_eq(m.get_pixel(0, 0), before, "undo restores the pixel")

	# Real controller event path through the viewport.
	view.canvas.grab_focus()
	var start_cursor: Vector2i = view.canvas.cursor
	_push_joy(tree, JOY_BUTTON_DPAD_RIGHT, true)
	_push_joy(tree, JOY_BUTTON_DPAD_RIGHT, false)
	assert_eq(view.canvas.cursor.x, start_cursor.x + 1, "d-pad moves the pixel cursor")
	var before_accept := m.get_pixel(view.canvas.cursor.x, view.canvas.cursor.y)
	_push_joy(tree, JOY_BUTTON_B, true)
	_push_joy(tree, JOY_BUTTON_B, false)
	assert_ne(m.get_pixel(view.canvas.cursor.x, view.canvas.cursor.y), before_accept,
			"accept paints through the joypad path")
	view._undo()
	var tool_before: int = view.canvas.tool
	_push_joy(tree, JOY_BUTTON_A, true)
	_push_joy(tree, JOY_BUTTON_A, false)
	assert_eq(view.canvas.tool, (tool_before + 1) % PixelCanvas.TOOL_COUNT,
			"cancel cycles the tool")

	# Frame ops from the bottom strip.
	var frame_count := m.frame_count()
	view._add_frame()
	assert_eq(m.frame_count(), frame_count + 1)
	view._delete_frame()
	assert_eq(m.frame_count(), frame_count)

	# Line tool through the canvas: anchor, move, commit.
	view._select_tool(PixelCanvas.Tool.LINE)
	view.canvas.cursor = Vector2i(0, 0)
	var before_line := m.get_pixel(3, 3)
	view.canvas._press()
	view.canvas._move_cursor(Vector2i(3, 3))
	view.canvas._press()
	assert_eq(m.get_pixel(3, 3), view.color_index, "line tool paints the end point")
	view._undo()
	assert_eq(m.get_pixel(3, 3), before_line, "whole line undone in one step")

	# Playback preview.
	view._start_play()
	assert_true(view._playing, "playback starts")
	view._stop_play()
	assert_false(view._playing, "playback stops")

	# Duration edit.
	view._on_frame_selected(0)
	view._on_duration_changed(250)
	assert_eq(m.frame_duration(), 250)

	# Palette + tool selection.
	view._select_color(3)
	assert_eq(view.color_index, 3)
	assert_eq(view.palette_grid.selected_index, 3)
	view._select_tool(PixelCanvas.Tool.FILL)
	assert_eq(view.canvas.tool, PixelCanvas.Tool.FILL)

	# Rename through the dialog.
	var old_id: String = view.current_id
	view._rename_overlay.visible = true
	view._rename_edit.text = old_id + "_renamed"
	view._confirm_rename()
	assert_true(App.project.sprites.has(old_id + "_renamed"), "rename writes the project")

	# Duplicate then delete the copy.
	var after_rename_count := App.project.sprites.size()
	view._duplicate_sprite()
	assert_eq(App.project.sprites.size(), after_rename_count + 1)
	view._delete_sprite()
	assert_eq(App.project.sprites.size(), after_rename_count)

	# Sprite list: create and delete a sprite.
	var sprite_count := App.project.sprites.size()
	view._new_sprite()
	assert_eq(App.project.sprites.size(), sprite_count + 1)
	view._delete_sprite()
	assert_eq(App.project.sprites.size(), sprite_count)
	assert_eq(App.project.sprites.size(), saved_sprites.size())

	tree.root.remove_child(view)
	view.free()
	App.project.sprites = saved_sprites


func _push_joy(tree: SceneTree, button: int, pressed: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.pressed = pressed
	tree.root.push_input(ev)

