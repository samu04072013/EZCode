-- Split Duel - 2 player splitscreen duel (local multiplayer sample).
-- API: players(), btn(player, name), player_color(i), split(mode), camera(player, x, y)

split("vertical")

local HALF = 320
local SPEED = 170
local fighters = {
  { x = 150, y = 180, hp = 3 },
  { x = 490, y = 180, hp = 3 },
}
local winner = 0

local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

function start()
  print("SPLIT DUEL - touch and press A to strike")
end

function update(dt)
  if winner > 0 then
    if btn(1, "a") or btn(2, "a") then
      fighters[1].hp = 3
      fighters[2].hp = 3
      winner = 0
    end
    return
  end

  for i = 1, 2 do
    local f = fighters[i]
    local dx, dy = btn(i, "left")
    f.x = clamp(f.x + dx * SPEED * dt, 12, 628)
    f.y = clamp(f.y + dy * SPEED * dt, 12, 348)
    -- each player's viewport follows their own fighter
    camera(i, f.x - (i - 1) * HALF - HALF / 2, 0)
  end

  local a = fighters[1]
  local b = fighters[2]
  if math.abs(a.x - b.x) < 22 and math.abs(a.y - b.y) < 22 then
    if btn(1, "a") then b.hp = b.hp - 1 end
    if btn(2, "a") then a.hp = a.hp - 1 end
    -- push apart so one touch deals one hit
    if a.x < b.x then
      a.x = a.x - 8
      b.x = b.x + 8
    else
      a.x = a.x + 8
      b.x = b.x - 8
    end
  end

  if a.hp <= 0 then winner = 2 end
  if b.hp <= 0 then winner = 1 end
end

function draw()
  cls(1)
  for x = 0, 640, 40 do rectfill(x, 0, 1, 360, 2) end
  for y = 0, 360, 40 do rectfill(0, y, 640, 1, 2) end
  for i = 1, 2 do
    local f = fighters[i]
    circfill(f.x, f.y, 10, player_color(i))
    print("P" .. i .. " HP " .. f.hp, f.x - 24, f.y - 30, player_color(i))
  end
  if winner > 0 then
    print("P" .. winner .. " WINS - press A", 232, 168, 13)
  end
end
