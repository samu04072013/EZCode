class_name LobbyModel
extends RefCounted
## Roster shared by every peer in a LAN lobby: peer id -> name, ready flag and
## colour slot. Pure data (no UI, no networking), so it is trivial to test and
## is sent over RPC as the dictionary from [method to_dict].

const MenuPrefsScript := preload("res://src/menu/menu_prefs.gd")

const MAX_PLAYERS := 8
const HOST_ID := 1
const COLORS: Array[Color] = [
	ThemeFactory.MINT,
	ThemeFactory.CYAN,
	ThemeFactory.PINK,
	ThemeFactory.AMBER,
	ThemeFactory.VIOLET,
	ThemeFactory.RED,
]

## Id of the player sitting at this peer.
var local_id := HOST_ID
## id (int) -> {id: int, name: String, ready: bool, color: int}
var players: Dictionary = {}


func clear() -> void:
	players.clear()


func count() -> int:
	return players.size()


func has_player(id: int) -> bool:
	return players.has(id)


func get_player(id: int) -> Dictionary:
	var entry: Dictionary = players.get(id, {})
	return entry.duplicate()


func color_for_index(index: int) -> Color:
	return COLORS[posmod(index, COLORS.size())]


func color_for(id: int) -> Color:
	var entry: Dictionary = players.get(id, {})
	return color_for_index(int(entry.get("color", 0)))


## Smallest colour slot not used by the current roster.
func next_color_index() -> int:
	var used := {}
	for id in players:
		used[int(players[id].get("color", 0))] = true
	var i := 0
	while used.has(i) and i < 64:
		i += 1
	return i


func add_player(id: int, name: String, ready := false, color_index := -1) -> Dictionary:
	if id <= 0 or players.has(id) or players.size() >= MAX_PLAYERS:
		return {}
	var clean := MenuPrefsScript.sanitize_name(name)
	if clean == "":
		clean = "Player"
	var color := color_index if color_index >= 0 else next_color_index()
	var entry := {"id": id, "name": clean, "ready": ready, "color": color}
	players[id] = entry
	return entry.duplicate()


func remove_player(id: int) -> bool:
	return players.erase(id)


func rename_player(id: int, name: String) -> bool:
	if not players.has(id):
		return false
	var clean := MenuPrefsScript.sanitize_name(name)
	if clean == "":
		return false
	players[id]["name"] = clean
	return true


## Returns true only when the value actually changed.
func set_ready(id: int, ready: bool) -> bool:
	if not players.has(id):
		return false
	if bool(players[id]["ready"]) == ready:
		return false
	players[id]["ready"] = ready
	return true


func toggle_ready(id: int) -> bool:
	if not players.has(id):
		return false
	return set_ready(id, not bool(players[id]["ready"]))


func is_ready(id: int) -> bool:
	return bool(players.get(id, {}).get("ready", false))


func ready_count() -> int:
	var n := 0
	for id in players:
		if bool(players[id]["ready"]):
			n += 1
	return n


func all_ready() -> bool:
	return not players.is_empty() and ready_count() == players.size()


## Host first, then ascending peer id.
func sorted_ids() -> Array[int]:
	var ids: Array[int] = []
	for id in players:
		ids.append(int(id))
	ids.sort()
	return ids


func sorted_players() -> Array:
	var out: Array = []
	for id in sorted_ids():
		out.append((players[id] as Dictionary).duplicate())
	return out


## Wire format: an array (not a dictionary keyed by id) so it survives any
## variant encoding and is easy to validate on the other side.
func to_dict() -> Dictionary:
	var list: Array = []
	for entry in sorted_players():
		list.append({
			"id": int(entry["id"]),
			"name": String(entry["name"]),
			"ready": bool(entry["ready"]),
			"color": int(entry["color"]),
		})
	return {"version": 1, "players": list}


## Replace the roster from a wire dictionary. Malformed entries are skipped;
## returns false (and leaves the roster untouched) when nothing usable arrived.
func apply_dict(data: Dictionary) -> bool:
	if not data.has("players") or not data["players"] is Array:
		return false
	var next := {}
	for raw in data["players"]:
		if not raw is Dictionary or next.size() >= MAX_PLAYERS:
			continue
		var id := int(raw.get("id", 0))
		if id <= 0 or next.has(id):
			continue
		var clean := MenuPrefsScript.sanitize_name(String(raw.get("name", "Player")))
		if clean == "":
			clean = "Player"
		next[id] = {
			"id": id,
			"name": clean,
			"ready": bool(raw.get("ready", false)),
			"color": maxi(0, int(raw.get("color", next.size()))),
		}
	if next.is_empty():
		return false
	players = next
	return true
