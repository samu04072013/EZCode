extends RefCounted
## ProjectData variants behind the bundled online-level catalog.
##
## build_levels.gd saves one variant per catalog id as
## res://src/online/levels/<id>.ezp, so every catalog entry ships a real,
## loadable project - not a placeholder. Each variant has its own name,
## scripts, sprites, sounds and graph.


static func build(id: String, title: String) -> ProjectData:
	match id:
		"neon_runner":
			return _neon_runner(title)
		"star_drifter":
			return _star_drifter(title)
		"dungeon_dash":
			return _dungeon_dash(title)
		"chip_tune_lab":
			return _chip_tune_lab(title)
		"blob_farm":
			return _blob_farm(title)
		"gravity_golf":
			return _gravity_golf(title)
	return _fallback(title)


# --------------------------------------------------------------------------
# Levels
# --------------------------------------------------------------------------

static func _neon_runner(title: String) -> ProjectData:
	var p := _base(title)
	p.scripts["main.lua"] = """-- Neon Runner
-- Left/Right: steer. A: jump. Grab shards to grow the combo.

local player = { x = 160, y = 280, w = 12, h = 16, vy = 0 }
local speed = 210
local score = 0
local combo = 1
local shards = {}

function start()
  print("NEON RUNNER")
  for i = 1, 6 do
    shards[i] = { x = 200 + i * 74, y = 200 + (i % 3) * 44 }
  end
end

function update(dt)
  local ax = btn("left")
  player.x = clamp(player.x + ax * speed * dt, 24, 500)
  player.vy = player.vy + 640 * dt
  player.y = clamp(player.y + player.vy, 120, 292)
  if player.y >= 292 and btn("a") then player.vy = -330 end
  for _, s in ipairs(shards) do
    if math.abs(s.x - player.x) < 16 and math.abs(s.y - player.y) < 18 then
      score = score + 10 * combo
      combo = combo + 1
      sfx("shard")
      s.x = s.x - 560
      if s.x < 40 then s.x = s.x + 560 end
    end
  end
end

function draw()
  cls(1)
  rectfill(0, 310, 640, 50, 2)
  for x = 0, 640, 32 do rectfill(x, 310, 16, 2, 6) end
  rectfill(player.x, player.y, player.w, player.h, 6)
  rectfill(player.x + 2, player.y + 3, 4, 4, 5)
  for _, s in ipairs(shards) do
    circfill(s.x, s.y, 5, 8)
  end
  print("SCORE " .. score, 16, 12, 5)
  print("x" .. combo, 132, 12, 6)
end
"""
	p.scripts["lib/mathx.lua"] = """-- Shared helpers.
function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

function lerp(a, b, t)
  return a + (b - a) * t
end
"""
	p.sprites["runner"] = _sprite([
		"00066000",
		"00066000",
		"00666600",
		"06655660",
		"00666600",
		"00266200",
		"00200200",
		"02000200",
	], {"0": 0, "2": 2, "5": 5, "6": 6})
	p.sprites["shard"] = _sprite([
		"00000000",
		"00088000",
		"00888880",
		"08888888",
		"00888880",
		"00088000",
		"00000000",
		"00000000",
	], {"0": 0, "8": 8})
	p.sounds["shard"] = _sound(132, 16, "square", [
		{"step": 0, "note": 76, "len": 1, "vol": 0.7},
		{"step": 2, "note": 83, "len": 1, "vol": 0.6},
	])
	p.graphs["on_start"] = _graph([
		{"id": 1, "type": "event_start", "pos": Vector2(60, 90), "props": {}},
		{"id": 2, "type": "action_set_var", "pos": Vector2(320, 80), "props": {"name": "speed", "value": "210"}},
		{"id": 3, "type": "action_play_sound", "pos": Vector2(560, 80), "props": {"sound": "shard"}},
	], [
		{"from": 1, "from_port": 0, "to": 2, "to_port": 0},
		{"from": 2, "from_port": 0, "to": 3, "to_port": 0},
	])
	return p


static func _star_drifter(title: String) -> ProjectData:
	var p := _base(title)
	p.scripts["main.lua"] = """-- Star Drifter
-- Stick: thrust. A: fire. Dodge the belt.

local ship = { x = 320, y = 300, vx = 0, vy = 0 }
local bullets = {}
local rocks = {}
local wave = 1
local hull = 3

function start()
  print("STAR DRIFTER")
  for i = 1, 8 do
    rocks[i] = { x = 40 + i * 68, y = 40 + (i * 37) % 180, r = 6 + i % 3 * 4 }
  end
end

function update(dt)
  local ax, ay = btn("stick")
  ship.vx = (ship.vx + ax * 360 * dt) * 0.94
  ship.vy = (ship.vy + ay * 360 * dt) * 0.94
  ship.x = clamp(ship.x + ship.vx * dt, 20, 620)
  ship.y = clamp(ship.y + ship.vy * dt, 20, 340)
  if btn("a") and #bullets < 12 then
    bullets[#bullets + 1] = { x = ship.x, y = ship.y - 12 }
    sfx("laser")
  end
  for i = #bullets, 1, -1 do
    local b = bullets[i]
    b.y = b.y - 420 * dt
    if b.y < 0 then table.remove(bullets, i) end
  end
  for _, r in ipairs(rocks) do
    r.y = r.y + 26 * dt
    if r.y > 380 then
      r.y = -20
      r.x = math.random(40, 600)
    end
  end
end

function draw()
  cls(0)
  for i = 0, 40 do rectfill((i * 97) % 640, (i * 53) % 360, 1, 1, 3) end
  for _, r in ipairs(rocks) do circfill(r.x, r.y, r.r, 4) end
  for _, b in ipairs(bullets) do rectfill(b.x - 1, b.y - 6, 2, 8, 13) end
  rectfill(ship.x - 7, ship.y - 8, 14, 16, 8)
  rectfill(ship.x - 2, ship.y - 14, 4, 8, 6)
  print("WAVE " .. wave, 16, 12, 5)
  print("HULL " .. hull, 16, 30, 11)
end
"""
	p.scripts["lib/vec.lua"] = """-- Tiny 2D helpers.
function len(x, y)
  return math.sqrt(x * x + y * y)
end

function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end
"""
	p.sprites["ship"] = _sprite([
		"00000000",
		"00066000",
		"00066000",
		"00888800",
		"08888880",
		"08888880",
		"00888800",
		"00000000",
	], {"0": 0, "6": 6, "8": 8})
	p.sprites["rock"] = _sprite([
		"00000000",
		"00033000",
		"00333330",
		"03344330",
		"03333330",
		"00333300",
		"00033000",
		"00000000",
	], {"0": 0, "3": 3, "4": 4})
	p.sounds["laser"] = _sound(160, 16, "saw", [
		{"step": 0, "note": 88, "len": 1, "vol": 0.5},
		{"step": 1, "note": 84, "len": 1, "vol": 0.4},
	])
	p.graphs["on_start"] = _graph([
		{"id": 1, "type": "event_start", "pos": Vector2(50, 100), "props": {}},
		{"id": 2, "type": "action_print", "pos": Vector2(300, 70), "props": {"message": "drift!"}},
		{"id": 3, "type": "action_set_var", "pos": Vector2(300, 200), "props": {"name": "wave", "value": "1"}},
	], [
		{"from": 1, "from_port": 0, "to": 2, "to_port": 0},
		{"from": 1, "from_port": 0, "to": 3, "to_port": 0},
	])
	return p


static func _dungeon_dash(title: String) -> ProjectData:
	var p := _base(title)
	p.scripts["main.lua"] = """-- Dungeon Dash
-- D-pad moves, A swings, X drinks a potion. The torch is always dying.

local hero = { x = 3, y = 4, hp = 6, torch = 1.0 }
local chests = {
  { x = 5, y = 2, cursed = false },
  { x = 7, y = 6, cursed = true },
}
local floor = 1

function start()
  print("DUNGEON DASH - floor " .. floor)
end

function update(dt)
  hero.torch = hero.torch - dt * 0.08
  if hero.torch <= 0 then
    hero.torch = 1.0
    hero.hp = hero.hp - 1
    sfx("hurt")
  end
  local ax, ay = btn("dir")
  hero.x = clamp(hero.x + ax, 1, 9)
  hero.y = clamp(hero.y + ay, 1, 7)
  if btn("a") then
    for _, c in ipairs(chests) do
      if c.x == hero.x and c.y == hero.y and not c.open then
        c.open = true
        hero.hp = hero.hp - (c.cursed and 2 or 0)
        hero.torch = 1.0
        sfx("coin")
      end
    end
  end
end

function draw()
  cls(1)
  for y = 1, 7 do
    for x = 1, 9 do
      rectfill(x * 64, y * 44, 62, 42, ((x + y) % 2 == 0) and 2 or 1)
    end
  end
  for _, c in ipairs(chests) do
    rectfill(c.x * 64 + 18, c.y * 44 + 10, 26, 20, c.open and 3 or 12)
  end
  circfill(hero.x * 64 + 32, hero.y * 44 + 22, 12, 6)
  rectfill(16, 12, 160 * hero.torch, 6, 12)
  print("HP " .. hero.hp, 16, 24, 5)
end
"""
	p.scripts["lib/floor.lua"] = """-- Floor generation helpers.
function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

function tile_hash(x, y)
  return (x * 73856093) ~ (y * 19349663)
end
"""
	p.sprites["hero"] = _sprite([
		"00000000",
		"00066000",
		"00666600",
		"06655660",
		"00666600",
		"00222200",
		"00200200",
		"02200220",
	], {"0": 0, "2": 2, "5": 5, "6": 6})
	p.sprites["chest"] = _sprite([
		"00000000",
		"00000000",
		"0cccc000",
		"0c444c00",
		"0c444c00",
		"0cccc000",
		"00000000",
		"00000000",
	], {"0": 0, "c": 12, "4": 4})
	p.sounds["coin"] = _sound(150, 16, "square", [
		{"step": 0, "note": 84, "len": 1, "vol": 0.6},
		{"step": 2, "note": 91, "len": 2, "vol": 0.5},
	])
	p.sounds["hurt"] = _sound(120, 16, "noise", [
		{"step": 0, "note": 48, "len": 2, "vol": 0.8},
	])
	p.graphs["on_start"] = _graph([
		{"id": 1, "type": "event_start", "pos": Vector2(60, 90), "props": {}},
		{"id": 2, "type": "action_set_var", "pos": Vector2(320, 90), "props": {"name": "floor", "value": "1"}},
		{"id": 3, "type": "action_print", "pos": Vector2(560, 90), "props": {"message": "descend..."}},
	], [
		{"from": 1, "from_port": 0, "to": 2, "to_port": 0},
		{"from": 2, "from_port": 0, "to": 3, "to_port": 0},
	])
	return p


static func _chip_tune_lab(title: String) -> ProjectData:
	var p := _base(title)
	p.scripts["main.lua"] = """-- Chip Tune Lab
-- D-pad paints, A toggles a step, Y starts/stops the loop.

local steps = 16
local rows = 4
local grid = {}
local cursor = { x = 1, y = 1 }
local playing = false
local beat = 0

function start()
  for y = 1, rows do
    grid[y] = {}
    for x = 1, steps do grid[y][x] = false end
  end
  grid[1][1] = true
  grid[2][5] = true
  grid[3][9] = true
  print("CHIP TUNE LAB")
end

function update(dt)
  local ax, ay = btn("dir")
  cursor.x = wrap(cursor.x + ax, 1, steps)
  cursor.y = wrap(cursor.y + ay, 1, rows)
  if btn("a") then
    grid[cursor.y][cursor.x] = not grid[cursor.y][cursor.x]
    sfx("tick")
  end
  if btn("y") then playing = not playing end
  if playing then
    beat = (beat + dt * 8) % steps
    local column = math.floor(beat) + 1
    for y = 1, rows do
      if grid[y][column] then sfx("tone") end
    end
  end
end

function draw()
  cls(0)
  for y = 1, rows do
    for x = 1, steps do
      local on = grid[y][x]
      rectfill(40 + (x - 1) * 36, 60 + (y - 1) * 48, 30, 40, on and (6 + y) or 2)
    end
  end
  local cx = 40 + (cursor.x - 1) * 36
  local cy = 60 + (cursor.y - 1) * 48
  rectfill(cx - 2, cy - 2, 34, 44, 5)
  if playing then
    local bx = 40 + math.floor(beat) * 36
    rectfill(bx, 48, 30, 6, 13)
  end
  print(playing and "PLAYING" or "PAUSED", 16, 12, 6)
end
"""
	p.scripts["lib/grid.lua"] = """-- Wrap-around grid helpers.
function wrap(v, lo, hi)
  local span = hi - lo + 1
  return lo + ((v - lo) % span + span) % span
end

function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end
"""
	p.sprites["note"] = _sprite([
		"00000000",
		"0000cc00",
		"0000cc00",
		"0000cc00",
		"00cccc00",
		"0ccccc00",
		"00ccc000",
		"00000000",
	], {"0": 0, "c": 12})
	p.sounds["tick"] = _sound(128, 16, "square", [
		{"step": 0, "note": 96, "len": 1, "vol": 0.4},
	])
	p.sounds["tone"] = _sound(128, 16, "triangle", [
		{"step": 0, "note": 72, "len": 4, "vol": 0.5},
	])
	p.graphs["on_start"] = _graph([
		{"id": 1, "type": "event_start", "pos": Vector2(60, 90), "props": {}},
		{"id": 2, "type": "action_play_sound", "pos": Vector2(320, 90), "props": {"sound": "tone"}},
	], [
		{"from": 1, "from_port": 0, "to": 2, "to_port": 0},
	])
	return p


static func _blob_farm(title: String) -> ProjectData:
	var p := _base(title)
	p.scripts["main.lua"] = """-- Blob Farm
-- A cozy paddock. A pets a blob, D-pad walks, nothing can hurt you.

local farmer = { x = 320, y = 280 }
local blobs = {}
local sprouts = {}
local day = 1

function start()
  for i = 1, 5 do
    blobs[i] = { x = 120 + i * 80, y = 220, mood = 2, hat = i % 2 == 0 }
  end
  for i = 1, 4 do
    sprouts[i] = { x = 100 + i * 120, y = 300, growth = 0.2 }
  end
  print("BLOB FARM - day " .. day)
end

function update(dt)
  local ax, ay = btn("dir")
  farmer.x = clamp(farmer.x + ax * 160 * dt, 40, 600)
  farmer.y = clamp(farmer.y + ay * 160 * dt, 180, 320)
  for _, b in ipairs(blobs) do
    if math.abs(b.x - farmer.x) < 20 and math.abs(b.y - farmer.y) < 20 then
      if btn("a") then
        b.mood = math.min(3, b.mood + 1)
        sfx("boop")
      end
    end
  end
  for _, s in ipairs(sprouts) do
    s.growth = math.min(1, s.growth + dt * 0.05)
  end
end

function draw()
  cls(2)
  rectfill(0, 320, 640, 40, 7)
  for _, s in ipairs(sprouts) do
    rectfill(s.x, s.y - 24 * s.growth, 4, 24 * s.growth, 13)
    circfill(s.x + 2, s.y - 24 * s.growth, 4, 14)
  end
  for _, b in ipairs(blobs) do
    circfill(b.x, b.y, 12, 6)
    circfill(b.x - 6, b.y - 5, 2, 0)
    circfill(b.x + 6, b.y - 5, 2, 0)
    if b.hat then rectfill(b.x - 6, b.y - 16, 12, 4, 11) end
  end
  rectfill(farmer.x - 4, farmer.y - 4, 8, 14, 8)
  print("DAY " .. day .. "   BLOBS " .. #blobs, 16, 12, 5)
end
"""
	p.scripts["lib/farm.lua"] = """-- Farm helpers.
function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

function mood_name(m)
  return ({"sleepy", "ok", "happy", "delighted"})[m] or "?"
end
"""
	p.sprites["blob"] = _sprite([
		"00000000",
		"00066000",
		"00666600",
		"06666660",
		"66066066",
		"06666660",
		"00666600",
		"00000000",
	], {"0": 0, "6": 6})
	p.sprites["sprout"] = _sprite([
		"00000000",
		"00000000",
		"00070000",
		"00777000",
		"00070000",
		"00070000",
		"00070000",
		"00000000",
	], {"0": 0, "7": 13})
	p.sounds["boop"] = _sound(110, 16, "triangle", [
		{"step": 0, "note": 67, "len": 2, "vol": 0.5},
	])
	p.graphs["on_start"] = _graph([
		{"id": 1, "type": "event_start", "pos": Vector2(60, 90), "props": {}},
		{"id": 2, "type": "action_set_var", "pos": Vector2(320, 90), "props": {"name": "day", "value": "1"}},
	], [
		{"from": 1, "from_port": 0, "to": 2, "to_port": 0},
	])
	return p


static func _gravity_golf(title: String) -> ProjectData:
	var p := _base(title)
	p.scripts["main.lua"] = """-- Gravity Golf
-- Aim with the stick, hold A to charge, release to putt.

local ball = { x = 120, y = 280, vx = 0, vy = 0, r = 6 }
local hole = { x = 520, y = 140, r = 12 }
local planets = {
  { x = 320, y = 220, r = 34, pull = 900 },
  { x = 460, y = 80, r = 18, pull = 500 },
}
local power = 0
local strokes = 0
local sunk = false

function start()
  print("GRAVITY GOLF - hole 7")
end

function update(dt)
  if sunk then
    if btn("a") then
      ball = { x = 120, y = 280, vx = 0, vy = 0, r = 6 }
      strokes = 0
      sunk = false
    end
    return
  end
  if btn("a") then
    power = math.min(1, power + dt)
  elseif power > 0 then
    local ax, ay = btn("stick")
    ball.vx = ax * 420 * power
    ball.vy = ay * 420 * power
    power = 0
    strokes = strokes + 1
    sfx("putt")
  end
  for _, pl in ipairs(planets) do
    local dx = pl.x - ball.x
    local dy = pl.y - ball.y
    local d = math.max(24, math.sqrt(dx * dx + dy * dy))
    ball.vx = ball.vx + dx / d * pl.pull * dt
    ball.vy = ball.vy + dy / d * pl.pull * dt
  end
  ball.vx = ball.vx * 0.995
  ball.vy = ball.vy * 0.995
  ball.x = ball.x + ball.vx * dt
  ball.y = ball.y + ball.vy * dt
  if math.abs(ball.x - hole.x) < hole.r and math.abs(ball.y - hole.y) < hole.r then
    sunk = true
    sfx("hole")
  end
end

function draw()
  cls(0)
  for _, pl in ipairs(planets) do circfill(pl.x, pl.y, pl.r, 9) end
  circfill(hole.x, hole.y, hole.r, 1)
  circfill(hole.x, hole.y, hole.r - 4, 0)
  circfill(ball.x, ball.y, ball.r, 5)
  if power > 0 then rectfill(16, 330, 200 * power, 8, 6) end
  print(sunk and "IN THE HOLE!" or ("STROKES " .. strokes), 16, 12, 6)
end
"""
	p.scripts["lib/physics.lua"] = """-- Gravity helpers.
function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

function attract(body, planet, dt)
  local dx = planet.x - body.x
  local dy = planet.y - body.y
  local d = math.max(24, math.sqrt(dx * dx + dy * dy))
  body.vx = body.vx + dx / d * planet.pull * dt
  body.vy = body.vy + dy / d * planet.pull * dt
end
"""
	p.sprites["ball"] = _sprite([
		"00000000",
		"00055000",
		"00555550",
		"05555555",
		"05555555",
		"00555550",
		"00055000",
		"00000000",
	], {"0": 0, "5": 5})
	p.sprites["planet"] = _sprite([
		"00099000",
		"00999990",
		"09999999",
		"09999999",
		"09999999",
		"00999990",
		"00099000",
		"00000000",
	], {"0": 0, "9": 9})
	p.sounds["putt"] = _sound(140, 16, "square", [
		{"step": 0, "note": 60, "len": 1, "vol": 0.6},
	])
	p.sounds["hole"] = _sound(140, 16, "triangle", [
		{"step": 0, "note": 79, "len": 2, "vol": 0.6},
		{"step": 2, "note": 84, "len": 2, "vol": 0.5},
		{"step": 4, "note": 88, "len": 4, "vol": 0.4},
	])
	p.graphs["on_start"] = _graph([
		{"id": 1, "type": "event_start", "pos": Vector2(60, 90), "props": {}},
		{"id": 2, "type": "action_set_var", "pos": Vector2(320, 90), "props": {"name": "strokes", "value": "0"}},
		{"id": 3, "type": "action_print", "pos": Vector2(560, 90), "props": {"message": "hole 7"}},
	], [
		{"from": 1, "from_port": 0, "to": 2, "to_port": 0},
		{"from": 2, "from_port": 0, "to": 3, "to_port": 0},
	])
	return p


static func _fallback(title: String) -> ProjectData:
	var p := _base(title)
	p.scripts["main.lua"] = "-- %s\nfunction start()\n  print(\"hello\")\nend\n" % title
	return p


# --------------------------------------------------------------------------
# Building blocks
# --------------------------------------------------------------------------

static func _base(title: String) -> ProjectData:
	var p := ProjectData.new()
	p.project_name = title
	p.entry_script = "main.lua"
	p.settings = {
		"target_mode": "tv",
		"lua_sandbox": true,
		"autosave_seconds": 60,
		"ui_scale": 1.0,
	}
	return p


static func _sprite(rows: Array, legend: Dictionary) -> Dictionary:
	var h := rows.size()
	var w: int = String(rows[0]).length()
	var pixels := PackedByteArray()
	pixels.resize(w * h)
	for y in h:
		var row: String = rows[y]
		for x in mini(w, row.length()):
			pixels[y * w + x] = int(legend.get(row.substr(x, 1), 0))
	return {
		"w": w, "h": h,
		"palette": PackedColorArray(ProjectData.DEFAULT_PALETTE),
		"frames": [{"pixels": pixels, "duration_ms": 100}],
	}


static func _sound(bpm: int, steps: int, wave: String, notes: Array) -> Dictionary:
	return {"bpm": bpm, "steps": steps, "channels": [{"wave": wave, "notes": notes}]}


static func _graph(nodes: Array, connections: Array) -> Dictionary:
	return {"nodes": nodes, "connections": connections}
