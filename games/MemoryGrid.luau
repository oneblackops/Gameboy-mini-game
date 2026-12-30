-- ============================================================
-- Memory Grid  (game module)
-- ============================================================
-- Tiles light up one after another. Repeat them in order with the
-- d-pad and A. Every round adds one more.
-- ============================================================

local Console = require('Console')
local Draw = require('Draw')

-- Each list is { easy, normal, hard }.
local GRID_SIZE = { 2, 3, 3 }
local FLASH_SECONDS = { 0.55, 0.45, 0.32 }

local GAP_SECONDS = 0.15
-- The breath before a sequence starts.
local READY_SECONDS = 0.7
local BOARD = 126
local TILE_GAP = 5

type Phase = 'ready' | 'show' | 'repeat' | 'wrong'

type Round = {
  host: Console.Host,
  settings: Console.Settings,
  size: number,
  sequence: { number },
  phase: Phase,
  time: number,
  -- The step being shown, or the one the player has to repeat next.
  step: number,
  cursor: number,
  -- The tile the player just pressed, while it is lit.
  pressed: number,
  pressTime: number,
}

local function startRound(self: Round)
  table.insert(self.sequence, math.random(1, self.size * self.size))
  self.phase = 'ready'
  self.time = 0
  self.step = 1
  self.host.setMessage('WATCH')
end

local function press(self: Round)
  self.pressed = self.cursor
  self.pressTime = 0.2
  if self.cursor ~= self.sequence[self.step] then
    self.phase = 'wrong'
    self.time = 0
    self.host.setMessage('WRONG TILE')
    self.host.shake(4)
    return
  end
  self.step += 1
  if self.step > #self.sequence then
    self.host.setScore(self.host.score() + 1)
    startRound(self)
  end
end

-- Each console gets its own copy of the game.
local function create(): Console.Game
  local round: Round? = nil

  local function init(host: Console.Host, settings: Console.Settings)
    host.setLabel('ROUNDS')
    local self: Round = {
      host = host,
      settings = settings,
      size = GRID_SIZE[settings.difficulty],
      sequence = {},
      phase = 'ready',
      time = 0,
      step = 1,
      cursor = 1,
      pressed = 0,
      pressTime = 0,
    }
    round = self
    -- Three steps to begin with, the third added by startRound.
    for _ = 1, 2 do
      table.insert(self.sequence, math.random(1, self.size * self.size))
    end
    startRound(self)
  end

  local function update(seconds: number)
    local self = round
    if not self then
      return
    end
    self.time += seconds
    self.pressTime = math.max(self.pressTime - seconds, 0)

    if self.phase == 'ready' then
      if self.time >= READY_SECONDS then
        self.phase = 'show'
        self.time = 0
      end
    elseif self.phase == 'show' then
      if self.time >= FLASH_SECONDS[self.settings.difficulty] + GAP_SECONDS then
        self.time = 0
        self.step += 1
        if self.step > #self.sequence then
          self.phase = 'repeat'
          self.step = 1
          self.host.setMessage('REPEAT')
        end
      end
    elseif self.phase == 'wrong' then
      if self.time >= 0.9 then
        self.host.gameOver('GAME OVER')
      end
    end
  end

  local function handleInput(button: Console.Button)
    local self = round
    if not self or self.phase == 'wrong' then
      return
    end
    local column = (self.cursor - 1) % self.size
    local row = (self.cursor - 1) // self.size
    if button == 'LEFT' then
      column = math.max(column - 1, 0)
    elseif button == 'RIGHT' then
      column = math.min(column + 1, self.size - 1)
    elseif button == 'UP' then
      row = math.max(row - 1, 0)
    elseif button == 'DOWN' then
      row = math.min(row + 1, self.size - 1)
    elseif button == 'A' and self.phase == 'repeat' then
      press(self)
      return
    end
    self.cursor = row * self.size + column + 1
  end

  local function draw(renderer: Renderer)
    local self = round
    if not self then
      return
    end

    local lit = 0
    if
      self.phase == 'show'
      and self.time < FLASH_SECONDS[self.settings.difficulty]
    then
      lit = self.sequence[self.step]
    elseif self.phase == 'wrong' then
      -- Blink the tile it should have been.
      lit = if self.time % 0.3 < 0.15 then self.sequence[self.step] else 0
    elseif self.pressTime > 0 then
      lit = self.pressed
    end

    local tile = (BOARD - TILE_GAP * (self.size - 1)) / self.size
    local left = (Console.WIDTH - BOARD) / 2
    local top = (Console.HEIGHT - BOARD) / 2
    for i = 1, self.size * self.size do
      local x = left + ((i - 1) % self.size) * (tile + TILE_GAP)
      local y = top + ((i - 1) // self.size) * (tile + TILE_GAP)
      Draw.rect(renderer, x, y, tile, tile, Draw.SHADE)
      if i == lit then
        Draw.rect(renderer, x, y, tile, tile, Draw.FLASH)
      end
      if i == self.cursor and self.phase ~= 'show' then
        Draw.frame(renderer, x, y, tile, tile, 3, Draw.INK)
      end
    end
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
