class_name UIKit
extends RefCounted
## Small reusable widgets shared by every EZCode tool.
##
## Every helper is static, builds plain Godot Controls and returns them. Nothing
## is added to the scene tree and no global state is touched, so the helpers are
## safe to call from any view, overlay or test - with or without a window.
##
## Example:
## [codeblock]
## var card := UIKit.panel_card()
## card.add_child(UIKit.section_header("FILES"))
## card.add_child(UIKit.empty_state("No project yet", "Save one from the editor.", ThemeFactory.MINT))
## [/codeblock]

const ToolIconScript := preload("res://src/ui/tool_icon.gd")
const InputGlyphScript := preload("res://src/ui/input_glyphs.gd")


# --------------------------------------------------------------------------
# Public helpers
# --------------------------------------------------------------------------

## All-caps section heading with a colored accent bar and a trailing hairline.
## Use it to introduce a group of controls inside rails, palettes and cards.
static func section_header(text: String, accent: Color = ThemeFactory.MINT) -> Control:
	var row := HBoxContainer.new()
	row.name = "SectionHeader"
	row.add_theme_constant_override("separation", 8)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var bar := ColorRect.new()
	bar.color = accent
	bar.custom_minimum_size = Vector2(3, 12)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)

	var label := Label.new()
	label.name = "SectionText"
	label.text = text.to_upper()
	label.theme_type_variation = "SectionLabel"
	row.add_child(label)

	var line := HSeparator.new()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.modulate = Color(1, 1, 1, 0.55)
	row.add_child(line)
	return row


## Compact rounded chip: a colored dot plus a short label. Good for tags,
## counts, save state and mode indicators.
static func chip(text: String, color: Color = ThemeFactory.MINT) -> Control:
	var panel := PanelContainer.new()
	panel.name = "Chip"
	panel.theme_type_variation = "Chip"
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	panel.add_child(row)
	row.add_child(accent_dot(color, 6))

	var label := Label.new()
	label.name = "ChipLabel"
	label.text = text
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", ThemeFactory.TEXT_DIM)
	row.add_child(label)
	return panel


## Centered "nothing here yet" card. Returns a full-area CenterContainer so it
## can be dropped straight into a content region. [param footer] is optional
## extra content appended below the body (path label, key hints, buttons...).
static func empty_state(title: String, body: String, accent: Color,
		footer: Control = null) -> CenterContainer:
	var center := CenterContainer.new()
	center.name = "EmptyState"
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var card := PanelContainer.new()
	card.name = "EmptyStateCard"
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(600, 0)
	center.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	card.add_child(row)

	var spine := ColorRect.new()
	spine.name = "AccentSpine"
	spine.color = accent
	spine.custom_minimum_size = Vector2(3, 0)
	spine.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spine)

	var column := VBoxContainer.new()
	column.name = "EmptyStateContent"
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 12)
	row.add_child(column)

	var tag := Label.new()
	tag.name = "TagLabel"
	tag.text = "MODULE"
	tag.theme_type_variation = "SectionLabel"
	tag.add_theme_color_override("font_color", accent)
	column.add_child(tag)

	var heading := Label.new()
	heading.name = "TitleLabel"
	heading.text = title
	heading.theme_type_variation = "H1"
	column.add_child(heading)

	var text := Label.new()
	text.name = "BodyLabel"
	text.text = body
	text.theme_type_variation = "Dim"
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(text)

	if footer != null:
		column.add_child(footer)
	return center


## Row of keycap hints, e.g. [code][["A", "Select"], ["B", "Back"]][/code].
## Each pair may be a two-element Array or a Dictionary with "key" and "label".
## Hint tokens that Stand for a shell action (A = accept ...).
const TOKEN_ACTIONS := {
	"A": "accept",
	"B": "cancel",
	"X": "stop",
	"Y": "run",
	"Start": "menu",
}


## Controller/keyboard glyph for [param action], driven by the live bindings.
static func input_glyph(settings, action: String, style := "") -> Control:
	var glyph := InputGlyphScript.new()
	glyph.name = "Glyph_%s" % action
	glyph.configure(settings, action, style)
	return glyph


## Shortcut chip for the command palette: action glyphs when the shortcut is a
## controller token, a plain keycap otherwise ("Ctrl+S", "F10"). With no input
## device connected the glyph would be empty, so a neutral "?" is shown.
static func shortcut_chip(settings, shortcut: String) -> Control:
	if settings != null and (TOKEN_ACTIONS.has(shortcut) or shortcut == "L/R"):
		if settings.primary_style() == "":
			return keycap("?")
	if settings != null and TOKEN_ACTIONS.has(shortcut):
		return input_glyph(settings, TOKEN_ACTIONS[shortcut])
	if settings != null and shortcut == "L/R":
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		row.add_child(input_glyph(settings, "tab_prev"))
		row.add_child(input_glyph(settings, "tab_next"))
		return row
	return keycap(shortcut)


## Legend row. [param settings] enables live controller chips + keycaps; without
## it the bar falls back to plain text keycaps.
static func key_hint_bar(pairs: Array, settings = null) -> Control:
	var row := HBoxContainer.new()
	row.name = "KeyHintBar"
	row.add_theme_constant_override("separation", 12)
	# No pad and no keyboard: nothing can be pressed, so say so once instead
	# of rendering device glyphs that do not exist.
	if settings != null and settings.primary_style() == "":
		var neutral := Label.new()
		neutral.name = "NeutralHint"
		neutral.text = "Press any button"
		neutral.theme_type_variation = "Faint"
		row.add_child(neutral)
		return row
	for pair in pairs:
		var key := ""
		var text := ""
		if pair is Array and pair.size() >= 2:
			key = str(pair[0])
			text = str(pair[1])
		elif pair is Dictionary:
			key = str(pair.get("key", ""))
			text = str(pair.get("label", ""))
		if key == "" and text == "":
			continue
		var hint := HBoxContainer.new()
		hint.name = "KeyHint"
		hint.add_theme_constant_override("separation", 4)
		if key != "":
			if settings != null and TOKEN_ACTIONS.has(key):
				hint.add_child(input_glyph(settings, TOKEN_ACTIONS[key]))
			elif settings != null and key == "L/R":
				hint.add_child(input_glyph(settings, "tab_prev"))
				hint.add_child(input_glyph(settings, "tab_next"))
			else:
				hint.add_child(face_button(key) if key.length() == 1 and "ABXY".contains(key) else keycap(key))
		if text != "":
			var label := Label.new()
			label.name = "HintLabel"
			label.text = text
			label.theme_type_variation = "Faint"
			hint.add_child(label)
		row.add_child(hint)
	return row


## Empty card panel with the shared "Card" styling. Add your own children.
static func panel_card() -> PanelContainer:
	var card := PanelContainer.new()
	card.name = "PanelCard"
	card.theme_type_variation = "Card"
	return card


## Small round color swatch used as an accent marker.
static func accent_dot(color: Color, size: int = 8) -> Control:
	var dot := PanelContainer.new()
	dot.name = "AccentDot"
	dot.custom_minimum_size = Vector2(size, size)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(maxi(2, size / 2))
	box.content_margin_left = 0
	box.content_margin_right = 0
	box.content_margin_top = 0
	box.content_margin_bottom = 0
	dot.add_theme_stylebox_override("panel", box)
	return dot


## Single keycap chip ("F10", "L/R", "Start"); handy when composing hint rows.
static func keycap(text: String) -> PanelContainer:
	var cap := PanelContainer.new()
	cap.name = "Keycap"
	cap.theme_type_variation = "Keycap"
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var label := Label.new()
	label.name = "KeycapLabel"
	label.text = text
	label.theme_type_variation = "KeycapLabel"
	cap.add_child(label)
	return cap


## Round controller face-button glyph (A / B / X / Y) with a role color, the
## console-native counterpart of a keycap.
static func face_button(text: String) -> PanelContainer:
	var color := ThemeFactory.TEXT_DIM
	match text:
		"A":
			color = ThemeFactory.MINT
		"B":
			color = ThemeFactory.PINK
		"X":
			color = ThemeFactory.VIOLET
		"Y":
			color = ThemeFactory.AMBER
	var size := 22
	var button := PanelContainer.new()
	button.name = "FaceButton"
	button.custom_minimum_size = Vector2(size, size)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var box := StyleBoxFlat.new()
	box.bg_color = Color(color, 0.16)
	box.border_color = Color(color, 0.65)
	box.set_border_width_all(2)
	box.set_corner_radius_all(size / 2)
	box.content_margin_left = 0
	box.content_margin_right = 0
	box.content_margin_top = 0
	box.content_margin_bottom = 0
	button.add_theme_stylebox_override("panel", box)
	var label := Label.new()
	label.name = "FaceLabel"
	label.text = text
	label.theme_type_variation = "KeycapLabel"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", color)
	button.add_child(label)
	return button


## Consistent vector icon for a tool ("code", "graph", "sprite", "sound",
## "files") or an action ("run", "menu"). Drawn with primitives, so it never
## depends on a glyph being present in the UI font.
static func tool_icon(kind: StringName, color: Color = ThemeFactory.MINT,
		size: int = 20) -> Control:
	var icon: Control = ToolIconScript.new()
	icon.setup(kind, color, size)
	return icon
