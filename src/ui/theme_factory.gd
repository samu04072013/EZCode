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
const TEXT_DIM := Color("#aab4cc")
const TEXT_FAINT := Color("#8b96b3")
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
	# Couch-first base size: ~2.6% of 720p height survives TV distance.
	t.default_font_size = 28
	_style_labels(t)
	_style_buttons(t)
	_style_panels(t)
	_style_inputs(t)
	_style_misc(t)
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
## focused element is obvious from across the room on a TV.
static func _focus_box(color: Color) -> StyleBoxFlat:
	var s := _box(Color(0, 0, 0, 0), 12, Color.WHITE, 5, 0, 0)
	s.expand_margin_left = 2
	s.expand_margin_right = 2
	s.expand_margin_top = 2
	s.expand_margin_bottom = 2
	s.shadow_color = Color(color, 0.35)
	s.shadow_size = 10
	return s


# --------------------------------------------------------------------------
# Labels
# --------------------------------------------------------------------------

static func _style_labels(t: Theme) -> void:
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))

	var mono := mono_font()

	t.set_type_variation("Brand", "Label")
	t.set_font_size("font_size", "Brand", 40)

	t.set_type_variation("Title", "Label")
	t.set_font_size("font_size", "Title", 34)

	t.set_type_variation("H1", "Label")
	t.set_font_size("font_size", "H1", 46)

	t.set_type_variation("H2", "Label")
	t.set_font_size("font_size", "H2", 36)

	t.set_type_variation("Dim", "Label")
	t.set_font_size("font_size", "Dim", 24)
	t.set_color("font_color", "Dim", TEXT_DIM)

	t.set_type_variation("Faint", "Label")
	t.set_font_size("font_size", "Faint", 22)
	t.set_color("font_color", "Faint", TEXT_FAINT)

	t.set_type_variation("Badge", "Label")
	t.set_font_size("font_size", "Badge", 19)
	t.set_color("font_color", "Badge", TEXT_DIM)

	t.set_type_variation("Accent", "Label")
	t.set_font_size("font_size", "Accent", 28)
	t.set_color("font_color", "Accent", MINT)

	t.set_type_variation("Mono", "Label")
	if mono != null:
		t.set_font("font", "Mono", mono)
	t.set_font_size("font_size", "Mono", 26)

	t.set_type_variation("MonoSmall", "Label")
	if mono != null:
		t.set_font("font", "MonoSmall", mono)
	t.set_font_size("font_size", "MonoSmall", 21)
	t.set_color("font_color", "MonoSmall", TEXT_DIM)

	# All-caps group heading used by rails, palettes and tool sidebars.
	t.set_type_variation("SectionLabel", "Label")
	t.set_font_size("font_size", "SectionLabel", 19)
	t.set_color("font_color", "SectionLabel", TEXT_FAINT)

	# Text drawn on a keycap chip (A / B / F10 / L/R ...).
	t.set_type_variation("KeycapLabel", "Label")
	if mono != null:
		t.set_font("font", "KeycapLabel", mono)
	t.set_font_size("font_size", "KeycapLabel", 18)
	t.set_color("font_color", "KeycapLabel", TEXT_DIM)


# --------------------------------------------------------------------------
# Buttons
# --------------------------------------------------------------------------

static func _style_buttons(t: Theme) -> void:
	t.set_font_size("font_size", "Button", 27)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", MINT)
	t.set_color("font_focus_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", TEXT_FAINT)
	t.set_stylebox("normal", "Button", _box(PANEL_2, 10, LINE, 1, 18, 12))
	t.set_stylebox("hover", "Button", _box(PANEL_3, 10, Color("#33415f"), 1, 18, 12))
	t.set_stylebox("pressed", "Button", _box(PANEL_3, 10, MINT, 1, 18, 12))
	t.set_stylebox("focus", "Button", _focus_box(CYAN))
	t.set_stylebox("disabled", "Button", _box(PANEL, 10, LINE_SOFT, 1, 18, 12))

	# Primary call to action -------------------------------------------------
	t.set_type_variation("PrimaryButton", "Button")
	t.set_stylebox("normal", "PrimaryButton", _box(MINT, 10, MINT, 1, 24, 12))
	t.set_stylebox("hover", "PrimaryButton", _box(MINT.lightened(0.14), 10, MINT.lightened(0.14), 1, 24, 12))
	t.set_stylebox("pressed", "PrimaryButton", _box(MINT.darkened(0.18), 10, MINT.darkened(0.18), 1, 24, 12))
	t.set_stylebox("focus", "PrimaryButton", _focus_box(Color.WHITE))
	t.set_color("font_color", "PrimaryButton", INK)
	t.set_color("font_hover_color", "PrimaryButton", INK)
	t.set_color("font_pressed_color", "PrimaryButton", INK)
	t.set_color("font_focus_color", "PrimaryButton", INK)

	# Left rail ----------------------------------------------------------------
	t.set_type_variation("RailButton", "Button")
	t.set_stylebox("normal", "RailButton", _box(Color(0, 0, 0, 0), 10, Color(0, 0, 0, 0), 0, 14, 10))
	t.set_stylebox("hover", "RailButton", _box(PANEL_2, 10, LINE_SOFT, 1, 14, 10))
	t.set_stylebox("pressed", "RailButton", _box(PANEL_2, 10, Color(MINT, 0.8), 1, 14, 10))
	t.set_stylebox("focus", "RailButton", _focus_box(CYAN))
	t.set_color("font_color", "RailButton", TEXT_DIM)
	t.set_color("font_hover_color", "RailButton", TEXT)
	t.set_color("font_pressed_color", "RailButton", TEXT)
	t.set_font_size("font_size", "RailButton", 28)

	# Segmented mode switch ------------------------------------------------------
	t.set_type_variation("ModeButton", "Button")
	t.set_stylebox("normal", "ModeButton", _box(Color(0, 0, 0, 0), 7, Color(0, 0, 0, 0), 0, 16, 8))
	t.set_stylebox("hover", "ModeButton", _box(PANEL_2, 7, Color(0, 0, 0, 0), 0, 16, 8))
	t.set_stylebox("pressed", "ModeButton", _box(PANEL_3, 7, Color(MINT, 0.55), 1, 16, 8))
	t.set_stylebox("focus", "ModeButton", _focus_box(CYAN))
	t.set_color("font_color", "ModeButton", TEXT_DIM)
	t.set_color("font_hover_color", "ModeButton", TEXT)
	t.set_color("font_pressed_color", "ModeButton", MINT)
	t.set_font_size("font_size", "ModeButton", 22)

	# Handheld bottom tabs ---------------------------------------------------------
	t.set_type_variation("TabButton", "Button")
	t.set_stylebox("normal", "TabButton", _box(Color(0, 0, 0, 0), 8, Color(0, 0, 0, 0), 0, 12, 12))
	t.set_stylebox("hover", "TabButton", _box(PANEL_2, 8, Color(0, 0, 0, 0), 0, 12, 12))
	t.set_stylebox("pressed", "TabButton", _box(PANEL_2, 8, Color(MINT, 0.75), 1, 12, 12))
	t.set_stylebox("focus", "TabButton", _focus_box(CYAN))
	t.set_color("font_color", "TabButton", TEXT_DIM)
	t.set_color("font_pressed_color", "TabButton", TEXT)
	t.set_font_size("font_size", "TabButton", 26)

	# Tiny icon/text button -----------------------------------------------------------
	t.set_type_variation("GhostButton", "Button")
	t.set_stylebox("normal", "GhostButton", _box(Color(0, 0, 0, 0), 8, Color(0, 0, 0, 0), 0, 14, 8))
	t.set_stylebox("hover", "GhostButton", _box(PANEL_2, 8, LINE_SOFT, 1, 14, 8))
	t.set_stylebox("pressed", "GhostButton", _box(PANEL_3, 8, MINT, 1, 14, 8))
	t.set_stylebox("focus", "GhostButton", _focus_box(CYAN))
	t.set_color("font_color", "GhostButton", TEXT_DIM)
	t.set_color("font_pressed_color", "GhostButton", MINT)
	t.set_font_size("font_size", "GhostButton", 22)

	# Command palette rows -------------------------------------------------------
	t.set_type_variation("PaletteRow", "Button")
	t.set_stylebox("normal", "PaletteRow", _box(Color(0, 0, 0, 0), 10, Color(0, 0, 0, 0), 0, 16, 10))
	t.set_stylebox("hover", "PaletteRow", _box(PANEL_2, 10, LINE_SOFT, 1, 16, 10))
	t.set_stylebox("pressed", "PaletteRow", _box(PANEL_3, 10, MINT, 1, 16, 10))
	t.set_stylebox("focus", "PaletteRow", _box(PANEL_3, 10, Color.WHITE, 4, 16, 10))
	t.set_color("font_color", "PaletteRow", TEXT)
	t.set_color("font_hover_color", "PaletteRow", TEXT)
	t.set_color("font_focus_color", "PaletteRow", TEXT)
	t.set_font_size("font_size", "PaletteRow", 25)

	# Workspace list rows (tool scaffold) ----------------------------------------
	t.set_type_variation("ListItem", "Button")
	t.set_stylebox("normal", "ListItem", _box(Color(0, 0, 0, 0), 8, Color(0, 0, 0, 0), 0, 14, 8))
	t.set_stylebox("hover", "ListItem", _box(PANEL_2, 8, LINE_SOFT, 1, 14, 8))
	t.set_stylebox("pressed", "ListItem", _box(PANEL_2, 8, MINT, 1, 14, 8))
	t.set_stylebox("focus", "ListItem", _box(Color(MINT, 0.10), 8, Color.WHITE, 4, 14, 8))
	t.set_color("font_color", "ListItem", TEXT)
	t.set_font_size("font_size", "ListItem", 25)


# --------------------------------------------------------------------------
# Panels
# --------------------------------------------------------------------------

static func _style_panels(t: Theme) -> void:
	t.set_stylebox("panel", "PanelContainer", _box(PANEL, 14, LINE, 1, 16, 14))

	t.set_type_variation("Toolbar", "PanelContainer")
	var toolbar := _box(BG, 0, LINE, 1, 18, 10)
	toolbar.border_width_top = 0
	toolbar.border_width_left = 0
	toolbar.border_width_right = 0
	t.set_stylebox("panel", "Toolbar", toolbar)

	t.set_type_variation("RailPanel", "PanelContainer")
	var rail := _box(BG_DEEP, 0, LINE_SOFT, 1, 14, 14)
	rail.border_width_top = 0
	rail.border_width_bottom = 0
	rail.border_width_left = 0
	t.set_stylebox("panel", "RailPanel", rail)

	# Right-hand utility column (project overview, quick actions, help).
	t.set_type_variation("ContextPanel", "PanelContainer")
	var context := _box(BG_DEEP, 0, LINE_SOFT, 1, 16, 14)
	context.border_width_top = 0
	context.border_width_bottom = 0
	context.border_width_right = 0
	t.set_stylebox("panel", "ContextPanel", context)

	# Bounded hero region that hosts the active tool view.
	t.set_type_variation("Workspace", "PanelContainer")
	var workspace := _box(BG_DEEP, 16, LINE, 1, 0, 0)
	t.set_stylebox("panel", "Workspace", workspace)

	t.set_type_variation("BottomTabs", "PanelContainer")
	var tabs := _box(BG, 0, LINE, 1, 10, 6)
	tabs.border_width_top = 0
	tabs.border_width_left = 0
	tabs.border_width_right = 0
	t.set_stylebox("panel", "BottomTabs", tabs)

	t.set_type_variation("StatusBar", "PanelContainer")
	var status := _box(BG_DEEP, 0, LINE_SOFT, 1, 16, 3)
	status.border_width_bottom = 0
	status.border_width_left = 0
	status.border_width_right = 0
	t.set_stylebox("panel", "StatusBar", status)

	t.set_type_variation("Card", "PanelContainer")
	var card := _box(PANEL, 16, LINE, 1, 24, 22)
	card.shadow_color = Color(0, 0, 0, 0.35)
	card.shadow_size = 16
	t.set_stylebox("panel", "Card", card)

	t.set_type_variation("Raised", "PanelContainer")
	t.set_stylebox("panel", "Raised", _box(PANEL_2, 12, LINE, 1, 20, 16))

	t.set_type_variation("Toast", "PanelContainer")
	var toast := _box(PANEL_3, 12, LINE, 1, 18, 10)
	toast.shadow_color = Color(0, 0, 0, 0.45)
	toast.shadow_size = 12
	t.set_stylebox("panel", "Toast", toast)

	t.set_type_variation("Segmented", "PanelContainer")
	t.set_stylebox("panel", "Segmented", _box(BG_DEEP, 10, LINE, 1, 6, 6))

	t.set_type_variation("Logo", "PanelContainer")
	t.set_stylebox("panel", "Logo", _box(MINT, 9, Color(0, 0, 0, 0), 0, 0, 0))

	t.set_type_variation("Chip", "PanelContainer")
	t.set_stylebox("panel", "Chip", _box(PANEL_2, 8, LINE, 1, 12, 4))

	# Small keyboard/controller keycap, e.g. "A", "F10", "L/R".
	t.set_type_variation("Keycap", "PanelContainer")
	t.set_stylebox("panel", "Keycap", _box(PANEL_3, 6, LINE, 1, 10, 3))

	# Command palette surface ---------------------------------------------------
	t.set_type_variation("PalettePanel", "PanelContainer")
	var palette := _box(PANEL, 18, LINE, 1, 0, 0)
	palette.shadow_color = Color(0, 0, 0, 0.55)
	palette.shadow_size = 28
	t.set_stylebox("panel", "PalettePanel", palette)


# --------------------------------------------------------------------------
# Inputs
# --------------------------------------------------------------------------

static func _style_inputs(t: Theme) -> void:
	var mono := mono_font()

	t.set_stylebox("normal", "LineEdit", _box(BG_DEEP, 8, LINE, 1, 16, 10))
	t.set_stylebox("focus", "LineEdit", _box(Color(0, 0, 0, 0), 8, Color.WHITE, 3, 16, 10))
	t.set_stylebox("read_only", "LineEdit", _box(PANEL, 8, LINE_SOFT, 1, 16, 10))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", TEXT_FAINT)
	t.set_color("caret_color", "LineEdit", MINT)
	t.set_color("selection_color", "LineEdit", Color(MINT, 0.25))
	t.set_font_size("font_size", "LineEdit", 26)

	t.set_stylebox("normal", "CodeEdit", _box(BG_DEEP, 10, LINE, 1, 16, 12))
	t.set_stylebox("focus", "CodeEdit", _box(BG_DEEP, 10, CYAN, 3, 16, 12))
	t.set_stylebox("read_only", "CodeEdit", _box(PANEL, 10, LINE_SOFT, 1, 16, 12))
	if mono != null:
		t.set_font("font", "CodeEdit", mono)
	t.set_font_size("font_size", "CodeEdit", 27)
	t.set_color("font_color", "CodeEdit", TEXT)
	t.set_color("caret_color", "CodeEdit", MINT)
	t.set_color("line_number_color", "CodeEdit", TEXT_FAINT)
	t.set_color("selection_color", "CodeEdit", Color(MINT, 0.22))
	t.set_color("current_line_color", "CodeEdit", Color(1, 1, 1, 0.035))
	t.set_color("word_highlighted_color", "CodeEdit", Color(CYAN, 0.12))
	t.set_constant("line_spacing", "CodeEdit", 10)

	t.set_stylebox("panel", "PopupMenu", _box(PANEL_2, 10, LINE, 1, 8, 8))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", INK)
	t.set_stylebox("hover", "PopupMenu", _box(MINT, 6, Color(0, 0, 0, 0), 0, 8, 4))
	t.set_font_size("font_size", "PopupMenu", 24)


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

	t.set_stylebox("panel", "TooltipPanel", _box(PANEL_3, 8, LINE, 1, 10, 6))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 22)

	t.set_stylebox("background", "ProgressBar", _box(PANEL_2, 6, Color(0, 0, 0, 0), 0, 0, 0))
	t.set_stylebox("fill", "ProgressBar", _box(MINT, 6, Color(0, 0, 0, 0), 0, 0, 0))
	t.set_color("font_color", "ProgressBar", INK)
	t.set_font_size("font_size", "ProgressBar", 20)

	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_stylebox("normal", "RichTextLabel", _box(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0, 0))
