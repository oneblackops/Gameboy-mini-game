-- ============================================================
-- Console  (module)
-- ============================================================
-- What every game agrees on: the buttons, the global settings,
-- what the console offers a game, and what a game must provide.
-- ============================================================

export type Button =
  'UP'
  | 'DOWN'
  | 'LEFT'
  | 'RIGHT'
  | 'A'
  | 'B'
  | 'START'
  | 'SELECT'

-- One table shared by the console and the running game, so a change
-- reaches the game straight away.
export type Settings = {
  -- 1 easy, 2 normal, 3 hard.
  difficulty: number,
  -- Game time runs this many times faster. Already applied to the
  -- seconds a game gets in update.
  speed: number,
}

export type Host = {
  vm: ViewModel,

  -- The score bar at the top of the screen.
  score: () -> number,
  setScore: (value: number) -> (),
  setLabel: (text: string) -> (),
  -- One line of text along the bottom of the screen.
  setMessage: (text: string) -> (),

  -- True while the player keeps LEFT or RIGHT pressed: -1, 0 or 1.
  heldDirection: () -> number,
  shake: (amount: number) -> (),

  -- Ends the round. The console destroys the game after this update.
  gameOver: (title: string) -> (),
}

export type Game = {
  -- Starts a fresh round.
  init: (host: Host, settings: Settings) -> (),
  update: (seconds: number) -> (),
  handleInput: (button: Button) -> (),
  -- Draws inside the play area, 0,0 to WIDTH,HEIGHT.
  draw: (renderer: Renderer) -> (),
  -- Drops the round and puts back anything it changed in the scene.
  destroy: () -> (),
}

return {
  -- The play area, below the score bar and above the message line.
  WIDTH = 195,
  HEIGHT = 142,
}
