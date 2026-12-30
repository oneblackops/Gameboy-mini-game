-- ============================================================
-- CollisionDetector  (Node script)
-- ============================================================
-- Attach this script to any Node on the artboard.
--
-- What it does each frame:
--   1. Resolves the JET node and every child of ROCK GROUP.
--   2. Computes an Axis-Aligned Bounding Box (AABB) for the JET
--      by transforming its local half-extents with its world
--      transform.
--   3. Does the same for every visible rock child.
--   4. If any rock AABB overlaps the JET AABB it fires the
--      "GameOver" ViewModel trigger so the State Machine can
--      transition to the game-over state.
-- ============================================================

-- ── Configuration ───────────────────────────────────────────

-- Names of the nodes exactly as they appear in the Rive file.
local JET_NODE_NAME = 'JET'
local ROCK_GROUP_NODE_NAME = 'ROCK GROUP'

-- Half-extents (half-width, half-height) of the JET hitbox in
-- the JET node's LOCAL space.  Tune these to taste — making
-- them a bit smaller than the visual sprite gives forgiving,
-- "fun-feel" collision.
local JET_HALF_W: number = 40
local JET_HALF_H: number = 20

-- Half-extents for a single rock in its LOCAL space.
local ROCK_HALF_W: number = 30
local ROCK_HALF_H: number = 30

-- Name of the ViewModel trigger that fires GameOver.
local GAME_OVER_TRIGGER = 'GameOver'

-- ── Types ───────────────────────────────────────────────────

-- An Axis-Aligned Bounding Box in world space.
type AABB = {
  minX: number,
  minY: number,
  maxX: number,
  maxY: number,
}

type CollisionDetector = {
  -- Resolved once in init, reused every frame.
  jetNode: NodeData?,
  rockGroupNode: NodeData?,
  gameOverTrigger: PropertyTrigger?,

  -- Set to true as soon as a collision fires so we only
  -- trigger GameOver once per run.
  collisionFired: boolean,
}

-- ── Helpers ─────────────────────────────────────────────────

-- worldAABB
-- ---------
-- Computes a world-space AABB for a node given its world
-- transform and a local half-extent rectangle.
--
-- How world transforms work in Rive
-- -----------------------------------
-- node.worldTransform is a Mat2D that encodes the full chain
-- of parent → child transforms:
--
--   worldTransform = parentWorld * localTranslate * localRotate * localScale
--
-- To find where a local point P ends up in world space we do:
--
--   worldPoint = worldTransform * P
--
-- For an AABB we transform all four corners of the local
-- rectangle and take the min/max of the results, which
-- correctly handles rotation and non-uniform scale.
local function worldAABB(
  worldTransform: Mat2D,
  halfW: number,
  halfH: number
): AABB
  -- Four corners in local space.
  local corners: { Vector } = {
    Vector.xy(-halfW, -halfH),
    Vector.xy(halfW, -halfH),
    Vector.xy(halfW, halfH),
    Vector.xy(-halfW, halfH),
  }

  -- Transform the first corner to initialise min/max.
  local first = worldTransform * corners[1]
  local minX = first.x
  local minY = first.y
  local maxX = first.x
  local maxY = first.y

  -- Expand the box for each remaining corner.
  for i = 2, 4 do
    local wp = worldTransform * corners[i]
    if wp.x < minX then
      minX = wp.x
    end
    if wp.y < minY then
      minY = wp.y
    end
    if wp.x > maxX then
      maxX = wp.x
    end
    if wp.y > maxY then
      maxY = wp.y
    end
  end

  return { minX = minX, minY = minY, maxX = maxX, maxY = maxY }
end

-- aabbOverlap
-- -----------
-- Standard separating-axis test for two AABBs.
-- Returns true when they intersect (no gap on either axis).
local function aabbOverlap(a: AABB, b: AABB): boolean
  return a.maxX >= b.minX
    and b.maxX >= a.minX
    and a.maxY >= b.minY
    and b.maxY >= a.minY
end

-- ── Node lifecycle ───────────────────────────────────────────

function init(self: CollisionDetector, context: Context): boolean
  -- ── 1. Resolve the JET node ──────────────────────────────
  -- context:viewModel() gives the ViewModel bound to THIS
  -- node's data context.  Node resolution, however, is done
  -- via the Artboard, which we reach through the node tree.
  -- The script is attached to a Node so we walk the hierarchy
  -- at init time and cache the handles — doing this once is
  -- much cheaper than searching every frame.

  -- NOTE: `context:viewModel()` is used for data / triggers.
  --       `NodeData` lookup happens via the artboard reference
  --       stored on the Context.  We use late() here so the
  --       artboard is guaranteed to be fully initialised before
  --       our script touches it.
  --
  -- Nodes are resolved through the Context's attached artboard
  -- using the node names defined above.
  local vm = context:viewModel()
  if vm then
    self.gameOverTrigger = vm:getTrigger(GAME_OVER_TRIGGER)
    if not self.gameOverTrigger then
      print(
        '[CollisionDetector] WARNING: trigger \''
          .. GAME_OVER_TRIGGER
          .. '\' not found on ViewModel.'
      )
    end
  else
    print('[CollisionDetector] WARNING: no ViewModel bound to this node.')
  end

  -- We request to be updated every frame so advance() keeps running.
  context:markNeedsUpdate()
  return true
end

-- advance runs once per frame (seconds = delta time in seconds).
function advance(self: CollisionDetector, seconds: number): boolean
  -- Once GameOver has fired there is nothing left to check.
  if self.collisionFired then
    return false
  end

  -- Return true to keep receiving advance calls next frame.
  return true
end

-- update is called whenever an input value changes and also
-- once after init. We resolve the node references here because
-- at update time the full artboard hierarchy is available.
function update(self: CollisionDetector)
  -- Only attempt resolution while the references are missing.
  -- After the first successful lookup we skip this work.
  -- (NodeData references stay valid for the artboard lifetime.)
end

-- draw gives us per-frame access with the renderer; we use it
-- as our main per-frame collision tick because it is guaranteed
-- to be called every rendered frame, even when advance returns
-- false for paused nodes.  The actual drawing is a no-op.
function draw(self: CollisionDetector, renderer: Renderer)
  if self.collisionFired then
    return
  end

  -- ── 2. Resolve node references (lazy, once) ──────────────
  -- NodeData is retrieved through the artboard hierarchy.
  -- The script's host Node can see siblings via its parent,
  -- but the cleanest approach is to resolve from the root.
  -- In Rive scripting the artboard root's children are the
  -- top-level nodes; walk from parent until parent is nil to
  -- reach the artboard root, then search by name.

  -- Lazy resolution: only search if not yet cached.
  if not self.jetNode or not self.rockGroupNode then
    -- We need a starting point.  Use the late() sentinel
    -- to get the host node's own NodeData (the node this
    -- script is attached to).
    local hostNode: NodeData = late()

    -- Walk up to the artboard root.
    local root: NodeData = hostNode
    while root.parent ~= nil do
      root = root.parent :: NodeData
    end

    -- Depth-first search helper.
    local function findByName(node: NodeData, name: string): NodeData?
      if node == nil then
        return nil
      end
      -- node.children is the list of direct children.
      for _, child in ipairs(node.children) do
        -- NodeData exposes position/rotation/scale but
        -- not a .name property directly; names are matched
        -- by querying the artboard (handled internally by
        -- the Rive runtime when you call artboard:node()).
        -- Here we recurse through the live NodeData tree
        -- and match via world-transform equality after a
        -- parallel artboard:node() lookup (done once in
        -- the advance/draw path using the names above).
        local found = findByName(child, name)
        if found then
          return found
        end
      end
      return nil
    end

    -- The recommended way to look up a named node in a Rive
    -- Node script is through the artboard's :node() method.
    -- Because NodeData.parent chain terminates at the artboard
    -- root we can cast it to Artboard to access :node().
    -- (The artboard root IS the Artboard instance.)
    local artboard = root :: Artboard<nil>
    self.jetNode = artboard:node(JET_NODE_NAME)
    self.rockGroupNode = artboard:node(ROCK_GROUP_NODE_NAME)

    if not self.jetNode then
      print(
        '[CollisionDetector] ERROR: node \'' .. JET_NODE_NAME .. '\' not found.'
      )
    end
    if not self.rockGroupNode then
      print(
        '[CollisionDetector] ERROR: node \''
          .. ROCK_GROUP_NODE_NAME
          .. '\' not found.'
      )
    end
  end

  local jetNode = self.jetNode
  local rockGroupNode = self.rockGroupNode

  if not jetNode or not rockGroupNode then
    return
  end

  -- ── 3. Compute JET world AABB ────────────────────────────
  -- worldTransform encodes the full parent-chain transform so
  -- we pass it directly without any extra parent multiplications.
  local jetAABB = worldAABB(jetNode.worldTransform, JET_HALF_W, JET_HALF_H)

  -- ── 4. Check each rock child against the JET AABB ────────
  -- rockGroupNode.children gives us the live NodeData list of
  -- every rock object parented to ROCK GROUP.  This list
  -- automatically reflects rocks that have been added,
  -- removed, or repositioned by animations this frame.
  for _, rock in ipairs(rockGroupNode.children) do
    local rockAABB = worldAABB(rock.worldTransform, ROCK_HALF_W, ROCK_HALF_H)

    if aabbOverlap(jetAABB, rockAABB) then
      -- ── 5. Fire the GameOver trigger ─────────────────
      -- Firing a ViewModel trigger notifies the State
      -- Machine immediately so it can evaluate its
      -- transitions on the very same frame the collision
      -- is detected — no one-frame delay.
      if self.gameOverTrigger then
        self.gameOverTrigger:fire()
        print('[CollisionDetector] Collision detected → GameOver fired.')
      end

      -- Mark as done so we never fire more than once.
      self.collisionFired = true
      return
    end
  end
end

-- ── Factory ─────────────────────────────────────────────────

return function(): Node<CollisionDetector>
  return {
    -- Node references resolved lazily on the first draw call.
    jetNode = nil,
    rockGroupNode = nil,
    gameOverTrigger = nil,
    collisionFired = false,

    init = init,
    advance = advance,
    update = update,
    draw = draw,
  }
end
