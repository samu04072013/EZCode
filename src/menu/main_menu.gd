extends Control
## EZCode main menu - the front door of the console.
##
## Left: the wordmark and a vertical list of large feature entries (controller
## focus ring, keyboard arrows, mouse click/hover). Right: a rotating hero card
## that previews the online features with honest capability notes. Settings and
## quit confirmations are in-place modal overlays, closed with B / Esc.
##
## Every scene transition goes through MenuContext so this screen still builds
## and navigates in headless tests (no tree -> no scene change).

const UIKit := preload("res://src/ui/ui_kit.gd")
const ThemeFactoryScript := preload("res://src/ui/theme_factory.gd")
const UISettingsScript := preload("res://src/ui/ui_settings.gd")
const MenuContext := preload("res://src/menu/menu_context.gd")
const MenuIconScript := preload("res://src/menu/menu_icon.gd")
const HeroArtScript := preload("res://src/menu/hero_art.gd")
const BackdropScript := preload("res://src/menu/menu_backdrop.gd")
const LobbyScript := preload("res://src/menu/lobby.gd")

const EDITOR_SCENE := "res://scenes/editor_shell.tscn"
const LOBBY_SCENE := "res://src/menu/lobby_view.tscn"
const LEVELS_SCENE := "res://src/online/levels_view.tscn"

const HERO_INTERVAL := 7.0
const HERO_HOLD := 14.0

## The feature list, in navigation order. `id` is the action, `icon` maps to
## menu_icon.gd, `accent` tints the icon and selection bar.
const FEATURES: Array[Dictionary] = [
	{"id": "create", "title": "CREATE", "desc": "Jump into the editor - code, sprites, sound, logic",
		"icon": "create", "accent": ThemeFactory.MINT},
	{"id": "play", "title": "ONLINE PLAY", "desc": "Host or join a LAN lobby and play with friends",
		"icon": "play", "accent": ThemeFactory.CYAN},
	{"id": "coop", "title": "LOCAL CO-OP", "desc": "Same system, up to 4 controllers",
		"icon": "coop", "accent": ThemeFactory.VIOLET},
	{"id": "levels", "title": "ONLINE LEVELS", "desc": "Browse and share levels from self-hosted servers",
		"icon": "levels", "accent": ThemeFactory.AMBER},
	{"id": "settings", "title": "SETTINGS", "desc": "UI scale, connected devices and input",
		"icon": "settings", "accent": ThemeFactory.TEXT_DIM},
	{"id": "quit", "title": "QUIT", "desc": "Close EZCode",
		"icon": "quit", "accent": ThemeFactory.PINK},
]

## Trailer-style hero rotation for the online features.
const HERO_FEATURES: Array[Dictionary] = [
	{"id": "play", "title": "ONLINE PLAY", "accent": ThemeFactory.CYAN,
		"body": "Host a LAN lobby from this console or join a friend by IP. Roster, ready flags and player colours stay in sync.",
		"chips": ["LAN", "UDP 25777"],
		"note": "Local network only - no internet matchmaking yet."},
	{"id": "coop", "title": "LOCAL CO-OP", "accent": ThemeFactory.VIOLET,
		"body": "One system, up to four controllers. Open a game and play together on the same screen or in splitscreen.",
		"chips": ["LOCAL", "1-4 PADS"],
		"note": "No network needed: connect controllers, then open Preview > Samples."},
	{"id": "levels", "title": "ONLINE LEVELS", "accent": ThemeFactory.AMBER,
		"body": "Browse shared levels from the community. Until the online service is live, the catalog stays offline.",
		"chips": ["SELF-HOSTED"],
		"note": "No central server - self-hosted servers over the network."},
]

var settings
var selected_index := 0
var last_action := ""
var last_toast := ""

var _base_theme: Theme
var _built := false

var _feature_buttons: Array[Button] = []
var _feature_bars: Array[ColorRect] = []
var _feature_chevrons: Array[Label] = []
var _feature_titles: Array[Label] = []
var _feature_icons: Array[Control] = []

var _hero_art
var _hero_title: Label
var _hero_body: Label
var _hero_note: Label
var _hero_chips: HBoxContainer
var _hero_dot_row: HBoxContainer
var _hero_dots: Array[PanelContainer] = []
var _hero_index := 0
var _hero_hold := HERO_HOLD

var _settings_panel: Control
var _settings_open := false
var _scale_buttons := {}
var _device_values := {}
var _input_mode_buttons := {}
var _quit_panel: Control
var _quit_open := false
var _done_button: Button
var _mode_chip_label: Label


# --------------------------------------------------------------------------
# Lifecycle
# --------------------------------------------------------------------------

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_ensure_state()
	theme = ThemeFactoryScript.scaled(_base_theme, settings.scale)
	_build()
	_refresh_mode_chip()
	_refresh_scale_buttons()
	_refresh_devices()
	_refresh_input_modes()
	_apply_extra_flags()
	if is_inside_tree() and not _feature_buttons.is_empty():
		_feature_buttons[selected_index].grab_focus()
	set_process(true)


func _process(delta: float) -> void:
	if not _built or _settings_open or _quit_open or not is_inside_tree():
		return
	_hero_hold -= delta
	if _hero_hold <= 0.0:
		_hero_hold = HERO_INTERVAL
		_set_hero((_hero_index + 1) % HERO_FEATURES.size())


func _unhandled_input(event: InputEvent) -> void:
	if _settings_open:
		if event.is_action_pressed("ui_cancel"):
			_close_settings()
			if is_inside_tree():
				get_viewport().set_input_as_handled()
		return
	if _quit_open:
		if event.is_action_pressed("ui_cancel"):
			_close_quit()
			if is_inside_tree():
				get_viewport().set_input_as_handled()
		return
	# Root screen: B / Esc has nothing to back out of; the QUIT row confirms.


func _ensure_state() -> void:
	if settings == null:
		settings = UISettingsScript.new()
		settings.load()
	if _base_theme == null:
		_base_theme = MenuContext.shared_theme(self)
	if settings != null and not settings.devices_changed.is_connected(_on_devices_changed):
		settings.devices_changed.connect(_on_devices_changed)


## TV / handheld label from App when mounted, else the 720p TV default.
func _refresh_mode_chip() -> void:
	if _mode_chip_label == null:
		return
	var mode := "tv"
	if is_inside_tree():
		var tree := get_tree()
		if tree.root.has_node("App"):
			mode = String(tree.root.get_node("App").mode)
	_mode_chip_label.text = "HANDHELD" if mode == "handheld" else "TV MODE"


func _apply_extra_flags() -> void:
	var extra := MenuContext.extra(self)
	if extra == "":
		return
	if extra.begins_with("hero:"):
		_set_hero_by_id(extra.trim_prefix("hero:"))
	elif extra == "settings":
		_open_settings()


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _build() -> void:
	if _built:
		return
	_built = true
	_ensure_state()

	var backdrop = BackdropScript.new()
	backdrop.name = "Backdrop"
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.set_accent(ThemeFactory.MINT)
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 30)
	margin.add_theme_constant_override("margin_right", 30)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	column.add_child(_build_topbar())

	var content := HBoxContainer.new()
	content.name = "Content"
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 24)
	column.add_child(content)

	content.add_child(_build_left_column())
	content.add_child(_build_hero())

	column.add_child(_build_footer())

	_build_settings_overlay()
	_build_quit_overlay()
	_set_hero(0)
	_refresh_feature_selection()


func _build_topbar() -> Control:
	var bar := HBoxContainer.new()
	bar.name = "TopBar"
	bar.custom_minimum_size = Vector2(0, 28)
	bar.add_theme_constant_override("separation", 8)

	var dot := UIKit.accent_dot(ThemeFactory.MINT, 7)
	bar.add_child(dot)
	var crumb := Label.new()
	crumb.name = "Breadcrumb"
	crumb.text = "EZCODE // MAIN MENU"
	crumb.theme_type_variation = "MonoSmall"
	bar.add_child(crumb)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	var mode_chip := UIKit.chip("TV MODE", ThemeFactory.CYAN)
	_mode_chip_label = mode_chip.find_child("ChipLabel", true, false) as Label
	bar.add_child(mode_chip)
	bar.add_child(UIKit.chip("LAN", ThemeFactory.MINT))
	bar.add_child(UIKit.chip("v1.0 BETA", ThemeFactory.TEXT_FAINT))
	return bar


func _build_left_column() -> Control:
	var left := VBoxContainer.new()
	left.name = "LeftColumn"
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 10)

	# Wordmark + tagline.
	var brand := HBoxContainer.new()
	brand.name = "Brand"
	brand.add_theme_constant_override("separation", 12)
	left.add_child(brand)

	var mark := PanelContainer.new()
	mark.name = "BrandMark"
	mark.custom_minimum_size = Vector2(52, 52)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var mark_box := StyleBoxFlat.new()
	mark_box.bg_color = ThemeFactory.MINT
	mark_box.set_corner_radius_all(10)
	mark.add_theme_stylebox_override("panel", mark_box)
	var mark_label := Label.new()
	mark_label.text = "EZ"
	mark_label.theme_type_variation = "Mono"
	mark_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mark_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mark_label.add_theme_color_override("font_color", ThemeFactory.INK)
	mark_label.add_theme_font_size_override("font_size", 20)
	mark.add_child(mark_label)
	brand.add_child(mark)

	var brand_text := VBoxContainer.new()
	brand_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand_text.add_theme_constant_override("separation", 0)
	brand.add_child(brand_text)

	var word := HBoxContainer.new()
	word.name = "Wordmark"
	word.add_theme_constant_override("separation", 2)
	brand_text.add_child(word)
	var ez := Label.new()
	ez.text = "EZ"
	ez.add_theme_font_override("font", _display_font())
	ez.add_theme_font_size_override("font_size", 44)
	ez.add_theme_color_override("font_color", ThemeFactory.MINT)
	word.add_child(ez)
	var code := Label.new()
	code.text = "Code"
	code.add_theme_font_override("font", _display_font())
	code.add_theme_font_size_override("font_size", 44)
	code.add_theme_color_override("font_color", ThemeFactory.TEXT)
	word.add_child(code)

	var tagline := HBoxContainer.new()
	tagline.name = "Tagline"
	tagline.add_theme_constant_override("separation", 8)
	brand_text.add_child(tagline)
	var tick := ColorRect.new()
	tick.color = ThemeFactory.MINT
	tick.custom_minimum_size = Vector2(14, 2)
	tick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tagline.add_child(tick)
	var tag := Label.new()
	tag.text = "MAKE GAMES. ON YOUR CONSOLE."
	tag.theme_type_variation = "SectionLabel"
	tag.add_theme_color_override("font_color", ThemeFactory.TEXT_DIM)
	tagline.add_child(tag)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 2)
	left.add_child(gap)

	# Feature list.
	var list := VBoxContainer.new()
	list.name = "FeatureList"
	list.add_theme_constant_override("separation", 4)
	left.add_child(list)
	for i in FEATURES.size():
		var button := _make_feature_button(i)
		list.add_child(button)
		_feature_buttons.append(button)

	var tail := HBoxContainer.new()
	tail.name = "Tail"
	tail.add_theme_constant_override("separation", 8)
	left.add_child(tail)
	tail.add_child(UIKit.accent_dot(ThemeFactory.AMBER, 6))
	var tail_label := Label.new()
	tail_label.text = "LAN play, local co-op and self-hosted level servers are supported."
	tail_label.theme_type_variation = "Faint"
	tail.add_child(tail_label)

	return left


func _make_feature_button(index: int) -> Button:
	var feature: Dictionary = FEATURES[index]
	var accent: Color = feature["accent"]
	var button := Button.new()
	button.name = "Feature_%s" % feature["id"]
	button.theme_type_variation = &"ListItem"
	button.custom_minimum_size = Vector2(0, 50)
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(_activate.bind(String(feature["id"])))
	button.focus_entered.connect(_on_feature_focused.bind(index))
	button.mouse_entered.connect(_on_feature_hovered.bind(index))

	var row := HBoxContainer.new()
	row.name = "Row"
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8
	row.offset_right = -12
	row.offset_top = 5
	row.offset_bottom = -5
	row.add_theme_constant_override("separation", 12)
	button.add_child(row)

	var bar := ColorRect.new()
	bar.name = "SelectionBar"
	bar.color = accent
	bar.custom_minimum_size = Vector2(3, 0)
	bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bar.visible = index == selected_index
	row.add_child(bar)
	_feature_bars.append(bar)

	var icon_box := PanelContainer.new()
	icon_box.name = "IconBox"
	icon_box.custom_minimum_size = Vector2(34, 34)
	icon_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var icon_style := StyleBoxFlat.new()
	icon_style.bg_color = Color(accent, 0.12)
	icon_style.border_color = Color(accent, 0.38)
	icon_style.set_border_width_all(1)
	icon_style.set_corner_radius_all(8)
	icon_box.add_theme_stylebox_override("panel", icon_style)
	row.add_child(icon_box)
	var icon_center := CenterContainer.new()
	icon_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_box.add_child(icon_center)
	var icon = MenuIconScript.new()
	icon.setup(StringName(feature["icon"]), accent, 18)
	icon_center.add_child(icon)
	_feature_icons.append(icon)

	var text := VBoxContainer.new()
	text.name = "Text"
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text.add_theme_constant_override("separation", 0)
	row.add_child(text)

	var title := Label.new()
	title.name = "Title"
	title.text = String(feature["title"])
	title.theme_type_variation = "Mono"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", ThemeFactory.TEXT_DIM)
	text.add_child(title)
	_feature_titles.append(title)

	var desc := Label.new()
	desc.name = "Desc"
	desc.text = String(feature["desc"])
	desc.theme_type_variation = "Dim"
	desc.add_theme_font_size_override("font_size", 13)
	text.add_child(desc)

	var chevron := Label.new()
	chevron.name = "Chevron"
	chevron.text = ">"
	chevron.theme_type_variation = "Mono"
	chevron.add_theme_color_override("font_color", ThemeFactory.TEXT_FAINT)
	chevron.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(chevron)
	_feature_chevrons.append(chevron)

	_ignore_mouse(row)
	return button


func _build_hero() -> Control:
	var panel := PanelContainer.new()
	panel.name = "HeroPanel"
	panel.theme_type_variation = "Card"
	panel.custom_minimum_size = Vector2(408, 0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var column := VBoxContainer.new()
	column.name = "HeroColumn"
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	column.add_child(header)
	header.add_child(UIKit.section_header("Featured", ThemeFactory.MINT))
	header.add_child(UIKit.chip("ROTATING", ThemeFactory.TEXT_FAINT))

	_hero_art = HeroArtScript.new()
	_hero_art.name = "HeroArt"
	_hero_art.custom_minimum_size = Vector2(0, 168)
	_hero_art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_hero_art)

	_hero_title = Label.new()
	_hero_title.name = "HeroTitle"
	_hero_title.theme_type_variation = "H2"
	_hero_title.add_theme_font_size_override("font_size", 26)
	column.add_child(_hero_title)

	_hero_body = Label.new()
	_hero_body.name = "HeroBody"
	_hero_body.theme_type_variation = "Dim"
	_hero_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hero_body.custom_minimum_size = Vector2(0, 56)
	column.add_child(_hero_body)

	_hero_chips = HBoxContainer.new()
	_hero_chips.name = "HeroChips"
	_hero_chips.add_theme_constant_override("separation", 6)
	column.add_child(_hero_chips)

	var grow := Control.new()
	grow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(grow)

	_hero_dot_row = HBoxContainer.new()
	_hero_dot_row.name = "HeroDots"
	_hero_dot_row.add_theme_constant_override("separation", 5)
	_hero_dot_row.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(_hero_dot_row)
	for i in HERO_FEATURES.size():
		var dot := PanelContainer.new()
		dot.name = "HeroDot_%d" % i
		dot.custom_minimum_size = Vector2(6, 6)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_hero_dot_row.add_child(dot)
		_hero_dots.append(dot)

	var note_row := HBoxContainer.new()
	note_row.name = "HeroNoteRow"
	note_row.add_theme_constant_override("separation", 6)
	column.add_child(note_row)
	note_row.add_child(UIKit.accent_dot(ThemeFactory.AMBER, 6))
	_hero_note = Label.new()
	_hero_note.name = "HeroNote"
	_hero_note.theme_type_variation = "Faint"
	_hero_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note_row.add_child(_hero_note)

	return panel


func _build_footer() -> Control:
	var footer := HBoxContainer.new()
	footer.name = "Footer"
	footer.custom_minimum_size = Vector2(0, 24)
	footer.add_theme_constant_override("separation", 10)
	footer.add_child(UIKit.key_hint_bar([["A", "Select"], ["D-pad", "Navigate"]], settings))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	var note := Label.new()
	note.name = "FooterNote"
	note.text = "LAN & OFFLINE CATALOG  ·  NO ACCOUNT NEEDED"
	note.theme_type_variation = "Faint"
	footer.add_child(note)
	return footer


# --------------------------------------------------------------------------
# Settings overlay
# --------------------------------------------------------------------------

func _build_settings_overlay() -> void:
	_settings_panel = Control.new()
	_settings_panel.name = "SettingsOverlay"
	_settings_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_settings_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_panel.z_index = 120
	_settings_panel.visible = false
	add_child(_settings_panel)

	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(ThemeFactory.BG_DEEP, 0.8)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			_close_settings())
	_settings_panel.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_settings_panel.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "SettingsPanel"
	panel.theme_type_variation = "PalettePanel"
	panel.custom_minimum_size = Vector2(600, 0)
	center.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(margin)

	var column := VBoxContainer.new()
	column.name = "SettingsColumn"
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	column.add_child(header)
	var title := Label.new()
	title.text = "Settings"
	title.theme_type_variation = "H2"
	header.add_child(title)
	var grow := Control.new()
	grow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(grow)
	var hint := Label.new()
	hint.text = "B · BACK"
	hint.theme_type_variation = "Faint"
	header.add_child(hint)

	column.add_child(HSeparator.new())

	# The body scrolls at large UI scales; the header and Done stay pinned.
	var scroll := ScrollContainer.new()
	scroll.name = "SettingsScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.follow_focus = true
	scroll.custom_minimum_size = Vector2(0, 330)
	column.add_child(scroll)

	var body := VBoxContainer.new()
	body.name = "SettingsBody"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	scroll.add_child(body)

	body.add_child(_section_label("DISPLAY"))

	var scale_row := HBoxContainer.new()
	scale_row.name = "ScaleRow"
	scale_row.add_theme_constant_override("separation", 8)
	body.add_child(scale_row)
	var scale_label := Label.new()
	scale_label.text = "UI scale"
	scale_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scale_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	scale_row.add_child(scale_label)
	var group := ButtonGroup.new()
	for value in UISettingsScript.SCALES:
		var b := Button.new()
		b.name = "Scale_%d" % int(value * 100)
		b.text = "%d%%" % int(value * 100)
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size = Vector2(62, 30)
		b.focus_mode = Control.FOCUS_ALL
		b.pressed.connect(_on_scale_selected.bind(float(value)))
		scale_row.add_child(b)
		_scale_buttons[float(value)] = b

	var scale_note := Label.new()
	scale_note.text = "Applies to the menu immediately and is shared with the editor (user://settings.cfg)."
	scale_note.theme_type_variation = "Faint"
	scale_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(scale_note)

	body.add_child(_section_label("CONNECTED DEVICES"))
	_device_values["gamepad"] = _device_row(body, "Gamepad", ThemeFactory.MINT)
	_device_values["keyboard"] = _device_row(body, "Keyboard", ThemeFactory.CYAN)

	var device_actions := HBoxContainer.new()
	device_actions.name = "DeviceActions"
	device_actions.add_theme_constant_override("separation", 8)
	body.add_child(device_actions)
	var recheck := Button.new()
	recheck.text = "Recheck devices"
	recheck.theme_type_variation = &"GhostButton"
	recheck.pressed.connect(_on_recheck_devices)
	device_actions.add_child(recheck)
	var device_note := Label.new()
	device_note.text = "Hot-plug is detected live; the editor's F10 menu has full bindings."
	device_note.theme_type_variation = "Faint"
	device_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	device_note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	device_actions.add_child(device_note)

	body.add_child(_section_label("INPUT MODE"))
	var mode_row := HBoxContainer.new()
	mode_row.name = "InputModeRow"
	mode_row.add_theme_constant_override("separation", 8)
	body.add_child(mode_row)
	var mode_group := ButtonGroup.new()
	for mode in ["auto", "controller", "keyboard"]:
		var mb := Button.new()
		mb.name = "InputMode_%s" % mode
		mb.text = mode.capitalize()
		mb.toggle_mode = true
		mb.button_group = mode_group
		mb.custom_minimum_size = Vector2(110, 30)
		mb.pressed.connect(_on_input_mode_selected.bind(mode))
		mode_row.add_child(mb)
		_input_mode_buttons[mode] = mb

	column.add_child(HSeparator.new())
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	column.add_child(footer)
	var about := Label.new()
	about.text = "EZCode beta · Godot 4.7 · Lua 5.4"
	about.theme_type_variation = "Faint"
	about.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	about.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer.add_child(about)
	_done_button = Button.new()
	_done_button.name = "DoneButton"
	_done_button.text = "Done"
	_done_button.theme_type_variation = &"PrimaryButton"
	_done_button.custom_minimum_size = Vector2(120, 34)
	_done_button.pressed.connect(_close_settings)
	footer.add_child(_done_button)


func _device_row(parent: VBoxContainer, label: String, color: Color) -> Label:
	var row := HBoxContainer.new()
	row.name = "Device_%s" % label
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	row.add_child(UIKit.accent_dot(color, 8))
	var name_label := Label.new()
	name_label.text = label
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var value := Label.new()
	value.name = "Value"
	value.theme_type_variation = "MonoSmall"
	row.add_child(value)
	return value


func _section_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = "SectionLabel"
	return label


func _open_settings() -> void:
	if _settings_open or _settings_panel == null:
		return
	_settings_open = true
	_settings_panel.visible = true
	_refresh_devices()
	_refresh_scale_buttons()
	_refresh_input_modes()
	if is_inside_tree():
		var target: Button = _done_button
		for value in UISettingsScript.SCALES:
			if is_equal_approx(float(value), settings.scale):
				target = _scale_buttons[float(value)]
		target.grab_focus()


func _close_settings() -> void:
	if not _settings_open:
		return
	_settings_open = false
	_settings_panel.visible = false
	if is_inside_tree():
		_feature_buttons[selected_index].grab_focus()


func _on_scale_selected(value: float) -> void:
	settings.set_scale(value)
	if is_inside_tree():
		settings.save()
	theme = ThemeFactoryScript.scaled(_base_theme, value)
	_refresh_scale_buttons()


func _refresh_scale_buttons() -> void:
	for value in _scale_buttons:
		var b: Button = _scale_buttons[value]
		b.button_pressed = is_equal_approx(float(value), settings.scale)


func _on_recheck_devices() -> void:
	settings.refresh_devices()
	_refresh_devices()


func _refresh_devices() -> void:
	if _device_values.is_empty():
		return
	var pad: bool = settings.is_gamepad_connected()
	var kb: bool = settings.is_keyboard_connected()
	_device_values["gamepad"].text = "connected" if pad else "none"
	_device_values["gamepad"].add_theme_color_override("font_color", ThemeFactory.MINT if pad else ThemeFactory.TEXT_FAINT)
	_device_values["keyboard"].text = "connected" if kb else "none"
	_device_values["keyboard"].add_theme_color_override("font_color", ThemeFactory.CYAN if kb else ThemeFactory.TEXT_FAINT)


func _on_devices_changed(_pad: bool, _kb: bool) -> void:
	_refresh_devices()


func _on_input_mode_selected(mode: String) -> void:
	settings.set_input_mode(mode)
	if is_inside_tree():
		settings.save()
	_refresh_input_modes()


func _refresh_input_modes() -> void:
	for mode in _input_mode_buttons:
		(_input_mode_buttons[mode] as Button).button_pressed = mode == settings.input_mode


# --------------------------------------------------------------------------
# Quit confirm
# --------------------------------------------------------------------------

func _build_quit_overlay() -> void:
	_quit_panel = Control.new()
	_quit_panel.name = "QuitOverlay"
	_quit_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_quit_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_quit_panel.z_index = 121
	_quit_panel.visible = false
	add_child(_quit_panel)

	var scrim := ColorRect.new()
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(ThemeFactory.BG_DEEP, 0.8)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			_close_quit())
	_quit_panel.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_quit_panel.add_child(center)

	var panel := PanelContainer.new()
	panel.theme_type_variation = "PalettePanel"
	panel.custom_minimum_size = Vector2(440, 0)
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)
	var title := Label.new()
	title.text = "Quit EZCode?"
	title.theme_type_variation = "H2"
	column.add_child(title)
	var body := Label.new()
	body.text = "Close the app? Unsaved changes in the editor are not saved automatically."
	body.theme_type_variation = "Dim"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(body)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 8)
	column.add_child(row)
	var cancel := Button.new()
	cancel.name = "CancelQuit"
	cancel.text = "Cancel"
	cancel.theme_type_variation = &"GhostButton"
	cancel.custom_minimum_size = Vector2(110, 34)
	cancel.pressed.connect(_close_quit)
	row.add_child(cancel)
	var quit := Button.new()
	quit.name = "ConfirmQuit"
	quit.text = "Quit"
	quit.custom_minimum_size = Vector2(110, 34)
	quit.add_theme_color_override("font_color", ThemeFactory.PINK)
	quit.pressed.connect(_quit_now)
	row.add_child(quit)


func _open_quit() -> void:
	if _quit_open or _quit_panel == null:
		return
	_quit_open = true
	_quit_panel.visible = true
	if is_inside_tree():
		(_quit_panel.find_child("CancelQuit", true, false) as Button).grab_focus()


func _close_quit() -> void:
	if not _quit_open:
		return
	_quit_open = false
	_quit_panel.visible = false
	if is_inside_tree():
		_feature_buttons[selected_index].grab_focus()


func _quit_now() -> void:
	if is_inside_tree():
		get_tree().quit()


# --------------------------------------------------------------------------
# Navigation / actions
# --------------------------------------------------------------------------

func _move_selection(delta: int) -> void:
	selected_index = wrapi(selected_index + delta, 0, FEATURES.size())
	_on_feature_focused(selected_index)
	if is_inside_tree():
		_feature_buttons[selected_index].grab_focus()


func _on_feature_focused(index: int) -> void:
	selected_index = clampi(index, 0, FEATURES.size() - 1)
	_refresh_feature_selection()
	var hero_index := _hero_index_for(String(FEATURES[selected_index]["id"]))
	if hero_index >= 0:
		_set_hero(hero_index)
	_hero_hold = HERO_HOLD


func _on_feature_hovered(index: int) -> void:
	if is_inside_tree():
		_feature_buttons[index].grab_focus()
	else:
		_on_feature_focused(index)


func _refresh_feature_selection() -> void:
	for i in _feature_bars.size():
		var focused := i == selected_index
		_feature_bars[i].visible = focused
		_feature_chevrons[i].add_theme_color_override("font_color",
			ThemeFactory.MINT if focused else ThemeFactory.TEXT_FAINT)
		_feature_titles[i].add_theme_color_override("font_color",
			ThemeFactory.TEXT if focused else ThemeFactory.TEXT_DIM)


func _activate(id: String) -> void:
	last_action = id
	match id:
		"create":
			_open_editor()
		"play":
			_open_lobby(false)
		"coop":
			_open_local_coop()
		"levels":
			_open_levels()
		"settings":
			_open_settings()
		"quit":
			_open_quit()


func _open_editor() -> void:
	if not ResourceLoader.exists(EDITOR_SCENE):
		_toast("Editor scene unavailable")
		return
	_go_to(EDITOR_SCENE)


func _open_local_coop() -> void:
	# Local co-op runs in the editor preview - no lobby or network involved.
	_open_editor()


func _open_lobby(coop: bool) -> void:
	LobbyScript.coop_requested = coop
	if not ResourceLoader.exists(LOBBY_SCENE):
		_toast("Lobby scene unavailable")
		return
	_go_to(LOBBY_SCENE)


func _open_levels() -> void:
	if not ResourceLoader.exists(LEVELS_SCENE):
		_toast("Online Levels is not available yet - the catalog is offline for now.")
		return
	_go_to(LEVELS_SCENE)


func _go_to(path: String) -> bool:
	if MenuContext.go_to(self, path):
		return true
	if not ResourceLoader.exists(path):
		_toast("Missing scene: %s" % path)
	return false


func _toast(text: String) -> void:
	last_toast = MenuContext.toast(self, text)


# --------------------------------------------------------------------------
# Hero rotation
# --------------------------------------------------------------------------

func _hero_index_for(id: String) -> int:
	for i in HERO_FEATURES.size():
		if String(HERO_FEATURES[i]["id"]) == id:
			return i
	return -1


func _set_hero_by_id(id: String) -> void:
	var index := _hero_index_for(id)
	if index >= 0:
		_set_hero(index)


func _set_hero(index: int) -> void:
	if HERO_FEATURES.is_empty():
		return
	_hero_index = clampi(index, 0, HERO_FEATURES.size() - 1)
	var feature: Dictionary = HERO_FEATURES[_hero_index]
	var accent: Color = feature["accent"]
	if _hero_art != null:
		_hero_art.set_mode(StringName(feature["id"]), accent)
	if _hero_title != null:
		_hero_title.text = String(feature["title"])
		_hero_title.add_theme_color_override("font_color", accent)
	if _hero_body != null:
		_hero_body.text = String(feature["body"])
	if _hero_note != null:
		_hero_note.text = String(feature["note"])
	_rebuild_hero_chips()
	_refresh_hero_dots()


func _rebuild_hero_chips() -> void:
	if _hero_chips == null:
		return
	for child in _hero_chips.get_children():
		_hero_chips.remove_child(child)
		child.free()
	var feature: Dictionary = HERO_FEATURES[_hero_index]
	var chips: Array = feature.get("chips", [])
	for text in chips:
		_hero_chips.add_child(UIKit.chip(String(text), feature["accent"]))


func _refresh_hero_dots() -> void:
	for i in _hero_dots.size():
		var active := i == _hero_index
		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(4)
		style.bg_color = HERO_FEATURES[i]["accent"] if active else ThemeFactory.LINE
		_hero_dots[i].add_theme_stylebox_override("panel", style)
		_hero_dots[i].custom_minimum_size = Vector2(18 if active else 6, 6)


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

func _display_font() -> Font:
	var base := ThemeFactory.mono_font()
	if base == null:
		base = ThemeDB.fallback_font
	var variation := FontVariation.new()
	variation.base_font = base
	variation.variation_embolden = 1.1
	return variation


func _ignore_mouse(control: Control) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in control.get_children():
		if child is Control:
			_ignore_mouse(child)
