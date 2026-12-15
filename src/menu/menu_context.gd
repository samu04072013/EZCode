extends RefCounted
## Shared plumbing for the front-end screens (main menu + lobby).
##
## Everything here goes through the scene tree instead of referencing the
## `App` autoload directly, so the same scripts run in headless unit tests
## (no tree) without extra guards at every call site.

const MenuPrefsScript := preload("res://src/menu/menu_prefs.gd")


## The shared theme from App when it is mounted, else a fresh build.
static func shared_theme(node: Node) -> Theme:
	var app := _app(node)
	if app != null and app.theme is Theme:
		return app.theme
	return ThemeFactory.build()


## Capture/debug flags (`--extra=...`) from App, empty outside the app.
static func debug_flags(node: Node) -> Dictionary:
	var app := _app(node)
	if app != null and app.debug_flags is Dictionary:
		return app.debug_flags
	return {}


## One-shot `--extra` value: "host3", "coop", "settings", ...
static func extra(node: Node) -> String:
	return String(debug_flags(node).get("extra", ""))


## Forward a message to the App toast when it exists. Returns the text so
## callers can record it for tests.
static func toast(node: Node, text: String) -> String:
	var app := _app(node)
	if app != null and app.has_method("toast"):
		app.toast(text)
	return text


## Change scene by path. Returns false (and does nothing) when there is no
## tree - e.g. a unit test - or the scene does not exist.
static func go_to(node: Node, path: String) -> bool:
	if not node.is_inside_tree() or not ResourceLoader.exists(path):
		return false
	var tree := node.get_tree()
	return tree.change_scene_to_file(path) == OK


static func _app(node: Node) -> Node:
	if not node.is_inside_tree():
		return null
	var tree := node.get_tree()
	return tree.root.get_node_or_null("App")
