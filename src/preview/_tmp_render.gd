extends Control
## Temporary render probe (P6) - deleted after debugging.

func _ready() -> void:
	App.debug_flags = {"extra": "preview"}
	var shell: Node = preload("res://scenes/editor_shell.tscn").instantiate()
	add_child(shell)
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("/tmp/opencode/direct.png")
	print("DIRECT CAPTURE ", img.get_size())
	get_tree().quit()
