require 'app/blot_shape'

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
  # The size of a blot when the shadow touches the unit, and when it stops
  # spreading: its length away from the shadow's edge, its width, and how far its
  # center is from where the unit was. All compared to a unit's size, and with the
  # fuzzy edge, so blots look a bit smaller.
  BLOT_AT_FIRST = [3.4, 2.8, 0.4].freeze
  BLOT_IN_THE_END = [7.2, 4.2, 1.7].freeze
  # For how many ticks blots go on spreading, slower and slower
  BLOT_TICKS = 100
  # How many different shapes there are
  BLOT_SHAPES = 6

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
    # The sprites of the blots that do not spread anymore
    @finished_sprites = []
  end

  # To be called when a cell got darker
  def change(index, darkness)
    # Pictures start with the top row
    row = @rows - 1 - index.idiv(@columns)
    @pixels[(row * @columns) + (index % @columns)] = ((MAX_ALPHA * darkness).to_i << 24) | @color
    @changed = true
  end

  def draw(args, camera, blots, ticks)
    @blot_paths ||= draw_blot_shapes(args)
    update_picture(args) if @changed && (ticks % PICTURE_INTERVAL).zero?
    args.outputs.primitives << camera.to_screen(@bounds).merge(path: :shadow, scale_quality_enum: 1)
    args.outputs.primitives << blot_sprites(camera, blots, ticks)
  end

  private

  # Returns the names of the pictures
  def draw_blot_shapes(args)
    random = Random.new(1)
    color = (BLOT_COLOR[:b] << 16) | (BLOT_COLOR[:g] << 8) | BLOT_COLOR[:r]
    Array.new(BLOT_SHAPES) do |number|
      name = :"blot_#{number}"
      picture = args.pixel_array(name)
      picture.w = BlotShape::SIZE
      picture.h = BlotShape::SIZE
      picture.pixels = BlotShape.new(random).opacities.map { |opacity| ((opacity * 255).to_i << 24) | color }
      name
    end
  end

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
    spreading = (@finished_sprites.size...blots.size).map { |index| blot_sprite(blots[index], index, ticks) }
    Geometry.find_all_intersect_rect(camera.view, @finished_sprites + spreading).map { |blot| camera.to_screen(blot) }
  end

  # The oldest blots come first, so they finish in their order
  def finish_blots(blots, ticks)
    while (blot = blots[@finished_sprites.size]) && ticks - blot[:tick] >= BLOT_TICKS
      @finished_sprites << blot_sprite(blot, @finished_sprites.size, ticks)
    end
  end

  # In the world
  def blot_sprite(blot, index, ticks)
    # From 0 to 1, starts fast and slows down
    spread = 1 - ((1 - [(ticks - blot[:tick]) / BLOT_TICKS, 1].min)**3)
    size = @unit_size * blot[:size]
    length, width, distance = BLOT_AT_FIRST.zip(BLOT_IN_THE_END).map { |a, b| (a + ((b - a) * spread)) * size }
    angle = blot[:angle] * Math::PI / 180
    {
      x: blot[:x] + (Math.cos(angle) * distance), y: blot[:y] + (Math.sin(angle) * distance),
      w: length, h: width, anchor_x: 0.5, anchor_y: 0.5, angle: blot[:angle],
      path: @blot_paths[index % BLOT_SHAPES], scale_quality_enum: 1
    }
  end
end
