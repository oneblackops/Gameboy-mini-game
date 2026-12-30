-- ============================================================
-- ButtonMotion  (module)
-- ============================================================
-- Makes the console's buttons sink when pressed and spring back up
-- with one small bounce. The scene turns the numbers written here
-- into movement: 0 is up, 1 is fully pressed, and the bounce goes a
-- little below 0.
--
-- This is the plastic, not the game, so it also works while the
-- console is off.
-- ============================================================

local Console = require('Console')

-- How fast a button goes down and comes back up. Higher is snappier.
local PRESS_SPEED = 55
local RELEASE_SPEED = 26

-- 1 stops without a bounce. Lower bounces more.
local PRESS_DAMPING = 1
local RELEASE_DAMPING = 0.55

-- The quickest tap still pushes the button all the way down.
local SHORTEST_PRESS = 0.08

local STEP = 1 / 240

type Spring = { value: number, velocity: number }

type Key = {
  hold: Property<boolean>?,
  pressed: Property<boolean>?,
  -- What is left of SHORTEST_PRESS.
  time: number,
}

export type ButtonMotion = {
  keys: { [Console.Button]: Key },
  springs: { [string]: Spring },
  outputs: { [string]: Property<number>? },
}

local OUTPUTS = {
  'A DEPTH',
  'B DEPTH',
  'START DEPTH',
  'SELECT DEPTH',
  -- Which way the d-pad leans, from -1 to 1.
  'PAD X',
  'PAD Y',
}

local BUTTONS: { Console.Button } =
  { 'UP', 'DOWN', 'LEFT', 'RIGHT', 'A', 'B', 'START', 'SELECT' }

local ButtonMotion = {}

function ButtonMotion.new(vm: ViewModel): ButtonMotion
  local keys: { [Console.Button]: Key } = {}
  for _, button in ipairs(BUTTONS) do
    keys[button] = {
      hold = vm:getBoolean('HOLD ' .. button),
      pressed = vm:getBoolean('PRESS ' .. button),
      time = 0,
    }
  end
  local springs: { [string]: Spring } = {}
  local outputs: { [string]: Property<number>? } = {}
  for _, name in ipairs(OUTPUTS) do
    springs[name] = { value = 0, velocity = 0 }
    outputs[name] = vm:getNumber(name)
  end
  return { keys = keys, springs = springs, outputs = outputs }
end

local function move(
  self: ButtonMotion,
  name: string,
  target: number,
  seconds: number
)
  local spring = self.springs[name]
  local speed = if target ~= 0 then PRESS_SPEED else RELEASE_SPEED
  local damping = if target ~= 0 then PRESS_DAMPING else RELEASE_DAMPING
  local steps = math.max(1, math.ceil(seconds / STEP))
  local dt = seconds / steps
  for _ = 1, steps do
    local pull = (target - spring.value) * speed * speed
    spring.velocity += (pull - 2 * damping * speed * spring.velocity) * dt
    spring.value += spring.velocity * dt
  end
  -- Come to a full stop, so nothing is redrawn for no reason.
  if
    math.abs(target - spring.value) < 0.001
    and math.abs(spring.velocity) < 0.01
  then
    spring.value = target
    spring.velocity = 0
  end
  local output = self.outputs[name]
  if output and output.value ~= spring.value then
    output.value = spring.value
  end
end

-- Call before the presses are read, as reading clears them.
function ButtonMotion.update(self: ButtonMotion, seconds: number)
  -- After a hitch, carry on from where the buttons were.
  seconds = math.min(seconds, 1 / 20)

  local function depth(button: Console.Button): number
    local key = self.keys[button]
    if key.pressed and key.pressed.value then
      key.time = SHORTEST_PRESS
    else
      key.time = math.max(key.time - seconds, 0)
    end
    local held = key.hold ~= nil and key.hold.value
    return if held or key.time > 0 then 1 else 0
  end

  move(self, 'A DEPTH', depth('A'), seconds)
  move(self, 'B DEPTH', depth('B'), seconds)
  move(self, 'START DEPTH', depth('START'), seconds)
  move(self, 'SELECT DEPTH', depth('SELECT'), seconds)
  move(self, 'PAD X', depth('RIGHT') - depth('LEFT'), seconds)
  move(self, 'PAD Y', depth('DOWN') - depth('UP'), seconds)
end

return ButtonMotion
