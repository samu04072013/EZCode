class_name MenuPrefs
extends RefCounted
## Small persisted preferences owned by the main menu / lobby:
## the player name and the last IP used to join a LAN lobby.
##
## Stored in `user://menu.cfg` with [ConfigFile]. The editor's own display and
## input settings live in `user://settings.cfg` (UISettings) - this file only
## holds the front-end identity values.

const DEFAULT_PATH := "user://menu.cfg"
const MAX_NAME_LENGTH := 16
const DEFAULT_IP := "127.0.0.1"

var path := DEFAULT_PATH
var player_name := "Player"
var last_ip := DEFAULT_IP


func _init(config_path := DEFAULT_PATH) -> void:
	path = config_path
	player_name = default_name()


## Best-guess name for a first boot: the OS account name, cleaned up.
static func default_name() -> String:
	var raw := OS.get_environment("USER")
	if raw.strip_edges() == "":
		raw = OS.get_environment("USERNAME")
	var cleaned := sanitize_name(raw.capitalize())
	return cleaned if cleaned != "" else "Player"


## One display-safe line: control characters dropped, whitespace collapsed,
## trimmed and capped to [constant MAX_NAME_LENGTH].
static func sanitize_name(raw: String) -> String:
	var out := ""
	var last_space := true
	for i in raw.length():
		var code := raw.unicode_at(i)
		if code < 32 or code == 127:
			continue
		var ch := raw[i]
		if ch == " " or ch == "\t":
			if last_space:
				continue
			last_space = true
			out += " "
		else:
			last_space = false
			out += ch
	out = out.strip_edges()
	if out.length() > MAX_NAME_LENGTH:
		out = out.substr(0, MAX_NAME_LENGTH).strip_edges()
	return out


func load_prefs() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return false
	var stored := sanitize_name(String(cfg.get_value("player", "name", player_name)))
	if stored != "":
		player_name = stored
	var ip := String(cfg.get_value("online", "last_ip", last_ip)).strip_edges()
	if ip != "":
		last_ip = ip
	return true


func save_prefs() -> bool:
	player_name = sanitize_name(player_name)
	if player_name == "":
		player_name = "Player"
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", player_name)
	cfg.set_value("online", "last_ip", last_ip)
	return cfg.save(path) == OK
