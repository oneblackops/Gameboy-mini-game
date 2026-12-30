-- ============================================================
-- JetBlitz  (game module)
-- ============================================================
-- Rocks fall, the jet dodges. LEFT and RIGHT change lane.
--
-- The rocks and the jet are artwork in the scene. This module moves
-- them through View Model 1 and never draws anything itself.
-- ============================================================

local Console = require('Console')

-- ── Difficulty ──────────────────────────────────────────────
-- Each pair is { value at score 0, value at TOP_SPEED_SCORE }.
-- The game moves smoothly from one to the other as you score.

local TOP_SPEED_SCORE = 80

-- How fast rocks fall. The visible screen is about 560 units tall.
local FALL_SPEED = { 240, 640 }

-- Seconds between waves of rocks.
local WAVE_GAP = { 1.4, 0.7 }

-- Milliseconds the jet takes to change lane.
local JET_MOVE_MS = { 280, 140 }

-- ── Jet feel ────────────────────────────────────────────────
-- The jet is pulled to its lane by a spring, so it speeds up, slows
-- down and can change its mind halfway. The spring's own target
-- glides across, so the jet eases into a move instead of jerking.

-- 1 stops dead on the lane. Lower drifts past it and settles back.
local JET_DAMPING = 0.82

-- How quickly that target glides, compared with the spring. Lower is a
-- softer start.
local JET_EASE = 2.2

-- How far the jet leans into a one lane move, in degrees, and the most
-- it can ever lean.
local JET_LEAN = 20
local JET_MAX_LEAN = 28

-- How quickly it leans over and levels out. Lower feels heavier.
local JET_LEAN_RATE = 20

-- 1 levels out dead flat. Lower rocks a touch the other way first.
local JET_LEAN_DAMPING = 0.7

-- How much narrower the jet looks at full lean, as if it rolled.
local JET_ROLL = 0.22

-- The jet floats a little even in a straight line. Looks only: hits
-- are checked without it.
local JET_BOB = 1.3
local JET_BOB_SECONDS = 1.9
local JET_SWAY = 1.6
local JET_SWAY_SECONDS = 2.7

-- How far it sinks back in a full lean.
local JET_TURN_DIP = 1.6

-- What the DIFFICULTY setting does to rock speed and wave rate.
local DIFFICULTY_PACE = { 0.75, 1, 1.25 }

-- Score needed before two, then three, rocks can fall at once.
local TWO_ROCKS_SCORE = 6
local THREE_ROCKS_SCORE = 25

-- Seconds before the first rock of a round.
local FIRST_WAVE_DELAY = 0.3

-- Rocks in one wave start up to this far apart, so they don't
-- fall in a straight line.
local WAVE_STAGGER = 50

-- ── Layout ──────────────────────────────────────────────────
-- Everything here is measured in the space of ROCK GROUP.

local LANE_COUNT = 5
local ROCKS_PER_LANE = 3
local LANE_X = { -257, -131, 7, 136, 268 }

-- Above and below the visible screen.
local ROCK_PARK_Y = -90
local ROCK_END_Y = 580

-- The jet's x with JET POSITION at -1 and at 1.
local JET_LEFT_X = -258
local JET_RIGHT_X = 264
local JET_Y = 421
-- About 75% of the drawn hitbox. Lower is more forgiving.
local JET_HALF_W = 26.6
local JET_HALF_H = 25.1
local ROCK_RADIUS = 21

-- ── Types ───────────────────────────────────────────────────

type Rock = {
  yProperty: Property<number>?,
  y: number,
  falling: boolean,
  passed: boolean,
}

type JetBlitz = {
  host: Console.Host,
  settings: Console.Settings,

  -- One list of rocks per lane, left to right.
  lanes: { { Rock } },
  nextWave: number,

  -- Where the jet is, from -1 (far left) to 1 (far right), how fast it
  -- is moving, and its lean, where 1 is a full one lane lean.
  jetPosition: number,
  jetVelocity: number,
  jetLean: number,
  jetLeanVelocity: number,
  -- Where the spring is pulling to right now.
  jetAim: number,
  -- Runs on for the floating.
  jetClock: number,

  score: Property<number>?,
  jetLoc: Property<number>?,
  jetPositionProperty: Property<number>?,
  jetTilt: Property<number>?,
  jetWidth: Property<number>?,
  jetBob: Property<number>?,
  -- 1 while the jet's artwork is on show, otherwise 0.
  jetVisible: Property<number>?,
}

-- ── Small helpers ───────────────────────────────────────────

local function numberOf(property: Property<number>?): number
  return if property then property.value else 0
end

local function setNumber(property: Property<number>?, value: number)
  if property and property.value ~= value then
    property.value = value
  end
end

-- ── Speed ───────────────────────────────────────────────────

-- Picks the value for the current score out of a { start, top } pair.
local function ramp(self: JetBlitz, range: { number }): number
  local t = math.min(numberOf(self.score) / TOP_SPEED_SCORE, 1)
  return range[1] + (range[2] - range[1]) * t
end

local function pace(self: JetBlitz): number
  return DIFFICULTY_PACE[self.settings.difficulty] or 1
end

-- ── Rocks ───────────────────────────────────────────────────

local function parkRock(rock: Rock)
  rock.falling = false
  rock.y = ROCK_PARK_Y
  setNumber(rock.yProperty, ROCK_PARK_Y)
end

local function parkRocks(self: JetBlitz)
  for _, lane in ipairs(self.lanes) do
    for _, rock in ipairs(lane) do
      parkRock(rock)
    end
  end
end

-- True when every lane is open, or sits right next to an open one.
-- So a wave can always be dodged with a single press.
local function canDodge(blocked: { boolean }): boolean
  for i = 1, LANE_COUNT do
    local leftOpen = i > 1 and not blocked[i - 1]
    local rightOpen = i < LANE_COUNT and not blocked[i + 1]
    if blocked[i] and not leftOpen and not rightOpen then
      return false
    end
  end
  return true
end

local function dropRock(lane: { Rock })
  for _, rock in ipairs(lane) do
    if not rock.falling then
      rock.falling = true
      rock.passed = false
      rock.y = ROCK_PARK_Y - math.random() * WAVE_STAGGER
      return
    end
  end
end

local function dropWave(self: JetBlitz)
  local score = numberOf(self.score)
  local most = 1
  if score >= THREE_ROCKS_SCORE then
    most = 3
  elseif score >= TWO_ROCKS_SCORE then
    most = 2
  end

  local blocked: { boolean } = { false, false, false, false, false }

  -- Add rocks one at a time, skipping lanes that would trap the jet.
  for _ = 1, math.random(1, most) do
    local choices: { number } = {}
    for i = 1, LANE_COUNT do
      if not blocked[i] then
        blocked[i] = true
        if canDodge(blocked) then
          table.insert(choices, i)
        end
        blocked[i] = false
      end
    end
    if #choices > 0 then
      local pick = choices[math.random(1, #choices)]
      blocked[pick] = true
      dropRock(self.lanes[pick])
    end
  end
end

local function moveRocks(self: JetBlitz, seconds: number)
  self.nextWave -= seconds
  if self.nextWave <= 0 then
    dropWave(self)
    self.nextWave += ramp(self, WAVE_GAP) / pace(self)
  end

  local step = ramp(self, FALL_SPEED) * pace(self) * seconds
  for _, lane in ipairs(self.lanes) do
    for _, rock in ipairs(lane) do
      if rock.falling then
        rock.y += step
        if rock.y > ROCK_END_Y then
          parkRock(rock)
        else
          setNumber(rock.yProperty, rock.y)
        end
      end
    end
  end
end

-- ── The jet ─────────────────────────────────────────────────

local function showJet(self: JetBlitz)
  local degrees = math.max(
    -JET_MAX_LEAN,
    math.min(JET_MAX_LEAN, self.jetLean * JET_LEAN)
  )
  setNumber(self.jetPositionProperty, self.jetPosition)
  local full = math.pi * 2
  local sway = math.sin(self.jetClock / JET_SWAY_SECONDS * full) * JET_SWAY
  local bob = math.sin(self.jetClock / JET_BOB_SECONDS * full) * JET_BOB
  local dip = math.min(math.abs(self.jetLean), 1) * JET_TURN_DIP
  setNumber(self.jetTilt, math.rad(degrees + sway))
  setNumber(self.jetBob, bob + dip)
  setNumber(
    self.jetWidth,
    1 - JET_ROLL * math.abs(degrees) / JET_MAX_LEAN
  )
end

local function centerJet(self: JetBlitz)
  self.jetPosition = 0
  self.jetVelocity = 0
  self.jetLean = 0
  self.jetLeanVelocity = 0
  self.jetAim = 0
  self.jetClock = 0
  showJet(self)
end

-- Flies the jet towards the lane in JET LOC. Returns its x.
local function moveJet(self: JetBlitz, seconds: number): number
  local loc = math.max(-100, math.min(100, numberOf(self.jetLoc)))
  setNumber(self.jetLoc, loc)
  local target = loc / 100

  -- A spring this stiff covers about 95% of the move in JET_MOVE_MS.
  local stiffness = 4000 / ramp(self, JET_MOVE_MS)
  -- The top speed of a one lane move, which gives a full lean.
  local laneSpeed = stiffness * 0.22

  -- Small steps, so it flies the same at any frame rate.
  local steps = math.max(1, math.ceil(seconds * 240))
  local dt = seconds / steps
  self.jetClock += seconds
  for _ = 1, steps do
    self.jetAim += (target - self.jetAim)
      * math.min(stiffness * JET_EASE * dt, 1)
    local pull = (self.jetAim - self.jetPosition) * stiffness * stiffness
    local drag = 2 * JET_DAMPING * stiffness * self.jetVelocity
    self.jetVelocity += (pull - drag) * dt
    self.jetPosition += self.jetVelocity * dt

    local lean = self.jetVelocity / laneSpeed
    local leanPull = (lean - self.jetLean) * JET_LEAN_RATE * JET_LEAN_RATE
    local leanDrag = 2 * JET_LEAN_DAMPING * JET_LEAN_RATE * self.jetLeanVelocity
    self.jetLeanVelocity += (leanPull - leanDrag) * dt
    self.jetLean += self.jetLeanVelocity * dt
  end

  showJet(self)
  return JET_LEFT_X
    + (JET_RIGHT_X - JET_LEFT_X) * (self.jetPosition + 1) / 2
end

-- Scores passed rocks. Returns true when a rock touches the jet.
local function checkRocks(self: JetBlitz, jetX: number): boolean
  for i, lane in ipairs(self.lanes) do
    for _, rock in ipairs(lane) do
      if rock.falling and not rock.passed then
        if rock.y - ROCK_RADIUS > JET_Y + JET_HALF_H then
          rock.passed = true
          setNumber(self.score, numberOf(self.score) + 1)
        else
          -- Distance from the rock's centre to the jet's box.
          local dx = math.max(math.abs(LANE_X[i] - jetX) - JET_HALF_W, 0)
          local dy = math.max(math.abs(rock.y - JET_Y) - JET_HALF_H, 0)
          if dx * dx + dy * dy <= ROCK_RADIUS * ROCK_RADIUS then
            return true
          end
        end
      end
    end
  end
  return false
end

-- ── Lifecycle ───────────────────────────────────────────────

local function findRocks(vm: ViewModel): { { Rock } }
  local lanes: { { Rock } } = {}
  for lane = 1, LANE_COUNT do
    local rocks: { Rock } = {}
    for i = 1, ROCKS_PER_LANE do
      local name = 'LANE ' .. lane .. ' ROCK ' .. i
      local yProperty = vm:getNumber(name)
      if not yProperty then
        print('[JetBlitz] ERROR: no property ' .. name)
      end
      table.insert(rocks, {
        yProperty = yProperty,
        y = ROCK_PARK_Y,
        falling = false,
        passed = false,
      })
    end
    table.insert(lanes, rocks)
  end
  return lanes
end

-- Each console gets its own copy of the game.
local function create(): Console.Game
  local round: JetBlitz? = nil

  local function init(host: Console.Host, settings: Console.Settings)
    local vm = host.vm
    host.setLabel('SCORE')
    host.setMessage('')
    local self: JetBlitz = {
      host = host,
      settings = settings,
      lanes = findRocks(vm),
      nextWave = FIRST_WAVE_DELAY,
      jetPosition = 0,
      jetVelocity = 0,
      jetLean = 0,
      jetLeanVelocity = 0,
      jetAim = 0,
      jetClock = 0,
      score = vm:getNumber('SCORE'),
      jetLoc = vm:getNumber('JET LOC'),
      jetPositionProperty = vm:getNumber('JET POSITION'),
      jetTilt = vm:getNumber('JET TILT'),
      jetWidth = vm:getNumber('JET WIDTH'),
      jetBob = vm:getNumber('JET BOB'),
      jetVisible = vm:getNumber('JET VISIBLE'),
    }
    round = self
    parkRocks(self)
    centerJet(self)
    setNumber(self.jetLoc, 0)
    setNumber(self.jetVisible, 1)
  end

  local function update(seconds: number)
    local self = round
    if not self then
      return
    end
    local jetX = moveJet(self, seconds)
    moveRocks(self, seconds)
    if checkRocks(self, jetX) then
      self.host.gameOver('GAME OVER')
    end
  end

  local function handleInput(button: Console.Button)
    local self = round
    if not self then
      return
    end
    -- moveJet keeps JET LOC between -100 and 100.
    if button == 'LEFT' then
      setNumber(self.jetLoc, numberOf(self.jetLoc) - 50)
    elseif button == 'RIGHT' then
      setNumber(self.jetLoc, numberOf(self.jetLoc) + 50)
    end
  end

  local function draw(_renderer: Renderer)
    -- The scene draws the rocks and the jet.
  end

  local function destroy()
    local self = round
    if self then
      parkRocks(self)
      setNumber(self.jetLoc, 0)
      setNumber(self.jetVisible, 0)
    end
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
