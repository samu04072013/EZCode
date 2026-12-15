class_name CommandPalette
extends Control
## Controller-friendly command palette overlay.
##
## Opened by the editor shell (Start / F10 / the Menu button). Shows a fuzzy
## searchable list of commands - switch tool, toggle mode, run, save, new
## project - navigable with the D-pad and accepted with A / Enter, closed with
## B / Esc. Purely additive: the shell feeds it command dictionaries and it
## executes their Callables.
##
## Command dictionary shape:
## [codeblock]
## {
##     id: "tool_code",          # unique id (also used as the row name)
##     label: "Open Code",       # main text
##     hint: "Lua editor",       # secondary text / tooltip
##     shortcut: "Y",            # optional keycap on the right
##     accent: ThemeFactory.MINT,# accent dot color
##     group: "TOOLS",           # small right-aligned group tag
##     keywords: "lua script",   # extra fuzzy-search terms
##     action: Callable,         # invoked when accepted
## }
## [/codeblock]

signal closed

## Shared widget factory (preloaded so headless runs work without a class-cache rescan).
const UiKit := preload("res://src/ui/ui_kit.gd")

const ROW_HEIGHT := 40
const PANEL_WIDTH := 620
const LIST_HEIGHT := 300

var _commands: Array = []
## Optional bindings model: renders live controller/keyboard glyphs.
var settings = null
var _rows: Array[Button] = []

var _scrim: ColorRect
var _panel: PanelContainer
var _search: LineEdit
var _list: VBoxContainer
var _count: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	visible = false


# --------------------------------------------------------------------------
# Public API
# --------------------------------------------------------------------------

## Replace the command list. Call before [method open] (re-call to update
## labels such as Run/Stop between openings).
func setup(commands: Array) -> void:
	_commands = commands


func open() -> void:
	_build()
	visible = true
	_search.text = ""
	_refresh("")
	if is_inside_tree():
		_search.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func is_open() -> bool:
	return visible


# --------------------------------------------------------------------------
# Fuzzy matching
# --------------------------------------------------------------------------

## Subsequence match with a score. Returns -1 when [param query] does not
## match [param text]. Higher is better: consecutive and word-start matches
## win, long gaps and long haystacks cost points. Empty query = 0 (match all).
static func fuzzy_score(query: String, text: String) -> int:
	var q := query.strip_edges().to_lower()
	if q == "":
		return 0
	var t := text.to_lower()
	var score := 0
	var ti := 0
	var last := -2
	for qi in q.length():
		var ch := q.substr(qi, 1)
		var found := t.find(ch, ti)
		if found == -1:
			return -1
		if found == last + 1:
			score += 10
		elif found == 0 or t.substr(found - 1, 1) == " " or t.substr(found - 1, 1) == "/":
			score += 6
		else:
			score += 2
		score -= mini(found - ti, 6)
		last = found
		ti = found + 1
	score -= t.length() / 8
	return score


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _build() -> void:
	if _panel != null:
		return

	_scrim = ColorRect.new()
	_scrim.name = "Scrim"
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.color = Color(ThemeFactory.BG_DEEP, 0.80)
	_scrim.gui_input.connect(_on_scrim_input)
	add_child(_scrim)

	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = PanelContainer.new()
	_panel.name = "PalettePanel"
	_panel.theme_type_variation = "PalettePanel"
	_panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	center.add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	_panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)

	# Header -----------------------------------------------------------------
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	column.add_child(header)
	var bar := ColorRect.new()
	bar.color = ThemeFactory.MINT
	bar.custom_minimum_size = Vector2(3, 14)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(bar)
	var title := Label.new()
	title.text = "COMMANDS"
	title.theme_type_variation = "SectionLabel"
	header.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	header.add_child(UiKit.keycap("Start"))
	header.add_child(UiKit.keycap("F10"))

	# Search -----------------------------------------------------------------
	_search = LineEdit.new()
	_search.name = "SearchField"
	_search.placeholder_text = "Search commands..."
	_search.clear_button_enabled = true
	_search.text_changed.connect(_refresh)
	_search.text_submitted.connect(func(_t: String) -> void: _activate_first())
	column.add_child(_search)

	column.add_child(HSeparator.new())

	# List ---------------------------------------------------------------------
	var scroll := ScrollContainer.new()
	scroll.name = "CommandScroll"
	scroll.custom_minimum_size = Vector2(0, LIST_HEIGHT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.focus_mode = Control.FOCUS_NONE
	column.add_child(scroll)

	_list = VBoxContainer.new()
	_list.name = "CommandList"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 2)
	scroll.add_child(_list)

	# Footer ---------------------------------------------------------------------
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	column.add_child(footer)
	footer.add_child(UiKit.key_hint_bar([["A", "Run"], ["B", "Close"], ["Up/Down", "Navigate"]], settings))
	var foot_spacer := Control.new()
	foot_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(foot_spacer)
	_count = Label.new()
	_count.name = "CountLabel"
	_count.theme_type_variation = "Faint"
	footer.add_child(_count)


# --------------------------------------------------------------------------
# Filtering
# --------------------------------------------------------------------------

func _refresh(query: String) -> void:
	if _list == null:
		return
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_rows.clear()

	var scored: Array = []
	for i in _commands.size():
		var cmd: Dictionary = _commands[i]
		var hay := "%s %s %s" % [
			String(cmd.get("label", "")),
			String(cmd.get("group", "")),
			String(cmd.get("keywords", "")),
		]
		var s := fuzzy_score(query, hay)
		if s >= 0:
			scored.append({"cmd": cmd, "score": s, "index": i})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.score != b.score:
			return a.score > b.score
		return a.index < b.index
	)

	for entry in scored:
		var row := _make_row(entry.cmd)
		_list.add_child(row)
		_rows.append(row)

	if _rows.is_empty():
		var none := Label.new()
		none.name = "NoMatches"
		none.text = "No matching commands"
		none.theme_type_variation = "Faint"
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list.add_child(none)

	_count.text = "%d command%s" % [scored.size(), "" if scored.size() == 1 else "s"]
	_wire_focus()


func _make_row(cmd: Dictionary) -> Button:
	var b := Button.new()
	b.name = "Row_%s" % String(cmd.get("id", "cmd"))
	b.theme_type_variation = "PaletteRow"
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	b.tooltip_text = String(cmd.get("hint", ""))
	b.pressed.connect(_activate.bind(cmd))

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	b.add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)
	var icon_kind := StringName(cmd.get("icon", ""))
	if icon_kind != &"":
		var icon := UiKit.tool_icon(icon_kind, cmd.get("accent", ThemeFactory.MINT), 18)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(icon)
	else:
		row.add_child(UiKit.accent_dot(cmd.get("accent", ThemeFactory.MINT)))

	var label := Label.new()
	label.text = String(cmd.get("label", ""))
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)

	var group := String(cmd.get("group", ""))
	if group != "":
		var tag := Label.new()
		tag.text = group.to_upper()
		tag.theme_type_variation = "SectionLabel"
		tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(tag)

	var shortcut := String(cmd.get("shortcut", ""))
	if shortcut != "":
		row.add_child(UiKit.shortcut_chip(settings, shortcut))
	return b


func _wire_focus() -> void:
	if not is_inside_tree() or _rows.is_empty():
		return
	_search.focus_neighbor_bottom = _search.get_path_to(_rows[0])
	for i in _rows.size():
		var row := _rows[i]
		var prev: Control = _rows[i - 1] if i > 0 else _search
		var next: Control = _rows[i + 1] if i < _rows.size() - 1 else _search
		row.focus_neighbor_top = row.get_path_to(prev)
		row.focus_neighbor_bottom = row.get_path_to(next)


func _activate_first() -> void:
	if _rows.is_empty():
		return
	for child in _list.get_children():
		if child is Button:
			(child as Button).pressed.emit()
			return


# --------------------------------------------------------------------------
# Input
# --------------------------------------------------------------------------

func _activate(cmd: Dictionary) -> void:
	close()
	var action: Callable = cmd.get("action", Callable())
	if action.is_valid():
		action.call()


func _on_scrim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		close()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
