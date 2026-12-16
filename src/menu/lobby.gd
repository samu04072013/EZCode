extends Control
## LAN lobby used by ONLINE PLAY (local co-op runs in the editor preview).
##
## Real networking on top of [ENetMultiplayerPeer] and Godot's high-level
## multiplayer API: the host owns the roster, clients request a join, everyone
## gets roster broadcasts (name, ready flag, colour), clients toggle READY and
## the host starts the session. Disconnects and errors are surfaced in the
## status line. A SOLO/offline mode drives the same UI without any socket, and
## the capture harness can seed a simulated roster for screenshots.
##
## Honest scope: this lobby synchronises the *player roster* only. Game state
## is not synchronised - each player's preview runs locally. The session
## screen says so out loud.

signal session_started(players: Array)
signal left_lobby
signal roster_changed

const UiKit := preload("res://src/ui/ui_kit.gd")
const ThemeFactoryScript := preload("res://src/ui/theme_factory.gd")
const UISettingsScript := preload("res://src/ui/ui_settings.gd")
const MenuContext := preload("res://src/menu/menu_context.gd")
const MenuPrefsScript := preload("res://src/menu/menu_prefs.gd")
const LobbyModelScript := preload("res://src/menu/lobby_model.gd")
const MenuIconScript := preload("res://src/menu/menu_icon.gd")
const BackdropScript := preload("res://src/menu/menu_backdrop.gd")

const MAIN_MENU_SCENE := "res://src/menu/main_menu.tscn"
const DEFAULT_PORT := 25777
const MAX_CLIENTS := 7
const CONNECT_TIMEOUT_MS := 8000

## Set by the main menu right before changing scene to this lobby.
static var coop_requested := false

var coop := false
var prefs
var settings
var model
var port := DEFAULT_PORT
var hosting := false
var joining := false
var joined := false
var solo := false
var session_active := false
var demo_roster := false
var last_status := ""
var last_status_kind := "idle"

var _backdrop
var _built := false
var _connect_deadline := 0

# Connection card
var _name_edit: LineEdit
var _ip_edit: LineEdit
var _port_spin: SpinBox
var _host_button: Button
var _join_button: Button
var _solo_button: Button
var _leave_button: Button
var _status_label: Label
var _status_chip_label: Label

# Header
var _mode_title: Label
var _mode_sub: Label
var _mode_chip_label: Label
var _port_chip_label: Label

# Players card / session page
var _roster_list: VBoxContainer
var _roster_count_label: Label
var _ready_count_label: Label
var _demo_chip: Control
var _empty_state: Control
var _ready_button: Button
var _start_button: Button
var _lobby_page: VBoxContainer
var _session_page: VBoxContainer
var _session_title: Label
var _session_players: HFlowContainer
var _session_note: Label


# --------------------------------------------------------------------------
# Static helpers (headless-testable)
# --------------------------------------------------------------------------

static func mode_title_for(is_coop: bool) -> String:
	return "LOCAL CO-OP" if is_coop else "ONLINE PLAY"


static func mode_subtitle_for(is_coop: bool) -> String:
	return "ONE SYSTEM · MULTIPLE CONTROLLERS" if is_coop else "LAN LOBBY"


static func session_title_for(count: int) -> String:
	return "Session started - %d player%s" % [count, "" if count == 1 else "s"]


## Permissive address check: a dotted quad in range, or a hostname made of
## letters/digits/dots/hyphens (ENet resolves names itself).
static func valid_address(addr: String) -> bool:
	var a := addr.strip_edges()
	if a == "" or a.length() > 64:
		return false
	var parts := a.split(".")
	if parts.size() == 4:
		var numeric := true
		for p in parts:
			if p == "" or not p.is_valid_int():
				numeric = false
				break
		if numeric:
			for p in parts:
				var n := int(p)
				if n < 0 or n > 255:
					return false
			return true
	# All-numeric dotted strings must be a valid IPv4 (reject 1.2.3.4.5.6).
	var dotted_numeric := a.contains(".")
	for p in parts:
		if p == "" or not p.is_valid_int():
			dotted_numeric = false
			break
	if dotted_numeric:
		return false
	for i in a.length():
		var ch := a[i]
		var ok := ch == "." or ch == "-" or ch == "_" or ch == ":"
		ok = ok or (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9")
		if not ok:
			return false
	return true


static func describe_connect_error(err: int) -> String:
	match err:
		OK:
			return "Connected"
		ERR_CANT_CREATE:
			return "port busy or unavailable"
		ERR_CANT_CONNECT:
			return "connection refused"
		ERR_TIMEOUT:
			return "connection timed out"
		ERR_UNAVAILABLE:
			return "networking unavailable"
		ERR_ALREADY_IN_USE:
			return "already in a session"
		_:
			return "network error (%s)" % error_string(err)


func mode_title() -> String:
	return mode_title_for(coop)


func mode_subtitle() -> String:
	return mode_subtitle_for(coop)


# --------------------------------------------------------------------------
# Lifecycle
# --------------------------------------------------------------------------

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_ensure_state()
	coop = coop_requested
	coop_requested = false
	theme = ThemeFactoryScript.scaled(MenuContext.shared_theme(self), settings.scale)
	_build()
	_connect_net_signals()
	_apply_extra_flags()
	_refresh_all()
	if is_inside_tree() and _name_edit != null:
		_name_edit.grab_focus()
	set_process(true)


func _process(_delta: float) -> void:
	if joining and _connect_deadline > 0 and Time.get_ticks_msec() > _connect_deadline:
		joining = false
		_connect_deadline = 0
		_teardown_peer()
		_set_status("Connection timed out after %d s - is the host running?" % int(CONNECT_TIMEOUT_MS / 1000), "error")
		_refresh_all()


func _input(event: InputEvent) -> void:
	# B / Esc backs out even while a LineEdit has focus, so a keyboard user is
	# never trapped in the lobby form.
	if event.is_action_pressed("ui_cancel"):
		_on_back_pressed()
		if is_inside_tree():
			get_viewport().set_input_as_handled()


func _ensure_state() -> void:
	if prefs == null:
		prefs = MenuPrefsScript.new()
		prefs.load_prefs()
	if settings == null:
		settings = UISettingsScript.new()
		settings.load()
	if model == null:
		model = LobbyModelScript.new()
		model.local_id = LobbyModelScript.HOST_ID
		model.add_player(LobbyModelScript.HOST_ID, prefs.player_name)


func _connect_net_signals() -> void:
	if not is_inside_tree():
		return
	var api := multiplayer
	if not api.connected_to_server.is_connected(_on_connected_to_server):
		api.connected_to_server.connect(_on_connected_to_server)
	if not api.connection_failed.is_connected(_on_connection_failed):
		api.connection_failed.connect(_on_connection_failed)
	if not api.server_disconnected.is_connected(_on_server_disconnected):
		api.server_disconnected.connect(_on_server_disconnected)
	if not api.peer_connected.is_connected(_on_peer_connected):
		api.peer_connected.connect(_on_peer_connected)
	if not api.peer_disconnected.is_connected(_on_peer_disconnected):
		api.peer_disconnected.connect(_on_peer_disconnected)


func _apply_extra_flags() -> void:
	var extra := MenuContext.extra(self)
	if extra == "":
		return
	if extra.begins_with("coop"):
		coop = true
	if extra in ["host3", "host", "lobby", "coop", "session", "coop-session"]:
		_demo_lobby(["Mira", "Jun", "Ari"] if extra != "host" else [])
		if extra in ["session", "coop-session"]:
			_start_session()
	elif extra == "solo":
		enter_solo()


# --------------------------------------------------------------------------
# Networking - host / join / leave
# --------------------------------------------------------------------------

func host_game() -> Error:
	if not is_inside_tree():
		return ERR_UNCONFIGURED
	_leave_lobby(false, false)
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		_set_status("Could not host on UDP %d - %s" % [port, describe_connect_error(err)], "error")
		_refresh_all()
		return err
	multiplayer.multiplayer_peer = peer
	hosting = true
	joined = false
	solo = false
	model.clear()
	model.local_id = multiplayer.get_unique_id()
	model.add_player(model.local_id, _player_name())
	_save_name()
	_set_status("Hosting on UDP %d - waiting for players" % port, "host")
	_refresh_all()
	return OK


func join_game() -> Error:
	if not is_inside_tree():
		return ERR_UNCONFIGURED
	var addr := _ip_text()
	if not valid_address(addr):
		_set_status("Enter a valid IP or hostname (e.g. 127.0.0.1)", "error")
		_refresh_all()
		return ERR_INVALID_PARAMETER
	_leave_lobby(false, false)
	port = int(_port_spin.value) if _port_spin != null else port
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(addr, port)
	if err != OK:
		_set_status("Could not connect to %s:%d - %s" % [addr, port, describe_connect_error(err)], "error")
		_refresh_all()
		return err
	multiplayer.multiplayer_peer = peer
	joining = true
	prefs.last_ip = addr
	_connect_deadline = Time.get_ticks_msec() + CONNECT_TIMEOUT_MS
	_set_status("Connecting to %s:%d ..." % [addr, port], "connecting")
	_refresh_all()
	return OK


func enter_solo() -> void:
	_leave_lobby(false, false)
	solo = true
	model.clear()
	model.local_id = LobbyModelScript.HOST_ID
	model.add_player(model.local_id, _player_name(), true)
	_set_status("Solo / offline lobby - no network", "solo")
	_refresh_all()


## Drop any peer and reset the lobby UI. [param go_back] returns to the menu,
## [param announce] updates the status line.
func _leave_lobby(go_back := false, announce := true) -> void:
	hosting = false
	joining = false
	joined = false
	solo = false
	session_active = false
	demo_roster = false
	_connect_deadline = 0
	_teardown_peer()
	model.clear()
	if announce:
		_set_status("Ready to host or join", "idle")
	_refresh_all()
	left_lobby.emit()
	if go_back:
		_go_to_menu()


func _teardown_peer() -> void:
	if not is_inside_tree():
		return
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer
	if peer != null and not (peer is OfflineMultiplayerPeer):
		peer.close()
	multiplayer.multiplayer_peer = null


func _on_connected_to_server() -> void:
	joining = false
	joined = true
	_connect_deadline = 0
	model.clear()
	model.local_id = multiplayer.get_unique_id()
	_rpc_request_join.rpc_id(1, _player_name())
	_set_status("Connected to host - syncing roster", "connected")
	_refresh_all()


func _on_connection_failed() -> void:
	if not joining:
		return
	joining = false
	_connect_deadline = 0
	_teardown_peer()
	_set_status("Connection failed - check the IP and that the host is running", "error")
	_refresh_all()


func _on_server_disconnected() -> void:
	if not joined:
		return
	joined = false
	joining = false
	session_active = false
	_teardown_peer()
	model.clear()
	_set_status("Host closed the lobby", "error")
	_refresh_all()


func _on_peer_connected(id: int) -> void:
	if hosting:
		_set_status("Peer %d connected - waiting for join" % id, "host")


func _on_peer_disconnected(id: int) -> void:
	if not hosting:
		return
	if model.remove_player(id):
		_broadcast_roster()
		_set_status("Hosting on UDP %d - %d players" % [port, model.count()], "host")
		_refresh_all()


## Server only: push the roster to every connected client.
func _broadcast_roster() -> void:
	roster_changed.emit()
	if not hosting or not is_inside_tree() or multiplayer.multiplayer_peer == null:
		return
	if multiplayer.get_peers().is_empty():
		return
	_rpc_apply_roster.rpc(model.to_dict())


# --------------------------------------------------------------------------
# RPCs
# --------------------------------------------------------------------------

@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_join(player_name: String) -> void:
	if not hosting:
		return
	var id := multiplayer.get_remote_sender_id()
	if id <= 1:
		return
	model.add_player(id, player_name)
	_broadcast_roster()
	_set_status("Hosting on UDP %d - %d players" % [port, model.count()], "host")
	_refresh_all()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_ready(ready: bool) -> void:
	if not hosting:
		return
	var id := multiplayer.get_remote_sender_id()
	if model.set_ready(id, ready):
		_broadcast_roster()
		_refresh_all()


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_roster(data: Dictionary) -> void:
	if hosting:
		return
	if model.apply_dict(data):
		model.local_id = multiplayer.get_unique_id()
		roster_changed.emit()
		_refresh_all()


@rpc("authority", "call_remote", "reliable")
func _rpc_session_started(data: Dictionary) -> void:
	if hosting:
		return
	model.apply_dict(data)
	session_active = true
	var list: Array = model.sorted_players()
	_show_session(list)
	session_started.emit(list)


# --------------------------------------------------------------------------
# Actions
# --------------------------------------------------------------------------

func _in_lobby() -> bool:
	return hosting or joined or solo


func _on_host_pressed() -> void:
	host_game()


func _on_join_pressed() -> void:
	join_game()


func _on_solo_pressed() -> void:
	enter_solo()


func _on_ready_pressed() -> void:
	if not _in_lobby():
		return
	var id: int = model.local_id
	if hosting or solo:
		if model.toggle_ready(id):
			_broadcast_roster()
			_refresh_all()
	else:
		var desired: bool = not model.is_ready(id)
		_rpc_client_ready.rpc_id(1, desired)
		_set_status("Ready state sent to host", "connecting")


func _on_start_pressed() -> void:
	if not (hosting or solo) or model.count() == 0:
		return
	_start_session()


func _start_session() -> void:
	session_active = true
	var list: Array = model.sorted_players()
	if hosting and not solo and is_inside_tree() and multiplayer.multiplayer_peer != null \
			and not multiplayer.get_peers().is_empty():
		_rpc_session_started.rpc(model.to_dict())
	_show_session(list)
	session_started.emit(list)


func _close_session() -> void:
	session_active = false
	_session_page.visible = false
	_lobby_page.visible = true
	_refresh_all()


func _on_back_pressed() -> void:
	if session_active:
		_close_session()
	else:
		_leave_lobby(true)


func _go_to_menu() -> void:
	if not MenuContext.go_to(self, MAIN_MENU_SCENE):
		_set_status("Main menu unavailable", "error")


func _player_name() -> String:
	var raw := ""
	if _name_edit != null:
		raw = _name_edit.text
	if raw.strip_edges() == "" and prefs != null:
		raw = prefs.player_name
	var clean := MenuPrefsScript.sanitize_name(raw)
	return clean if clean != "" else "Player"


func _ip_text() -> String:
	if _ip_edit != null and _ip_edit.text.strip_edges() != "":
		return _ip_edit.text.strip_edges()
	return String(prefs.last_ip) if prefs != null else "127.0.0.1"


func _save_name() -> void:
	if prefs == null:
		return
	prefs.player_name = _player_name()
	if is_inside_tree():
		prefs.save_prefs()


# --------------------------------------------------------------------------
# Capture / demo hooks
# --------------------------------------------------------------------------

func _demo_lobby(names: Array) -> void:
	var err := host_game()
	if err != OK:
		# Port busy (another app or capture): keep the same screen, honestly
		# labelled as an offline demo with a simulated roster.
		solo = true
		model.clear()
		model.local_id = LobbyModelScript.HOST_ID
		model.add_player(model.local_id, _player_name(), true)
	_simulate_players(names)


## Seed fake roster entries for screenshots and UI tests. Never used for real
## play - the header shows a DEMO chip while active.
func _simulate_players(names: Array) -> void:
	var i := 0
	for n in names:
		model.add_player(100 + i, String(n), i < 2)
		i += 1
	model.set_ready(model.local_id, true)
	demo_roster = not names.is_empty()
	if hosting:
		_set_status("Hosting on UDP %d - %d players" % [port, model.count()], "host")
	else:
		_set_status("Offline demo - simulated roster (%d players)" % model.count(), "solo")
	_refresh_all()


# --------------------------------------------------------------------------
# Construction
# --------------------------------------------------------------------------

func _build() -> void:
	if _built:
		return
	_built = true
	_ensure_state()

	_backdrop = BackdropScript.new()
	_backdrop.name = "Backdrop"
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.set_accent(ThemeFactory.CYAN)
	add_child(_backdrop)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 30)
	margin.add_theme_constant_override("margin_right", 30)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 12)
	add_child(margin)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	column.add_child(_build_topbar())
	column.add_child(_build_header())

	var content := HBoxContainer.new()
	content.name = "Content"
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 16)
	column.add_child(content)
	content.add_child(_build_connection_card())
	content.add_child(_build_players_card())

	column.add_child(_build_footer())
	_refresh_header()


func _build_topbar() -> Control:
	var bar := HBoxContainer.new()
	bar.name = "TopBar"
	bar.custom_minimum_size = Vector2(0, 30)
	bar.add_theme_constant_override("separation", 8)

	var back := Button.new()
	back.name = "BackButton"
	back.text = "<  MAIN MENU"
	back.theme_type_variation = &"GhostButton"
	back.focus_mode = Control.FOCUS_ALL
	back.pressed.connect(_on_back_pressed)
	bar.add_child(back)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	var mode_chip := UiKit.chip("PLAY", ThemeFactory.CYAN)
	_mode_chip_label = mode_chip.find_child("ChipLabel", true, false) as Label
	bar.add_child(mode_chip)
	var port_chip := UiKit.chip("UDP %d" % DEFAULT_PORT, ThemeFactory.MINT)
	_port_chip_label = port_chip.find_child("ChipLabel", true, false) as Label
	bar.add_child(port_chip)
	var status_chip := UiKit.chip("OFFLINE", ThemeFactory.TEXT_FAINT)
	_status_chip_label = status_chip.find_child("ChipLabel", true, false) as Label
	bar.add_child(status_chip)
	return bar


func _build_header() -> Control:
	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation", 12)

	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	header.add_child(titles)

	_mode_title = Label.new()
	_mode_title.name = "ModeTitle"
	_mode_title.theme_type_variation = "H1"
	_mode_title.add_theme_font_size_override("font_size", 30)
	titles.add_child(_mode_title)

	_mode_sub = Label.new()
	_mode_sub.name = "ModeSub"
	_mode_sub.theme_type_variation = "SectionLabel"
	_mode_sub.add_theme_color_override("font_color", ThemeFactory.TEXT_DIM)
	titles.add_child(_mode_sub)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)

	var tag := VBoxContainer.new()
	tag.add_theme_constant_override("separation", 0)
	header.add_child(tag)
	var tag_title := Label.new()
	tag_title.text = "LOCAL NETWORK"
	tag_title.theme_type_variation = "SectionLabel"
	tag_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tag.add_child(tag_title)
	var tag_body := Label.new()
	tag_body.text = "LAN / offline catalog"
	tag_body.theme_type_variation = "Faint"
	tag_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tag.add_child(tag_body)
	return header


func _build_connection_card() -> Control:
	var card := PanelContainer.new()
	card.name = "ConnectionCard"
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(360, 0)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	card.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 7)
	margin.add_child(column)
	column.add_child(UiKit.section_header("Connection", ThemeFactory.MINT))

	column.add_child(_field_label("PLAYER NAME"))
	_name_edit = LineEdit.new()
	_name_edit.name = "NameEdit"
	_name_edit.placeholder_text = "Player"
	_name_edit.max_length = MenuPrefsScript.MAX_NAME_LENGTH
	_name_edit.text = String(prefs.player_name)
	_name_edit.text_submitted.connect(func(_t: String) -> void: _save_name())
	column.add_child(_name_edit)

	var port_row := HBoxContainer.new()
	port_row.add_theme_constant_override("separation", 8)
	column.add_child(port_row)
	var port_label := _field_label("UDP PORT")
	port_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	port_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	port_row.add_child(port_label)
	_port_spin = SpinBox.new()
	_port_spin.name = "PortSpin"
	_port_spin.min_value = 1024
	_port_spin.max_value = 65535
	_port_spin.step = 1
	_port_spin.value = port
	_port_spin.custom_minimum_size = Vector2(120, 32)
	port_row.add_child(_port_spin)

	_host_button = Button.new()
	_host_button.name = "HostButton"
	_host_button.text = "HOST LOBBY"
	_host_button.theme_type_variation = &"PrimaryButton"
	_host_button.custom_minimum_size = Vector2(0, 36)
	_host_button.pressed.connect(_on_host_pressed)
	column.add_child(_host_button)

	column.add_child(HSeparator.new())
	column.add_child(_field_label("JOIN BY IP"))

	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 8)
	column.add_child(join_row)
	_ip_edit = LineEdit.new()
	_ip_edit.name = "IpEdit"
	_ip_edit.text = String(prefs.last_ip)
	_ip_edit.placeholder_text = "127.0.0.1"
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ip_edit.text_submitted.connect(func(_t: String) -> void: join_game())
	join_row.add_child(_ip_edit)
	_join_button = Button.new()
	_join_button.name = "JoinButton"
	_join_button.text = "JOIN"
	_join_button.custom_minimum_size = Vector2(92, 32)
	_join_button.pressed.connect(_on_join_pressed)
	join_row.add_child(_join_button)

	var utility := HBoxContainer.new()
	utility.add_theme_constant_override("separation", 8)
	column.add_child(utility)
	_solo_button = Button.new()
	_solo_button.name = "SoloButton"
	_solo_button.text = "SOLO / OFFLINE"
	_solo_button.theme_type_variation = &"GhostButton"
	_solo_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_solo_button.pressed.connect(_on_solo_pressed)
	utility.add_child(_solo_button)
	_leave_button = Button.new()
	_leave_button.name = "LeaveButton"
	_leave_button.text = "LEAVE"
	_leave_button.theme_type_variation = &"GhostButton"
	_leave_button.add_theme_color_override("font_color", ThemeFactory.PINK)
	_leave_button.pressed.connect(func() -> void: _leave_lobby(true))
	utility.add_child(_leave_button)

	column.add_child(HSeparator.new())
	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 6)
	column.add_child(status_row)
	var dot := UiKit.accent_dot(ThemeFactory.TEXT_FAINT, 6)
	dot.name = "StatusDot"
	status_row.add_child(dot)
	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	_status_label.text = "Ready to host or join"
	_status_label.theme_type_variation = "Faint"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(_status_label)

	var note := Label.new()
	note.text = "LAN only - no matchmaking service. Ports must be reachable on your network."
	note.theme_type_variation = "Faint"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(note)
	return card


func _build_players_card() -> Control:
	var card := PanelContainer.new()
	card.name = "PlayersCard"
	card.theme_type_variation = "Card"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	card.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	_lobby_page = VBoxContainer.new()
	_lobby_page.name = "LobbyPage"
	_lobby_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lobby_page.add_theme_constant_override("separation", 8)
	column.add_child(_lobby_page)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	_lobby_page.add_child(header)
	header.add_child(UiKit.section_header("Players", ThemeFactory.CYAN))
	_roster_count_label = Label.new()
	_roster_count_label.theme_type_variation = "MonoSmall"
	_roster_count_label.text = "0"
	header.add_child(_roster_count_label)
	_ready_count_label = Label.new()
	_ready_count_label.theme_type_variation = "MonoSmall"
	_ready_count_label.text = "0/0 READY"
	header.add_child(_ready_count_label)
	_demo_chip = UiKit.chip("DEMO", ThemeFactory.AMBER)
	_demo_chip.visible = false
	header.add_child(_demo_chip)

	_roster_list = VBoxContainer.new()
	_roster_list.name = "RosterList"
	_roster_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_roster_list.add_theme_constant_override("separation", 4)
	_lobby_page.add_child(_roster_list)

	_empty_state = _build_empty_state()
	_lobby_page.add_child(_empty_state)

	var grow := Control.new()
	grow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lobby_page.add_child(grow)

	var actions := HBoxContainer.new()
	actions.name = "Actions"
	actions.add_theme_constant_override("separation", 8)
	_lobby_page.add_child(actions)
	_ready_button = Button.new()
	_ready_button.name = "ReadyButton"
	_ready_button.text = "READY"
	_ready_button.custom_minimum_size = Vector2(160, 38)
	_ready_button.pressed.connect(_on_ready_pressed)
	actions.add_child(_ready_button)
	_start_button = Button.new()
	_start_button.name = "StartButton"
	_start_button.text = "START SESSION"
	_start_button.theme_type_variation = &"PrimaryButton"
	_start_button.custom_minimum_size = Vector2(200, 38)
	_start_button.pressed.connect(_on_start_pressed)
	actions.add_child(_start_button)

	# Session page -------------------------------------------------------
	_session_page = VBoxContainer.new()
	_session_page.name = "SessionPage"
	_session_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_session_page.add_theme_constant_override("separation", 10)
	_session_page.visible = false
	column.add_child(_session_page)

	var session_tag_row := HBoxContainer.new()
	session_tag_row.add_theme_constant_override("separation", 8)
	_session_page.add_child(session_tag_row)
	var session_tag := Label.new()
	session_tag.text = "SESSION"
	session_tag.theme_type_variation = "SectionLabel"
	session_tag.add_theme_color_override("font_color", ThemeFactory.MINT)
	session_tag_row.add_child(session_tag)
	session_tag_row.add_child(UiKit.chip("LOCAL PREVIEW ONLY", ThemeFactory.AMBER))

	_session_title = Label.new()
	_session_title.name = "SessionTitle"
	_session_title.theme_type_variation = "H1"
	_session_title.add_theme_font_size_override("font_size", 28)
	_session_page.add_child(_session_title)

	_session_players = HFlowContainer.new()
	_session_players.name = "SessionPlayers"
	_session_players.add_theme_constant_override("h_separation", 6)
	_session_players.add_theme_constant_override("v_separation", 6)
	_session_page.add_child(_session_players)

	var note_panel := PanelContainer.new()
	note_panel.name = "SessionNotePanel"
	var note_style := StyleBoxFlat.new()
	note_style.bg_color = Color(ThemeFactory.AMBER, 0.08)
	note_style.border_color = Color(ThemeFactory.AMBER, 0.45)
	note_style.set_border_width_all(1)
	note_style.set_corner_radius_all(8)
	note_style.content_margin_left = 12
	note_style.content_margin_right = 12
	note_style.content_margin_top = 10
	note_style.content_margin_bottom = 10
	note_panel.add_theme_stylebox_override("panel", note_style)
	_session_page.add_child(note_panel)
	var note_row := HBoxContainer.new()
	note_row.add_theme_constant_override("separation", 8)
	note_panel.add_child(note_row)
	note_row.add_child(UiKit.accent_dot(ThemeFactory.AMBER, 8))
	_session_note = Label.new()
	_session_note.name = "SessionNote"
	_session_note.theme_type_variation = "Dim"
	_session_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_session_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note_row.add_child(_session_note)

	var session_grow := Control.new()
	session_grow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_session_page.add_child(session_grow)

	var session_actions := HBoxContainer.new()
	session_actions.add_theme_constant_override("separation", 8)
	_session_page.add_child(session_actions)
	var back_button := Button.new()
	back_button.name = "SessionBackButton"
	back_button.text = "BACK TO LOBBY"
	back_button.theme_type_variation = &"GhostButton"
	back_button.custom_minimum_size = Vector2(160, 36)
	back_button.pressed.connect(_close_session)
	session_actions.add_child(back_button)
	var leave_button := Button.new()
	leave_button.text = "LEAVE"
	leave_button.theme_type_variation = &"GhostButton"
	leave_button.add_theme_color_override("font_color", ThemeFactory.PINK)
	leave_button.pressed.connect(func() -> void: _leave_lobby(true))
	session_actions.add_child(leave_button)
	return card


func _build_empty_state() -> Control:
	var center := CenterContainer.new()
	center.name = "EmptyState"
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	center.add_child(column)
	var icon_center := CenterContainer.new()
	column.add_child(icon_center)
	var icon = MenuIconScript.new()
	icon.setup(&"lan", ThemeFactory.CYAN, 40)
	icon_center.add_child(icon)
	var title := Label.new()
	title.text = "No lobby yet"
	title.theme_type_variation = "H2"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var body := Label.new()
	body.text = "Host from this console or join a friend by IP.\nSolo / offline works without a network."
	body.theme_type_variation = "Faint"
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(body)
	return center


func _build_footer() -> Control:
	var footer := HBoxContainer.new()
	footer.name = "Footer"
	footer.custom_minimum_size = Vector2(0, 24)
	footer.add_theme_constant_override("separation", 10)
	footer.add_child(UiKit.key_hint_bar([["A", "Select"], ["B", "Back"], ["D-pad", "Navigate"]], settings))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	var note := Label.new()
	note.text = "ROSTER SYNC ONLY  ·  GAME STATE RUNS LOCALLY"
	note.theme_type_variation = "Faint"
	footer.add_child(note)
	return footer


func _field_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = "SectionLabel"
	return label


# --------------------------------------------------------------------------
# Refresh
# --------------------------------------------------------------------------

func _refresh_all() -> void:
	if not _built:
		return
	_refresh_header()
	_refresh_roster()
	_refresh_actions()


func _refresh_header() -> void:
	if _mode_title != null:
		_mode_title.text = mode_title()
	if _mode_sub != null:
		_mode_sub.text = "%s · HOST OR JOIN" % mode_subtitle()
	if _mode_chip_label != null:
		_mode_chip_label.text = "CO-OP" if coop else "PLAY"
	if _port_chip_label != null:
		_port_chip_label.text = "UDP %d" % port
	if _backdrop != null:
		_backdrop.set_accent(ThemeFactory.VIOLET if coop else ThemeFactory.CYAN)


func _refresh_roster() -> void:
	if _roster_list == null:
		return
	for child in _roster_list.get_children():
		_roster_list.remove_child(child)
		child.free()
	var entries: Array = model.sorted_players()
	for entry in entries:
		_roster_list.add_child(_make_player_row(entry))
	_roster_count_label.text = "%d/%d" % [entries.size(), LobbyModelScript.MAX_PLAYERS]
	_ready_count_label.text = "%d/%d READY" % [model.ready_count(), entries.size()]
	if _demo_chip != null:
		_demo_chip.visible = demo_roster
	if _empty_state != null:
		_empty_state.visible = entries.is_empty()
	_roster_list.visible = not entries.is_empty()


func _make_player_row(entry: Dictionary) -> Control:
	var id := int(entry["id"])
	var row := PanelContainer.new()
	row.name = "Player_%d" % id
	var style := StyleBoxFlat.new()
	style.bg_color = Color(ThemeFactory.PANEL_2, 0.55)
	style.border_color = Color(ThemeFactory.LINE_SOFT, 0.95)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	row.add_theme_stylebox_override("panel", style)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	row.add_child(h)
	h.add_child(UiKit.accent_dot(model.color_for(id), 10))

	var name_label := Label.new()
	name_label.name = "Name"
	var suffix := " (you)" if id == model.local_id else ""
	name_label.text = String(entry["name"]) + suffix
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(name_label)

	if id == LobbyModelScript.HOST_ID:
		h.add_child(UiKit.chip("HOST", ThemeFactory.MINT))
	if bool(entry["ready"]):
		h.add_child(UiKit.chip("READY", ThemeFactory.MINT))
	else:
		h.add_child(UiKit.chip("NOT READY", ThemeFactory.TEXT_FAINT))
	return row


func _refresh_actions() -> void:
	if _ready_button == null:
		return
	var in_lobby := _in_lobby()
	var is_host := hosting or solo
	var local_ready: bool = model.is_ready(model.local_id)
	_ready_button.disabled = not in_lobby
	_ready_button.text = "CANCEL READY" if local_ready else "READY"
	_ready_button.visible = not session_active
	_start_button.visible = is_host and not session_active
	_start_button.disabled = model.count() == 0
	_host_button.disabled = in_lobby or joining
	_join_button.disabled = in_lobby or joining
	_solo_button.disabled = in_lobby or joining
	_name_edit.editable = not in_lobby
	_ip_edit.editable = not in_lobby
	_port_spin.editable = not in_lobby
	_leave_button.visible = in_lobby
	_lobby_page.visible = not session_active
	_session_page.visible = session_active


func _set_status(text: String, kind: String) -> void:
	last_status = text
	last_status_kind = kind
	if _status_label != null:
		_status_label.text = text
		_status_label.add_theme_color_override("font_color", _status_color(kind))
	if _status_chip_label != null:
		_status_chip_label.text = _status_short(kind)
		_status_chip_label.add_theme_color_override("font_color", _status_color(kind))


func _status_short(kind: String) -> String:
	match kind:
		"host":
			return "HOSTING"
		"connected":
			return "CONNECTED"
		"connecting":
			return "CONNECTING"
		"solo":
			return "SOLO"
		"error":
			return "ERROR"
		_:
			return "OFFLINE"


func _status_color(kind: String) -> Color:
	match kind:
		"host", "connected":
			return ThemeFactory.MINT
		"connecting":
			return ThemeFactory.AMBER
		"solo":
			return ThemeFactory.CYAN
		"error":
			return ThemeFactory.RED
		_:
			return ThemeFactory.TEXT_FAINT


# --------------------------------------------------------------------------
# Session screen
# --------------------------------------------------------------------------

func _show_session(list: Array) -> void:
	if _session_title == null:
		return
	_session_title.text = session_title_for(list.size())
	for child in _session_players.get_children():
		_session_players.remove_child(child)
		child.free()
	for entry in list:
		var chip_text := "%s%s" % [String(entry["name"]), " · HOST" if int(entry["id"]) == LobbyModelScript.HOST_ID else ""]
		_session_players.add_child(UiKit.chip(chip_text, model.color_for(int(entry["id"]))))
	_session_note.text = ("Game-state sync is not implemented yet. This LAN lobby shares the player roster only - "
		+ "each player's preview runs locally on their own machine.")
	_lobby_page.visible = false
	_session_page.visible = true
	if _ready_button != null:
		_ready_button.visible = false
	if _start_button != null:
		_start_button.visible = false
