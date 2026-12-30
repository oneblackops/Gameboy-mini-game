-- ============================================================
-- Bounce Breaker  (game module)
-- ============================================================
-- Knock out every brick with the ball. A launches it. Clearing the
-- wall scores a bonus and builds a faster one.
-- ============================================================

local Console = require('Console')
local Draw = require('Draw')

-- Each list is { easy, normal, hard }.
local PADDLE_WIDTH = { 48, 38, 30 }
local ROWS = { 2, 3, 3 }
-- How far a bounce can stray by chance, in degrees.
local STRAY = { 2, 6, 12 }
-- Rows, from the top, that take two hits.
local TOUGH_ROWS = { 0, 0, 1 }

local LIVES = 3
local WALL_BONUS = 10

-- Units a second: at the start, more for each wall, and the most.
local BALL_SPEED = 88
local BALL_SPEED_STEP = 14
local BALL_SPEED_TOP = 170
-- The steepest a ball leaves the paddle, in degrees from straight up.
local MAX_ANGLE = 58

local PADDLE_SPEED = 170
-- How far one tap moves the paddle.
local TAP_MOVE = 8

local BALL = 2.5
local PADDLE_Y = 133
local PADDLE_HEIGHT = 5
local COLUMNS = 8
local BRICK_WIDTH = Console.WIDTH / COLUMNS
local BRICK_HEIGHT = 10
local BRICK_TOP = 16

type Brick = {
  x: number,
  y: number,
  hits: number,
  -- Counts down after a hit.
  flash: number,
}

type Round = {
  host: Console.Host,
  settings: Console.Settings,
  lives: number,
  wall: number,
  bricks: { Brick },
  paddle: number,
  ballX: number,
  ballY: number,
  velocityX: number,
  velocityY: number,
  -- The ball waits on the paddle until A.
  waiting: boolean,
}

local function paddleWidth(self: Round): number
  return PADDLE_WIDTH[self.settings.difficulty]
end

local function serve(self: Round)
  self.waiting = true
  self.host.setMessage('A LAUNCH')
end

local function buildWall(self: Round)
  self.bricks = {}
  local difficulty = self.settings.difficulty
  for row = 1, ROWS[difficulty] do
    for column = 1, COLUMNS do
      table.insert(self.bricks, {
        x = (column - 1) * BRICK_WIDTH,
        y = BRICK_TOP + (row - 1) * BRICK_HEIGHT,
        hits = if row <= TOUGH_ROWS[difficulty] then 2 else 1,
        flash = 0,
      })
    end
  end
end

-- Sends the ball up at an angle from straight up, in degrees.
local function launch(self: Round, degrees: number)
  local stray = STRAY[self.settings.difficulty]
  degrees += (math.random() * 2 - 1) * stray
  local speed =
    math.min(BALL_SPEED + (self.wall - 1) * BALL_SPEED_STEP, BALL_SPEED_TOP)
  self.velocityX = math.sin(math.rad(degrees)) * speed
  self.velocityY = -math.cos(math.rad(degrees)) * speed
end

local function hitBricks(self: Round)
  for _, brick in ipairs(self.bricks) do
    if brick.hits > 0 then
      local nearX = math.clamp(self.ballX, brick.x, brick.x + BRICK_WIDTH)
      local nearY = math.clamp(self.ballY, brick.y, brick.y + BRICK_HEIGHT)
      local dx = self.ballX - nearX
      local dy = self.ballY - nearY
      if dx * dx + dy * dy < BALL * BALL then
        -- Bounce away from whichever side it touched.
        if math.abs(dx) > math.abs(dy) then
          self.velocityX = math.abs(self.velocityX) * math.sign(dx)
        else
          local side = if dy ~= 0
            then math.sign(dy)
            else -math.sign(self.velocityY)
          self.velocityY = math.abs(self.velocityY) * side
        end
        brick.hits -= 1
        brick.flash = 1
        self.host.setScore(self.host.score() + 1)
        return
      end
    end
  end
end

local function isCleared(self: Round): boolean
  for _, brick in ipairs(self.bricks) do
    if brick.hits > 0 then
      return false
    end
  end
  return true
end

local function moveBall(self: Round, seconds: number)
  self.ballX += self.velocityX * seconds
  self.ballY += self.velocityY * seconds

  if self.ballX < BALL then
    self.ballX = BALL
    self.velocityX = math.abs(self.velocityX)
  elseif self.ballX > Console.WIDTH - BALL then
    self.ballX = Console.WIDTH - BALL
    self.velocityX = -math.abs(self.velocityX)
  end
  if self.ballY < BALL then
    self.ballY = BALL
    self.velocityY = math.abs(self.velocityY)
  end

  hitBricks(self)

  local half = paddleWidth(self) / 2
  local offset = (self.ballX - self.paddle) / half
  if
    self.velocityY > 0
    and self.ballY + BALL >= PADDLE_Y
    and self.ballY < PADDLE_Y + PADDLE_HEIGHT
    and math.abs(offset) <= 1 + BALL / half
  then
    self.ballY = PADDLE_Y - BALL
    launch(self, math.clamp(offset, -1, 1) * MAX_ANGLE)
  end
end

-- Each console gets its own copy of the game.
local function create(): Console.Game
  local round: Round? = nil

  local function init(host: Console.Host, settings: Console.Settings)
    host.setLabel('SCORE')
    local self: Round = {
      host = host,
      settings = settings,
      lives = LIVES,
      wall = 1,
      bricks = {},
      paddle = Console.WIDTH / 2,
      ballX = 0,
      ballY = 0,
      velocityX = 0,
      velocityY = 0,
      waiting = true,
    }
    round = self
    buildWall(self)
    serve(self)
  end

  local function update(seconds: number)
    local self = round
    if not self then
      return
    end

    local half = paddleWidth(self) / 2
    self.paddle = math.clamp(
      self.paddle + self.host.heldDirection() * PADDLE_SPEED * seconds,
      half,
      Console.WIDTH - half
    )
    for _, brick in ipairs(self.bricks) do
      brick.flash = math.max(brick.flash - seconds * 5, 0)
    end

    if self.waiting then
      self.ballX = self.paddle
      self.ballY = PADDLE_Y - BALL
      return
    end

    -- Short steps, so a fast ball can't jump through a brick.
    local steps = math.max(1, math.ceil(BALL_SPEED_TOP * seconds / 2))
    for _ = 1, steps do
      moveBall(self, seconds / steps)
    end

    if isCleared(self) then
      self.wall += 1
      self.host.setScore(self.host.score() + WALL_BONUS)
      buildWall(self)
      serve(self)
    elseif self.ballY > Console.HEIGHT + BALL then
      self.lives -= 1
      self.host.shake(4)
      if self.lives <= 0 then
        self.host.gameOver('GAME OVER')
      else
        serve(self)
      end
    end
  end

  local function handleInput(button: Console.Button)
    local self = round
    if not self then
      return
    end
    if button == 'LEFT' then
      self.paddle -= TAP_MOVE
    elseif button == 'RIGHT' then
      self.paddle += TAP_MOVE
    elseif button == 'A' and self.waiting then
      self.waiting = false
      self.host.setMessage('')
      launch(self, if math.random() < 0.5 then -25 else 25)
    end
  end

  local function draw(renderer: Renderer)
    local self = round
    if not self then
      return
    end

    Draw.lives(renderer, self.lives)
    for _, brick in ipairs(self.bricks) do
      local x = brick.x + 1
      local y = brick.y + 1
      local width = BRICK_WIDTH - 2
      local height = BRICK_HEIGHT - 2
      if brick.hits > 0 then
        local ink = if brick.hits > 1 then Draw.INK else Draw.SHADE
        Draw.rect(renderer, x, y, width, height, ink)
      end
      if brick.flash > 0 then
        -- A cleared brick swells and thins out as it goes.
        local grow = if brick.hits > 0 then 0 else (1 - brick.flash) * 3
        local thin = if brick.hits > 0 then height else height * brick.flash
        Draw.rect(
          renderer,
          x - grow,
          y + (height - thin) / 2,
          width + grow * 2,
          thin,
          Draw.FLASH
        )
      end
    end

    local width = paddleWidth(self)
    Draw.rect(
      renderer,
      self.paddle - width / 2,
      PADDLE_Y,
      width,
      PADDLE_HEIGHT,
      Draw.INK
    )
    Draw.disc(renderer, self.ballX, self.ballY, BALL, Draw.INK)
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
