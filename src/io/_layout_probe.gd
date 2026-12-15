extends Node

func _ready() -> void:
	var shell: Node = preload("res://scenes/editor_shell.tscn").instantiate()
	add_child(shell)
	await get_tree().process_frame
	await get_tree().process_frame
	App.set_tool(&"files")
	if OS.get_environment("PROBE_MODE") == "handheld":
		App.set_mode(App.MODE_HANDHELD)
	for i in 8:
		await get_tree().process_frame
	await get_tree().process_frame
	var focus := get_viewport().gui_get_focus_owner()
	print("FOCUS: ", focus.get_path() if focus != null else "none")
	_dump(shell, 0)
	print("VIEWPORT: ", get_viewport().get_visible_rect().size)
	get_tree().quit()

func _dump(n: Node, depth: int) -> void:
	if n is Control:
		var c := n as Control
		if not c.is_visible_in_tree():
			return
		var r := c.get_global_rect()
		var flag := ""
		if r.size.x < 0 or r.size.y < 0:
			flag += " NEGATIVE"
		if r.position.x < -1 or r.position.y < -1 or r.end.x > 1281 or r.end.y > 721:
			flag += " OUT-OF-SCREEN"
		var parent := c.get_parent()
		if parent is Control and not (parent as Control).clip_contents:
			var pr := (parent as Control).get_global_rect()
			if r.end.x > pr.end.x + 1 or r.end.y > pr.end.y + 1:
				flag += " OVERFLOWS-PARENT(%s)" % parent.name
		if c is Label and (c as Label).autowrap_mode == TextServer.AUTOWRAP_OFF:
			var minsz := c.get_minimum_size()
			if c.size.x + 1 < minsz.x:
				flag += " CLIPPED-TEXT(min %.0f > %.0f)" % [minsz.x, c.size.x]
		var txt := ""
		if c is Label:
			txt = " \"" + (c as Label).text.substr(0, 40) + "\""
		elif c is Button:
			txt = " \"" + (c as Button).text.substr(0, 40) + "\""
		print("%s%s [%s] rect=(%.0f,%.0f %.0fx%.0f)%s%s" % ["  ".repeat(depth), c.name, c.get_class(), r.position.x, r.position.y, r.size.x, r.size.y, flag, txt])
	for child in n.get_children():
		_dump(child, depth + 1)
