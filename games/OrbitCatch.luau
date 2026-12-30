-- ============================================================
-- Orbit Catch  (game module)
-- ============================================================
-- Things fly out from the middle. Turn the paddle around the ring
-- to catch the diamonds and let the round hazards go past.
-- LEFT turns the paddle anticlockwise, RIGHT clockwise.
-- ============================================================

local Console = require('Console')
local Draw = require('Draw')

-- Each list is { easy, normal, hard }.
local SPAWN_SECONDS = { 1.5, 1.2, 0.95 }
local HAZARD_CHANCE = { 0.2, 0.3, 0.42 }
-- Half the paddle's length, in radians.
local PADDLE_HALF = { 0.44, 0.38, 0.32 }

local LIVES = 3
-- Units a second, at the start and at TOP_SCORE.
local TRAVEL_SPEED = { 36, 64 }
local TOP_SCORE = 40

local PADDLE_SPEED = 3.6
-- How far one tap turns the paddle.
local TAP_TURN = 0.16

local RADIUS = 62
local CENTER_X = Console.WIDTH / 2
local CENTER_Y = Console.HEIGHT / 2
local TURN = math.pi * 2

type Flyer = {
  angle: number,
  distance: number,
  hazard: boolean,
  -- Nil until it reaches the ring. Then what is left of its way out.
  leaving: number?,
}

type Round = {
  host: Console.Host,
  settings: Console.Settings,
  lives: number,
  paddle: number,
  flyers: { Flyer },
  nextSpawn: number,
  -- Where the last diamond went, so the next one is in reach.
  lastAngle: number,
  sinceGem: number,
  pulse: number,
}

local ring = Path.new()
local ringPaint =
  Paint.with({ style = 'stroke', thickness = 1.5, color = 0x80191D0B })
local arcPaint = Paint.with({
  style = 'stroke',
  thickness = 6,
  cap = 'round',
  color = 0xFF191D0B,
})

local function addArc(path: Path, from: number, to: number)
  local steps = math.max(2, math.ceil(math.abs(to - from) / 0.1))
  for i = 0, steps do
    local angle = from + (to - from) * i / steps
    local point = Vector.xy(math.cos(angle) * RADIUS, math.sin(angle) * RADIUS)
    if i == 0 then
      path:moveTo(point)
    else
      path:lineTo(point)
    end
  end
end

addArc(ring, 0, TURN)
ring:close()

-- The shortest way round from one angle to another.
local function angleBetween(from: number, to: number): number
  return (to - from + math.pi) % TURN - math.pi
end

local function spawn(self: Round)
  local interval = SPAWN_SECONDS[self.settings.difficulty]
  local hazard = math.random() < HAZARD_CHANCE[self.settings.difficulty]
  self.sinceGem += interval
  local angle: number
  if hazard then
    angle = math.random() * TURN
  else
    -- Never further than the paddle can travel in time.
    local reach = math.min(PADDLE_SPEED * self.sinceGem * 0.7, math.pi)
    angle = self.lastAngle + (math.random() * 2 - 1) * reach
    self.lastAngle = angle
    self.sinceGem = 0
  end
  table.insert(self.flyers, {
    angle = angle,
    distance = 0,
    hazard = hazard,
    leaving = nil,
  })
end

local function loseLife(self: Round)
  self.lives -= 1
  self.host.shake(3)
  if self.lives <= 0 then
    self.host.gameOver('GAME OVER')
  end
end

-- Each console gets its own copy of the game.
local function create(): Console.Game
  local round: Round? = nil

  local function init(host: Console.Host, settings: Console.Settings)
    host.setLabel('SCORE')
    host.setMessage('')
    round = {
      host = host,
      settings = settings,
      lives = LIVES,
      paddle = -math.pi / 2,
      flyers = {},
      nextSpawn = 0.6,
      lastAngle = -math.pi / 2,
      sinceGem = 0,
      pulse = 0,
    }
  end

  local function update(seconds: number)
    local self = round
    if not self then
      return
    end

    self.paddle += self.host.heldDirection() * PADDLE_SPEED * seconds
    self.pulse = math.max(self.pulse - seconds * 4, 0)

    self.nextSpawn -= seconds
    if self.nextSpawn <= 0 then
      spawn(self)
      self.nextSpawn += SPAWN_SECONDS[self.settings.difficulty]
    end

    local t = math.min(self.host.score() / TOP_SCORE, 1)
    local step = (TRAVEL_SPEED[1] + (TRAVEL_SPEED[2] - TRAVEL_SPEED[1]) * t)
      * seconds
    local half = PADDLE_HALF[self.settings.difficulty]

    for i = #self.flyers, 1, -1 do
      local flyer = self.flyers[i]
      flyer.distance += step
      if flyer.leaving then
        flyer.leaving -= seconds * 4
        if flyer.leaving <= 0 then
          table.remove(self.flyers, i)
        end
      elseif flyer.distance >= RADIUS - 4 then
        -- A little forgiving for diamonds, a little less for hazards.
        local reach = if flyer.hazard then half else half + 0.08
        local caught = math.abs(angleBetween(self.paddle, flyer.angle)) <= reach
        if caught then
          table.remove(self.flyers, i)
        else
          flyer.leaving = 1
        end
        if caught and not flyer.hazard then
          self.host.setScore(self.host.score() + 1)
          self.pulse = 1
        elseif caught or not flyer.hazard then
          loseLife(self)
        end
      end
    end
  end

  local function handleInput(button: Console.Button)
    local self = round
    if not self then
      return
    end
    if button == 'LEFT' then
      self.paddle -= TAP_TURN
    elseif button == 'RIGHT' then
      self.paddle += TAP_TURN
    end
  end

  local function draw(renderer: Renderer)
    local self = round
    if not self then
      return
    end

    Draw.lives(renderer, self.lives)
    Draw.disc(renderer, CENTER_X, CENTER_Y, 5, Draw.SHADE)

    for _, flyer in ipairs(self.flyers) do
      local x = CENTER_X + math.cos(flyer.angle) * flyer.distance
      local y = CENTER_Y + math.sin(flyer.angle) * flyer.distance
      local size = 5 * (flyer.leaving or 1)
      if flyer.hazard then
        Draw.disc(renderer, x, y, size, Draw.INK)
      else
        Draw.diamond(renderer, x, y, size, Draw.INK)
        Draw.diamond(renderer, x, y, size * 0.6, Draw.FLASH)
      end
    end

    renderer:save()
    renderer:transform(Mat2D.withTranslation(CENTER_X, CENTER_Y))
    renderer:drawPath(ring, ringPaint)
    -- A new path, as the renderer still holds the last one.
    local arc = Path.new()
    local half = PADDLE_HALF[self.settings.difficulty]
    addArc(arc, self.paddle - half, self.paddle + half)
    arcPaint.thickness = 6 + self.pulse * 4
    renderer:drawPath(arc, arcPaint)
    renderer:restore()
  end

  local function destroy()
    round = nil
  end

  return {
    init = init,
    update = update,
    handleInput = handleInput,
    draw = draw,
    destroy = destroy,
  }
end

return create
