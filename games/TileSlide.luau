-- ============================================================
-- Tile Slide  (game module)
-- ============================================================
-- Push every box onto a target. Boxes can't be pulled, so B puts
-- the level back when one gets stuck.
-- ============================================================

local Console = require('Console')
local Draw = require('Draw')

type Level = {
  -- The fewest moves it can be solved in.
  best: number,
  rows: { string },
}

-- # wall   $ box   . target   @ player   - floor
local LEVELS: { Level } = {
  {
    best = 6,
    rows = {
      '-.$-',
      '--#-',
      '@---',
      '-#--',
    },
  },
  {
    best = 12,
    rows = {
      '@---',
      '.$##',
      '----',
      '---#',
    },
  },
  {
    best = 14,
    rows = {
      '-----',
      '---@-',
      '-.#--',
      '--$--',
      '--###',
    },
  },
  {
    best = 18,
    rows = {
      '.---.',
      '@----',
      '$$--#',
      '-----',
      '-#--#',
    },
  },
  {
    best = 24,
    rows = {
      '.-.--',
      '-#-$-',
      '-$-@-',
      '#---#',
      '--#-#',
    },
  },
  {
    best = 30,
    rows = {
      '---.-',
      '-#-$-',
      '-#-#.',
      '-$-@#',
      '#----',
    },
  },
  {
    best = 31,
    rows = {
      '#--#-',
      '#.---',
      '--#-#',
      '-$@--',
      '#.$--',
    },
  },
  {
    best = 43,
    rows = {
      '-#--#',
      '@.$-#',
      '-#---',
      '-$.#-',
      '-#---',
    },
  },
}

-- The first level for { easy, normal, hard }.
local FIRST_LEVEL = { 1, 3, 5 }

-- Points for a level, and the extra for solving it in the fewest moves.
local LEVEL_SCORE = 10
local BEST_BONUS = 5

local BOARD = 134
local MOVE_SECONDS = 0.09
local CLEAR_SECONDS = 0.8

type Cell = { x: number, y: number }

type Round = {
  host: Console.Host,
  level: number,
  size: number,
  walls: { Cell },
  targets: { Cell },
  boxes: { Cell },
  player: Cell,
  moves: number,
  -- The last step, for sliding things into place.
  stepX: number,
  stepY: number,
  stepTime: number,
  movedBox: Cell?,
  clearTime: number?,
}

local function find(cells: { Cell }, x: number, y: number): Cell?
  for _, cell in ipairs(cells) do
    if cell.x == x and cell.y == y then
      return cell
    end
  end
  return nil
end

local function showMoves(self: Round)
  local best = LEVELS[self.level].best
  if self.moves == 0 then
    self.host.setMessage(`BEST {best}  B RESET`)
  else
    self.host.setMessage(`MOVES {self.moves}  BEST {best}`)
  end
end

local function loadLevel(self: Round)
  local rows = LEVELS[self.level].rows
  self.size = #rows
  self.walls = {}
  self.targets = {}
  self.boxes = {}
  for y, row in ipairs(rows) do
    for x = 1, #row do
      local kind = string.sub(row, x, x)
      local cell = { x = x, y = y }
      if kind == '#' then
        table.insert(self.walls, cell)
      elseif kind == '.' then
        table.insert(self.targets, cell)
      elseif kind == '$' then
        table.insert(self.boxes, cell)
      elseif kind == '@' then
        self.player = cell
      end
    end
  end
  self.moves = 0
  self.stepTime = 0
  self.movedBox = nil
  self.clearTime = nil
  self.host.setLabel(`LEVEL {self.level}`)
  showMoves(self)
end

local function isSolved(self: Round): boolean
  for _, box in ipairs(self.boxes) do
    if not find(self.targets, box.x, box.y) then
      return false
    end
  end
  return true
end

local function isOpen(self: Round, x: number, y: number): boolean
  return x >= 1
    and y >= 1
    and x <= self.size
    and y <= self.size
    and not find(self.walls, x, y)
end

local function move(self: Round, dx: number, dy: number)
  local x = self.player.x + dx
  local y = self.player.y + dy
  if not isOpen(self, x, y) then
    return
  end
  local box = find(self.boxes, x, y)
  if box then
    if
      not isOpen(self, x + dx, y + dy)
      or find(self.boxes, x + dx, y + dy)
    then
      self.host.shake(1)
      return
    end
    box.x += dx
    box.y += dy
  end
  self.player = { x = x, y = y }
  self.movedBox = box
  self.stepX = dx
  self.stepY = dy
  self.stepTime = MOVE_SECONDS
  self.moves += 1
  showMoves(self)

  if isSolved(self) then
    local bonus = if self.moves <= LEVELS[self.level].best
      then BEST_BONUS
      else 0
    self.host.setScore(self.host.score() + LEVEL_SCORE + bonus)
    self.host.setMessage(if bonus > 0 then 'PERFECT' else 'SOLVED')
    self.clearTime = CLEAR_SECONDS
  end
end

-- Each console gets its own copy of the game.
local function create(): Console.Game
  local round: Round? = nil

  local function init(host: Console.Host, settings: Console.Settings)
    local self: Round = {
      host = host,
      level = FIRST_LEVEL[settings.difficulty],
      size = 0,
      walls = {},
      targets = {},
      boxes = {},
      player = { x = 1, y = 1 },
      moves = 0,
      stepX = 0,
      stepY = 0,
      stepTime = 0,
      movedBox = nil,
      clearTime = nil,
    }
    round = self
    loadLevel(self)
  end

  local function update(seconds: number)
    local self = round
    if not self then
      return
    end
    self.stepTime = math.max(self.stepTime - seconds, 0)

    local clearTime = self.clearTime
    if clearTime then
      clearTime -= seconds
      self.clearTime = clearTime
      if clearTime <= 0 then
        if self.level >= #LEVELS then
          self.host.gameOver('ALL CLEAR')
        else
          self.level += 1
          loadLevel(self)
        end
      end
    end
  end

  local function handleInput(button: Console.Button)
    local self = round
    if not self or self.clearTime then
      return
    end
    if button == 'LEFT' then
      move(self, -1, 0)
    elseif button == 'RIGHT' then
      move(self, 1, 0)
    elseif button == 'UP' then
      move(self, 0, -1)
    elseif button == 'DOWN' then
      move(self, 0, 1)
    elseif button == 'B' then
      loadLevel(self)
    end
  end

  local function draw(renderer: Renderer)
    local self = round
    if not self then
      return
    end

    local cell = BOARD / self.size
    local left = (Console.WIDTH - BOARD) / 2
    local top = (Console.HEIGHT - BOARD) / 2
    Draw.frame(
      renderer,
      left - 2,
      top - 2,
      BOARD + 4,
      BOARD + 4,
      2,
      Draw.INK
    )

    for _, wall in ipairs(self.walls) do
      local x = left + (wall.x - 1) * cell
      local y = top + (wall.y - 1) * cell
      Draw.rect(renderer, x, y, cell, cell, Draw.SHADE)
      Draw.rect(renderer, x, y, cell, cell / 2 - 1, Draw.FAINT)
    end

    for _, target in ipairs(self.targets) do
      local x = left + (target.x - 0.5) * cell
      local y = top + (target.y - 0.5) * cell
      Draw.diamond(renderer, x, y, cell * 0.24, Draw.FLASH)
      Draw.diamond(renderer, x, y, cell * 0.12, Draw.INK)
    end

    -- How much of the last step is still to go.
    local behind = self.stepTime / MOVE_SECONDS * cell
    local blink = self.clearTime ~= nil and (self.clearTime or 0) % 0.25 > 0.12

    for _, box in ipairs(self.boxes) do
      local x = left + (box.x - 1) * cell
      local y = top + (box.y - 1) * cell
      if box == self.movedBox then
        x -= self.stepX * behind
        y -= self.stepY * behind
      end
      local size = cell - 6
      Draw.rect(renderer, x + 3, y + 3, size, size, Draw.INK)
      Draw.frame(renderer, x + 6, y + 6, size - 6, size - 6, 1.5, Draw.LIGHT)
      if blink or find(self.targets, box.x, box.y) then
        Draw.diamond(renderer, x + cell / 2, y + cell / 2, cell * 0.2, Draw.FLASH)
      end
    end

    local x = left + (self.player.x - 0.5) * cell - self.stepX * behind
    local y = top + (self.player.y - 0.5) * cell - self.stepY * behind
    Draw.disc(renderer, x, y, cell * 0.36, Draw.INK)
    Draw.rect(renderer, x - cell * 0.18, y - 4, cell * 0.11, 5, Draw.FLASH)
    Draw.rect(renderer, x + cell * 0.07, y - 4, cell * 0.11, 5, Draw.FLASH)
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
