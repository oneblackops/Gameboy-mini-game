-- ============================================================
-- GlobalSettings  (module)
-- ============================================================
-- The settings page. The choices live in View Model 1, so they last
-- through power off, and an app that embeds the file can read them,
-- save them and put them back.
-- ============================================================

local Console = require('Console')

local DIFFICULTIES = { 'EASY', 'NORMAL', 'HARD' }

local SPEEDS = {
  { name = 'OFF', scale = 1 },
  { name = '1.25X', scale = 1.25 },
  { name = '1.5X', scale = 1.5 },
}

-- The screen behind everything, and JetBlitz's rocks in front of it.
local PALETTES = {
  { name = 'GREEN', color = 0xFF4D5E17, rock = 0xFF545D38 },
  { name = 'GRAY', color = 0xFF8C9290, rock = 0xFF6B706E },
  { name = 'AMBER', color = 0xFFB9731A, rock = 0xFF8C5A22 },
  { name = 'ICE', color = 0xFF6FA3BD, rock = 0xFF4E7689 },
}

local ROW_DIFFICULTY = 0
local ROW_SPEED = 1
local ROW_SCREEN = 2
local ROW_BACK = 3
local ROW_COUNT = 4

export type GlobalSettings = {
  -- What the games read.
  values: Console.Settings,
  row: Property<number>?,
  difficulty: Property<number>?,
  speed: Property<number>?,
  palette: Property<number>?,
  difficultyText: Property<string>?,
  speedText: Property<string>?,
  screenText: Property<string>?,
  screenColor: Property<Color>?,
  rockColor: Property<Color>?,
}

local GlobalSettings = {}

function GlobalSettings.new(vm: ViewModel): GlobalSettings
  return {
    values = { difficulty = 2, speed = 1 },
    row = vm:getNumber('SETTINGS ROW'),
    difficulty = vm:getNumber('DIFFICULTY'),
    speed = vm:getNumber('SPEED UP'),
    palette = vm:getNumber('PALETTE'),
    difficultyText = vm:getString('DIFFICULTY TEXT'),
    speedText = vm:getString('SPEED UP TEXT'),
    screenText = vm:getString('SCREEN TEXT'),
    screenColor = vm:getColor('SCREEN COLOR'),
    rockColor = vm:getColor('ROCK COLOR'),
  }
end

-- A stored choice as a list position, whatever an app wrote into it.
local function choice(property: Property<number>?, count: number): number
  local value = if property then math.round(property.value) else 0
  return math.clamp(value, 0, count - 1) + 1
end

local function change(property: Property<number>?, count: number, by: number)
  if property then
    property.value = (choice(property, count) - 1 + by) % count
  end
end

local function setText(property: Property<string>?, value: string)
  if property and property.value ~= value then
    property.value = value
  end
end

local function setColor(property: Property<Color>?, value: Color)
  if property and property.value ~= value then
    property.value = value
  end
end

-- Hands the stored choices to the games and to the scene.
function GlobalSettings.apply(self: GlobalSettings)
  local difficulty = choice(self.difficulty, #DIFFICULTIES)
  local speed = SPEEDS[choice(self.speed, #SPEEDS)]
  local palette = PALETTES[choice(self.palette, #PALETTES)]

  self.values.difficulty = difficulty
  self.values.speed = speed.scale

  setText(self.difficultyText, DIFFICULTIES[difficulty])
  setText(self.speedText, speed.name)
  setText(self.screenText, palette.name)
  setColor(self.screenColor, palette.color)
  setColor(self.rockColor, palette.rock)
end

function GlobalSettings.open(self: GlobalSettings)
  if self.row then
    self.row.value = ROW_DIFFICULTY
  end
end

-- Returns true when the player leaves the page.
function GlobalSettings.handleInput(
  self: GlobalSettings,
  button: Console.Button
): boolean
  local row = choice(self.row, ROW_COUNT) - 1
  if button == 'B' or button == 'SELECT' then
    return true
  elseif button == 'UP' or button == 'DOWN' then
    change(self.row, ROW_COUNT, if button == 'UP' then -1 else 1)
    return false
  end

  if row == ROW_BACK then
    return button == 'A' or button == 'START'
  end
  local by = if button == 'LEFT' then -1 else 1
  if row == ROW_DIFFICULTY then
    change(self.difficulty, #DIFFICULTIES, by)
  elseif row == ROW_SPEED then
    change(self.speed, #SPEEDS, by)
  elseif row == ROW_SCREEN then
    change(self.palette, #PALETTES, by)
  end
  return false
end

return GlobalSettings
