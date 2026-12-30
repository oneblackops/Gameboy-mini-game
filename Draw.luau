-- ============================================================
-- Draw  (module)
-- ============================================================
-- The few shapes and inks the mini games draw with. The inks are
-- dark or see-through, so every screen colour shows through them.
-- ============================================================

local Draw = {}

Draw.INK = Paint.with({ style = 'fill', color = 0xFF191D0B })
Draw.SHADE = Paint.with({ style = 'fill', color = 0x80191D0B })
Draw.FAINT = Paint.with({ style = 'fill', color = 0x30191D0B })
Draw.LIGHT = Paint.with({ style = 'fill', color = 0x40FFFFFF })
Draw.FLASH = Paint.with({ style = 'fill', color = 0xC0FFFFFF })

-- One unit square and one unit circle, stretched into place.
local square = Path.new()
square:moveTo(Vector.xy(0, 0))
square:lineTo(Vector.xy(1, 0))
square:lineTo(Vector.xy(1, 1))
square:lineTo(Vector.xy(0, 1))
square:close()

local CURVE = 0.5523
local circle = Path.new()
circle:moveTo(Vector.xy(1, 0))
circle:cubicTo(Vector.xy(1, CURVE), Vector.xy(CURVE, 1), Vector.xy(0, 1))
circle:cubicTo(Vector.xy(-CURVE, 1), Vector.xy(-1, CURVE), Vector.xy(-1, 0))
circle:cubicTo(Vector.xy(-1, -CURVE), Vector.xy(-CURVE, -1), Vector.xy(0, -1))
circle:cubicTo(Vector.xy(CURVE, -1), Vector.xy(1, -CURVE), Vector.xy(1, 0))
circle:close()

local function place(renderer: Renderer, path: Path, paint: Paint, where: Mat2D)
  renderer:save()
  renderer:transform(where)
  renderer:drawPath(path, paint)
  renderer:restore()
end

function Draw.rect(
  renderer: Renderer,
  x: number,
  y: number,
  width: number,
  height: number,
  paint: Paint
)
  if width > 0 and height > 0 then
    place(
      renderer,
      square,
      paint,
      Mat2D.withScaleAndTranslation(width, height, x, y)
    )
  end
end

function Draw.frame(
  renderer: Renderer,
  x: number,
  y: number,
  width: number,
  height: number,
  line: number,
  paint: Paint
)
  Draw.rect(renderer, x, y, width, line, paint)
  Draw.rect(renderer, x, y + height - line, width, line, paint)
  Draw.rect(renderer, x, y + line, line, height - line * 2, paint)
  Draw.rect(renderer, x + width - line, y + line, line, height - line * 2, paint)
end

function Draw.disc(
  renderer: Renderer,
  x: number,
  y: number,
  radius: number,
  paint: Paint
)
  place(
    renderer,
    circle,
    paint,
    Mat2D.withScaleAndTranslation(radius, radius, x, y)
  )
end

-- A square standing on its corner.
function Draw.diamond(
  renderer: Renderer,
  x: number,
  y: number,
  radius: number,
  paint: Paint
)
  place(
    renderer,
    square,
    paint,
    Mat2D.values(radius, radius, -radius, radius, x, y - radius)
  )
end

-- Lives left, as blocks in the top left corner.
function Draw.lives(renderer: Renderer, count: number)
  for i = 1, count do
    Draw.rect(renderer, 5 + (i - 1) * 8, 5, 5, 5, Draw.INK)
  end
end

return Draw
