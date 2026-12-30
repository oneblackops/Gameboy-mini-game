-- ============================================================
-- CollisionDetector  (Node script)
-- ============================================================
-- Runs one round of JET BLITZ:
--   * The MAIN GAME state fires "GameStarted" -> a round begins.
--   * Waves of rocks fall. They start slow and speed up with
--     SCORE, and so does the jet's lane change (JET MOVE MS).
--   * A rock that falls past the jet          -> SCORE + 1.
--   * A rock that touches the jet             -> fires "GameOver",
--     which moves the SCREEN layer to its GAME OVER state.
--   * On the game over screen, START confirms the highlighted
--     option (CHOICE: 0 = try again, 1 = exit).
-- ============================================================

-- ── Configuration ───────────────────────────────────────────

local JET_HITBOX_NAME = 'JET HITBOX'
local ROCK_GROUP_NAME = 'ROCK GROUP'

-- Half the size of the JET HITBOX rectangle, in its own space.
local JET_HALF_W = 35.5
local JET_HALF_H = 33.5

-- The hitbox is drawn a little larger than the jet. Lower this
-- for a more forgiving game, raise it for a stricter one.
local JET_FORGIVENESS = 0.75

-- Radius of a rock, in its own space.
local ROCK_RADIUS = 30

-- ── Difficulty ──────────────────────────────────────────────
-- Each pair is { value at score 0, value at TOP_SPEED_SCORE }.
-- The game moves smoothly from one to the other as you score.

local TOP_SPEED_SCORE = 80

-- How fast rocks fall. The screen is about 620 units tall.
local FALL_SPEED = { 240, 640 }

-- Seconds between waves of rocks.
local WAVE_GAP = { 1.4, 0.7 }

-- Milliseconds the jet takes to change lane.
local JET_MOVE_MS = { 250, 120 }

-- Score needed before two, then three, rocks can fall at once.
local TWO_ROCKS_SCORE = 6
local THREE_ROCKS_SCORE = 25

-- Seconds before the first rock of a round.
local FIRST_WAVE_DELAY = 0.6

-- Rocks in one wave start up to this far apart, so they don't
-- fall in a straight line.
local WAVE_STAGGER = 50

-- Where a rock leaves the bottom of the screen.
local ROCK_END_Y = 640

-- JET LOC runs from -100 (far left lane) to 100 (far right).
local JET_LOC_LIMIT = 100

local CHOICE_TRY_AGAIN = 0

-- ── Types ───────────────────────────────────────────────────

type Rock = {
  node: NodeData,
  lane: NodeData,
  restY: number,
  y: number,
  spin: number,
  falling: boolean,
  passed: boolean,
}

type CollisionDetector = {
  jet: NodeData?,
  -- One list of rocks per lane, ordered left to right.
  lanes: { { Rock } },
  nextWave: number,
  playing: boolean,
  menuMode: number,

  gameOver: PropertyTrigger?,
  gameOverActive: Property<boolean>?,
  start: Property<boolean>?,
  power: Property<boolean>?,
  score: Property<number>?,
  choice: Property<number>?,
  jetLoc: Property<number>?,
  mode: Property<number>?,
  jetMoveMs: Property<number>?,
}

-- ── Difficulty and rocks ────────────────────────────────────

local function currentScore(self: CollisionDetector): number
  return if self.score then self.score.value else 0
end

-- Picks the value for the current score out of a { start, top } pair.
local function ramp(self: CollisionDetector, range: { number }): number
  local t = math.min(currentScore(self) / TOP_SPEED_SCORE, 1)
  return range[1] + (range[2] - range[1]) * t
end

local function updateJetSpeed(self: CollisionDetector)
  if self.jetMoveMs then
    self.jetMoveMs.value = math.round(ramp(self, JET_MOVE_MS))
  end
end

local function parkRock(rock: Rock)
  rock.falling = false
  rock.y = rock.restY
  rock.node.y = rock.restY
end

local function parkRocks(self: CollisionDetector)
  for _, lane in self.lanes do
    for _, rock in lane do
      parkRock(rock)
    end
  end
end

-- True when every lane is open, or sits right next to an open one.
-- So a wave can always be dodged with a single press.
local function canDodge(blocked: { boolean }): boolean
  for i = 1, #blocked do
    local leftOpen = i > 1 and not blocked[i - 1]
    local rightOpen = i < #blocked and not blocked[i + 1]
    if blocked[i] and not leftOpen and not rightOpen then
      return false
    end
  end
  return true
end

local function dropRock(lane: { Rock })
  for _, rock in lane do
    if not rock.falling then
      rock.falling = true
      rock.passed = false
      rock.y = rock.restY - math.random() * WAVE_STAGGER
      rock.spin = (1 + math.random() * 2) * (if math.random() < 0.5 then -1 else 1)
      return
    end
  end
end

local function dropWave(self: CollisionDetector)
  local score = currentScore(self)
  local most = 1
  if score >= THREE_ROCKS_SCORE then
    most = 3
  elseif score >= TWO_ROCKS_SCORE then
    most = 2
  end

  local count = math.random(1, most)
  local blocked: { boolean } = {}
  for i = 1, #self.lanes do
    blocked[i] = false
  end

  -- Add rocks one at a time, skipping lanes that would trap the jet.
  for _ = 1, count do
    local choices: { number } = {}
    for i = 1, #self.lanes do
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
    self.nextWave += ramp(self, WAVE_GAP)
  end

  local speed = ramp(self, FALL_SPEED)
  for _, lane in self.lanes do
    for _, rock in lane do
      if rock.falling then
        rock.y += speed * seconds
        if rock.y > ROCK_END_Y then
          parkRock(rock)
        else
          rock.node.y = rock.y
          rock.node.rotation += rock.spin * seconds
        end
      end
    end
  end
end

-- ── Round control ───────────────────────────────────────────

local function beginRound(self: CollisionDetector)
  self.playing = true
  if self.score then
    self.score.value = 0
  end
  if self.gameOverActive then
    self.gameOverActive.value = false
  end
  if self.mode then
    self.menuMode = self.mode.value
  end
  self.nextWave = FIRST_WAVE_DELAY
  parkRocks(self)
  updateJetSpeed(self)
end

local function endRound(self: CollisionDetector)
  self.playing = false
  parkRocks(self)
  if self.choice then
    self.choice.value = CHOICE_TRY_AGAIN
  end
  if self.gameOverActive then
    self.gameOverActive.value = true
  end
  if self.start then
    self.start.value = false
  end
  if self.jetLoc then
    self.jetLoc.value = 0
  end
  if self.gameOver then
    self.gameOver:fire()
  end
end

-- ── Per-frame checks ────────────────────────────────────────

-- Scores passed rocks. Returns true when a rock touches the jet.
local function checkRocks(self: CollisionDetector): boolean
  local jet = self.jet
  if not jet then
    return false
  end

  local jetWorld = jet.worldTransform
  local halfW = JET_HALF_W * math.abs(jetWorld.xx) * JET_FORGIVENESS
  local halfH = JET_HALF_H * math.abs(jetWorld.yy) * JET_FORGIVENESS

  for _, lane in self.lanes do
    for _, rock in lane do
      if rock.falling and not rock.passed then
        local laneWorld = rock.lane.worldTransform
        local at = laneWorld * Vector.xy(rock.node.x, rock.y)
        local radius = ROCK_RADIUS * rock.node.scaleX * math.abs(laneWorld.xx)

        if at.y - radius > jetWorld.ty + halfH then
          rock.passed = true
          if self.score then
            self.score.value += 1
          end
          updateJetSpeed(self)
        else
          -- Distance from the rock's centre to the jet's box.
          local dx = math.max(math.abs(at.x - jetWorld.tx) - halfW, 0)
          local dy = math.max(math.abs(at.y - jetWorld.ty) - halfH, 0)
          if dx * dx + dy * dy <= radius * radius then
            return true
          end
        end
      end
    end
  end

  return false
end

-- ── Node lifecycle ──────────────────────────────────────────

function init(self: CollisionDetector, context: Context): boolean
  -- The first init runs before the view model is bound, on an
  -- instance Rive throws away. The next one gets the data.
  local vm = context:viewModel()
  local artboard = context:artboard()
  if not vm or not artboard then
    return true
  end

  self.gameOver = vm:getTrigger('GameOver')
  self.gameOverActive = vm:getBoolean('GAME OVER ACTIVE')
  self.start = vm:getBoolean('START')
  self.power = vm:getBoolean('SWITCH')
  self.score = vm:getNumber('SCORE')
  self.choice = vm:getNumber('CHOICE')
  self.jetLoc = vm:getNumber('JET LOC')
  self.mode = vm:getNumber('MODE')
  self.jetMoveMs = vm:getNumber('JET MOVE MS')

  self.jet = artboard:node(JET_HITBOX_NAME)
  if not self.jet then
    print(`[CollisionDetector] ERROR: node '{JET_HITBOX_NAME}' not found.`)
  end

  -- ROCK GROUP holds one group per lane, and each lane its rocks.
  local rockGroup = artboard:node(ROCK_GROUP_NAME)
  if rockGroup then
    local laneNodes = rockGroup.children
    table.sort(laneNodes, function(a: NodeData, b: NodeData): boolean
      return a.x < b.x
    end)
    for _, laneNode in laneNodes do
      local lane: { Rock } = {}
      for _, node in laneNode.children do
        table.insert(lane, {
          node = node,
          lane = laneNode,
          restY = node.y,
          y = node.y,
          spin = 0,
          falling = false,
          passed = false,
        })
      end
      table.insert(self.lanes, lane)
    end
  else
    print(`[CollisionDetector] ERROR: node '{ROCK_GROUP_NAME}' not found.`)
  end

  local gameStarted = vm:getTrigger('GameStarted')
  if gameStarted then
    gameStarted:addListener(function()
      beginRound(self)
    end)
  end

  return true
end

function advance(self: CollisionDetector, seconds: number): boolean
  local start = self.start
  local over = self.gameOverActive
  if not start or not over then
    return true
  end

  -- Up and down also move the main menu's highlight. Hold it still
  -- while the menu is not on screen.
  if (self.playing or over.value) and self.mode then
    self.mode.value = self.menuMode
  end

  if over.value then
    if self.power and not self.power.value then
      over.value = false
    elseif start.value and self.choice then
      -- Try again leaves START on, and the SCREEN layer restarts the
      -- game. Exit turns it off, and the layer returns to the menu.
      if self.choice.value ~= CHOICE_TRY_AGAIN then
        start.value = false
        over.value = false
      end
    end
  elseif self.playing then
    if not start.value then
      -- SELECT or the power switch ended the round.
      self.playing = false
      parkRocks(self)
    else
      if self.jetLoc then
        self.jetLoc.value =
          math.clamp(self.jetLoc.value, -JET_LOC_LIMIT, JET_LOC_LIMIT)
      end
      moveRocks(self, seconds)
      if checkRocks(self) then
        endRound(self)
      end
    end
  end

  return true
end

function draw(self: CollisionDetector, renderer: Renderer)
  -- Nothing to draw: this script only runs the rules.
end

-- ── Factory ─────────────────────────────────────────────────

return function(): Node<CollisionDetector>
  return {
    jet = nil,
    lanes = {},
    nextWave = 0,
    playing = false,
    menuMode = 0,

    gameOver = nil,
    gameOverActive = nil,
    start = nil,
    power = nil,
    score = nil,
    choice = nil,
    jetLoc = nil,
    mode = nil,
    jetMoveMs = nil,

    init = init,
    advance = advance,
    draw = draw,
  }
end
