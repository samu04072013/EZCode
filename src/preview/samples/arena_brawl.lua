-- Arena Brawl - 4 players on one screen, grab the coin (local multiplayer sample).
-- API: players(), btn(player, name), player_color(i)

local dots = {}
local coin = { x = 320, y = 180 }
local SPEED = 180

local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

local function spawn_coin()
  coin.x = math.random(30, 610)
  coin.y = math.random(30, 330)
end

function start()
  for i = 1, players() do
    dots[i] = { x = 80 + (i - 1) * 160, y = 180, score = 0 }
  end
  spawn_coin()
  print("ARENA BRAWL - grab the coin")
end

function update(dt)
  for i = 1, players() do
    local d = dots[i]
    if d == nil then
      -- a controller was plugged in mid-game
      d = { x = 320, y = 180, score = 0 }
      dots[i] = d
    end
    local dx, dy = btn(i, "left")
    d.x = clamp(d.x + dx * SPEED * dt, 14, 626)
    d.y = clamp(d.y + dy * SPEED * dt, 14, 346)
    if math.abs(d.x - coin.x) < 20 and math.abs(d.y - coin.y) < 20 then
      d.score = d.score + 1
      spawn_coin()
      sfx("blip")
    end
  end
end

function draw()
  cls(1)
  rectfill(0, 0, 640, 2, 3)
  rectfill(0, 358, 640, 2, 3)
  rectfill(0, 0, 2, 360, 3)
  rectfill(638, 0, 2, 360, 3)
  circfill(coin.x, coin.y, 7, 13)
  for i = 1, players() do
    local d = dots[i]
    if d ~= nil then
      circfill(d.x, d.y, 11, player_color(i))
      print("P" .. i .. " " .. d.score, d.x - 14, d.y - 30, player_color(i))
    end
  end
end
