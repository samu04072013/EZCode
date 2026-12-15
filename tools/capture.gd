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

	# Fixed-size offscreen viewport so the output is identical on any window.
	var vp := SubViewport.new()
	vp.size = SHOT_SIZE
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)

	var shell: Node = preload("res://scenes/editor_shell.tscn").instantiate()
	vp.add_child(shell)

	# Let layout, tweens and rendering settle.
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw

	var img := vp.get_texture().get_image()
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
