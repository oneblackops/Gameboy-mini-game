-- ============================================================
-- CollisionDetector  (Node script)
-- ============================================================
-- Runs JET BLITZ: the menu, the settings page, each round and
-- the game over screen.
--
-- It only talks to the scene through View Model 1. Listeners
-- write button presses into it, this script decides what they
-- mean, and the state machine and data binds show the result.
--
-- Buttons:
--   START or A   confirm the highlighted item
--   SELECT or B  go back
--   Up / down    move the highlight
--   Left / right steer the jet, or change a setting
-- ============================================================

-- ── Difficulty ──────────────────────────────────────────────
-- Each pair is { value at score 0, value at TOP_SPEED_SCORE }.
-- The game moves smoothly from one to the other as you score.

local TOP_SPEED_SCORE = 80

-- How fast rocks fall. The visible screen is about 560 units tall.
local FALL_SPEED = { 240, 640 }

-- Seconds between waves of rocks.
local WAVE_GAP = { 1.4, 0.7 }

-- Milliseconds the jet takes to change lane.
local JET_MOVE_MS = { 250, 120 }

-- ── Jet feel ────────────────────────────────────────────────
-- The jet is pulled to its lane by a spring, so it speeds up, slows
-- down and can change its mind halfway.

-- 1 stops dead on the lane. Lower drifts past it and settles back.
local JET_DAMPING = 0.78

-- How far the jet leans into a one lane move, in degrees, and the most
-- it can ever lean.
local JET_LEAN = 20
local JET_MAX_LEAN = 28

-- How quickly it leans over and levels out. Lower feels heavier.
local JET_LEAN_RATE = 18

-- How much narrower the jet looks at full lean, as if it rolled.
local JET_ROLL = 0.22

-- What the DIFFICULTY setting does to rock speed and wave rate.
local DIFFICULTY_NAMES = { 'EASY', 'NORMAL', 'HARD' }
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

-- Seconds after power on before the menu is ready.
local BOOT_SECONDS = 3.4

local MENU_START = 0
local MENU_SETTINGS = 1
local MENU_EXIT = 2

local CHOICE_TRY_AGAIN = 0

local ROW_DIFFICULTY = 0
local ROW_SPEED_UP = 1
local ROW_SCREEN = 2
local ROW_BACK = 3

-- ── Types ───────────────────────────────────────────────────

type Rock = {
  yProperty: Property<number>?,
  y: number,
  falling: boolean,
  passed: boolean,
}

type CollisionDetector = {
  ready: boolean,
  bootTime: number,
  playing: boolean,
  menuMode: number,

  -- One list of rocks per lane, left to right.
  lanes: { { Rock } },
  nextWave: number,

  -- Where the jet is, from -1 (far left) to 1 (far right), how fast it
  -- is moving, and its lean, where 1 is a full one lane lean.
  jetPosition: number,
  jetVelocity: number,
  jetLean: number,

  gameOver: PropertyTrigger?,
  over: Property<boolean>?,
  start: Property<boolean>?,
  power: Property<boolean>?,
  powerLevel: Property<number>?,
  confirm: Property<boolean>?,
  back: Property<boolean>?,
  settingsOpen: Property<boolean>?,
  settingsRow: Property<number>?,
  difficulty: Property<number>?,
  speedUp: Property<boolean>?,
  greyScreen: Property<number>?,
  difficultyText: Property<string>?,
  speedUpText: Property<string>?,
  screenText: Property<string>?,
  score: Property<number>?,
  choice: Property<number>?,
  jetLoc: Property<number>?,
  mode: Property<number>?,
  jetPositionProperty: Property<number>?,
  jetTilt: Property<number>?,
  jetWidth: Property<number>?,
}

-- ── Small helpers ───────────────────────────────────────────

local function isOn(property: Property<boolean>?): boolean
  return if property then property.value else false
end

local function numberOf(property: Property<number>?): number
  return if property then property.value else 0
end

local function setFlag(property: Property<boolean>?, value: boolean)
  if property and property.value ~= value then
    property.value = value
  end
end

local function setNumber(property: Property<number>?, value: number)
  if property and property.value ~= value then
    property.value = value
  end
end

local function setText(property: Property<string>?, value: string)
  if property and property.value ~= value then
    property.value = value
  end
end

-- Reads a button press once.
local function take(property: Property<boolean>?): boolean
  local pressed = isOn(property)
  setFlag(property, false)
  return pressed
end

-- How far up / down moved MODE since the last frame. The menu's own
-- highlight stays where it was.
local function takeUpDown(self: CollisionDetector): number
  local moved = numberOf(self.mode) - self.menuMode
  setNumber(self.mode, self.menuMode)
  return moved
end

-- Left / right nudge JET LOC. Off the game screen that is a direction.
local function takeLeftRight(self: CollisionDetector): number
  local moved = numberOf(self.jetLoc)
  setNumber(self.jetLoc, 0)
  if moved > 0 then
    return 1
  elseif moved < 0 then
    return -1
  end
  return 0
end

-- ── Speed ───────────────────────────────────────────────────

-- Picks the value for the current score out of a { start, top } pair.
local function ramp(self: CollisionDetector, range: { number }): number
  if not isOn(self.speedUp) then
    return range[1]
  end
  local t = math.min(numberOf(self.score) / TOP_SPEED_SCORE, 1)
  return range[1] + (range[2] - range[1]) * t
end

local function pace(self: CollisionDetector): number
  return DIFFICULTY_PACE[numberOf(self.difficulty) + 1] or 1
end

-- ── Rocks ───────────────────────────────────────────────────

local function parkRock(rock: Rock)
  rock.falling = false
  rock.y = ROCK_PARK_Y
  setNumber(rock.yProperty, ROCK_PARK_Y)
end

local function parkRocks(self: CollisionDetector)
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

local function dropWave(self: CollisionDetector)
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

local function moveRocks(self: CollisionDetector, seconds: number)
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

local function showJet(self: CollisionDetector)
  local degrees = math.max(
    -JET_MAX_LEAN,
    math.min(JET_MAX_LEAN, self.jetLean * JET_LEAN)
  )
  setNumber(self.jetPositionProperty, self.jetPosition)
  setNumber(self.jetTilt, math.rad(degrees))
  setNumber(
    self.jetWidth,
    1 - JET_ROLL * math.abs(degrees) / JET_MAX_LEAN
  )
end

local function centerJet(self: CollisionDetector)
  self.jetPosition = 0
  self.jetVelocity = 0
  self.jetLean = 0
  showJet(self)
end

-- Flies the jet towards the lane in JET LOC. Returns its x.
local function moveJet(self: CollisionDetector, seconds: number): number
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
  for _ = 1, steps do
    local pull = (target - self.jetPosition) * stiffness * stiffness
    local drag = 2 * JET_DAMPING * stiffness * self.jetVelocity
    self.jetVelocity += (pull - drag) * dt
    self.jetPosition += self.jetVelocity * dt

    local lean = self.jetVelocity / laneSpeed
    self.jetLean += (lean - self.jetLean) * math.min(JET_LEAN_RATE * dt, 1)
  end

  showJet(self)
  return JET_LEFT_X
    + (JET_RIGHT_X - JET_LEFT_X) * (self.jetPosition + 1) / 2
end

-- Scores passed rocks. Returns true when a rock touches the jet.
local function checkRocks(self: CollisionDetector, jetX: number): boolean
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

-- ── Screens ─────────────────────────────────────────────────

local function stopRound(self: CollisionDetector)
  self.playing = false
  parkRocks(self)
  setFlag(self.start, false)
  setNumber(self.jetLoc, 0)
end

local function beginRound(self: CollisionDetector)
  parkRocks(self)
  self.nextWave = FIRST_WAVE_DELAY
  centerJet(self)
  setNumber(self.jetLoc, 0)
  setNumber(self.score, 0)
  setFlag(self.over, false)
  setFlag(self.start, true)
  self.playing = true
end

local function endRound(self: CollisionDetector)
  stopRound(self)
  setNumber(self.choice, CHOICE_TRY_AGAIN)
  setFlag(self.over, true)
  if self.gameOver then
    self.gameOver:fire()
  end
end

-- Everything off, ready for the next power on.
local function reset(self: CollisionDetector)
  stopRound(self)
  self.bootTime = 0
  self.menuMode = MENU_START
  setNumber(self.mode, MENU_START)
  setFlag(self.over, false)
  setFlag(self.settingsOpen, false)
  setFlag(self.confirm, false)
  setFlag(self.back, false)
end

local function updateMenu(self: CollisionDetector)
  local mode =
    math.max(MENU_START, math.min(MENU_EXIT, numberOf(self.mode)))
  setNumber(self.mode, mode)
  self.menuMode = mode
  setNumber(self.jetLoc, 0)

  take(self.back)
  if take(self.confirm) then
    if mode == MENU_SETTINGS then
      setNumber(self.settingsRow, ROW_DIFFICULTY)
      setFlag(self.settingsOpen, true)
    elseif mode == MENU_EXIT then
      -- Same as sliding the power switch to OFF.
      setFlag(self.power, false)
      setNumber(self.powerLevel, 0)
      reset(self)
    else
      beginRound(self)
    end
  end
end

local function showSettings(self: CollisionDetector)
  setText(
    self.difficultyText,
    DIFFICULTY_NAMES[numberOf(self.difficulty) + 1] or 'NORMAL'
  )
  setText(self.speedUpText, if isOn(self.speedUp) then 'ON' else 'OFF')
  setText(
    self.screenText,
    if numberOf(self.greyScreen) > 0 then 'GREY' else 'GREEN'
  )
end

local function updateSettings(self: CollisionDetector)
  local row = numberOf(self.settingsRow) + takeUpDown(self)
  row = math.max(ROW_DIFFICULTY, math.min(ROW_BACK, row))
  setNumber(self.settingsRow, row)

  local change = takeLeftRight(self)
  local confirmed = take(self.confirm)
  local close = take(self.back)

  if row == ROW_BACK then
    close = close or confirmed
  elseif confirmed then
    change = 1
  end

  if change ~= 0 then
    if row == ROW_DIFFICULTY then
      setNumber(self.difficulty, (numberOf(self.difficulty) + change) % 3)
    elseif row == ROW_SPEED_UP then
      setFlag(self.speedUp, not isOn(self.speedUp))
    elseif row == ROW_SCREEN then
      setNumber(self.greyScreen, 1 - numberOf(self.greyScreen))
    end
  end

  if close then
    setFlag(self.settingsOpen, false)
  end
end

local function updateGameOver(self: CollisionDetector)
  takeUpDown(self)
  takeLeftRight(self)
  local confirmed = take(self.confirm)
  local leave = take(self.back)

  if confirmed and numberOf(self.choice) == CHOICE_TRY_AGAIN then
    beginRound(self)
  elseif confirmed or leave then
    setFlag(self.over, false)
  end
end

local function updateRound(self: CollisionDetector, seconds: number)
  takeUpDown(self)
  take(self.confirm)
  if take(self.back) then
    stopRound(self)
    return
  end

  local jetX = moveJet(self, seconds)
  moveRocks(self, seconds)
  if checkRocks(self, jetX) then
    endRound(self)
  end
end

-- ── Node lifecycle ──────────────────────────────────────────

function init(self: CollisionDetector, context: Context): boolean
  -- The first init runs before the view model is bound, on an
  -- instance Rive throws away. The next one gets the data.
  local vm = context:viewModel()
  if not vm then
    return true
  end

  self.gameOver = vm:getTrigger('GameOver')
  self.over = vm:getBoolean('GAME OVER ACTIVE')
  self.start = vm:getBoolean('START')
  self.power = vm:getBoolean('SWITCH')
  self.powerLevel = vm:getNumber('ON/OFF')
  self.confirm = vm:getBoolean('BUTTON CONFIRM')
  self.back = vm:getBoolean('BUTTON BACK')
  self.settingsOpen = vm:getBoolean('SETTINGS OPEN')
  self.settingsRow = vm:getNumber('SETTINGS ROW')
  self.difficulty = vm:getNumber('DIFFICULTY')
  self.speedUp = vm:getBoolean('SPEED UP')
  self.greyScreen = vm:getNumber('GREY SCREEN')
  self.difficultyText = vm:getString('DIFFICULTY TEXT')
  self.speedUpText = vm:getString('SPEED UP TEXT')
  self.screenText = vm:getString('SCREEN TEXT')
  self.score = vm:getNumber('SCORE')
  self.choice = vm:getNumber('CHOICE')
  self.jetLoc = vm:getNumber('JET LOC')
  self.mode = vm:getNumber('MODE')
  self.jetPositionProperty = vm:getNumber('JET POSITION')
  self.jetTilt = vm:getNumber('JET TILT')
  self.jetWidth = vm:getNumber('JET WIDTH')

  for lane = 1, LANE_COUNT do
    local rocks: { Rock } = {}
    for i = 1, ROCKS_PER_LANE do
      local name = 'LANE ' .. lane .. ' ROCK ' .. i
      local yProperty = vm:getNumber(name)
      if not yProperty then
        print('[CollisionDetector] ERROR: no property ' .. name)
      end
      table.insert(rocks, {
        yProperty = yProperty,
        y = ROCK_PARK_Y,
        falling = false,
        passed = false,
      })
    end
    table.insert(self.lanes, rocks)
  end

  self.ready = true
  return true
end

function advance(self: CollisionDetector, seconds: number): boolean
  if not self.ready then
    return true
  end

  if not isOn(self.power) then
    reset(self)
    return true
  end

  -- Ignore the buttons until the boot screens have finished.
  if self.bootTime < BOOT_SECONDS then
    local bootTime = self.bootTime + seconds
    reset(self)
    self.bootTime = bootTime
    return true
  end

  -- A hitch must not carry a rock straight through the jet.
  local step = math.min(seconds, 1 / 20)

  if isOn(self.over) then
    updateGameOver(self)
  elseif self.playing then
    updateRound(self, step)
  elseif isOn(self.settingsOpen) then
    updateSettings(self)
  else
    updateMenu(self)
  end
  showSettings(self)
  return true
end

function draw(self: CollisionDetector, renderer: Renderer)
  -- Nothing to draw: this script only runs the rules.
end

-- ── Factory ─────────────────────────────────────────────────

return function(): Node<CollisionDetector>
  return {
    ready = false,
    bootTime = 0,
    playing = false,
    menuMode = 0,
    lanes = {},
    nextWave = 0,
    jetPosition = 0,
    jetVelocity = 0,
    jetLean = 0,

    gameOver = nil,
    over = nil,
    start = nil,
    power = nil,
    powerLevel = nil,
    confirm = nil,
    back = nil,
    settingsOpen = nil,
    settingsRow = nil,
    difficulty = nil,
    speedUp = nil,
    greyScreen = nil,
    difficultyText = nil,
    speedUpText = nil,
    screenText = nil,
    score = nil,
    choice = nil,
    jetLoc = nil,
    mode = nil,
    jetPositionProperty = nil,
    jetTilt = nil,
    jetWidth = nil,

    init = init,
    advance = advance,
    draw = draw,
  }
end
