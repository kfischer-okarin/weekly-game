# Generates a city: big and small roads with blocks of buildings between them.
#
# Cuts the area in two with a road again and again until the pieces are small
# enough for a block. The first cuts are the big roads. Blocks hold one big
# building or get cut into lots for small ones, with alleys between them.
#
# The same seed always gives the same city.
class CityGenerator
  BIG_ROAD_WIDTH = 176
  SMALL_ROAD_WIDTH = 80
  ALLEY_WIDTH = 40
  # Areas with a longer side than this get cut by a big road
  BIG_ROAD_AREA_SIZE = 2400
  MAX_BLOCK_SIZE = 720
  SIDEWALK_WIDTH = 24
  BIG_BUILDING_SHARE = 0.35
  # A block for small buildings gets cut until its lots are not longer than this
  MAX_LOT_SIZE = 260
  EMPTY_LOT_SHARE = 0.08
  # Cuts are at least this share of the length away from the ends
  MIN_CUT_SHARE = 0.36

  # No building is longer than this
  MAX_BUILDING_SIZE = MAX_BLOCK_SIZE - (SIDEWALK_WIDTH * 2)

  def initialize(width:, height:, seed:)
    @bounds = { x: 0, y: 0, w: width, h: height }
    @random = Random.new(seed)
  end

  # Returns a Hash with the :bounds and lists of :roads, :blocks and
  # :buildings, all rects. Roads and buildings have a :size, :big or :small.
  def generate
    @roads = []
    @blocks = []
    @buildings = []
    cut_into_blocks(shrink(@bounds, SMALL_ROAD_WIDTH))
    @blocks.each do |block|
      build_on(shrink(block, SIDEWALK_WIDTH))
    end
    { bounds: @bounds, roads: @roads, blocks: @blocks, buildings: @buildings }
  end

  private

  def shrink(rect, amount)
    { x: rect[:x] + amount, y: rect[:y] + amount, w: rect[:w] - (amount * 2), h: rect[:h] - (amount * 2) }
  end

  def cut_into_blocks(area)
    length = [area[:w], area[:h]].max
    if length <= MAX_BLOCK_SIZE
      @blocks << area
      return
    end

    size = length > BIG_ROAD_AREA_SIZE ? :big : :small
    parts, road = cut(area, size == :big ? BIG_ROAD_WIDTH : SMALL_ROAD_WIDTH)
    @roads << road.merge(size: size)
    parts.each { |part| cut_into_blocks(part) }
  end

  def build_on(area)
    if @random.rand < BIG_BUILDING_SHARE
      @buildings << area.merge(size: :big)
    else
      build_small_ones_on(area)
    end
  end

  def build_small_ones_on(area)
    if [area[:w], area[:h]].max <= MAX_LOT_SIZE
      @buildings << area.merge(size: :small) if @random.rand >= EMPTY_LOT_SHARE
      return
    end

    parts, = cut(area, ALLEY_WIDTH)
    parts.each { |part| build_small_ones_on(part) }
  end

  # Cuts the area across its longer side. Returns the two parts and the gap
  # between them.
  def cut(area, gap)
    axis, size = area[:w] >= area[:h] ? %i[x w] : %i[y h]
    room = area[size] - gap
    first = (room * (MIN_CUT_SHARE + (@random.rand * (1 - (MIN_CUT_SHARE * 2))))).round
    [
      [
        area.merge(size => first),
        area.merge(axis => area[axis] + first + gap, size => room - first)
      ],
      area.merge(axis => area[axis] + first, size => gap)
    ]
  end
end
