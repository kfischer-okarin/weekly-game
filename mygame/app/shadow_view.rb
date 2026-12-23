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
  # How big blots get, compared to a unit, and in how many ticks
  BLOT_GROWTH = 2.6
  BLOT_TICKS = 40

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

  # Two circles each, so that they look a bit different
  def blot_sprites(camera, blots, ticks)
    boxes = blots.map { |blot| blot.merge(w: @unit_size, h: @unit_size, anchor_x: 0.5, anchor_y: 0.5) }
    Geometry.find_all_intersect_rect(camera.view, boxes).flat_map do |blot|
      age = [(ticks - blot[:tick]) / BLOT_TICKS, 1].min
      size = @unit_size * camera.zoom * (1 + ((BLOT_GROWTH - 1) * age))
      x = camera.screen_x(blot[:x])
      y = camera.screen_y(blot[:y])
      side = size * 0.35 * age
      angle = blot[:angle] * Math::PI / 180
      [
        blot_circle(x, y, size),
        blot_circle(x + (Math.cos(angle) * side), y + (Math.sin(angle) * side), size * 0.7)
      ]
    end
  end

  def blot_circle(x, y, size)
    { x: x, y: y, w: size, h: size * 0.85, anchor_x: 0.5, anchor_y: 0.5, path: :circle, a: 230, **BLOT_COLOR }
  end
end
