# Draws a Shadow, and the blots that remain of the units it caught.
#
# Every cell of the shadow is one pixel of a small picture, which gets drawn so
# much bigger that the engine blends the pixels into each other. That gives the
# shadow its soft outline.
class ShadowView
  COLOR = { r: 22, g: 8, b: 38 }.freeze
  MAX_ALPHA = 238
  # In how many ticks the picture gets updated once
  PICTURE_INTERVAL = 3
  BLOT_COLOR = { r: 2, g: 0, b: 6 }.freeze
  # A blot is a pool where the unit was and a splash away from the shadow's edge.
  # Both are flattened circles. Their length in the direction of the splash, their
  # width and how far they are from the unit, all compared to a unit's size: at
  # the moment when the shadow touches the unit, and when they stop spreading
  POOL = { from: [1.8, 1.6, 0.0], to: [2.9, 2.6, 0.2] }.freeze
  SPLASH = { from: [1.7, 1.0, 0.8], to: [2.6, 1.6, 1.7] }.freeze
  # For how many ticks blots go on spreading, slower and slower
  BLOT_TICKS = 100

  def initialize(shadow:, bounds:, unit_size:)
    @columns = shadow.columns
    @rows = shadow.rows
    @bounds = { x: bounds[:x], y: bounds[:y], w: @columns * Shadow::CELL_SIZE, h: @rows * Shadow::CELL_SIZE }
    @unit_size = unit_size
    # Pixels have the form 0xAABBGGRR. The transparent ones have the color, too,
    # because it gets blended into the ones next to them.
    @color = (COLOR[:b] << 16) | (COLOR[:g] << 8) | COLOR[:r]
    @pixels = Array.new(@columns * @rows, @color)
    @changed = true
    # The sprites of the blots that do not spread anymore, and how many blots
    @finished_sprites = []
    @finished = 0
  end

  # To be called when a cell got darker
  def change(index, darkness)
    # Pictures start with the top row
    row = @rows - 1 - index.idiv(@columns)
    @pixels[(row * @columns) + (index % @columns)] = ((MAX_ALPHA * darkness).to_i << 24) | @color
    @changed = true
  end

  def draw(args, camera, blots, ticks)
    update_picture(args) if @changed && (ticks % PICTURE_INTERVAL).zero?
    args.outputs.primitives << camera.to_screen(@bounds).merge(path: :shadow, scale_quality_enum: 1)
    args.outputs.primitives << blot_sprites(camera, blots, ticks)
  end

  private

  # The engine draws a pixel array until the next one with its name, but does not
  # keep the pixels for changing them, so it needs all of them every time
  def update_picture(args)
    picture = args.pixel_array(:shadow)
    picture.w = @columns
    picture.h = @rows
    picture.pixels = @pixels
    @changed = false
  end

  def blot_sprites(camera, blots, ticks)
    finish_blots(blots, ticks)
    spreading = blots.drop(@finished).flat_map { |blot| parts_of(blot, ticks) }
    Geometry.find_all_intersect_rect(camera.view, @finished_sprites + spreading).map { |part| camera.to_screen(part) }
  end

  # The oldest blots come first, so they finish in their order
  def finish_blots(blots, ticks)
    while @finished < blots.size && ticks - blots[@finished][:tick] >= BLOT_TICKS
      @finished_sprites.concat(parts_of(blots[@finished], ticks))
      @finished += 1
    end
  end

  def parts_of(blot, ticks)
    # Starts fast and slows down
    spread = 1 - ((1 - [(ticks - blot[:tick]) / BLOT_TICKS, 1].min)**3)
    [blot_part(blot, POOL, spread), blot_part(blot, SPLASH, spread)]
  end

  # In the world. spread goes from 0 to 1
  def blot_part(blot, part, spread)
    unit_size = @unit_size * blot[:size]
    length, width, distance = part[:from].zip(part[:to]).map { |from, to| (from + ((to - from) * spread)) * unit_size }
    angle = blot[:angle] * Math::PI / 180
    {
      x: blot[:x] + (Math.cos(angle) * distance), y: blot[:y] + (Math.sin(angle) * distance),
      w: length, h: width, anchor_x: 0.5, anchor_y: 0.5, angle: blot[:angle],
      path: :blot, scale_quality_enum: 1, a: 235, **BLOT_COLOR
    }
  end
end
