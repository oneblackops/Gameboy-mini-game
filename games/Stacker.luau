-- ============================================================
-- Stacker  (game module)
-- ============================================================
-- A bar slides back and forth. Press A to drop it on the stack.
-- Whatever hangs over is cut off. A perfect drop scores 2.
-- ============================================================

local Console = require('Console')
local Draw = require('Draw')

-- Each list is { easy, normal, hard }.
local START_WIDTH = { 92, 74, 58 }
-- How far off a drop can be and still count as perfect.
local PERFECT = { 5, 3.5, 2 }

-- Units a second: at the start, more for each bar, and the most.
local SLIDE_SPEED = 70
local SLIDE_STEP = 3
local SLIDE_TOP = 190

local BAR_HEIGHT = 11
-- The stack scrolls once it is this many bars tall.
local ROWS_SHOWN = 8

type Bar = { x: number, width: number }
type Scrap = { x: number, y: number, width: number, fall: number }

type Round = {
  host: Console.Host,
  settings: Console.Settings,
  stack: { Bar },
  bar: Bar,
  direction: number,
  scraps: { Scrap },
  -- Counts down while the word PERFECT shows.
  pulse: number,
  -- How many bars the view has moved up.
  scroll: number,
}

-- The top edge of a bar. The first one sits on the floor.
local function rowY(self: Round, row: number): number
  return Console.HEIGHT - (row - self.scroll) * BAR_HEIGHT
end

local function nextBar(self: Round)
  local width = self.stack[#self.stack].width
  -- Take turns coming in from the left and from the right.
  local fromLeft = #self.stack % 2 == 1
  self.bar = {
    x = if fromLeft then 0 else Console.WIDTH - width,
    width = width,
  }
  self.direction = if fromLeft then 1 else -1
end

local function dropBar(self: Round)
  local top = self.stack[#self.stack]
  local bar = self.bar
  local y = rowY(self, #self.stack + 1)
  local score = self.host.score()

  if math.abs(bar.x - top.x) <= PERFECT[self.settings.difficulty] then
    table.insert(self.stack, { x = top.x, width = top.width })
    self.pulse = 1
    self.host.setScore(score + 2)
    self.host.setMessage('PERFECT')
    nextBar(self)
    return
  end

  local left = math.max(bar.x, top.x)
  local right = math.min(bar.x + bar.width, top.x + top.width)
  if right <= left then
    self.host.shake(4)
    self.host.gameOver('GAME OVER')
    return
  end

  if bar.x < left then
    table.insert(
      self.scraps,
      { x = bar.x, y = y, width = left - bar.x, fall = 0 }
    )
  else
    table.insert(
      self.scraps,
      { x = right, y = y, width = bar.x + bar.width - right, fall = 0 }
    )
  end
  table.insert(self.stack, { x = left, width = right - left })
  self.host.setScore(score + 1)
  self.host.setMessage('')
  self.pulse = 0
  nextBar(self)
end

-- Each console gets its own copy of the game.
local function create(): Console.Game
  local round: Round? = nil

  local function init(host: Console.Host, settings: Console.Settings)
    host.setLabel('SCORE')
    host.setMessage('A DROP')
    local width = START_WIDTH[settings.difficulty]
    local self: Round = {
      host = host,
      settings = settings,
      stack = { { x = (Console.WIDTH - width) / 2, width = width } },
      bar = { x = 0, width = width },
      direction = 1,
      scraps = {},
      pulse = 0,
      scroll = 0,
    }
    round = self
  end

  local function update(seconds: number)
    local self = round
    if not self then
      return
    end

    local speed = math.min(SLIDE_SPEED + #self.stack * SLIDE_STEP, SLIDE_TOP)
    local bar = self.bar
    local far = Console.WIDTH - bar.width
    bar.x += self.direction * speed * seconds
    if bar.x <= 0 then
      bar.x = 0
      self.direction = 1
    elseif bar.x >= far then
      bar.x = far
      self.direction = -1
    end

    if self.pulse > 0 then
      self.pulse -= seconds * 1.5
      if self.pulse <= 0 then
        self.host.setMessage('')
      end
    end

    local scroll = math.max(#self.stack - ROWS_SHOWN, 0)
    self.scroll += (scroll - self.scroll) * math.min(seconds * 10, 1)

    for i = #self.scraps, 1, -1 do
      local scrap = self.scraps[i]
      scrap.fall += 300 * seconds
      scrap.y += scrap.fall * seconds
      if scrap.y > Console.HEIGHT then
        table.remove(self.scraps, i)
      end
    end
  end

  local function handleInput(button: Console.Button)
    local self = round
    if self and button == 'A' then
      dropBar(self)
    end
  end

  local function draw(renderer: Renderer)
    local self = round
    if not self then
      return
    end

    for row, bar in ipairs(self.stack) do
      local y = rowY(self, row)
      if y < Console.HEIGHT then
        local ink = if row % 2 == 0 then Draw.SHADE else Draw.INK
        Draw.rect(renderer, bar.x, y, bar.width, BAR_HEIGHT - 1, ink)
      end
    end

    for _, scrap in ipairs(self.scraps) do
      Draw.rect(
        renderer,
        scrap.x,
        scrap.y,
        scrap.width,
        BAR_HEIGHT - 1,
        Draw.SHADE
      )
    end

    -- A perfect bar lights up and sends out a ring.
    if self.pulse > 0 then
      local top = self.stack[#self.stack]
      local y = rowY(self, #self.stack)
      local grow = (1 - self.pulse) * 14
      Draw.frame(
        renderer,
        top.x - grow,
        y - grow,
        top.width + grow * 2,
        BAR_HEIGHT + grow * 2,
        1.5,
        Draw.FLASH
      )
      if self.pulse > 0.6 then
        Draw.rect(renderer, top.x, y, top.width, BAR_HEIGHT - 1, Draw.FLASH)
      end
    end

    Draw.rect(
      renderer,
      self.bar.x,
      rowY(self, #self.stack + 1),
      self.bar.width,
      BAR_HEIGHT - 1,
      Draw.INK
    )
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
