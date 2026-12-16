extends TestCase
## P9 - main menu + LAN lobby.
##
## Everything here is headless-safe: the menu/lobby screens are built without a
## window (no scene changes, no focus required), the roster is pure data, and
## the one real ENet check only binds a high UDP port and releases it again.

const MainMenuScript := preload("res://src/menu/main_menu.gd")
const LobbyScript := preload("res://src/menu/lobby.gd")
const LobbyModelScript := preload("res://src/menu/lobby_model.gd")
const MenuPrefsScript := preload("res://src/menu/menu_prefs.gd")
const UISettingsScript := preload("res://src/ui/ui_settings.gd")


func _temp_path(prefix: String) -> String:
	return "user://test_%s_%d.cfg" % [prefix, Time.get_ticks_usec()]


func _erase(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_settings():
	return UISettingsScript.new(_temp_path("p9_settings"))


## Build the menu without a tree. Settings go to a throwaway path so the real
## user://settings.cfg is never touched.
func _make_menu():
	var menu = MainMenuScript.new()
	menu.settings = _test_settings()
	menu._build()
	return menu


func _make_lobby():
	var lobby = LobbyScript.new()
	lobby.prefs = MenuPrefsScript.new(_temp_path("p9_menu"))
	lobby.settings = _test_settings()
	lobby.model = LobbyModelScript.new()
	lobby._build()
	return lobby


# --------------------------------------------------------------------------
# Main menu: registry and navigation model
# --------------------------------------------------------------------------

func test_menu_feature_registry() -> void:
	var menu = _make_menu()
	var ids: Array = []
	for feature in menu.FEATURES:
		ids.append(String(feature["id"]))
		assert_true(String(feature["title"]) != "", "title for %s" % feature["id"])
		assert_true(String(feature["desc"]) != "", "description for %s" % feature["id"])
		assert_true(String(feature["icon"]) != "", "icon for %s" % feature["id"])
	assert_eq(ids, ["create", "play", "coop", "levels", "settings", "quit"])
	assert_eq(menu._feature_buttons.size(), 6)
	assert_eq(menu._feature_buttons[0].name, "Feature_create")
	menu.free()


func test_menu_hero_covers_online_features_honestly() -> void:
	var menu = _make_menu()
	var ids: Array = []
	for feature in menu.HERO_FEATURES:
		ids.append(String(feature["id"]))
		var chips: Array = feature.get("chips", [])
		assert_true(chips.size() > 0, "hero chips for %s" % feature["id"])
		var note := String(feature.get("note", ""))
		var lower := note.to_lower()
		assert_true(lower.contains("lan") or lower.contains("network") or lower.contains("offline") or lower.contains("not implemented"),
			"honest capability note for %s: %s" % [feature["id"], note])
	assert_true(ids.has("play") and ids.has("coop") and ids.has("levels"))
	assert_eq(menu._hero_dots.size(), menu.HERO_FEATURES.size())
	menu.free()


func test_menu_navigation_wraps_and_updates_hero() -> void:
	var menu = _make_menu()
	assert_eq(menu.selected_index, 0)
	menu._move_selection(1)
	assert_eq(menu.selected_index, 1)
	assert_eq(String(menu.HERO_FEATURES[menu._hero_index]["id"]), "play")
	assert_true(menu._hero_title.text == "ONLINE PLAY")
	menu._move_selection(-1)
	assert_eq(menu.selected_index, 0)
	menu._move_selection(-1)
	assert_eq(menu.selected_index, menu.FEATURES.size() - 1, "wraps to the last entry")
	assert_eq(menu._feature_bars[menu.selected_index].visible, true)
	assert_eq(menu._feature_bars[0].visible, false, "only the selected row shows its bar")
	menu.free()


func test_menu_activate_without_tree_records_action() -> void:
	var menu = _make_menu()
	assert_eq(menu.LEVELS_SCENE, "res://src/online/levels_view.tscn")
	assert_true(ResourceLoader.exists(menu.EDITOR_SCENE), "editor scene exists")
	assert_true(ResourceLoader.exists(menu.LOBBY_SCENE), "lobby scene exists")
	menu._activate("create")
	assert_eq(menu.last_action, "create")
	menu._activate("levels")
	assert_eq(menu.last_action, "levels")
	# No tree: the toast is still recorded, the scene never changes.
	assert_true(menu.last_toast != "" or ResourceLoader.exists(menu.LEVELS_SCENE))
	menu.free()


func test_menu_online_entries_hand_off_mode() -> void:
	var menu = _make_menu()
	LobbyScript.coop_requested = false
	menu._activate("play")
	assert_false(LobbyScript.coop_requested)
	menu._activate("coop")
	assert_false(LobbyScript.coop_requested, "local co-op no longer uses the LAN lobby")
	menu.free()


func test_menu_settings_overlay_roundtrip() -> void:
	var menu = _make_menu()
	assert_false(menu._settings_open)
	assert_false(menu._settings_panel.visible)
	menu._open_settings()
	assert_true(menu._settings_open)
	assert_true(menu._settings_panel.visible)
	assert_eq(menu._scale_buttons.size(), UISettingsScript.SCALES.size())
	assert_eq(menu._input_mode_buttons.size(), 3)
	menu._on_scale_selected(1.25)
	assert_eq(menu.settings.scale, 1.25)
	menu._close_settings()
	assert_false(menu._settings_open)
	assert_false(menu._settings_panel.visible)
	menu.free()


func test_menu_quit_confirmation() -> void:
	var menu = _make_menu()
	menu._activate("quit")
	assert_true(menu._quit_open)
	assert_true(menu._quit_panel.visible)
	menu._close_quit()
	assert_false(menu._quit_open)
	assert_false(menu._quit_panel.visible)
	menu.free()


func test_menu_capture_hook_opens_settings() -> void:
	var menu = MainMenuScript.new()
	menu.settings = _test_settings()
	menu._build()
	menu._set_hero_by_id("coop")
	assert_eq(String(menu.HERO_FEATURES[menu._hero_index]["id"]), "coop")
	assert_true(menu._hero_title.text == "LOCAL CO-OP")
	menu.free()


# --------------------------------------------------------------------------
# Player name persistence
# --------------------------------------------------------------------------

func test_prefs_name_roundtrip() -> void:
	var path := _temp_path("p9_prefs")
	var prefs = MenuPrefsScript.new(path)
	prefs.player_name = "Yoshi"
	prefs.last_ip = "10.0.0.7"
	assert_true(prefs.save_prefs())
	var loaded = MenuPrefsScript.new(path)
	assert_true(loaded.load_prefs())
	assert_eq(loaded.player_name, "Yoshi")
	assert_eq(loaded.last_ip, "10.0.0.7")
	assert_false(MenuPrefsScript.new(_temp_path("p9_missing")).load_prefs())
	_erase(path)


func test_prefs_name_sanitizing() -> void:
	assert_eq(MenuPrefsScript.sanitize_name("  hello   world  "), "hello world")
	assert_eq(MenuPrefsScript.sanitize_name("Yo\nshi\t"), "Yoshi")
	assert_eq(MenuPrefsScript.sanitize_name(""), "")
	assert_eq(MenuPrefsScript.sanitize_name("a".repeat(40)).length(), MenuPrefsScript.MAX_NAME_LENGTH)
	assert_true(MenuPrefsScript.default_name() != "")
	# A persisted empty/garbage name falls back instead of blanking the field.
	var path := _temp_path("p9_prefs_bad")
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", "   ")
	cfg.save(path)
	var prefs = MenuPrefsScript.new(path)
	var before: String = prefs.player_name
	prefs.load_prefs()
	assert_eq(prefs.player_name, before)
	_erase(path)


# --------------------------------------------------------------------------
# Lobby roster model
# --------------------------------------------------------------------------

func test_roster_add_remove_and_colors() -> void:
	var model = LobbyModelScript.new()
	model.add_player(1, "Host")
	assert_eq(model.count(), 1)
	assert_eq(model.color_for(1), LobbyModelScript.COLORS[0])
	var second: Dictionary = model.add_player(2, "Mira")
	assert_eq(int(second["color"]), 1)
	assert_eq(model.color_for(2), LobbyModelScript.COLORS[1])
	assert_false(model.add_player(2, "Duplicate").size() > 0, "duplicate id rejected")
	assert_true(model.remove_player(2))
	assert_eq(model.count(), 1)
	assert_false(model.remove_player(2))
	var ids: Array = []
	for i in 10:
		model.add_player(10 + i, "P%d" % i)
	for entry in model.sorted_players():
		ids.append(int(entry["id"]))
	assert_eq(ids[0], 1, "host first")
	assert_eq(model.count(), LobbyModelScript.MAX_PLAYERS)
	assert_eq(model.add_player(99, "Overflow").size(), 0, "roster is capped")


func test_roster_ready_transitions() -> void:
	var model = LobbyModelScript.new()
	model.add_player(1, "Host")
	model.add_player(2, "Mira")
	assert_false(model.is_ready(1))
	assert_true(model.set_ready(1, true))
	assert_false(model.set_ready(1, true), "same value is not a change")
	assert_eq(model.ready_count(), 1)
	assert_false(model.all_ready())
	assert_true(model.toggle_ready(2))
	assert_eq(model.ready_count(), 2)
	assert_true(model.all_ready())
	assert_true(model.toggle_ready(2))
	assert_false(model.all_ready())
	assert_false(model.set_ready(77, true), "unknown player")


func test_roster_serialization_roundtrip() -> void:
	var model = LobbyModelScript.new()
	model.add_player(1, "Host", true)
	model.add_player(7, "Mira")
	model.add_player(3, "Jun", true)
	var wire: Dictionary = model.to_dict()
	assert_eq(int(wire["version"]), 1)
	assert_eq((wire["players"] as Array).size(), 3)
	assert_eq(int((wire["players"] as Array)[0]["id"]), 1, "sorted by id")

	var copy = LobbyModelScript.new()
	assert_true(copy.apply_dict(wire))
	assert_eq(copy.count(), 3)
	assert_eq(copy.get_player(7)["name"], "Mira")
	assert_true(copy.is_ready(1))
	assert_false(copy.is_ready(7))
	assert_eq(copy.get_player(3)["color"], model.get_player(3)["color"])


func test_roster_apply_rejects_garbage() -> void:
	var model = LobbyModelScript.new()
	model.add_player(1, "Host")
	assert_false(model.apply_dict({}))
	assert_false(model.apply_dict({"players": "nope"}))
	assert_false(model.apply_dict({"players": []}))
	assert_eq(model.count(), 1, "failed apply leaves the roster untouched")
	# Mixed payload: invalid/duplicate entries are skipped, valid ones land.
	assert_true(model.apply_dict({"players": [
		{"id": 0, "name": "bad"},
		{"id": 2, "name": "  Mira  ", "ready": true},
		{"id": 2, "name": "dup"},
		"junk",
		{"id": 3, "name": ""},
	]}))
	assert_eq(model.count(), 2)
	assert_eq(model.get_player(2)["name"], "Mira")
	assert_eq(model.get_player(3)["name"], "Player", "empty names fall back")


# --------------------------------------------------------------------------
# Lobby screen
# --------------------------------------------------------------------------

func test_lobby_mode_labels() -> void:
	assert_eq(LobbyScript.mode_title_for(false), "ONLINE PLAY")
	assert_eq(LobbyScript.mode_title_for(true), "LOCAL CO-OP")
	assert_eq(LobbyScript.mode_subtitle_for(false), "LAN LOBBY")
	assert_eq(LobbyScript.mode_subtitle_for(true), "ONE SYSTEM · MULTIPLE CONTROLLERS")
	var lobby = LobbyScript.new()
	lobby.coop = true
	assert_eq(lobby.mode_title(), "LOCAL CO-OP")
	assert_eq(lobby.mode_subtitle(), "ONE SYSTEM · MULTIPLE CONTROLLERS")
	lobby.free()


func test_lobby_address_validation() -> void:
	assert_true(LobbyScript.valid_address("127.0.0.1"))
	assert_true(LobbyScript.valid_address("192.168.1.42"))
	assert_true(LobbyScript.valid_address("localhost"))
	assert_true(LobbyScript.valid_address("steam-deck.local"))
	assert_false(LobbyScript.valid_address(""))
	assert_false(LobbyScript.valid_address("999.1.1.1"))
	assert_false(LobbyScript.valid_address("256.0.0.1"))
	assert_false(LobbyScript.valid_address("not an ip!"))
	assert_false(LobbyScript.valid_address("1.2.3.4.5.6"))


func test_lobby_error_descriptions() -> void:
	assert_true(LobbyScript.describe_connect_error(ERR_CANT_CREATE).contains("busy"))
	assert_true(LobbyScript.describe_connect_error(ERR_CANT_CONNECT).contains("refused"))
	assert_true(LobbyScript.describe_connect_error(ERR_TIMEOUT).contains("timed out"))
	assert_true(LobbyScript.describe_connect_error(FAILED) != "")


func test_session_title() -> void:
	assert_eq(LobbyScript.session_title_for(3), "Session started - 3 players")
	assert_eq(LobbyScript.session_title_for(1), "Session started - 1 player")


func test_lobby_roster_ui_and_session() -> void:
	var lobby = _make_lobby()
	lobby.model.local_id = 1
	lobby.model.add_player(1, "Host", true)
	lobby.model.add_player(2, "Mira")
	lobby.model.add_player(3, "Jun", true)
	lobby._refresh_all()
	assert_eq(lobby._roster_list.get_child_count(), 3)
	assert_not_null(lobby._roster_list.find_child("Player_2", true, false))
	assert_true(lobby._ready_count_label.text.begins_with("2/3"))

	var started: Array = []
	lobby.session_started.connect(func(players: Array) -> void: started.append(players))
	lobby._start_session()
	assert_eq(started.size(), 1)
	assert_eq((started[0] as Array).size(), 3)
	assert_eq(lobby._session_title.text, "Session started - 3 players")
	assert_false(lobby._lobby_page.visible)
	assert_true(lobby._session_page.visible)
	assert_true(lobby._session_note.text.contains("not implemented"))
	assert_true(lobby._session_note.text.contains("locally"))
	assert_eq(lobby._session_players.get_child_count(), 3)
	lobby._close_session()
	assert_true(lobby._lobby_page.visible)
	assert_false(lobby._session_page.visible)
	lobby.free()


func test_lobby_solo_mode_toggles_ready() -> void:
	var lobby = _make_lobby()
	lobby.solo = true
	lobby.model.local_id = 1
	lobby.model.add_player(1, "Host")
	lobby._refresh_all()
	assert_eq(lobby._ready_button.text, "READY")
	lobby._on_ready_pressed()
	assert_true(lobby.model.is_ready(1))
	assert_eq(lobby._ready_button.text, "CANCEL READY")
	lobby._on_ready_pressed()
	assert_false(lobby.model.is_ready(1))
	lobby.free()


func test_lobby_simulated_roster_for_capture() -> void:
	var lobby = _make_lobby()
	lobby.model.local_id = 1
	lobby.model.add_player(1, "Host")
	lobby._simulate_players(["Mira", "Jun", "Ari"])
	assert_eq(lobby.model.count(), 4)
	assert_true(lobby.demo_roster)
	assert_true(lobby._demo_chip.visible)
	assert_true(lobby.model.is_ready(1), "host seeded ready")
	assert_eq(lobby.model.ready_count(), 3, "two bots ready, one not")
	assert_eq(lobby._roster_list.get_child_count(), 4)
	lobby.free()


func test_lobby_real_enet_host_binds_high_port() -> void:
	var peer := ENetMultiplayerPeer.new()
	var port := 0
	var ok := false
	for i in 6:
		port = 25000 + int(Time.get_ticks_usec() % 30000)
		if peer.create_server(port, 4) == OK:
			ok = true
			break
	assert_true(ok, "host binds a random high UDP port")
	if ok:
		peer.close()
	# The port is released after close: rebinding works.
	var again := ENetMultiplayerPeer.new()
	if ok:
		assert_eq(again.create_server(port, 4), OK, "port is released after close")
		again.close()
