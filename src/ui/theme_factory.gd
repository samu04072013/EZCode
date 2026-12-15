class_name ThemeFactory
extends RefCounted
## Central visual identity for EZCode. Built in code so every tool
## shares one theme; pieces extend it with type variations.

const BG := Color("#0a0d16")
const BG_DEEP := Color("#06080f")
const PANEL := Color("#121826")
const PANEL_2 := Color("#182134")
const PANEL_3 := Color("#1f2a42")
const LINE := Color("#26314b")
const LINE_SOFT := Color("#1b2437")
const TEXT := Color("#e9edf8")
const TEXT_DIM := Color("#8d97b0")
const TEXT_FAINT := Color("#7e89a5")
const MINT := Color("#20e3b2")
const CYAN := Color("#5ed4ff")
const PINK := Color("#ff5d8f")
const AMBER := Color("#ffc857")
const RED := Color("#ff5c5c")
const VIOLET := Color("#a78bfa")
const INK := Color("#061018")

const MONO_PATH := "res://assets/fonts/LiberationMono-Regular.ttf"


static func mono_font() -> Font:
	if ResourceLoader.exists(MONO_PATH):
		var f: Resource = load(MONO_PATH)
		if f is Font:
			return f
	return null


static func build() -> Theme:
	var t := Theme.new()
	# Dashboard density: 16px base, matching the shipped progress.html scale.
	t.default_font_size = 16
	_style_labels(t)
	_style_buttons(t)
	_style_panels(t)
	_style_inputs(t)
	_style_misc(t)
	return t


## Scale an existing theme by [param factor] (0.75 - 1.5 in the UI).
## Returns the same theme untouched at 100% so the shared instance is reused.
static func scaled(base: Theme, factor: float) -> Theme:
	var k := clampf(factor, 0.5, 2.0)
	if is_equal_approx(k, 1.0) or base == null:
		return base
	var t: Theme = base.duplicate()
	t.default_font_size = maxi(8, int(round(t.default_font_size * k)))
	for type in t.get_type_list():
		for name in t.get_font_size_list(type):
			t.set_font_size(name, type, maxi(6, int(round(t.get_font_size(name, type) * k))))
		for name in t.get_constant_list(type):
			var value := t.get_constant(name, type)
			if value > 0:
				t.set_constant(name, type, maxi(1, int(round(value * k))))
		for name in t.get_stylebox_list(type):
			var sb := t.get_stylebox(name, type)
			if sb is StyleBoxFlat:
				var flat: StyleBoxFlat = sb.duplicate()
				flat.content_margin_left = roundf(flat.content_margin_left * k)
				flat.content_margin_right = roundf(flat.content_margin_right * k)
				flat.content_margin_top = roundf(flat.content_margin_top * k)
				flat.content_margin_bottom = roundf(flat.content_margin_bottom * k)
				flat.border_width_left = maxi(1, int(round(flat.border_width_left * k)))
				flat.border_width_right = maxi(1, int(round(flat.border_width_right * k)))
				flat.border_width_top = maxi(1, int(round(flat.border_width_top * k)))
				flat.border_width_bottom = maxi(1, int(round(flat.border_width_bottom * k)))
				flat.corner_radius_top_left = int(round(flat.corner_radius_top_left * k))
				flat.corner_radius_top_right = int(round(flat.corner_radius_top_right * k))
				flat.corner_radius_bottom_left = int(round(flat.corner_radius_bottom_left * k))
				flat.corner_radius_bottom_right = int(round(flat.corner_radius_bottom_right * k))
				flat.expand_margin_left = roundf(flat.expand_margin_left * k)
				flat.expand_margin_right = roundf(flat.expand_margin_right * k)
				flat.expand_margin_top = roundf(flat.expand_margin_top * k)
				flat.expand_margin_bottom = roundf(flat.expand_margin_bottom * k)
				flat.shadow_size = int(round(flat.shadow_size * k))
				t.set_stylebox(name, type, flat)
	return t


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

static func _box(bg: Color, radius := 10, border := Color.TRANSPARENT, border_w := 0,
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


## Focus ring shared by every focusable widget: a thick, high-contrast white
## outline that expands past the control plus a soft accent glow, so the
## focused element stays obvious from across the room.
static func _focus_box(color: Color) -> StyleBoxFlat:
	var s := _box(Color(0, 0, 0, 0), 8, Color.WHITE, 3, 0, 0)
	s.expand_margin_left = 1
	s.expand_margin_right = 1
	s.expand_margin_top = 1
	s.expand_margin_bottom = 1
	s.shadow_color = Color(color, 0.35)
	s.shadow_size = 6
	return s


# --------------------------------------------------------------------------
# Labels
# --------------------------------------------------------------------------

static func _style_labels(t: Theme) -> void:
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))

	var mono := mono_font()

	t.set_type_variation("Brand", "Label")
	t.set_font_size("font_size", "Brand", 22)

	t.set_type_variation("Title", "Label")
	t.set_font_size("font_size", "Title", 20)

	t.set_type_variation("H1", "Label")
	t.set_font_size("font_size", "H1", 34)

	t.set_type_variation("H2", "Label")
	t.set_font_size("font_size", "H2", 22)

	t.set_type_variation("Dim", "Label")
	t.set_font_size("font_size", "Dim", 13)
	t.set_color("font_color", "Dim", TEXT_DIM)

	t.set_type_variation("Faint", "Label")
	t.set_font_size("font_size", "Faint", 12)
	t.set_color("font_color", "Faint", TEXT_FAINT)

	t.set_type_variation("Badge", "Label")
	t.set_font_size("font_size", "Badge", 12)
	t.set_color("font_color", "Badge", TEXT_DIM)

	t.set_type_variation("Accent", "Label")
	t.set_font_size("font_size", "Accent", 16)
	t.set_color("font_color", "Accent", MINT)

	t.set_type_variation("Mono", "Label")
	if mono != null:
		t.set_font("font", "Mono", mono)
	t.set_font_size("font_size", "Mono", 16)

	t.set_type_variation("MonoSmall", "Label")
	if mono != null:
		t.set_font("font", "MonoSmall", mono)
	t.set_font_size("font_size", "MonoSmall", 13)
	t.set_color("font_color", "MonoSmall", TEXT_DIM)

	# All-caps group heading used by rails, palettes and tool sidebars.
	t.set_type_variation("SectionLabel", "Label")
	t.set_font_size("font_size", "SectionLabel", 12)
	t.set_color("font_color", "SectionLabel", TEXT_FAINT)

	# Text drawn on a keycap chip (A / B / F10 / L/R ...).
	t.set_type_variation("KeycapLabel", "Label")
	if mono != null:
		t.set_font("font", "KeycapLabel", mono)
	t.set_font_size("font_size", "KeycapLabel", 12)
	t.set_color("font_color", "KeycapLabel", TEXT_DIM)


# --------------------------------------------------------------------------
# Buttons
# --------------------------------------------------------------------------

static func _style_buttons(t: Theme) -> void:
	t.set_font_size("font_size", "Button", 15)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", MINT)
	t.set_color("font_focus_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", TEXT_FAINT)
	t.set_stylebox("normal", "Button", _box(PANEL_2, 8, LINE, 1, 12, 7))
	t.set_stylebox("hover", "Button", _box(PANEL_3, 8, Color("#33415f"), 1, 12, 7))
	t.set_stylebox("pressed", "Button", _box(PANEL_3, 8, MINT, 1, 12, 7))
	t.set_stylebox("focus", "Button", _focus_box(CYAN))
	t.set_stylebox("disabled", "Button", _box(PANEL, 8, LINE_SOFT, 1, 12, 7))

	# Primary call to action -------------------------------------------------
	t.set_type_variation("PrimaryButton", "Button")
	t.set_stylebox("normal", "PrimaryButton", _box(MINT, 8, MINT, 1, 16, 7))
	t.set_stylebox("hover", "PrimaryButton", _box(MINT.lightened(0.14), 8, MINT.lightened(0.14), 1, 16, 7))
	t.set_stylebox("pressed", "PrimaryButton", _box(MINT.darkened(0.18), 8, MINT.darkened(0.18), 1, 16, 7))
	t.set_stylebox("focus", "PrimaryButton", _focus_box(Color.WHITE))
	t.set_color("font_color", "PrimaryButton", INK)
	t.set_color("font_hover_color", "PrimaryButton", INK)
	t.set_color("font_pressed_color", "PrimaryButton", INK)
	t.set_color("font_focus_color", "PrimaryButton", INK)

	# Left rail ----------------------------------------------------------------
	t.set_type_variation("RailButton", "Button")
	t.set_stylebox("normal", "RailButton", _box(Color(0, 0, 0, 0), 8, Color(0, 0, 0, 0), 0, 12, 8))
	t.set_stylebox("hover", "RailButton", _box(PANEL_2, 8, LINE_SOFT, 1, 12, 8))
	t.set_stylebox("pressed", "RailButton", _box(PANEL_2, 8, Color(MINT, 0.8), 1, 12, 8))
	t.set_stylebox("focus", "RailButton", _focus_box(CYAN))
	t.set_color("font_color", "RailButton", TEXT_DIM)
	t.set_color("font_hover_color", "RailButton", TEXT)
	t.set_color("font_pressed_color", "RailButton", TEXT)
	t.set_font_size("font_size", "RailButton", 16)

	# Segmented mode switch ------------------------------------------------------
	t.set_type_variation("ModeButton", "Button")
	t.set_stylebox("normal", "ModeButton", _box(Color(0, 0, 0, 0), 5, Color(0, 0, 0, 0), 0, 12, 4))
	t.set_stylebox("hover", "ModeButton", _box(PANEL_2, 5, Color(0, 0, 0, 0), 0, 12, 4))
	t.set_stylebox("pressed", "ModeButton", _box(PANEL_3, 5, Color(MINT, 0.55), 1, 12, 4))
	t.set_stylebox("focus", "ModeButton", _focus_box(CYAN))
	t.set_color("font_color", "ModeButton", TEXT_DIM)
	t.set_color("font_hover_color", "ModeButton", TEXT)
	t.set_color("font_pressed_color", "ModeButton", MINT)
	t.set_font_size("font_size", "ModeButton", 13)

	# Handheld bottom tabs ---------------------------------------------------------
	t.set_type_variation("TabButton", "Button")
	t.set_stylebox("normal", "TabButton", _box(Color(0, 0, 0, 0), 6, Color(0, 0, 0, 0), 0, 10, 8))
	t.set_stylebox("hover", "TabButton", _box(PANEL_2, 6, Color(0, 0, 0, 0), 0, 10, 8))
	t.set_stylebox("pressed", "TabButton", _box(PANEL_2, 6, Color(MINT, 0.75), 1, 10, 8))
	t.set_stylebox("focus", "TabButton", _focus_box(CYAN))
	t.set_color("font_color", "TabButton", TEXT_DIM)
	t.set_color("font_pressed_color", "TabButton", TEXT)
	t.set_font_size("font_size", "TabButton", 15)

	# Tiny icon/text button -----------------------------------------------------------
	t.set_type_variation("GhostButton", "Button")
	t.set_stylebox("normal", "GhostButton", _box(Color(0, 0, 0, 0), 6, Color(0, 0, 0, 0), 0, 12, 5))
	t.set_stylebox("hover", "GhostButton", _box(PANEL_2, 6, LINE_SOFT, 1, 12, 5))
	t.set_stylebox("pressed", "GhostButton", _box(PANEL_3, 6, MINT, 1, 12, 5))
	t.set_stylebox("focus", "GhostButton", _focus_box(CYAN))
	t.set_color("font_color", "GhostButton", TEXT_DIM)
	t.set_color("font_pressed_color", "GhostButton", MINT)
	t.set_font_size("font_size", "GhostButton", 13)

	# Command palette rows -------------------------------------------------------
	t.set_type_variation("PaletteRow", "Button")
	t.set_stylebox("normal", "PaletteRow", _box(Color(0, 0, 0, 0), 8, Color(0, 0, 0, 0), 0, 12, 6))
	t.set_stylebox("hover", "PaletteRow", _box(PANEL_2, 8, LINE_SOFT, 1, 12, 6))
	t.set_stylebox("pressed", "PaletteRow", _box(PANEL_3, 8, MINT, 1, 12, 6))
	t.set_stylebox("focus", "PaletteRow", _box(PANEL_3, 8, Color.WHITE, 3, 12, 6))
	t.set_color("font_color", "PaletteRow", TEXT)
	t.set_color("font_hover_color", "PaletteRow", TEXT)
	t.set_color("font_focus_color", "PaletteRow", TEXT)
	t.set_font_size("font_size", "PaletteRow", 15)

	# Workspace list rows (tool scaffold) ----------------------------------------
	t.set_type_variation("ListItem", "Button")
	t.set_stylebox("normal", "ListItem", _box(Color(0, 0, 0, 0), 6, Color(0, 0, 0, 0), 0, 12, 5))
	t.set_stylebox("hover", "ListItem", _box(PANEL_2, 6, LINE_SOFT, 1, 12, 5))
	t.set_stylebox("pressed", "ListItem", _box(PANEL_2, 6, MINT, 1, 12, 5))
	t.set_stylebox("focus", "ListItem", _box(Color(MINT, 0.10), 6, Color.WHITE, 3, 12, 5))
	t.set_color("font_color", "ListItem", TEXT)
	t.set_font_size("font_size", "ListItem", 15)


# --------------------------------------------------------------------------
# Panels
# --------------------------------------------------------------------------

static func _style_panels(t: Theme) -> void:
	t.set_stylebox("panel", "PanelContainer", _box(PANEL, 10, LINE, 1, 14, 12))

	t.set_type_variation("Toolbar", "PanelContainer")
	var toolbar := _box(BG, 0, LINE, 1, 14, 6)
	toolbar.border_width_top = 0
	toolbar.border_width_left = 0
	toolbar.border_width_right = 0
	t.set_stylebox("panel", "Toolbar", toolbar)

	t.set_type_variation("RailPanel", "PanelContainer")
	var rail := _box(BG_DEEP, 0, LINE_SOFT, 1, 12, 10)
	rail.border_width_top = 0
	rail.border_width_bottom = 0
	rail.border_width_left = 0
	t.set_stylebox("panel", "RailPanel", rail)

	# Right-hand utility column (project overview, quick actions, help).
	t.set_type_variation("ContextPanel", "PanelContainer")
	var context := _box(BG_DEEP, 0, LINE_SOFT, 1, 12, 10)
	context.border_width_top = 0
	context.border_width_bottom = 0
	context.border_width_right = 0
	t.set_stylebox("panel", "ContextPanel", context)

	# Bounded hero region that hosts the active tool view.
	t.set_type_variation("Workspace", "PanelContainer")
	var workspace := _box(BG_DEEP, 10, LINE, 1, 0, 0)
	t.set_stylebox("panel", "Workspace", workspace)

	t.set_type_variation("BottomTabs", "PanelContainer")
	var tabs := _box(BG, 0, LINE, 1, 8, 4)
	tabs.border_width_top = 0
	tabs.border_width_left = 0
	tabs.border_width_right = 0
	t.set_stylebox("panel", "BottomTabs", tabs)

	t.set_type_variation("StatusBar", "PanelContainer")
	var status := _box(BG_DEEP, 0, LINE_SOFT, 1, 12, 2)
	status.border_width_bottom = 0
	status.border_width_left = 0
	status.border_width_right = 0
	t.set_stylebox("panel", "StatusBar", status)

	t.set_type_variation("Card", "PanelContainer")
	var card := _box(PANEL, 12, LINE, 1, 16, 14)
	card.shadow_color = Color(0, 0, 0, 0.35)
	card.shadow_size = 10
	t.set_stylebox("panel", "Card", card)

	t.set_type_variation("Raised", "PanelContainer")
	t.set_stylebox("panel", "Raised", _box(PANEL_2, 8, LINE, 1, 14, 10))

	t.set_type_variation("Toast", "PanelContainer")
	var toast := _box(PANEL_3, 8, LINE, 1, 12, 8)
	toast.shadow_color = Color(0, 0, 0, 0.45)
	toast.shadow_size = 8
	t.set_stylebox("panel", "Toast", toast)

	t.set_type_variation("Segmented", "PanelContainer")
	t.set_stylebox("panel", "Segmented", _box(BG_DEEP, 6, LINE, 1, 4, 4))

	t.set_type_variation("Logo", "PanelContainer")
	t.set_stylebox("panel", "Logo", _box(MINT, 6, Color(0, 0, 0, 0), 0, 0, 0))

	t.set_type_variation("Chip", "PanelContainer")
	t.set_stylebox("panel", "Chip", _box(PANEL_2, 6, LINE, 1, 8, 2))

	# Small keyboard/controller keycap, e.g. "A", "F10", "L/R".
	t.set_type_variation("Keycap", "PanelContainer")
	t.set_stylebox("panel", "Keycap", _box(PANEL_3, 4, LINE, 1, 8, 2))

	# Command palette surface ---------------------------------------------------
	t.set_type_variation("PalettePanel", "PanelContainer")
	var palette := _box(PANEL, 12, LINE, 1, 0, 0)
	palette.shadow_color = Color(0, 0, 0, 0.55)
	palette.shadow_size = 18
	t.set_stylebox("panel", "PalettePanel", palette)


# --------------------------------------------------------------------------
# Inputs
# --------------------------------------------------------------------------

static func _style_inputs(t: Theme) -> void:
	var mono := mono_font()

	t.set_stylebox("normal", "LineEdit", _box(BG_DEEP, 6, LINE, 1, 12, 6))
	t.set_stylebox("focus", "LineEdit", _box(Color(0, 0, 0, 0), 6, Color.WHITE, 2, 12, 6))
	t.set_stylebox("read_only", "LineEdit", _box(PANEL, 6, LINE_SOFT, 1, 12, 6))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", TEXT_FAINT)
	t.set_color("caret_color", "LineEdit", MINT)
	t.set_color("selection_color", "LineEdit", Color(MINT, 0.25))
	t.set_font_size("font_size", "LineEdit", 15)

	t.set_stylebox("normal", "CodeEdit", _box(BG_DEEP, 8, LINE, 1, 12, 8))
	t.set_stylebox("focus", "CodeEdit", _box(BG_DEEP, 8, CYAN, 2, 12, 8))
	t.set_stylebox("read_only", "CodeEdit", _box(PANEL, 8, LINE_SOFT, 1, 12, 8))
	if mono != null:
		t.set_font("font", "CodeEdit", mono)
	t.set_font_size("font_size", "CodeEdit", 16)
	t.set_color("font_color", "CodeEdit", TEXT)
	t.set_color("caret_color", "CodeEdit", MINT)
	t.set_color("line_number_color", "CodeEdit", TEXT_FAINT)
	t.set_color("selection_color", "CodeEdit", Color(MINT, 0.22))
	t.set_color("current_line_color", "CodeEdit", Color(1, 1, 1, 0.035))
	t.set_color("word_highlighted_color", "CodeEdit", Color(CYAN, 0.12))
	t.set_constant("line_spacing", "CodeEdit", 4)

	t.set_stylebox("panel", "PopupMenu", _box(PANEL_2, 8, LINE, 1, 6, 6))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", INK)
	t.set_stylebox("hover", "PopupMenu", _box(MINT, 4, Color(0, 0, 0, 0), 0, 6, 3))
	t.set_font_size("font_size", "PopupMenu", 14)


# --------------------------------------------------------------------------
# Misc
# --------------------------------------------------------------------------

static func _style_misc(t: Theme) -> void:
	var sep := StyleBoxLine.new()
	sep.color = LINE
	sep.thickness = 1
	t.set_stylebox("separator", "HSeparator", sep)
	var vsep := StyleBoxLine.new()
	vsep.color = LINE
	vsep.thickness = 1
	vsep.vertical = true
	t.set_stylebox("separator", "VSeparator", vsep)

	t.set_stylebox("scroll", "VScrollBar", _box(Color(0, 0, 0, 0), 4, Color(0, 0, 0, 0), 0, 0, 0))
	t.set_stylebox("grabber", "VScrollBar", _box(PANEL_3, 4, Color(0, 0, 0, 0), 0, 0, 0))
	t.set_stylebox("grabber_highlight", "VScrollBar", _box(Color("#33415f"), 4, Color(0, 0, 0, 0), 0, 0, 0))
	t.set_stylebox("grabber_pressed", "VScrollBar", _box(MINT, 4, Color(0, 0, 0, 0), 0, 0, 0))

	t.set_stylebox("panel", "TooltipPanel", _box(PANEL_3, 6, LINE, 1, 8, 4))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 13)

	t.set_stylebox("background", "ProgressBar", _box(PANEL_2, 6, Color(0, 0, 0, 0), 0, 0, 0))
	t.set_stylebox("fill", "ProgressBar", _box(MINT, 6, Color(0, 0, 0, 0), 0, 0, 0))
	t.set_color("font_color", "ProgressBar", INK)
	t.set_font_size("font_size", "ProgressBar", 12)

	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_stylebox("normal", "RichTextLabel", _box(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0, 0))
