extends Control
## Online Levels - the community level browser.
##
## Full-screen store surface: searchable level list on the left, detail pane
## with INSTALL / PLAY / REMOVE on the right, sort chips and a category filter
## on top. Controller-first (focus ring everywhere, A select, B back, X like,
## Y play) with mouse and keyboard support on every control.
##
## The catalog is a local bundle shipped with the app: the "download" is a
## clearly-labelled simulation of copying the cartridge into project storage -
## there is no server, and the view never claims one.

const Model := preload("res://src/online/levels_model.gd")
const StateScript := preload("res://src/online/levels_state.gd")
const InstallerScript := preload("res://src/online/level_installer.gd")
const SourceScript := preload("res://src/online/levels_source.gd")
const SourceSetScript := preload("res://src/online/levels_source_set.gd")
const PublisherScript := preload("res://src/online/levels_publisher.gd")
const ThumbScript := preload("res://src/online/level_thumb.gd")
const UiKit := preload("res://src/ui/ui_kit.gd")

const MAIN_MENU := "res://src/menu/main_menu.tscn"
const EDITOR_SHELL := "res://scenes/editor_shell.tscn"
const DETAIL_WIDTH := 400
const DOWNLOAD_SECONDS := 1.3

var _catalog: Array = []
var _local_catalog: Array = []
var _remote_catalog: Array = []
var _filtered: Array = []
var _state
var _installer
var _source
var _publisher
var _hub
var _sources: Array = []
var _source_statuses := {}
var _code_lookup_seq := 0

var _source_mode := "local"
var _remote_base := ""
var _remote_loading := false
var _source_seq := 0
var _source_error := ""
var _source_buttons := {}
var _source_status: Label
var _offline_chip: Control
var _offline_chip_label: Label
var _selected_id := ""
var _query := ""
var _category := "All"
var _sort_key := "popular"
var _category_values: Array = []

var _downloading := false
var _download_level_id := ""
var _download_progress := 0.0
var _download_tween: Tween
var _download_is_remote := false
var _download_seq := 0
var _download_started_ms := 0

# Chrome ---------------------------------------------------------------------
var _search: LineEdit
var _code_search: LineEdit
var _sort_buttons := {}
var _category_button: MenuButton
var _category_popup: PopupMenu
var _count_label: Label
var _back_btn: Button
var _notice: Label
var _notice_tween: Tween

# List -----------------------------------------------------------------------
var _list: VBoxContainer
var _list_scroll: ScrollContainer
var _rows := {}
var _row_accents := {}

# Detail ---------------------------------------------------------------------
var _hero: Control
var _detail_title: Label
var _detail_author: Label
var _detail_badge: Label
var _desc: Label
var _tags: HFlowContainer
var _stat_values := {}
var _contents: Label
var _installed_path: Label
var _copy_local_btn: Button
var _origin_note: Label
var _install_btn: Button
var _play_btn: Button
var _remove_btn: Button
var _like_btn: Button
var _contents_cache := {}

# Download panel -------------------------------------------------------------
var _download_panel: PanelContainer
var _download_bar: ProgressBar
var _download_text: Label
var _download_skip: Button
var _download_tag: Label
var _download_note: Label

# Modal ----------------------------------------------------------------------
var _modal: Control
var _modal_title: Label
var _modal_body: Label
var _modal_confirm: Button
var _modal_cancel: Button
var _modal_action := Callable()
var _modal_return_focus: Control

# Publish modal --------------------------------------------------------------
var _publish_modal: Control
var _publish_hint: Label
var _publish_title: LineEdit
var _publish_id: LineEdit
var _publish_author: LineEdit
var _publish_desc: LineEdit
var _publish_category: LineEdit
var _publish_tags: LineEdit
var _publish_version: LineEdit
var _publish_url: LineEdit
var _publish_status: Label
var _publish_btn: Button
var _publish_cancel: Button
var _publish_play: Button
var _publish_share_panel: PanelContainer
var _publish_share_code: Label
var _publish_share_server: Label
var _publish_share_copy: Button
var _publish_id_edited := false
var _publish_syncing_id := false
var _publish_busy := false
var _published_id := ""
var _publish_open_btn: Button

# Server URL modal -----------------------------------------------------------
var _server_btn: Button
var _server_modal: Control
var _server_save_btn: Button
var _server_cancel_btn: Button
var _server_test_seq := 0
var _editor_list: VBoxContainer
var _editor_hint: Label
var _editor_rows: Array = []


func _ready() -> void:
	theme = App.theme if App.theme != null else ThemeFactory.build()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_state = StateScript.new()
	_state.load_state()
	_installer = InstallerScript.new(App.io, _state)
	_local_catalog = Model.load_catalog()
	_catalog = _local_catalog
	_sources = SourceScript.load_sources(_state.path)
	_remote_base = str(_sources[0].get("url", "")) if not _sources.is_empty() else ""
	_source = SourceScript.new(_remote_base, _make_http_fetcher())
	_source.payload_fetcher = _make_http_payload_fetcher()
	_hub = SourceSetScript.new(_sources, _make_http_fetcher())
	_publisher = PublisherScript.new(_remote_base, _make_http_uploader())
	_build()
	_refresh_categories()
	_refresh_list()
	_update_source_ui()
	_apply_debug_extra()
	_focus_first.call_deferred()


# --------------------------------------------------------------------------
# Layout
# --------------------------------------------------------------------------

func _build() -> void:
	add_child(_build_backdrop())

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 12)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	root.add_child(_build_header())
	root.add_child(_build_filter_bar())

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	body.add_child(_build_list_panel())
	body.add_child(_build_detail_panel())
	root.add_child(body)

	root.add_child(_build_footer())
	_build_modal()
	_build_publish_modal()
	_build_server_modal()


func _build_backdrop() -> Control:
	var rect := TextureRect.new()
	rect.name = "Backdrop"
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	var gradient := Gradient.new()
	gradient.set_color(0, ThemeFactory.BG)
	gradient.set_color(1, ThemeFactory.BG_DEEP)
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.width = 64
	tex.height = 720
	tex.fill_from = Vector2(0.0, 0.0)
	tex.fill_to = Vector2(0.25, 1.0)
	rect.texture = tex
	return rect


func _build_header() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var accent := ColorRect.new()
	accent.color = ThemeFactory.MINT
	accent.custom_minimum_size = Vector2(4, 34)
	accent.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(accent)

	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", -4)
	titles.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	titles.add_child(_label("ONLINE LEVELS", "H1", 28))
	titles.add_child(_label("COMMUNITY SHOWCASE  ·  BROWSE  ·  INSTALL  ·  PLAY", "SectionLabel"))
	row.add_child(titles)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	row.add_child(_build_source_toggle())

	_server_btn = Button.new()
	_server_btn.name = "ServerButton"
	_server_btn.theme_type_variation = "GhostButton"
	_server_btn.custom_minimum_size = Vector2(180, 32)
	_server_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_server_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_server_btn.pressed.connect(_open_server_modal)
	row.add_child(_server_btn)

	_publish_open_btn = Button.new()
	_publish_open_btn.name = "PublishButton"
	_publish_open_btn.text = "PUBLISH"
	_publish_open_btn.theme_type_variation = "PrimaryButton"
	_publish_open_btn.custom_minimum_size = Vector2(0, 32)
	_publish_open_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_publish_open_btn.tooltip_text = "Publish the current project to the online levels server"
	_publish_open_btn.pressed.connect(_open_publish)
	row.add_child(_publish_open_btn)

	var local := UiKit.chip("LOCAL CATALOG", ThemeFactory.MINT)
	local.tooltip_text = "The catalog is bundled with EZCode. No community server is contacted unless you switch SOURCE to ONLINE."
	row.add_child(local)

	_offline_chip = UiKit.chip("OFFLINE", ThemeFactory.AMBER)
	_offline_chip.tooltip_text = "Connection status: the bundled catalog is always available offline."
	_offline_chip_label = _offline_chip.find_child("ChipLabel", true, false) as Label
	row.add_child(_offline_chip)

	_back_btn = Button.new()
	_back_btn.name = "BackButton"
	_back_btn.text = "‹ BACK"
	_back_btn.theme_type_variation = "GhostButton"
	_back_btn.tooltip_text = "Return to the main menu (B / Esc)"
	_back_btn.pressed.connect(_go_back)
	row.add_child(_back_btn)
	return row


## LOCAL / ONLINE source switch. ONLINE stays disabled until a server URL is
## saved from the SERVER editor.
func _build_source_toggle() -> Control:
	var caption := _label("SOURCE", "SectionLabel", 10)
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var segment := PanelContainer.new()
	segment.theme_type_variation = "Segmented"
	var seg_row := HBoxContainer.new()
	seg_row.add_theme_constant_override("separation", 2)
	segment.add_child(seg_row)
	var group := ButtonGroup.new()
	for spec in [["local", "LOCAL"], ["online", "ONLINE"]]:
		var key := String(spec[0])
		var b := Button.new()
		b.text = String(spec[1])
		b.theme_type_variation = "ModeButton"
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_ALL
		b.custom_minimum_size = Vector2(70, 30)
		b.pressed.connect(func() -> void: _request_source(key))
		seg_row.add_child(b)
		_source_buttons[key] = b

	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.add_child(caption)
	box.add_child(segment)
	return box


func _build_filter_bar() -> Control:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Raised"

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)

	_search = LineEdit.new()
	_search.name = "SearchField"
	_search.placeholder_text = "Search levels, authors, tags"
	_search.custom_minimum_size = Vector2(330, 38)
	_search.max_length = 64
	_search.text_changed.connect(_on_search_changed)
	_search.text_submitted.connect(func(_t: String) -> void: _focus_list_first())
	row.add_child(_search)

	# Sort chips ---------------------------------------------------------
	var segment := PanelContainer.new()
	segment.theme_type_variation = "Segmented"
	var seg_row := HBoxContainer.new()
	seg_row.add_theme_constant_override("separation", 2)
	segment.add_child(seg_row)
	for key in Model.SORT_KEYS:
		var k := String(key)
		var b := Button.new()
		b.text = String(Model.SORT_LABELS.get(k, k.to_upper()))
		b.theme_type_variation = "ModeButton"
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_ALL
		b.custom_minimum_size = Vector2(78, 30)
		b.tooltip_text = "Sort by %s" % k
		b.pressed.connect(func() -> void: _set_sort(k))
		seg_row.add_child(b)
		_sort_buttons[k] = b
	row.add_child(segment)

	# Category filter ----------------------------------------------------
	_category_button = MenuButton.new()
	_category_button.name = "CategoryFilter"
	_category_button.theme_type_variation = "ModeButton"
	_category_button.text = "ALL CATEGORIES"
	_category_button.custom_minimum_size = Vector2(160, 38)
	_category_button.tooltip_text = "Filter by category"
	_category_popup = _category_button.get_popup()
	_category_popup.id_pressed.connect(_on_category_pressed)
	row.add_child(_category_button)

	_code_search = LineEdit.new()
	_code_search.placeholder_text = "CODE  EZ-....-...."
	_code_search.custom_minimum_size = Vector2(190, 38)
	_code_search.max_length = 24
	_code_search.tooltip_text = "Enter a share code to find a level on your servers"
	_code_search.add_theme_color_override("font_placeholder_color", ThemeFactory.TEXT_DIM)
	_code_search.text_submitted.connect(func(text: String) -> void: _lookup_code(text))
	row.add_child(_code_search)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_source_status = _label("● LOCAL", "Badge", 11)
	_source_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_source_status)

	_count_label = _label("", "Badge")
	_count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_count_label)
	return panel


func _build_list_panel() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _flat_box(ThemeFactory.PANEL, 12, ThemeFactory.LINE, 1))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	panel.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	margin.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(UiKit.section_header("Community levels", ThemeFactory.MINT))
	var hint := _label("A SELECT", "Faint", 11)
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(hint)
	col.add_child(head)

	_list_scroll = ScrollContainer.new()
	_list_scroll.name = "LevelList"
	_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_scroll.follow_focus = true
	col.add_child(_list_scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	_list_scroll.add_child(_list)
	return panel


func _build_detail_panel() -> Control:
	var panel := PanelContainer.new()
	panel.name = "DetailPane"
	panel.add_theme_stylebox_override("panel", _flat_box(ThemeFactory.PANEL, 12, ThemeFactory.LINE, 1))
	panel.custom_minimum_size = Vector2(DETAIL_WIDTH, 0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(scroll)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	scroll.add_child(col)

	col.add_child(UiKit.section_header("Level detail", ThemeFactory.MINT))

	_hero = ThumbScript.new()
	_hero.custom_minimum_size = Vector2(0, 150)
	_hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(_hero)

	_detail_title = _label("", "H2", 24)
	_detail_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_detail_title)

	var author_row := HBoxContainer.new()
	author_row.add_theme_constant_override("separation", 8)
	_detail_author = _label("", "Dim")
	author_row.add_child(_detail_author)
	var author_spacer := Control.new()
	author_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	author_row.add_child(author_spacer)
	_detail_badge = _label("", "", 11)
	author_row.add_child(_detail_badge)
	col.add_child(author_row)

	_desc = _label("", "Dim", 13)
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_desc)

	_tags = HFlowContainer.new()
	_tags.add_theme_constant_override("h_separation", 4)
	_tags.add_theme_constant_override("v_separation", 4)
	col.add_child(_tags)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 2)
	col.add_child(grid)
	for spec in [["likes", "LIKES"], ["size", "SIZE"], ["version", "VERSION"], ["updated", "UPDATED"], ["code", "CODE"]]:
		_stat(grid, String(spec[0]), String(spec[1]))

	col.add_child(HSeparator.new())

	_contents = _label("", "MonoSmall", 12)
	_contents.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_contents)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	col.add_child(actions)

	_install_btn = Button.new()
	_install_btn.name = "InstallButton"
	_install_btn.text = "INSTALL"
	_install_btn.theme_type_variation = "PrimaryButton"
	_install_btn.custom_minimum_size = Vector2(112, 36)
	_install_btn.tooltip_text = "Copy this level into project storage (A)"
	_install_btn.pressed.connect(_start_install)
	actions.add_child(_install_btn)

	_play_btn = Button.new()
	_play_btn.name = "PlayButton"
	_play_btn.text = "PLAY"
	_play_btn.custom_minimum_size = Vector2(80, 36)
	_play_btn.tooltip_text = "Open the installed level in the editor (Y)"
	_play_btn.pressed.connect(_play_selected)
	actions.add_child(_play_btn)

	_remove_btn = Button.new()
	_remove_btn.name = "RemoveButton"
	_remove_btn.text = "REMOVE"
	_remove_btn.theme_type_variation = "GhostButton"
	_remove_btn.custom_minimum_size = Vector2(92, 36)
	_remove_btn.tooltip_text = "Delete the installed copy (asks first)"
	_remove_btn.pressed.connect(_confirm_remove)
	actions.add_child(_remove_btn)

	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(gap)

	_like_btn = Button.new()
	_like_btn.name = "LikeButton"
	_like_btn.text = "♥"
	_like_btn.theme_type_variation = "GhostButton"
	_like_btn.custom_minimum_size = Vector2(96, 36)
	_like_btn.tooltip_text = "Like this level (X)"
	_like_btn.pressed.connect(_toggle_like)
	actions.add_child(_like_btn)

	_installed_path = _label("", "MonoSmall", 11)
	_installed_path.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(_installed_path)

	# Only for levels installed from a source: make a local copy first.
	var copy_row := HBoxContainer.new()
	copy_row.add_theme_constant_override("separation", 8)
	col.add_child(copy_row)
	_copy_local_btn = Button.new()
	_copy_local_btn.text = "COPY TO LOCAL"
	_copy_local_btn.theme_type_variation = "GhostButton"
	_copy_local_btn.custom_minimum_size = Vector2(130, 30)
	_copy_local_btn.tooltip_text = "Duplicate this online level as your own project so you can republish it"
	_copy_local_btn.pressed.connect(_copy_selected_to_local)
	_copy_local_btn.visible = false
	copy_row.add_child(_copy_local_btn)
	_origin_note = _label("", "Faint", 11)
	_origin_note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	copy_row.add_child(_origin_note)

	_download_panel = _build_download_panel()
	_download_panel.visible = false
	col.add_child(_download_panel)
	return panel


func _build_download_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "DownloadPanel"
	panel.theme_type_variation = "Raised"

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	_download_tag = _label("SIMULATED DOWNLOAD · LOCAL CATALOG", "SectionLabel", 11)
	_download_tag.add_theme_color_override("font_color", ThemeFactory.AMBER)
	head.add_child(_download_tag)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	_download_skip = Button.new()
	_download_skip.text = "SKIP"
	_download_skip.theme_type_variation = "GhostButton"
	_download_skip.pressed.connect(_skip_download)
	head.add_child(_download_skip)
	col.add_child(head)

	_download_bar = ProgressBar.new()
	_download_bar.min_value = 0
	_download_bar.max_value = 100
	_download_bar.show_percentage = false
	_download_bar.custom_minimum_size = Vector2(0, 10)
	col.add_child(_download_bar)

	_download_text = _label("", "MonoSmall", 12)
	col.add_child(_download_text)

	_download_note = _label("No network is used - the cartridge is copied from the bundled catalog.", "Faint", 11)
	_download_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_download_note)
	return panel


func _build_footer() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	for pair in [["A", "SELECT / INSTALL"], ["B", "BACK"], ["X", "LIKE"], ["Y", "PLAY"], ["↕", "BROWSE"]]:
		row.add_child(_hint(String(pair[0]), String(pair[1])))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_notice = _label("", "Dim", 12)
	_notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_notice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_notice)

	row.add_child(_label("LOCAL CATALOG · NO NETWORK", "MonoSmall", 11))
	return row


func _hint(key: String, what: String) -> Control:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	box.add_child(UiKit.keycap(key))
	var label := _label(what, "Faint", 11)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(label)
	return box


# --------------------------------------------------------------------------
# List
# --------------------------------------------------------------------------

func _build_row(level: Dictionary) -> Button:
	var id := String(level.get("id", ""))
	var title_text := String(level.get("title", ""))
	var category := String(level.get("category", ""))

	var b := Button.new()
	b.name = "Level_" + id
	b.custom_minimum_size = Vector2(0, 64)
	b.focus_mode = Control.FOCUS_ALL
	b.tooltip_text = "%s · by %s" % [title_text, String(level.get("author", ""))]
	b.add_theme_stylebox_override("normal", _flat_box(Color(0, 0, 0, 0), 10, Color(0, 0, 0, 0), 0))
	b.add_theme_stylebox_override("hover", _flat_box(ThemeFactory.PANEL_2, 10, ThemeFactory.LINE_SOFT, 1))
	b.add_theme_stylebox_override("pressed", _flat_box(ThemeFactory.PANEL_3, 10, ThemeFactory.MINT, 1))
	var focus := _flat_box(Color(ThemeFactory.MINT, 0.10), 10, ThemeFactory.MINT, 2)
	focus.shadow_color = Color(ThemeFactory.MINT, 0.30)
	focus.shadow_size = 5
	b.add_theme_stylebox_override("focus", focus)
	b.pressed.connect(func() -> void: _activate_row(id))
	b.focus_entered.connect(func() -> void: _select(id))

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 7)
	margin.add_theme_constant_override("margin_bottom", 7)
	b.add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)

	var accent := ColorRect.new()
	accent.custom_minimum_size = Vector2(3, 0)
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(accent)
	_row_accents[id] = accent

	var thumb: Control = ThumbScript.new()
	thumb.setup(level)
	thumb.custom_minimum_size = Vector2(84, 46)
	thumb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(thumb)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_box.add_theme_constant_override("separation", -2)
	title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title := _label(title_text, "", 17)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_box.add_child(title)
	var origin := "  ·  WEB" if _is_remote_level(level) else ""
	var author := _label("by %s%s" % [str(level.get("author", "")), origin], "MonoSmall", 12)
	if _is_remote_level(level):
		author.add_theme_color_override("font_color", ThemeFactory.CYAN)
	author.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_box.add_child(author)
	row.add_child(title_box)

	var tags: Array = level.get("tags", [])
	for i in mini(2, tags.size()):
		var chip := UiKit.chip(String(tags[i]), ThumbScript.accent_for(category))
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(chip)

	var liked: bool = _state != null and _state.is_liked(id)
	var likes: int = _state.effective_likes(level) if _state != null else int(level.get("likes", 0))
	var like_label := _label("♥ %d" % likes, "MonoSmall", 13)
	like_label.custom_minimum_size = Vector2(58, 0)
	like_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	like_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	like_label.add_theme_color_override("font_color", ThemeFactory.PINK if liked else ThemeFactory.TEXT_DIM)
	row.add_child(like_label)

	var size_label := _label(Model.fmt_size(int(level.get("size_kb", 1))), "MonoSmall", 12)
	size_label.custom_minimum_size = Vector2(52, 0)
	size_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	size_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(size_label)

	var installed: bool = _state != null and _state.is_installed(id)
	var badge := _label("● INSTALLED" if installed else "", "", 11)
	badge.custom_minimum_size = Vector2(84, 0)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.add_theme_color_override("font_color", ThemeFactory.MINT)
	row.add_child(badge)

	var source_label := str(level.get("source_label", "LOCAL")).to_upper()
	var source_badge := _label(source_label, "MonoSmall", 11)
	source_badge.custom_minimum_size = Vector2(74, 0)
	source_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	source_badge.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	source_badge.add_theme_color_override("font_color",
		ThemeFactory.CYAN if level.has("source_label") else ThemeFactory.TEXT_FAINT)
	row.add_child(source_badge)

	_ignore_mouse_children(b)
	return b


## Friendly state when the active catalog has nothing to show.
func _empty_hint() -> Control:
	var title_text := "No levels match"
	var sub_text := "Try another search or category. B clears the search."
	if _query == "" and _category == Model.ALL_CATEGORIES:
		if _source_mode == "online":
			if _sources.is_empty():
				title_text = "No server sources yet"
				sub_text = "Open SOURCES in the header to add a server."
			elif _all_sources_empty():
				title_text = "No levels on your servers yet"
				sub_text = "The servers are online but their catalogs are empty. Add a level or check SOURCES."
			else:
				title_text = "No levels from your sources"
				sub_text = "Check SOURCES, or switch to LOCAL for the bundled catalog."
		else:
			title_text = "No levels yet"
			sub_text = "Install a level or switch to ONLINE."
	var center := CenterContainer.new()
	center.custom_minimum_size = Vector2(0, 120)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	center.add_child(col)
	var title := _label(title_text, "Dim", 15)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var sub := _label(sub_text, "Faint", 12)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(sub)
	return center


func _all_sources_empty() -> bool:
	if _sources.is_empty() or _source_statuses.is_empty():
		return false
	for url in _source_statuses:
		if str(_source_statuses[url].get("status", "")) != "empty":
			return false
	return true


func _refresh_list() -> void:
	if _list == null:
		return
	var focused := _current_row_id()
	var bonus: Dictionary = _state.like_bonus() if _state != null else {}
	_filtered = Model.apply(_catalog, _query, _category, _sort_key, bonus)

	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_rows.clear()
	_row_accents.clear()

	for level in _filtered:
		var row := _build_row(level)
		_list.add_child(row)
		_rows[String(level.get("id", ""))] = row
	if _filtered.is_empty():
		_list.add_child(_empty_hint())

	if _selected_id == "" or not _rows.has(_selected_id):
		_selected_id = String(_filtered[0].get("id", "")) if not _filtered.is_empty() else ""
	_update_count()
	_refresh_detail()
	_paint_selection()
	_wire_focus()
	if focused != "" and _rows.has(focused):
		(_rows[focused] as Control).grab_focus()


func _update_count() -> void:
	if _count_label == null:
		return
	var shown := _filtered.size()
	var total := _catalog.size()
	_count_label.text = ("%d LEVELS" % shown) if shown == total else ("%d OF %d LEVELS" % [shown, total])


func _current_row_id() -> String:
	for id in _rows:
		if (_rows[id] as Control).has_focus():
			return String(id)
	return ""


func _paint_selection() -> void:
	for id in _row_accents:
		var accent: ColorRect = _row_accents[id]
		accent.color = ThemeFactory.MINT if String(id) == _selected_id else Color(0, 0, 0, 0)


# --------------------------------------------------------------------------
# Selection + detail
# --------------------------------------------------------------------------

func _select(id: String) -> void:
	if id == "":
		return
	if _downloading and id != _download_level_id:
		_cancel_download(false)
	_selected_id = id
	_paint_selection()
	_refresh_detail()


## A on a row: select it and hop to the action it offers (INSTALL, or PLAY
## once installed), so the next A does the obvious thing.
func _activate_row(id: String) -> void:
	_select(id)
	var installed: bool = _state != null and _state.is_installed(id)
	_focus_control(_play_btn if installed else _install_btn)


func _selected_level() -> Dictionary:
	return _level_by_id(_selected_id)


func _level_by_id(id: String) -> Dictionary:
	for level in _catalog:
		if level is Dictionary and String(level.get("id", "")) == id:
			return level
	return {}


func _refresh_detail() -> void:
	if _detail_title == null:
		return
	var level := _selected_level()
	if level.is_empty():
		_detail_title.text = "No level selected"
		_detail_author.text = ""
		_detail_badge.text = ""
		_desc.text = ""
		_contents.text = ""
		_installed_path.text = ""
		_clear_children(_tags)
		_install_btn.disabled = true
		_play_btn.disabled = true
		_remove_btn.disabled = true
		_like_btn.disabled = true
		return
	var id := String(level.get("id", ""))
	var category := String(level.get("category", ""))
	_hero.setup(level, true)
	_detail_title.text = String(level.get("title", ""))
	var origin_label := ""
	if level.has("source_label"):
		origin_label = "  ·  FROM %s" % str(level.get("source_label", "")).to_upper()
	_detail_author.text = "by %s  ·  %s%s%s" % [str(level.get("author", "")), category,
		"  ·  WEB" if _is_remote_level(level) else "", origin_label]

	var installed: bool = _state != null and _state.is_installed(id)
	_detail_badge.text = "● INSTALLED" if installed else "● NOT INSTALLED"
	_detail_badge.add_theme_color_override("font_color",
		ThemeFactory.MINT if installed else ThemeFactory.TEXT_FAINT)

	_desc.text = String(level.get("description", ""))

	_clear_children(_tags)
	for tag in level.get("tags", []):
		_tags.add_child(UiKit.chip(String(tag), ThumbScript.accent_for(category)))

	_stat_values["likes"].text = str(_state.effective_likes(level)) if _state != null else str(level.get("likes", 0))
	_stat_values["size"].text = Model.fmt_size(int(level.get("size_kb", 1)))
	_stat_values["version"].text = "v" + String(level.get("version", "1.0"))
	_stat_values["updated"].text = Model.fmt_date(String(level.get("updated", "")))
	_stat_values["code"].text = Model.share_code(id)

	_contents.text = _contents_for(level)

	var local_path: String = _state.installed_path(id) if _state != null else ""
	if local_path != "" and FileAccess.file_exists(local_path):
		_installed_path.text = "installed · ezcode/%s" % local_path.get_file()
		_installed_path.add_theme_color_override("font_color", ThemeFactory.MINT)
	else:
		_installed_path.text = "not installed · copies live in project storage"
		_installed_path.add_theme_color_override("font_color", ThemeFactory.TEXT_FAINT)
	_installed_path.tooltip_text = local_path

	_install_btn.disabled = installed or _downloading
	_install_btn.text = "INSTALLED" if installed else "INSTALL"
	_play_btn.disabled = not installed
	_remove_btn.disabled = not installed

	# Origin: installed from a source -> show where it came from and offer a
	# local copy (publishing an online level directly is refused).
	var origin: Dictionary = _state.origin_for(id) if _state != null else {}
	var is_online_copy := installed and not origin.is_empty()
	_copy_local_btn.visible = is_online_copy
	if is_online_copy:
		_origin_note.text = "online copy from %s" % _host_of(str(origin.get("source_url", "")))
		_origin_note.add_theme_color_override("font_color", ThemeFactory.AMBER)
	else:
		_origin_note.text = ""

	var liked: bool = _state != null and _state.is_liked(id)
	var likes: int = _state.effective_likes(level) if _state != null else int(level.get("likes", 0))
	_like_btn.disabled = false
	_like_btn.text = "♥ %d%s" % [likes, "  LIKED" if liked else ""]
	_like_btn.add_theme_color_override("font_color",
		ThemeFactory.PINK if liked else ThemeFactory.TEXT_DIM)


func _contents_for(level: Dictionary) -> String:
	var id := str(level.get("id", ""))
	if _contents_cache.has(id):
		return str(_contents_cache[id])
	var inspect_path := str(level.get("payload", ""))
	if _is_remote_level(level):
		var cached := SourceScript.cache_path(id)
		if FileAccess.file_exists(cached):
			inspect_path = cached
		else:
			return "CONTENTS  downloads on install"
	var text := "contents unavailable"
	if App.io != null and App.io.has_method("project_info"):
		var info: Dictionary = App.io.project_info(inspect_path)
		if bool(info.get("ok", false)):
			var counts: Dictionary = info.get("counts", {}) if info.get("counts") is Dictionary else {}
			text = "CONTENTS  %d scripts · %d sprites · %d sounds · %d graphs" % [
				int(counts.get("scripts", 0)), int(counts.get("sprites", 0)),
				int(counts.get("sounds", 0)), int(counts.get("graphs", 0))]
	_contents_cache[id] = text
	return text


func _stat(grid: GridContainer, key: String, title: String) -> void:
	grid.add_child(_label(title, "SectionLabel"))
	var value := _label("-", "MonoSmall", 13)
	value.add_theme_color_override("font_color", ThemeFactory.TEXT)
	grid.add_child(value)
	_stat_values[key] = value


# --------------------------------------------------------------------------
# Actions
# --------------------------------------------------------------------------

func _on_search_changed(text: String) -> void:
	_query = text
	_refresh_list()


func _set_sort(key: String) -> void:
	_sort_key = key
	if _sort_buttons.has(key):
		(_sort_buttons[key] as Button).set_pressed_no_signal(true)
	_refresh_list()


func _refresh_categories() -> void:
	_category_values = Model.categories(_catalog)
	_category_popup.clear()
	for i in _category_values.size():
		var name := String(_category_values[i])
		_category_popup.add_item("ALL CATEGORIES" if i == 0 else name.to_upper(), i)
	_update_category_label()


func _on_category_pressed(index: int) -> void:
	if index < 0 or index >= _category_values.size():
		return
	_category = String(_category_values[index])
	_update_category_label()
	_refresh_list()


func _update_category_label() -> void:
	if _category_button == null:
		return
	_category_button.text = "ALL CATEGORIES" if _category == Model.ALL_CATEGORIES else _category.to_upper()


func _toggle_like() -> void:
	var level := _selected_level()
	if level.is_empty() or _state == null:
		return
	var id := String(level.get("id", ""))
	var liked: bool = _state.toggle_like(id)
	_state.save_state()
	_notify(("Liked " if liked else "Unliked ") + String(level.get("title", "")))
	_refresh_list()


func _start_install() -> void:
	if _downloading or _installer == null:
		return
	var level := _selected_level()
	if level.is_empty() or _state.is_installed(str(level.get("id", ""))):
		return
	_download_level_id = str(level.get("id", ""))
	if _is_remote_level(level):
		_start_remote_download(level)
	else:
		_start_simulated_download(level)


## LOCAL catalog: the payload already ships with the app, so the short
## progress bar is explicitly a simulation of a copy.
func _start_simulated_download(level: Dictionary) -> void:
	_download_is_remote = false
	_downloading = true
	_download_panel.visible = true
	_download_skip.visible = true
	_download_skip.text = "SKIP"
	_download_tag.text = "SIMULATED DOWNLOAD · LOCAL CATALOG"
	_download_tag.add_theme_color_override("font_color", ThemeFactory.AMBER)
	_download_note.text = "No network is used - the cartridge is copied from the bundled catalog."
	_install_btn.disabled = true
	_set_download_progress(0.0)
	_download_tween = create_tween()
	_download_tween.tween_method(_set_download_progress, 0.0, 1.0, DOWNLOAD_SECONDS) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_download_tween.tween_callback(_finish_install)


## ONLINE catalog: a real HTTPRequest download into user://online_cache,
## then the cached archive goes through the same verified installer path.
func _start_remote_download(level: Dictionary) -> void:
	if _source == null:
		return
	_download_is_remote = true
	_downloading = true
	_download_seq += 1
	_download_started_ms = Time.get_ticks_msec()
	_download_panel.visible = true
	_download_skip.visible = true
	_download_skip.text = "CANCEL"
	_download_tag.text = "DOWNLOADING · %s" % _host_of(str(level.get("payload", "")))
	_download_tag.add_theme_color_override("font_color", ThemeFactory.CYAN)
	_download_note.text = "Real download into user://online_cache - project storage verifies the archive before installing."
	_install_btn.disabled = true
	_download_bar.value = 0
	_download_text.text = "Connecting…"
	var seq := _download_seq
	var on_progress := func(data: Dictionary) -> void:
		if seq == _download_seq:
			_on_payload_progress(data, level)
	var on_done := func(result: Dictionary) -> void:
		if seq == _download_seq:
			_on_payload_done(result, level)
	# Payload URLs belong to the level's own source, not the first server.
	_source.base_url = str(level.get("source_url", _remote_base))
	_source.fetch_payload(level, on_progress, on_done)


## Progress comes from bytes actually written to the cache file, never from a
## timer. ETA is only shown once a real transfer rate has been measured.
func _on_payload_progress(data: Dictionary, level: Dictionary) -> void:
	var bytes := int(data.get("bytes", 0))
	var elapsed := maxf(0.001, float(data.get("elapsed", 0.0)))
	var advertised := int(level.get("size_kb", 0)) * 1024
	var rate := float(bytes) / elapsed
	if advertised > 0 and _download_bar != null:
		_download_bar.value = clampf(float(bytes) / float(advertised) * 95.0, 0.0, 95.0)
	var text := "RECEIVED %s" % Model.fmt_size(int(bytes / 1024.0))
	if rate > 256.0:
		text += "  ·  %s/s" % Model.fmt_size(int(rate / 1024.0))
		if advertised > bytes:
			text += "  ·  ETA %ds" % int(ceil((advertised - bytes) / rate))
	else:
		text += "  ·  measuring speed…"
	if _download_text != null:
		_download_text.text = text


func _on_payload_done(result: Dictionary, level: Dictionary) -> void:
	_downloading = false
	_download_is_remote = false
	_download_panel.visible = false
	_download_skip.text = "SKIP"
	if not bool(result.get("ok", false)):
		_notify("Download failed: %s" % str(result.get("error", "unknown")))
		_refresh_list()
		return
	var cached := str(result.get("path", ""))
	if cached == "" or not FileAccess.file_exists(cached):
		_notify("Download failed: the cached file is missing.")
		_refresh_list()
		return
	_download_bar.value = 100
	var install_result: Dictionary = _installer.install(level, cached)
	if bool(install_result.get("ok", false)):
		_notify("Installed %s from ONLINE → %s" % [
			str(level.get("title", "")), str(install_result.get("path", "")).get_file()])
		# Remember where it came from: republishing needs COPY TO LOCAL first.
		var origin_url := str(level.get("source_url", _remote_base))
		var level_id := str(level.get("id", ""))
		if origin_url != "" and level_id != "":
			_state.set_origin(level_id, origin_url, level_id)
			_state.save_state()
	else:
		_notify("Install failed: %s" % str(install_result.get("error", "unknown")))
	_contents_cache.erase(str(level.get("id", "")))
	_refresh_list()


func _set_download_progress(progress: float) -> void:
	_download_progress = progress
	var level := _level_by_id(_download_level_id)
	var size_kb := int(level.get("size_kb", 1))
	var info := Model.download_text(progress, size_kb)
	if _download_bar != null:
		_download_bar.value = float(info["percent"])
	if _download_text != null:
		_download_text.text = str(info["text"])


func _skip_download() -> void:
	if not _downloading:
		return
	if _download_is_remote:
		_cancel_download()
		return
	if _download_tween != null and _download_tween.is_valid() and _download_tween.is_running():
		_download_tween.kill()
	_download_tween = null
	_finish_install()


func _finish_install() -> void:
	_downloading = false
	_download_is_remote = false
	if _download_tween != null:
		if _download_tween.is_valid() and _download_tween.is_running():
			_download_tween.kill()
		_download_tween = null
	if _download_panel != null:
		_download_panel.visible = false
	var level := _level_by_id(_download_level_id)
	if level.is_empty() or _installer == null:
		return
	var result: Dictionary = _installer.install(level)
	if bool(result.get("ok", false)):
		if bool(result.get("already", false)):
			_notify("%s is already installed." % str(level.get("title", "")))
		else:
			_notify("Installed %s → %s" % [
				str(level.get("title", "")), str(result.get("path", "")).get_file()])
	else:
		_notify("Install failed: %s" % str(result.get("error", "unknown")))
	_refresh_list()


func _cancel_download(announce := true) -> void:
	if not _downloading:
		return
	_download_seq += 1
	_downloading = false
	var was_remote := _download_is_remote
	_download_is_remote = false
	if _download_tween != null:
		if _download_tween.is_valid() and _download_tween.is_running():
			_download_tween.kill()
		_download_tween = null
	if _download_panel != null:
		_download_panel.visible = false
	if _download_skip != null:
		_download_skip.text = "SKIP"
	if announce:
		_notify("Download cancelled." if was_remote else "Install cancelled.")
	_refresh_detail()


# --------------------------------------------------------------------------
# Source: LOCAL / ONLINE
# --------------------------------------------------------------------------

func _request_source(mode: String) -> void:
	if mode == "online":
		if _remote_loading:
			return
		if _sources.is_empty():
			_notify("Add a server in SOURCES to go online.")
			_set_source_mode("local")
			return
		_start_online_fetch()
		return
	# LOCAL: always available, even while an online fetch is still in flight.
	if _remote_loading:
		_source_seq += 1
		_remote_loading = false
	_set_source_mode("local")
	_catalog = _local_catalog
	_source_error = ""
	_set_source_status("● LOCAL", ThemeFactory.TEXT_FAINT, "")
	_offline_chip_label.text = "OFFLINE"
	_offline_chip_label.add_theme_color_override("font_color", ThemeFactory.AMBER)
	_refresh_categories()
	_refresh_list()


func _start_online_fetch() -> void:
	if _sources.is_empty():
		_notify("Add a server in SOURCES first.")
		_set_source_mode("local")
		return
	_remote_loading = true
	_source_seq += 1
	var seq := _source_seq
	_set_source_mode("online")
	_set_source_status("◌ CONNECTING…", ThemeFactory.AMBER, "")
	_offline_chip_label.text = "CONNECTING"
	_offline_chip_label.add_theme_color_override("font_color", ThemeFactory.AMBER)
	_notify("Checking %d source(s) …" % _sources.size())
	_hub.sources = _sources
	_hub.fetch_all(func(summary: Dictionary) -> void:
		if seq != _source_seq:
			return
		_remote_loading = false
		_apply_sources_result(summary)
	)


## Merged catalog from every source. A server that answers with zero levels is
## EMPTY, never an error; errors only come from unreachable/invalid servers.
func _apply_sources_result(summary: Dictionary) -> void:
	_source_statuses = summary.get("statuses", {}) if summary.get("statuses") is Dictionary else {}
	_remote_catalog = summary.get("levels", [])
	_catalog = _remote_catalog
	_source_error = ""
	_set_source_mode("online")
	_offline_chip_label.text = "ONLINE"
	_offline_chip_label.add_theme_color_override("font_color", ThemeFactory.MINT)
	var errors := int(summary.get("errors", 0))
	if bool(summary.get("no_sources", false)):
		_set_source_status("▲ NO SOURCES", ThemeFactory.RED, "Add a server in SOURCES.")
	elif errors > 0 and _remote_catalog.is_empty():
		var first_error := ""
		for url in _source_statuses:
			if str(_source_statuses[url].get("status", "")) == "error":
				first_error = str(_source_statuses[url].get("error", ""))
				break
		_fallback_to_local(first_error if first_error != "" else "All servers failed.")
		return
	elif _remote_catalog.is_empty():
		_set_source_status("● ONLINE · EMPTY", ThemeFactory.TEXT_DIM,
			"The servers answered but have no levels yet.")
	elif errors > 0:
		_set_source_status("● ONLINE · %d  ·  ▲ %d" % [_remote_catalog.size(), errors],
			ThemeFactory.AMBER, _statuses_tooltip())
	else:
		_set_source_status("● ONLINE · %d" % _remote_catalog.size(), ThemeFactory.MINT,
			_statuses_tooltip())
	_refresh_server_chip()
	_refresh_categories()
	_refresh_list()


func _set_source_status(text: String, color: Color, tooltip: String) -> void:
	_source_status.text = text
	_source_status.add_theme_color_override("font_color", color)
	_source_status.tooltip_text = tooltip


func _statuses_tooltip() -> String:
	var lines: Array = []
	for url in _source_statuses:
		var entry: Dictionary = _source_statuses[url]
		var state := str(entry.get("status", ""))
		var text := state.to_upper()
		if state == "online":
			text = "ONLINE · %d" % int(entry.get("count", 0))
		elif state == "error":
			text = "ERROR · %s" % str(entry.get("error", ""))
		lines.append("%s: %s" % [str(entry.get("label", url)), text])
	return "\n".join(PackedStringArray(lines))


## Share-code search: checks the loaded catalog, then every source's catalog,
## then loads the level from <source>/api/levels/<id>.
func _lookup_code(code: String) -> void:
	if _hub == null or code.strip_edges() == "":
		return
	_code_lookup_seq += 1
	var seq := _code_lookup_seq
	_set_source_status("◌ LOOKING UP…", ThemeFactory.AMBER, code)
	_hub.sources = _sources
	_hub.lookup_code(code, func(result: Dictionary) -> void:
		if seq != _code_lookup_seq:
			return
		if bool(result.get("ok", false)):
			var level: Dictionary = result["level"]
			_set_source_mode("online")
			_offline_chip_label.text = "ONLINE"
			_offline_chip_label.add_theme_color_override("font_color", ThemeFactory.MINT)
			_upsert_level(level)
			var canonical := Model.share_code(str(level.get("id", "")))
			_set_source_status("● FOUND · %s" % canonical, ThemeFactory.MINT,
				str(result.get("source_url", "")))
			_notify("Found %s on %s" % [canonical, _host_of(str(result.get("source_url", "")))])
		else:
			_set_source_status("▲ CODE NOT FOUND", ThemeFactory.RED, str(result.get("error", "")))
			_notify(str(result.get("error", "No level found.")))
	)


## Any failure (bad URL, 404, malformed JSON, no network, timeout) lands here:
## the LOCAL catalog stays on screen with a visible status.
func _fallback_to_local(reason: String) -> void:
	_source_error = reason
	_remote_catalog.clear()
	_catalog = _local_catalog
	_set_source_mode("local")
	_source_status.text = "▲ OFFLINE · LOCAL"
	_source_status.add_theme_color_override("font_color", ThemeFactory.RED)
	_source_status.tooltip_text = reason
	_offline_chip_label.text = "OFFLINE"
	_offline_chip_label.add_theme_color_override("font_color", ThemeFactory.AMBER)
	_refresh_categories()
	_refresh_list()
	_notify("Online source failed (%s) - showing LOCAL catalog." % reason)


func _set_source_mode(mode: String) -> void:
	_source_mode = mode
	for key in _source_buttons:
		var button: Button = _source_buttons[key]
		button.set_pressed_no_signal(str(key) == mode)


func _update_source_ui() -> void:
	_set_source_mode(_source_mode)
	var online: Button = _source_buttons.get("online")
	if online != null:
		online.disabled = _sources.is_empty()
		online.tooltip_text = ("Fetch the catalog from %d source(s)" % _sources.size()) if not _sources.is_empty() \
			else "Add a server in SOURCES first"
	var local: Button = _source_buttons.get("local")
	if local != null:
		local.tooltip_text = "Use the bundled offline catalog"
	_source_status.text = "● LOCAL"
	_source_status.add_theme_color_override("font_color", ThemeFactory.TEXT_FAINT)
	_offline_chip_label.text = "OFFLINE"
	_offline_chip_label.add_theme_color_override("font_color", ThemeFactory.AMBER)
	_offline_chip.tooltip_text = "Connection status: the bundled LOCAL catalog is active."
	_refresh_server_chip()


func _is_remote_level(level: Dictionary) -> bool:
	var payload := str(level.get("payload", ""))
	return payload.begins_with("https://") or payload.begins_with("http://")


func _host_of(url: String) -> String:
	var u := url.strip_edges().trim_suffix("/")
	if u.contains("://"):
		var rest := u.split("://", true, 1)[1]
		return rest.get_slice("/", 0)
	return u


# --------------------------------------------------------------------------
# HTTPRequest-backed fetchers (tests and captures inject fakes instead)
# --------------------------------------------------------------------------

func _make_http_fetcher() -> Callable:
	return Callable(self, "_http_fetch")


func _http_fetch(url: String, done: Callable) -> void:
	var http := HTTPRequest.new()
	http.timeout = 10.0
	add_child(http)
	http.request_completed.connect(
		func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
			http.queue_free()
			done.call({
				"ok": result == HTTPRequest.RESULT_SUCCESS,
				"status": code,
				"body": body.get_string_from_utf8(),
				"error": "" if result == HTTPRequest.RESULT_SUCCESS else _http_result_text(result),
			}))
	var err := http.request(url)
	if err != OK:
		http.queue_free()
		done.call({"ok": false, "status": 0, "body": "", "error": "Request failed (%s)" % error_string(err)})


func _make_http_payload_fetcher() -> Callable:
	return Callable(self, "_http_download_payload")


func _http_download_payload(url: String, cache_path: String, on_progress: Callable, done: Callable) -> void:
	DirAccess.make_dir_recursive_absolute(cache_path.get_base_dir())
	if FileAccess.file_exists(cache_path):
		DirAccess.remove_absolute(cache_path)
	var started := Time.get_ticks_msec()
	var http := HTTPRequest.new()
	http.timeout = 20.0
	http.download_file = cache_path
	add_child(http)

	var poll := Timer.new()
	poll.wait_time = 0.2
	poll.timeout.connect(func() -> void:
		if is_instance_valid(http):
			on_progress.call({
				"bytes": _file_size(cache_path),
				"elapsed": (Time.get_ticks_msec() - started) / 1000.0,
			}))
	add_child(poll)
	poll.start()

	http.request_completed.connect(
		func(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
			poll.stop()
			poll.queue_free()
			var bytes := _file_size(cache_path)
			on_progress.call({"bytes": bytes, "elapsed": (Time.get_ticks_msec() - started) / 1000.0})
			if result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300:
				done.call({"ok": true, "status": code, "path": cache_path, "error": ""})
			else:
				if FileAccess.file_exists(cache_path):
					DirAccess.remove_absolute(cache_path)
				var reason := _http_result_text(result) if result != HTTPRequest.RESULT_SUCCESS \
					else "HTTP %d" % code
				done.call({"ok": false, "status": code, "path": "", "error": reason})
			http.queue_free())

	var err := http.request(url)
	if err != OK:
		poll.stop()
		poll.queue_free()
		http.queue_free()
		done.call({"ok": false, "status": 0, "path": "", "error": "Request failed (%s)" % error_string(err)})


func _http_result_text(result: int) -> String:
	match result:
		HTTPRequest.RESULT_CANT_CONNECT:
			return "Cannot connect."
		HTTPRequest.RESULT_CANT_RESOLVE:
			return "Cannot resolve host."
		HTTPRequest.RESULT_CONNECTION_ERROR:
			return "Connection error."
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "TLS handshake failed."
		HTTPRequest.RESULT_NO_RESPONSE:
			return "No response."
		HTTPRequest.RESULT_TIMEOUT:
			return "Request timed out."
		_:
			return "Network error (%d)." % result


func _make_http_uploader() -> Callable:
	return Callable(self, "_http_post_level")


## POSTs the publish request as JSON.
func _http_post_level(request: Dictionary, done: Callable) -> void:
	var http := HTTPRequest.new()
	http.timeout = 30.0
	add_child(http)
	http.request_completed.connect(
		func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
			http.queue_free()
			done.call({
				"ok": result == HTTPRequest.RESULT_SUCCESS,
				"status": code,
				"body": body.get_string_from_utf8(),
				"error": "" if result == HTTPRequest.RESULT_SUCCESS else _http_result_text(result),
			}))
	var err := http.request(str(request.get("url", "")), request.get("headers", PackedStringArray()),
		HTTPClient.METHOD_POST, str(request.get("body", "")))
	if err != OK:
		http.queue_free()
		done.call({"ok": false, "status": 0, "body": "", "error": "Request failed (%s)" % error_string(err)})


func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var n := f.get_length()
	f.close()
	return n


func _play_selected() -> void:
	_play_level(_selected_level())


func _play_level(level: Dictionary) -> void:
	if level.is_empty():
		return
	var id := String(level.get("id", ""))
	if _state == null or not _state.is_installed(id):
		_notify("Install this level first.")
		return
	var target: String = _state.installed_path(id)
	App.load_path(target)
	if App.current_path != target:
		_notify("The installed copy could not be loaded.")
		return
	_notify("Opening %s in the editor..." % String(level.get("title", "")))
	if ResourceLoader.exists(EDITOR_SHELL):
		get_tree().change_scene_to_file(EDITOR_SHELL)
	else:
		_show_preview(level, App.project)


func _confirm_remove() -> void:
	var level := _selected_level()
	if level.is_empty():
		return
	_show_modal("Remove %s?" % String(level.get("title", "")),
		"The installed copy is deleted from project storage. You can install it again from this catalog.",
		"REMOVE", Callable(self, "_do_remove_selected"), {"danger": true})


func _do_remove_selected() -> void:
	var level := _selected_level()
	if level.is_empty() or _installer == null:
		return
	var err: Error = _installer.remove(String(level.get("id", "")))
	if err == OK:
		_notify("Removed %s." % String(level.get("title", "")))
	else:
		_notify("Remove failed (%s)." % error_string(err))
	_refresh_list()


func _go_back() -> void:
	if ResourceLoader.exists(MAIN_MENU):
		get_tree().change_scene_to_file(MAIN_MENU)
	else:
		_notify("Main menu is not available in this build.")


func _notify(text: String) -> void:
	if _notice == null:
		return
	_notice.text = text
	if _notice_tween != null and _notice_tween.is_valid():
		_notice_tween.kill()
	_notice_tween = create_tween()
	_notice_tween.tween_interval(3.5)
	_notice_tween.tween_callback(func() -> void:
		if is_instance_valid(_notice):
			_notice.text = "")


# --------------------------------------------------------------------------
# Preview fallback (no editor shell in this build)
# --------------------------------------------------------------------------

func _show_preview(level: Dictionary, project: ProjectData) -> void:
	if project == null:
		return
	var scripts := ", ".join(PackedStringArray(project.script_names()))
	var body := "%s\n\n%s\n\nScripts: %s" % [project.summary(), String(level.get("description", "")), scripts]
	_show_modal("Preview · %s" % String(level.get("title", "")), body, "CLOSE", Callable(), {"single": true})


# --------------------------------------------------------------------------
# Modal
# --------------------------------------------------------------------------

func _build_modal() -> void:
	_modal = Control.new()
	_modal.name = "Modal"
	_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.visible = false
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal.z_index = 100
	add_child(_modal)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.05, 0.76)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal.add_child(center)

	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(480, 0)
	center.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	card.add_child(col)

	_modal_title = _label("", "H2")
	_modal_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_modal_title)

	_modal_body = _label("", "Dim")
	_modal_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_modal_body)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)

	_modal_cancel = Button.new()
	_modal_cancel.text = "CANCEL"
	_modal_cancel.theme_type_variation = "GhostButton"
	_modal_cancel.pressed.connect(_hide_modal)
	row.add_child(_modal_cancel)

	_modal_confirm = Button.new()
	_modal_confirm.text = "OK"
	_modal_confirm.theme_type_variation = "PrimaryButton"
	_modal_confirm.pressed.connect(_on_modal_confirm)
	row.add_child(_modal_confirm)


func _show_modal(title: String, body: String, confirm_text: String, action: Callable,
		opts := {}) -> void:
	_modal_return_focus = get_viewport().gui_get_focus_owner()
	_modal_title.text = title
	_modal_body.text = body
	_modal_body.visible = body != ""
	_modal_confirm.text = confirm_text
	_modal_action = action
	_style_confirm(bool(opts.get("danger", false)))
	var single := bool(opts.get("single", false))
	_modal_cancel.visible = not single
	_modal.visible = true
	if single:
		_modal_confirm.grab_focus()
	else:
		_modal_cancel.grab_focus()


func _hide_modal() -> void:
	_modal.visible = false
	_modal_action = Callable()
	if _modal_return_focus != null and is_instance_valid(_modal_return_focus) \
			and _modal_return_focus.is_inside_tree():
		_modal_return_focus.grab_focus()
	_modal_return_focus = null


func _on_modal_confirm() -> void:
	var action := _modal_action
	_hide_modal()
	if action.is_valid():
		action.call()


func _style_confirm(danger: bool) -> void:
	for state_name in ["normal", "hover", "pressed", "focus"]:
		_modal_confirm.remove_theme_stylebox_override(state_name)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		_modal_confirm.remove_theme_color_override(color_name)
	if not danger:
		return
	_modal_confirm.add_theme_stylebox_override("normal", _flat_box(ThemeFactory.RED, 8, ThemeFactory.RED, 1, 14, 8))
	_modal_confirm.add_theme_stylebox_override("hover", _flat_box(ThemeFactory.RED.lightened(0.12), 8, ThemeFactory.RED, 1, 14, 8))
	_modal_confirm.add_theme_stylebox_override("pressed", _flat_box(ThemeFactory.RED.darkened(0.15), 8, ThemeFactory.RED, 1, 14, 8))
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		_modal_confirm.add_theme_color_override(color_name, ThemeFactory.INK)


# --------------------------------------------------------------------------
# Publish
# --------------------------------------------------------------------------

func _build_publish_modal() -> void:
	_publish_modal = Control.new()
	_publish_modal.name = "PublishModal"
	_publish_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_publish_modal.visible = false
	_publish_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_publish_modal.z_index = 120
	add_child(_publish_modal)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.05, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_publish_modal.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_publish_modal.add_child(center)

	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(660, 0)
	center.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 7)
	card.add_child(col)

	col.add_child(UiKit.section_header("Publish level", ThemeFactory.MINT))

	_publish_hint = _label("", "Faint", 12)
	_publish_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_publish_hint)

	_publish_title = _form_field(col, "TITLE", "Level title")
	_publish_title.text_changed.connect(_on_publish_title_changed)

	var id_box := VBoxContainer.new()
	id_box.add_theme_constant_override("separation", 2)
	col.add_child(id_box)
	id_box.add_child(_label("ID (URL SLUG)", "SectionLabel"))
	_publish_id = _line_edit("lowercase a-z 0-9 _ -")
	_publish_id.text_changed.connect(func(_text: String) -> void:
		if not _publish_syncing_id:
			_publish_id_edited = true)
	id_box.add_child(_publish_id)

	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", 10)
	col.add_child(pair)
	_publish_author = _form_field(pair, "AUTHOR", "your handle", false, true)
	_publish_version = _form_field(pair, "VERSION", "1.0", false, true)

	var pair2 := HBoxContainer.new()
	pair2.add_theme_constant_override("separation", 10)
	col.add_child(pair2)
	_publish_category = _form_field(pair2, "CATEGORY", "Arcade", false, true)
	_publish_tags = _form_field(pair2, "TAGS", "comma, separated", false, true)

	_publish_desc = _form_field(col, "DESCRIPTION", "What is it? How does it play?")

	_publish_url = _form_field(col, "SERVER URL", "https://levels.example.dev")
	_publish_url.text_changed.connect(func(_text: String) -> void: _update_publish_hint())

	_publish_status = _label("", "Dim", 12)
	_publish_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_publish_status)

	_publish_share_panel = PanelContainer.new()
	_publish_share_panel.theme_type_variation = "Raised"
	_publish_share_panel.visible = false
	col.add_child(_publish_share_panel)
	var share_col := VBoxContainer.new()
	share_col.add_theme_constant_override("separation", 3)
	_publish_share_panel.add_child(share_col)
	var share_tag := _label("LEVEL UPLOADED · SHARE THIS CODE", "SectionLabel", 11)
	share_tag.add_theme_color_override("font_color", ThemeFactory.MINT)
	share_col.add_child(share_tag)
	_publish_share_code = _label("EZ-....-....", "Mono", 22)
	_publish_share_code.add_theme_color_override("font_color", ThemeFactory.MINT)
	share_col.add_child(_publish_share_code)
	var share_row := HBoxContainer.new()
	share_row.add_theme_constant_override("separation", 8)
	share_col.add_child(share_row)
	_publish_share_server = _label("", "MonoSmall", 11)
	_publish_share_server.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_publish_share_server.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	share_row.add_child(_publish_share_server)
	_publish_share_copy = Button.new()
	_publish_share_copy.text = "COPY"
	_publish_share_copy.theme_type_variation = "GhostButton"
	_publish_share_copy.pressed.connect(_copy_share_text)
	share_row.add_child(_publish_share_copy)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(row)

	_publish_play = Button.new()
	_publish_play.text = "PLAY"
	_publish_play.theme_type_variation = "PrimaryButton"
	_publish_play.visible = false
	_publish_play.pressed.connect(_publish_play_level)
	row.add_child(_publish_play)

	_publish_cancel = Button.new()
	_publish_cancel.text = "CANCEL"
	_publish_cancel.theme_type_variation = "GhostButton"
	_publish_cancel.pressed.connect(_close_publish)
	row.add_child(_publish_cancel)

	_publish_btn = Button.new()
	_publish_btn.text = "PUBLISH"
	_publish_btn.theme_type_variation = "PrimaryButton"
	_publish_btn.custom_minimum_size = Vector2(120, 34)
	_publish_btn.pressed.connect(_publish_submit)
	row.add_child(_publish_btn)


func _line_edit(placeholder := "") -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	edit.custom_minimum_size = Vector2(0, 32)
	edit.max_length = 512
	edit.add_theme_color_override("font_placeholder_color", ThemeFactory.TEXT_FAINT)
	return edit


func _form_field(parent: Control, title: String, placeholder := "", secret := false,
		expand := false) -> LineEdit:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	if expand:
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	box.add_child(_label(title, "SectionLabel"))
	var edit := _line_edit(placeholder)
	edit.secret = secret
	box.add_child(edit)
	return edit


func _open_publish() -> void:
	if _publish_modal == null:
		return
	# Installed online levels may not be republished as-is.
	var blocking: Dictionary = _origin_for_publish()
	if not blocking.is_empty():
		_show_modal("Can't republish an online level",
			"\"%s\" was installed from %s. Copy it to local first to make it your own, then publish." % [
				App.project.project_name if App.project != null else blocking.get("id", ""),
				_host_of(str(blocking.get("source_url", "")))],
			"COPY TO LOCAL", Callable(self, "_copy_current_to_local"))
		return
	var cfg := PublisherScript.read_config(_state.path)
	var project_name := App.project.project_name if App.project != null else "Untitled"
	_publish_title.text = project_name
	_publish_syncing_id = true
	_publish_id.text = PublisherScript.slugify(project_name)
	_publish_syncing_id = false
	_publish_id_edited = false
	_publish_author.text = str(cfg["author"])
	_publish_desc.text = ""
	_publish_category.text = _category if _category != Model.ALL_CATEGORIES else "Arcade"
	_publish_tags.text = ""
	_publish_version.text = "1.0"
	_publish_url.text = _remote_base if _remote_base != "" else str(cfg["catalog_url"])
	_publish_status.text = ""
	_publish_status.remove_theme_color_override("font_color")
	_publish_play.visible = false
	_publish_btn.disabled = false
	_publish_busy = false
	_publish_modal.visible = true
	_update_publish_hint()
	_wire_publish_focus()
	_publish_title.grab_focus()
	_publish_title.select_all()


func _close_publish() -> void:
	if _publish_modal != null:
		_publish_modal.visible = false
	if _rows.has(_selected_id):
		(_rows[_selected_id] as Control).grab_focus()
	elif _search != null:
		_search.grab_focus()


# --------------------------------------------------------------------------
# Origins: republish guard + copy to local
# --------------------------------------------------------------------------

## Origin of the currently open project (by path), {} when it is a plain
## local project.
func _origin_for_publish() -> Dictionary:
	if _state == null or App.current_path == "":
		return {}
	return _state.origin_for_path(App.current_path)


func _copy_current_to_local() -> void:
	var origin: Dictionary = _origin_for_publish()
	if origin.is_empty():
		_notify("This project is not an installed online level.")
		return
	_copy_origin_to_local(origin)


func _copy_selected_to_local() -> void:
	var level := _selected_level()
	if level.is_empty():
		return
	var id := str(level.get("id", ""))
	var origin: Dictionary = _state.origin_for(id) if _state != null else {}
	if origin.is_empty():
		_notify("This level is not an online copy.")
		return
	origin["id"] = id
	_copy_origin_to_local(origin)


func _copy_origin_to_local(origin: Dictionary) -> void:
	var result: Dictionary = _installer.copy_to_local(str(origin.get("id", "")))
	if not bool(result.get("ok", false)):
		_notify("Copy failed: %s" % str(result.get("error", "unknown")))
		return
	var new_path := str(result.get("path", ""))
	_notify("Copied to %s - you can publish it now." % new_path.get_file())
	App.load_path(new_path)
	_refresh_list()


## Adds a server to SOURCES when publishing to a URL that is not listed yet.
func _ensure_source(url: String) -> void:
	var clean := SourceScript.normalize_base(url)
	if clean == "":
		return
	for source in _sources:
		if str(source.get("url", "")) == clean:
			return
	_sources.append({"label": SourceScript.label_for_url(clean), "url": clean})
	SourceScript.save_sources(_state.path, _sources)
	_hub.sources = _sources
	_refresh_server_chip()


func _on_publish_title_changed(text: String) -> void:
	if _publish_syncing_id or _publish_id_edited:
		return
	_publish_syncing_id = true
	_publish_id.text = PublisherScript.slugify(text)
	_publish_syncing_id = false


func _update_publish_hint() -> void:
	if _publish_hint == null:
		return
	if App.project == null:
		_publish_hint.text = "No project is open. Open a project first."
		return
	var url := _publish_url.text.strip_edges() if _publish_url != null else ""
	if url == "":
		_publish_hint.text = "No server set yet. Enter the Server URL below, or use EDIT SERVER in the header. LOCAL browsing keeps working."
	else:
		_publish_hint.text = "Publishing “%s” to %s · the project is packaged as a .ezp and uploaded as JSON." % [
			App.project.project_name, _host_of(url)]


func _publish_submit() -> void:
	if _publish_busy:
		return
	if App.project == null:
		_set_publish_status("No project is open.", "error")
		return
	var url := SourceScript.normalize_base(_publish_url.text)
	if url == "":
		_set_publish_status("No server URL yet - enter one below or use EDIT SERVER.", "error")
		_publish_url.grab_focus()
		return
	if not SourceScript.is_valid_base(url):
		_set_publish_status("Server URL must be http(s):// or a local path.", "error")
		_publish_url.grab_focus()
		return
	var id := PublisherScript.slugify(_publish_id.text)
	_publish_syncing_id = true
	_publish_id.text = id
	_publish_syncing_id = false
	var author := _publish_author.text.strip_edges()

	var cfg_err := PublisherScript.save_config(_state.path, {
		"catalog_url": url, "author": author,
	})
	if cfg_err != OK:
		_set_publish_status("Could not save the server settings (%s)." % error_string(cfg_err), "error")
		return
	_remote_base = url
	_source.base_url = url
	_update_source_ui()
	_refresh_server_chip()
	_ensure_source(url)

	_publish_busy = true
	_publish_btn.disabled = true
	_publish_play.visible = false
	_set_publish_status("Packaging project…", "dim")
	var packaged := PublisherScript.package_project(App.io, App.project)
	if not bool(packaged["ok"]):
		_publish_busy = false
		_publish_btn.disabled = false
		_set_publish_status(str(packaged["error"]), "error")
		return
	var meta := {
		"id": id,
		"title": _publish_title.text,
		"author": author,
		"description": _publish_desc.text,
		"category": _publish_category.text,
		"tags": _publish_tags.text,
		"version": _publish_version.text,
		"base_url": url,
	}
	_set_publish_status("Sending to %s …" % _host_of(url), "amber")
	_publisher.base_url = url
	var bytes: PackedByteArray = packaged["bytes"]
	_publisher.publish(meta, bytes, func(result: Dictionary) -> void:
		_on_publish_done(result, meta, bytes))


func _on_publish_done(result: Dictionary, meta: Dictionary, bytes: PackedByteArray) -> void:
	_publish_busy = false
	_publish_btn.disabled = false
	var id := str(result.get("id", meta["id"]))
	if not bool(result.get("ok", false)):
		_set_publish_status(str(result.get("error", "Publish failed.")), "error")
		return
	_published_id = id
	_set_publish_status("Published %s · installed locally · PLAY is ready." % id, "ok")

	# Mark the published level installed: reuse the current project file, or
	# save a copy into project storage when it has never been saved.
	var install_path := App.current_path
	if install_path == "" or not FileAccess.file_exists(install_path):
		install_path = _unique_install_path(App.project.project_name)
		if App.io.save(App.project, install_path) != OK:
			install_path = ""
	if install_path != "":
		_state.set_installed(id, install_path)
		_state.save_state()

	_upsert_level({
		"id": id,
		"title": str(meta["title"]).strip_edges(),
		"author": str(meta["author"]).strip_edges(),
		"category": str(meta["category"]).strip_edges() if str(meta["category"]).strip_edges() != "" else "Misc",
		"description": str(meta["description"]).strip_edges(),
		"tags": PublisherScript.normalize_tags(meta["tags"]),
		"likes": 0,
		"size_kb": maxi(1, int(ceil(bytes.size() / 1024.0))),
		"updated": Time.get_date_string_from_system(),
		"version": str(meta["version"]).strip_edges(),
		"payload": SourceScript.resolve_payload(_remote_base, "levels/%s.ezp" % id),
		"source_url": _remote_base,
		"source_label": SourceScript.label_for_url(_remote_base),
	})
	_publish_play.visible = true
	_publish_play.text = "PLAY %s" % id
	_publish_share_panel.visible = true
	_publish_share_code.text = Model.share_code(id)
	_publish_share_server.text = _remote_base if _remote_base != "" else "local project"
	_publish_share_server.tooltip_text = _publish_share_server.text
	_wire_publish_focus()
	_publish_play.grab_focus()


## Copies the code (and the server URL, so it can be posted on a forum).
func _copy_share_text() -> void:
	var code := _publish_share_code.text
	var server := _publish_share_server.text
	var text := code if server == "" or server == "local project" else "%s  ·  %s" % [code, server]
	DisplayServer.clipboard_set(text)
	_set_publish_status("Copied %s" % text, "ok")


func _publish_play_level() -> void:
	var id := _published_id
	_close_publish()
	var level := _level_by_id(id)
	if level.is_empty():
		return
	_selected_id = id
	_refresh_detail()
	_play_level(level)


func _upsert_level(entry: Dictionary) -> void:
	var id := str(entry.get("id", ""))
	var replaced := false
	for i in _remote_catalog.size():
		if str(_remote_catalog[i].get("id", "")) == id:
			_remote_catalog[i] = entry
			replaced = true
			break
	if not replaced:
		_remote_catalog.append(entry)
	if _source_mode == "online":
		_catalog = _remote_catalog
		_refresh_categories()
		_refresh_list()
		_selected_id = id
		_refresh_detail()


func _set_publish_status(text: String, tone := "dim") -> void:
	if _publish_status == null:
		return
	_publish_status.text = text
	var color := ThemeFactory.TEXT_DIM
	match tone:
		"ok":
			color = ThemeFactory.MINT
		"error":
			color = ThemeFactory.RED
		"amber":
			color = ThemeFactory.AMBER
	_publish_status.add_theme_color_override("font_color", color)
	if tone != "dim":
		_notify(text)


func _wire_publish_focus() -> void:
	var ring: Array[Control] = [
		_publish_title, _publish_id, _publish_author, _publish_version,
		_publish_category, _publish_tags, _publish_desc, _publish_url,
		_publish_cancel, _publish_btn,
	]
	if _publish_play.visible:
		ring.insert(ring.size() - 2, _publish_play)
	for i in ring.size():
		ring[i].focus_next = ring[i].get_path_to(ring[(i + 1) % ring.size()])
		ring[i].focus_previous = ring[i].get_path_to(ring[(i - 1 + ring.size()) % ring.size()])


func _unique_install_path(display_name: String) -> String:
	if App.io != null and App.io.has_method("unique_path"):
		return str(App.io.call("unique_path", display_name))
	var root := App.io.ensure_projects_root() if App.io != null else "user://projects/ezcode"
	var base := str(display_name).strip_edges().to_snake_case()
	if base == "":
		base = "level"
	var candidate := root.path_join(base + ".ezp")
	var n := 2
	while FileAccess.file_exists(candidate):
		candidate = root.path_join("%s_%d.ezp" % [base, n])
		n += 1
	return candidate


# --------------------------------------------------------------------------
# Focus
# --------------------------------------------------------------------------

func _wire_focus() -> void:
	if not is_inside_tree():
		return
	var ring: Array[Control] = []
	if _search != null:
		ring.append(_search)
	for key in Model.SORT_KEYS:
		var k := String(key)
		if _sort_buttons.has(k):
			ring.append(_sort_buttons[k])
	if _category_button != null:
		ring.append(_category_button)
	var row_ids: Array = _rows.keys()
	for id in row_ids:
		ring.append(_rows[id])
	for button in [_install_btn, _play_btn, _remove_btn, _like_btn]:
		if button != null:
			ring.append(button)
	if _back_btn != null:
		ring.append(_back_btn)
	if ring.is_empty():
		return

	for i in ring.size():
		var control := ring[i]
		control.focus_next = control.get_path_to(ring[(i + 1) % ring.size()])
		control.focus_previous = control.get_path_to(ring[(i - 1 + ring.size()) % ring.size()])

	var first_row: Control = _rows[row_ids[0]] if not row_ids.is_empty() else null
	var last_row: Control = _rows[row_ids[row_ids.size() - 1]] if not row_ids.is_empty() else null

	if _search != null:
		_search.focus_neighbor_top = _search.get_path_to(_back_btn)
		_search.focus_neighbor_bottom = _search.get_path_to(first_row if first_row != null else _back_btn)
	for key in Model.SORT_KEYS:
		var k := String(key)
		if not _sort_buttons.has(k):
			continue
		var chip: Control = _sort_buttons[k]
		chip.focus_neighbor_top = chip.get_path_to(_back_btn)
		chip.focus_neighbor_bottom = chip.get_path_to(first_row if first_row != null else _back_btn)
	if _category_button != null:
		_category_button.focus_neighbor_top = _category_button.get_path_to(_back_btn)
		_category_button.focus_neighbor_bottom = _category_button.get_path_to(first_row if first_row != null else _back_btn)

	for i in row_ids.size():
		var row: Control = _rows[row_ids[i]]
		var up: Control = _rows[row_ids[i - 1]] if i > 0 else _search
		var down: Control = _rows[row_ids[i + 1]] if i < row_ids.size() - 1 else _install_btn
		row.focus_neighbor_top = row.get_path_to(up)
		row.focus_neighbor_bottom = row.get_path_to(down)
		row.focus_neighbor_left = row.get_path_to(_search)
		row.focus_neighbor_right = row.get_path_to(_install_btn)

	for button in [_install_btn, _play_btn, _remove_btn, _like_btn]:
		if button == null:
			continue
		button.focus_neighbor_left = button.get_path_to(_rows.get(_selected_id, _search))
		if last_row != null:
			button.focus_neighbor_top = button.get_path_to(last_row)
	if _back_btn != null:
		_back_btn.focus_neighbor_bottom = _back_btn.get_path_to(_search)


func _focus_first() -> void:
	if not is_inside_tree():
		return
	if get_viewport().gui_get_focus_owner() != null:
		return
	for id in _rows:
		(_rows[id] as Control).grab_focus()
		return
	if _search != null:
		_search.grab_focus()


func _focus_list_first() -> void:
	if _rows.is_empty():
		if _search != null:
			_search.grab_focus()
		return
	var first_id: String = String(_rows.keys()[0])
	(_rows[first_id] as Control).grab_focus()


# --------------------------------------------------------------------------
# Input
# --------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if _server_modal != null and _server_modal.visible:
		if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"btn_cancel"):
			_close_server_modal()
			get_viewport().set_input_as_handled()
		return

	if _publish_modal != null and _publish_modal.visible:
		if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"btn_cancel"):
			_close_publish()
			get_viewport().set_input_as_handled()
		return

	if _modal != null and _modal.visible:
		if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"btn_cancel"):
			_hide_modal()
			get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"btn_cancel"):
		if _search != null and _search.has_focus() and _search.text != "":
			_search.text = ""
			_on_search_changed("")
			get_viewport().set_input_as_handled()
			return
		if _downloading:
			_cancel_download()
			get_viewport().set_input_as_handled()
			return
		var owner := get_viewport().gui_get_focus_owner()
		if _detail_owns(owner) and _rows.has(_selected_id):
			(_rows[_selected_id] as Control).grab_focus()
			get_viewport().set_input_as_handled()
			return
		_go_back()
		get_viewport().set_input_as_handled()
		return

	var focus_owner := get_viewport().gui_get_focus_owner()
	if focus_owner is LineEdit:
		return
	if event.is_action_pressed(&"btn_tools"):
		_toggle_like()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"btn_run"):
		_play_selected()
		get_viewport().set_input_as_handled()


func _detail_owns(owner: Control) -> bool:
	if owner == null:
		return false
	for button in [_install_btn, _play_btn, _remove_btn, _like_btn, _download_skip]:
		if button != null and (owner == button or button.is_ancestor_of(owner)):
			return true
	return false


# --------------------------------------------------------------------------
# Capture hooks (--extra=...)
# --------------------------------------------------------------------------

func _apply_debug_extra() -> void:
	var extra := String(App.debug_flags.get("extra", ""))
	match extra:
		"detail":
			_select_index(1)
			_focus_control.call_deferred(_install_btn)
		"search":
			if _search != null:
				_search.text = "star"
				_on_search_changed("star")
				_search.grab_focus.call_deferred()
		"downloading":
			_select_index(0)
			_show_frozen_download(0.62)
		"online":
			_apply_online_capture()
		"online_error":
			_remote_base = _remote_base if _remote_base != "" else "https://levels.example.dev"
			_source.base_url = _remote_base
			_fallback_to_local("Cannot resolve host (levels.example.dev).")
		"publish":
			_apply_publish_capture()
		"sources", "server_url":
			_apply_sources_capture()
		"empty_server":
			_apply_empty_server_capture()
		"share_code":
			_apply_share_capture()
		"empty":
			if _search != null:
				_search.text = "zzzz"
				_on_search_changed("zzzz")


## --extra=online: the ONLINE source state with sample data, no network.
func _apply_online_capture() -> void:
	_remote_base = _remote_base if _remote_base != "" else "https://levels.example.dev"
	_sources = [{"label": "Community", "url": _remote_base}]
	_hub.sources = _sources
	_source.base_url = _remote_base
	var raw: Array = []
	for level in _local_catalog:
		var copy: Dictionary = level.duplicate(true)
		copy["payload"] = Model.join_url(_remote_base, "levels/%s.ezp" % str(level.get("id", "")))
		raw.append(copy)
	raw.append({
		"id": "orbit_kitchen", "title": "Orbit Kitchen", "author": "gravitychef",
		"category": "Puzzle",
		"description": "Cook in zero-g: flip pancakes around a black hole and plate them before the orbit decays.",
		"tags": ["Puzzle", "Space", "Cozy"], "likes": 88, "size_kb": 3,
		"updated": "2026-12-01", "version": "0.4",
	})
	var levels := Model.parse_catalog(raw, _remote_base)
	_apply_sources_result({
		"levels": levels,
		"statuses": {_remote_base: {"label": "Community", "status": "online",
			"count": levels.size(), "error": ""}},
		"online": 1, "empty": 0, "errors": 0, "no_sources": false, "all_empty": false,
	})
	_notify("Sample ONLINE catalog for this capture - no network was used.")


## --extra=sources: the SOURCES manager with one of each status.
func _apply_sources_capture() -> void:
	_sources = [
		{"label": "Community", "url": "https://levels.example.dev"},
		{"label": "Club", "url": "http://10.0.0.4:8080"},
		{"label": "USB stick", "url": "/media/usb/levels"},
	]
	_source_statuses = {
		"https://levels.example.dev": {"label": "Community", "status": "online", "count": 12, "error": ""},
		"http://10.0.0.4:8080": {"label": "Club", "status": "empty", "count": 0, "error": ""},
		"/media/usb/levels": {"label": "USB stick", "status": "error", "count": 0, "error": "Cannot connect"},
	}
	_remote_base = "https://levels.example.dev"
	_refresh_server_chip()
	_open_server_modal()


## --extra=empty_server: an ONLINE source that answers with zero levels.
func _apply_empty_server_capture() -> void:
	_sources = [{"label": "Test Server", "url": "https://empty.example"}]
	_hub.sources = _sources
	_hub.fetcher = func(_url: String, done: Callable) -> void:
		done.call({"ok": true, "status": 200, "body": "{\"levels\": []}"})
	_remote_base = "https://empty.example"
	_refresh_server_chip()
	_start_online_fetch()


## --extra=share_code: the post-publish sharing panel with sample data.
func _apply_share_capture() -> void:
	_open_publish()
	var id := "neon_runner"
	_published_id = id
	_publish_share_panel.visible = true
	_publish_share_code.text = Model.share_code(id)
	_publish_share_server.text = "https://levels.example.dev"
	_publish_share_server.tooltip_text = _publish_share_server.text
	_publish_play.visible = true
	_publish_play.text = "PLAY %s" % id
	_set_publish_status("Published %s · installed locally · PLAY is ready." % id, "ok")
	_wire_publish_focus()


## --extra=publish: open the publish form with demo values, nothing is sent.
func _apply_publish_capture() -> void:
	_open_publish()
	_publish_author.text = "yoshi"
	_publish_desc.text = "Neon paddle duel with a glowing ball, power-ups and local two-player."
	_publish_category.text = "Arcade"
	_publish_tags.text = "Arcade, Pong, Two-player"
	_publish_version.text = "1.0"
	_publish_url.text = "https://levels.example.dev"
	_update_publish_hint()


func _select_index(index: int) -> void:
	if _filtered.is_empty():
		return
	var level: Dictionary = _filtered[clampi(index, 0, _filtered.size() - 1)]
	_select(String(level.get("id", "")))


## Deterministic mid-download state for screenshots: no tween, no install.
func _show_frozen_download(progress: float) -> void:
	var level := _selected_level()
	if level.is_empty():
		return
	_download_level_id = String(level.get("id", ""))
	_downloading = true
	_download_panel.visible = true
	_download_skip.visible = false
	_set_download_progress(progress)
	_install_btn.disabled = true


func _focus_control(control: Control) -> void:
	if control != null and control.is_inside_tree() and not control.disabled:
		control.grab_focus()


# --------------------------------------------------------------------------
# Small helpers
# --------------------------------------------------------------------------

func _label(text: String, variation := "", font_size := 0) -> Label:
	var label := Label.new()
	label.text = text
	if variation != "":
		label.theme_type_variation = variation
	if font_size > 0:
		label.add_theme_font_size_override("font_size", font_size)
	return label


func _flat_box(bg: Color, radius: int, border: Color, border_w: int,
		pad_h := 0, pad_v := 0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(radius)
	box.set_border_width_all(border_w)
	box.border_color = border
	box.content_margin_left = pad_h
	box.content_margin_right = pad_h
	box.content_margin_top = pad_v
	box.content_margin_bottom = pad_v
	box.anti_aliasing = true
	return box


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _ignore_mouse_children(node: Node) -> void:
	for child in node.get_children():
		if child is Control:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ignore_mouse_children(child)


# --------------------------------------------------------------------------
# Server URL editor
# --------------------------------------------------------------------------

func _build_server_modal() -> void:
	_server_modal = Control.new()
	_server_modal.name = "ServerModal"
	_server_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_server_modal.visible = false
	_server_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_server_modal.z_index = 130
	add_child(_server_modal)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.05, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_server_modal.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_server_modal.add_child(center)

	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(760, 0)
	center.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	card.add_child(col)

	col.add_child(UiKit.section_header("Sources", ThemeFactory.CYAN))

	_editor_hint = _label("Levels from every source are merged. An empty catalog is EMPTY, not an error. Use http(s):// URLs or local paths.", "Faint", 12)
	_editor_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_editor_hint)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 250)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_editor_list = VBoxContainer.new()
	_editor_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_editor_list)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)

	var add_btn := Button.new()
	add_btn.text = "+ ADD SOURCE"
	add_btn.theme_type_variation = "GhostButton"
	add_btn.pressed.connect(_add_editor_row)
	row.add_child(add_btn)

	var row_spacer := Control.new()
	row_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(row_spacer)

	_server_cancel_btn = Button.new()
	_server_cancel_btn.text = "CANCEL"
	_server_cancel_btn.theme_type_variation = "GhostButton"
	_server_cancel_btn.pressed.connect(_close_server_modal)
	row.add_child(_server_cancel_btn)

	_server_save_btn = Button.new()
	_server_save_btn.text = "SAVE"
	_server_save_btn.theme_type_variation = "PrimaryButton"
	_server_save_btn.custom_minimum_size = Vector2(100, 34)
	_server_save_btn.pressed.connect(_save_sources_from_editor)
	row.add_child(_server_save_btn)


func _open_server_modal() -> void:
	if _server_modal == null:
		return
	_editor_hint.text = "Levels from every source are merged. An empty catalog is EMPTY, not an error. Use http(s):// URLs or local paths."
	_editor_hint.add_theme_color_override("font_color", ThemeFactory.TEXT_FAINT)
	_editor_rows.clear()
	for source in _sources:
		var url := str(source.get("url", ""))
		var status: Dictionary = _source_statuses.get(url, {}) if _source_statuses.get(url) is Dictionary else {}
		_editor_rows.append({
			"label": str(source.get("label", "")),
			"url": url,
			"status": _status_text(status),
			"tone": _status_tone(status),
		})
	if _editor_rows.is_empty():
		_editor_rows.append({"label": "", "url": "", "status": "", "tone": "dim"})
	_rebuild_editor_rows()
	_server_modal.visible = true
	_wire_server_focus()


func _close_server_modal() -> void:
	if _server_modal != null:
		_server_modal.visible = false
	if _server_btn != null:
		_server_btn.grab_focus()


# --------------------------------------------------------------------------
# Source rows
# --------------------------------------------------------------------------

func _rebuild_editor_rows() -> void:
	if _editor_list == null:
		return
	for child in _editor_list.get_children():
		_editor_list.remove_child(child)
		child.queue_free()
	for i in _editor_rows.size():
		_editor_list.add_child(_editor_row(i))
	_wire_server_focus()


func _editor_row(index: int) -> Control:
	var entry: Dictionary = _editor_rows[index]
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Raised"
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	panel.add_child(box)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)

	var label_edit := _line_edit("Label")
	label_edit.text = str(entry["label"])
	label_edit.custom_minimum_size = Vector2(120, 30)
	label_edit.text_changed.connect(func(text: String) -> void:
		if index < _editor_rows.size():
			_editor_rows[index]["label"] = text)
	row.add_child(label_edit)

	var url_edit := _line_edit("https://host  ·  /path/to/catalog")
	url_edit.text = str(entry["url"])
	url_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	url_edit.custom_minimum_size = Vector2(260, 30)
	url_edit.text_changed.connect(func(text: String) -> void:
		if index < _editor_rows.size():
			_editor_rows[index]["url"] = text)
	row.add_child(url_edit)

	row.add_child(_mini_button("TEST", func() -> void: _test_editor_source(index)))
	row.add_child(_mini_button("↑", func() -> void: _move_editor_row(index, -1)))
	row.add_child(_mini_button("↓", func() -> void: _move_editor_row(index, 1)))
	row.add_child(_mini_button("✕", func() -> void: _remove_editor_row(index)))

	var status := _label(str(entry["status"]), "MonoSmall", 11)
	status.add_theme_color_override("font_color", _tone_color(str(entry["tone"])))
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(status)
	return panel


func _mini_button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.theme_type_variation = "GhostButton"
	button.custom_minimum_size = Vector2(44, 30)
	button.pressed.connect(action)
	return button


func _add_editor_row() -> void:
	_editor_rows.append({"label": "", "url": "", "status": "", "tone": "dim"})
	_rebuild_editor_rows()


func _remove_editor_row(index: int) -> void:
	if index < 0 or index >= _editor_rows.size():
		return
	_editor_rows.remove_at(index)
	if _editor_rows.is_empty():
		_editor_rows.append({"label": "", "url": "", "status": "", "tone": "dim"})
	_rebuild_editor_rows()


func _move_editor_row(index: int, delta: int) -> void:
	var target := index + delta
	if index < 0 or index >= _editor_rows.size() or target < 0 or target >= _editor_rows.size():
		return
	var item: Dictionary = _editor_rows[index]
	_editor_rows[index] = _editor_rows[target]
	_editor_rows[target] = item
	_rebuild_editor_rows()


func _test_editor_source(index: int) -> void:
	if index < 0 or index >= _editor_rows.size():
		return
	var url := SourceScript.normalize_base(str(_editor_rows[index]["url"]))
	if url == "" or not SourceScript.is_valid_base(url):
		_editor_rows[index]["status"] = "Enter a valid http(s) URL or local path."
		_editor_rows[index]["tone"] = "error"
		_rebuild_editor_rows()
		return
	_editor_rows[index]["status"] = "Testing %s …" % url
	_editor_rows[index]["tone"] = "amber"
	_rebuild_editor_rows()
	_server_test_seq += 1
	var seq := _server_test_seq
	_hub.sources = _sources
	_hub.test_source(url, func(result: Dictionary) -> void:
		if seq != _server_test_seq:
			return
		# Rows may have been rebuilt meanwhile: match by URL, not index.
		for i in _editor_rows.size():
			if SourceScript.normalize_base(str(_editor_rows[i]["url"])) == url:
				_editor_rows[i]["status"] = _status_text(result)
				_editor_rows[i]["tone"] = _status_tone(result)
				break
		_rebuild_editor_rows())


func _status_text(status: Dictionary) -> String:
	match str(status.get("status", "")):
		"online":
			return "ONLINE · %d levels" % int(status.get("count", 0))
		"empty":
			return "EMPTY · no levels on this server yet"
		"error":
			return "ERROR · %s" % str(status.get("error", "unreachable"))
	return ""


func _status_tone(status: Dictionary) -> String:
	match str(status.get("status", "")):
		"online":
			return "ok"
		"empty":
			return "dim"
		"error":
			return "error"
	return "dim"


func _tone_color(tone: String) -> Color:
	match tone:
		"ok":
			return ThemeFactory.MINT
		"error":
			return ThemeFactory.RED
		"amber":
			return ThemeFactory.AMBER
	return ThemeFactory.TEXT_DIM


## Persists the list (the same [online] servers / catalog_url the source
## reads) and refreshes the catalog immediately.
func _save_sources_from_editor() -> void:
	var list: Array = []
	for entry in _editor_rows:
		var url := SourceScript.normalize_base(str(entry["url"]))
		if url == "":
			continue
		if not SourceScript.is_valid_base(url):
			_editor_hint.text = "Fix this URL first: %s" % url
			_editor_hint.add_theme_color_override("font_color", ThemeFactory.RED)
			return
		var label := str(entry["label"]).strip_edges()
		if label == "":
			label = SourceScript.label_for_url(url)
		list.append({"label": label, "url": url})
	var err := SourceScript.save_sources(_state.path, list)
	if err != OK:
		_editor_hint.text = "Could not save sources (%s)." % error_string(err)
		_editor_hint.add_theme_color_override("font_color", ThemeFactory.RED)
		return
	_sources = SourceScript.parse_sources(list)
	_hub.sources = _sources
	_remote_base = str(_sources[0].get("url", "")) if not _sources.is_empty() else ""
	_source.base_url = _remote_base
	_close_server_modal()
	_notify("%d source(s) saved." % _sources.size())
	if _sources.is_empty():
		_request_source("local")
	else:
		_start_online_fetch()


func _wire_server_focus() -> void:
	if _server_modal == null or not is_inside_tree():
		return
	var ring: Array[Control] = []
	_collect_focusables(_server_modal, ring)
	for i in ring.size():
		ring[i].focus_next = ring[i].get_path_to(ring[(i + 1) % ring.size()])
		ring[i].focus_previous = ring[i].get_path_to(ring[(i - 1 + ring.size()) % ring.size()])


func _collect_focusables(node: Node, out: Array[Control]) -> void:
	if node is Control:
		var control := node as Control
		if control.visible and control.focus_mode != Control.FOCUS_NONE:
			out.append(control)
	for child in node.get_children():
		_collect_focusables(child, out)


func _refresh_server_chip() -> void:
	if _server_btn == null:
		return
	if _sources.is_empty():
		_server_btn.text = "SERVER · not set"
		_server_btn.tooltip_text = "No server sources - click to add one"
		return
	var labels: Array = []
	for source in _sources:
		labels.append("%s (%s)" % [str(source.get("label", "")), str(source.get("url", ""))])
	var first := str(_sources[0].get("url", ""))
	var shown := first if SourceScript.is_local_base(first) else _host_of(first)
	if _sources.size() > 1:
		shown += " +%d" % (_sources.size() - 1)
	_server_btn.text = "SERVER · %s" % shown
	_server_btn.tooltip_text = "Manage level sources:\n" + "\n".join(PackedStringArray(labels))
