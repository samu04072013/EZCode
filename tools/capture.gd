extends Node
## Screenshot harness. Renders the real shell (with whatever views exist)
## into a fixed 1280x720 viewport and saves a PNG. Used by critic rounds.
##
## godot --path . tools/capture.tscn -- --out=/tmp/shot.png --tool=code --mode=tv --blind

const SHOT_SIZE := Vector2i(1280, 720)

var _args := {}


func _ready() -> void:
	_args = _parse(OS.get_cmdline_user_args())
	App.debug_flags = _args.duplicate()
	if _args.has("mode"):
		App.set_mode(StringName(_args["mode"]))
	if _args.has("tool"):
		App.set_tool(StringName(_args["tool"]))

	var target := SHOT_SIZE
	if _args.has("size"):
		var parts := String(_args["size"]).split("x")
		if parts.size() == 2:
			target = Vector2i(int(parts[0]), int(parts[1]))

	# Fixed-size render target so the output is identical on any physical window.
	# Higher resolutions render the same 720p logical layout at a larger scale,
	# like canvas_items stretch does on a 1080p handheld or 4K TV.
	var host := SubViewport.new()
	host.size = target
	host.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(host)

	var frame := Control.new()
	frame.size = Vector2(SHOT_SIZE)
	frame.scale = Vector2(target) / Vector2(SHOT_SIZE)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(frame)

	var shell: Node
	if _args.has("scene"):
		var scene_res: Resource = load(String(_args["scene"]))
		if scene_res is PackedScene:
			shell = (scene_res as PackedScene).instantiate()
		else:
			shell = preload("res://scenes/editor_shell.tscn").instantiate()
	else:
		shell = preload("res://scenes/editor_shell.tscn").instantiate()
	frame.add_child(shell)

	# Let layout, tweens and rendering settle.
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw

	var img := host.get_texture().get_image()
	var out: String = String(_args.get("out", "/tmp/opencode/capture.png"))
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	var err := img.save_png(out)
	print("CAPTURE %s %s %dx%d" % ["OK" if err == OK else "ERR", out, img.get_width(), img.get_height()])
	get_tree().quit(0 if err == OK else 1)


func _parse(args: PackedStringArray) -> Dictionary:
	var d := {}
	for a in args:
		var s := String(a)
		if s.begins_with("--") and s.contains("="):
			var parts := s.trim_prefix("--").split("=", true, 1)
			d[parts[0]] = parts[1]
		elif s.begins_with("--"):
			d[s.trim_prefix("--")] = true
	return d
