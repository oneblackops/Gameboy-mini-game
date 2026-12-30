-- ============================================================
-- MainMenu  (module)
-- ============================================================
-- The list of games. The names are text in the scene, in the same
-- order as here. MODE holds the highlighted row, counting from 0.
-- ============================================================

local Console = require('Console')
local BounceBreaker = require('games/BounceBreaker')
local JetBlitz = require('games/JetBlitz')
local MemoryGrid = require('games/MemoryGrid')
local OrbitCatch = require('games/OrbitCatch')
local Stacker = require('games/Stacker')
local TileSlide = require('games/TileSlide')

local MainMenu = {}

-- The last row, after the games, is SETTINGS.
function MainMenu.createGames(): { Console.Game }
  return {
    JetBlitz(),
    OrbitCatch(),
    Stacker(),
    MemoryGrid(),
    TileSlide(),
    BounceBreaker(),
  }
end

-- Returns the chosen row, counting from 1, or nil.
function MainMenu.handleInput(
  mode: Property<number>?,
  rows: number,
  button: Console.Button
): number?
  if not mode then
    return nil
  end
  if button == 'UP' or button == 'LEFT' then
    mode.value = (mode.value - 1) % rows
  elseif button == 'DOWN' or button == 'RIGHT' then
    mode.value = (mode.value + 1) % rows
  elseif button == 'A' or button == 'START' then
    return mode.value + 1
  end
  return nil
end

return MainMenu
