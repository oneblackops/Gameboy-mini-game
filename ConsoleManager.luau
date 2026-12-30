-- ============================================================
-- ConsoleManager  (Node script)
-- ============================================================
-- Runs the console: power, screens, buttons and the current game.
--
--   OFF -> BOOT -> MENU -> SETTINGS
--                       -> PLAYING -> GAME_OVER
--
-- Only the OFF button on top of the console turns it off. Its
-- listener writes SWITCH in View Model 1, and this script never does.
--
-- The scene writes button presses into View Model 1. This script is
-- the only reader, and passes each press to whatever is on screen.
-- One game at most is alive, and it only runs from advance below, so
-- nothing is left behind when it is destroyed.
-- ============================================================

local ButtonMotion = require('ButtonMotion')
local Console = require('Console')
local GlobalSettings = require('GlobalSettings')
local MainMenu = require('MainMenu')

-- Seconds after power on before the menu is ready.
local BOOT_SECONDS = 3.4

-- A hitch must not carry a rock or a ball straight through something.
local LONGEST_STEP = 1 / 20

local SHAKE_SECONDS = 0.25

-- The game over screen ignores buttons at first, so a press meant for
-- the game doesn't skip the score.
local GAME_OVER_LOCK = 0.5

local BUTTONS: { Console.Button } =
  { 'UP', 'DOWN', 'LEFT', 'RIGHT', 'A', 'B', 'START', 'SELECT' }

type Screen = 'OFF' | 'BOOT' | 'MENU' | 'SETTINGS' | 'PLAYING' | 'GAME_OVER'

type ButtonInput = {
  button: Console.Button,
  pressed: Property<boolean>?,
}

type ConsoleManager = {
  ready: boolean,
  screen: Screen,
  bootTime: number,
  -- Seconds the game over screen has been up.
  overTime: number,

  buttons: { ButtonInput },
  holdLeft: Property<boolean>?,
  holdRight: Property<boolean>?,
  -- A direction already held when a game starts counts only once it
  -- has been let go and pressed again.
  ignoreLeft: boolean,
  ignoreRight: boolean,
  buttonMotion: ButtonMotion.ButtonMotion?,

  games: { Console.Game },
  -- The game on screen, or the one that just ended.
  gameIndex: number,
  -- Only while PLAYING.
  game: Console.Game?,
  host: Console.Host?,
  settings: GlobalSettings.GlobalSettings?,
  -- Set by a game that wants to end.
  endTitle: string?,

  shakeSize: number,
  shakeTime: number,
  clip: Path,

  power: Property<boolean>?,
  start: Property<boolean>?,
  settingsOpen: Property<boolean>?,
  over: Property<boolean>?,
  gameOver: PropertyTrigger?,
  resultText: Property<string>?,
  mode: Property<number>?,
}

-- ── Small helpers ───────────────────────────────────────────

local function isOn(property: Property<boolean>?): boolean
  return if property then property.value else false
end

local function setFlag(property: Property<boolean>?, value: boolean)
  if property and property.value ~= value then
    property.value = value
  end
end

local function setText(property: Property<string>?, value: string)
  if property and property.value ~= value then
    property.value = value
  end
end

local function clearButtons(self: ConsoleManager)
  for _, input in ipairs(self.buttons) do
    setFlag(input.pressed, false)
  end
end

local function ignoreHolds(self: ConsoleManager)
  self.ignoreLeft = true
  self.ignoreRight = true
end

local function updateHolds(self: ConsoleManager)
  self.ignoreLeft = self.ignoreLeft and isOn(self.holdLeft)
  self.ignoreRight = self.ignoreRight and isOn(self.holdRight)
end

-- ── Screens ─────────────────────────────────────────────────

-- The one way to change screen. It always ends the running game, and
-- the flags it sets are what the SCREEN state machine layer follows.
local function goTo(self: ConsoleManager, screen: Screen)
  local game = self.game
  self.game = nil
  if game then
    game.destroy()
  end
  self.endTitle = nil
  self.shakeTime = 0

  self.screen = screen
  setFlag(self.start, screen == 'PLAYING')
  setFlag(self.settingsOpen, screen == 'SETTINGS')
  setFlag(self.over, screen == 'GAME_OVER')
end

local function startGame(self: ConsoleManager, index: number)
  local host = self.host
  local settings = self.settings
  if not host or not settings then
    return
  end
  goTo(self, 'PLAYING')
  ignoreHolds(self)
  host.setScore(0)
  local game = self.games[index]
  self.gameIndex = index
  self.game = game
  game.init(host, settings.values)
end

local function endGame(self: ConsoleManager, title: string)
  setText(self.resultText, title)
  goTo(self, 'GAME_OVER')
  self.overTime = 0
  if self.gameOver then
    self.gameOver:fire()
  end
end

-- ── Buttons ─────────────────────────────────────────────────

local function onButton(self: ConsoleManager, button: Console.Button)
  local settings = self.settings
  if self.screen == 'MENU' then
    local row = MainMenu.handleInput(self.mode, #self.games + 1, button)
    if row and row <= #self.games then
      startGame(self, row)
    elseif row and settings then
      GlobalSettings.open(settings)
      goTo(self, 'SETTINGS')
    end
  elseif self.screen == 'SETTINGS' then
    if settings and GlobalSettings.handleInput(settings, button) then
      goTo(self, 'MENU')
    end
  elseif self.screen == 'PLAYING' then
    if button == 'START' or button == 'SELECT' then
      goTo(self, 'MENU')
    elseif self.game then
      self.game.handleInput(button)
    end
  elseif self.screen == 'GAME_OVER' then
    if button == 'A' then
      startGame(self, self.gameIndex)
    elseif button == 'B' or button == 'START' or button == 'SELECT' then
      goTo(self, 'MENU')
    end
  end
end

-- Passes on each press once. When a press changes the screen, the rest
-- of that frame's presses are dropped, so none leak into the next one.
local function routeButtons(self: ConsoleManager)
  local screen = self.screen
  for _, input in ipairs(self.buttons) do
    if isOn(input.pressed) then
      setFlag(input.pressed, false)
      onButton(self, input.button)
      if self.screen ~= screen then
        clearButtons(self)
        return
      end
    end
  end
end

-- ── Playing ─────────────────────────────────────────────────

local function updateGame(self: ConsoleManager, seconds: number)
  local settings = self.settings
  if not settings then
    return
  end

  -- SPEED UP makes game time run faster for every game.
  local gameSeconds = math.min(seconds, LONGEST_STEP) * settings.values.speed
  local steps = math.max(1, math.ceil(gameSeconds / LONGEST_STEP))
  for _ = 1, steps do
    -- A button press can end the game before the first update.
    if self.game and not self.endTitle then
      self.game.update(gameSeconds / steps)
    end
  end
  if self.endTitle then
    endGame(self, self.endTitle)
  end
end

local function createHost(self: ConsoleManager, vm: ViewModel): Console.Host
  local score = vm:getNumber('SCORE')
  local label = vm:getString('HUD LABEL')
  local message = vm:getString('HUD MESSAGE')
  return {
    vm = vm,
    score = function(): number
      return if score then score.value else 0
    end,
    setScore = function(value: number)
      if score then
        score.value = value
      end
    end,
    setLabel = function(text: string)
      setText(label, text)
    end,
    setMessage = function(text: string)
      setText(message, text)
    end,
    heldDirection = function(): number
      local left = if isOn(self.holdLeft) and not self.ignoreLeft
        then 1
        else 0
      local right = if isOn(self.holdRight) and not self.ignoreRight
        then 1
        else 0
      return right - left
    end,
    shake = function(amount: number)
      self.shakeSize = amount
      self.shakeTime = SHAKE_SECONDS
    end,
    gameOver = function(title: string)
      self.endTitle = title
    end,
  }
end

-- ── Node lifecycle ──────────────────────────────────────────

function init(self: ConsoleManager, context: Context): boolean
  -- The first init runs before the view model is bound, on an
  -- instance Rive throws away. The next one gets the data.
  local vm = context:viewModel()
  if not vm then
    return true
  end

  self.power = vm:getBoolean('SWITCH')
  self.start = vm:getBoolean('START')
  self.settingsOpen = vm:getBoolean('SETTINGS OPEN')
  self.over = vm:getBoolean('GAME OVER ACTIVE')
  self.gameOver = vm:getTrigger('GameOver')
  self.resultText = vm:getString('RESULT TEXT')
  self.mode = vm:getNumber('MODE')
  self.holdLeft = vm:getBoolean('HOLD LEFT')
  self.holdRight = vm:getBoolean('HOLD RIGHT')

  self.buttons = {}
  for _, button in ipairs(BUTTONS) do
    local pressed = vm:getBoolean('PRESS ' .. button)
    if not pressed then
      print('[ConsoleManager] ERROR: no property PRESS ' .. button)
    end
    table.insert(self.buttons, { button = button, pressed = pressed })
  end

  self.clip:reset()
  self.clip:moveTo(Vector.xy(0, 0))
  self.clip:lineTo(Vector.xy(Console.WIDTH, 0))
  self.clip:lineTo(Vector.xy(Console.WIDTH, Console.HEIGHT))
  self.clip:lineTo(Vector.xy(0, Console.HEIGHT))
  self.clip:close()

  self.buttonMotion = ButtonMotion.new(vm)
  self.settings = GlobalSettings.new(vm)
  self.host = createHost(self, vm)
  self.games = MainMenu.createGames()
  self.ready = true
  return true
end

function advance(self: ConsoleManager, seconds: number): boolean
  if not self.ready then
    return true
  end
  if self.settings then
    GlobalSettings.apply(self.settings)
  end
  if self.buttonMotion then
    ButtonMotion.update(self.buttonMotion, seconds)
  end
  updateHolds(self)

  if not isOn(self.power) then
    if self.screen ~= 'OFF' then
      goTo(self, 'OFF')
    end
    -- Presses do nothing while the console is off.
    clearButtons(self)
    return true
  end

  if self.screen == 'OFF' then
    goTo(self, 'BOOT')
    self.bootTime = 0
    if self.mode then
      self.mode.value = 0
    end
  end

  if self.screen == 'BOOT' then
    clearButtons(self)
    self.bootTime += seconds
    if self.bootTime >= BOOT_SECONDS then
      goTo(self, 'MENU')
    end
    return true
  end

  if self.screen == 'GAME_OVER' then
    self.overTime += seconds
    if self.overTime < GAME_OVER_LOCK then
      clearButtons(self)
    end
  end

  -- A new game starts moving on the frame after it is launched.
  local wasPlaying = self.screen == 'PLAYING'
  routeButtons(self)
  if wasPlaying and self.screen == 'PLAYING' then
    updateGame(self, seconds)
  end
  self.shakeTime = math.max(self.shakeTime - seconds, 0)
  return true
end

function draw(self: ConsoleManager, renderer: Renderer)
  local game = self.game
  if not game then
    return
  end
  renderer:save()
  renderer:clipPath(self.clip)
  if self.shakeTime > 0 then
    local size = self.shakeSize * self.shakeTime / SHAKE_SECONDS
    renderer:transform(
      Mat2D.withTranslation(
        (math.random() * 2 - 1) * size,
        (math.random() * 2 - 1) * size
      )
    )
  end
  game.draw(renderer)
  renderer:restore()
end

-- ── Factory ─────────────────────────────────────────────────

return function(): Node<ConsoleManager>
  return {
    ready = false,
    screen = 'OFF',
    bootTime = 0,
    overTime = 0,

    buttons = {},
    holdLeft = nil,
    holdRight = nil,
    ignoreLeft = false,
    ignoreRight = false,
    buttonMotion = nil,

    games = {},
    gameIndex = 1,
    game = nil,
    host = nil,
    settings = nil,
    endTitle = nil,

    shakeSize = 0,
    shakeTime = 0,
    clip = Path.new(),

    power = nil,
    start = nil,
    settingsOpen = nil,
    over = nil,
    gameOver = nil,
    resultText = nil,
    mode = nil,

    init = init,
    advance = advance,
    draw = draw,
  }
end
