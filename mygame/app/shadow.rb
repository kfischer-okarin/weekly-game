require 'app/min_heap'
require 'app/rect_grid'

# A shadow that spreads over the city from some places where it starts, and
# swallows everything in the end.
#
# Works on a grid of cells. The shadow moves on from cell to cell, quicker
# through streets than over buildings, and through some areas quicker than
# through others, so that its outline gets tongues and bays. A cell that it
# reaches does not get dark at once, but bit by bit.
class Shadow
  CELL_SIZE = 32
  # How fast it gets through cells on average, in pixels per tick. It advances
  # faster than that, because it takes the quickest way through.
  STREET_SPEED = 1.0
  BUILDING_SPEED = 0.45
  # The speed varies by up to this factor in both directions
  SPEED_VARIATION = 2.2
  # Over how many cells the speed changes, for big tongues and for small ones
  BIG_TONGUES = 14
  SMALL_TONGUES = 4
  # How many ticks a cell takes to get completely dark
  RISE_TICKS = 100
  # In how many ticks each cell that is getting dark gets updated once
  RISE_INTERVAL = 3
  # From this darkness on the shadow is deadly
  DEADLY_DARKNESS = 0.5

  NEIGHBORS = [
    [-1, 0, 1.0], [1, 0, 1.0], [0, -1, 1.0], [0, 1, 1.0],
    [-1, -1, 1.414], [1, -1, 1.414], [-1, 1, 1.414], [1, 1, 1.414]
  ].freeze

  attr_reader :columns, :rows

  # sources are the rects where the shadow comes from
  def initialize(bounds:, buildings:, sources:, seed:)
    @bounds = bounds
    @columns = (bounds[:w] / CELL_SIZE).ceil
    @rows = (bounds[:h] / CELL_SIZE).ceil
    @building_grid = RectGrid.new(buildings, reach: CELL_SIZE)
    random = Random.new(seed)
    @big_noise = Noise.new(@columns, @rows, BIG_TONGUES, random)
    @small_noise = Noise.new(@columns, @rows, SMALL_TONGUES, random)
    @ticks = 0
    # 0 is no shadow, 1 is completely dark
    @darkness = Array.new(@columns * @rows, 0.0)
    # The tick at which the shadow reached a cell, by the index of the cell
    @reached_at = {}
    # [tick, index] of the cells that the shadow reaches next
    @front = MinHeap.new
    @rising = []
    start_from(sources)
  end

  # Yields the index and darkness of each cell that got darker
  def tick(&block)
    @ticks += 1
    spread
    darken(&block)
  end

  def deadly_at?(x, y)
    darkness_at(x, y) >= DEADLY_DARKNESS
  end

  # Changes smoothly between the centers of the cells, just like it looks
  def darkness_at(x, y)
    column = ((x - @bounds[:x]) / CELL_SIZE) - 0.5
    row = ((y - @bounds[:y]) / CELL_SIZE) - 0.5
    left = column.floor
    bottom = row.floor
    right_share = column - left
    top_share = row - bottom
    (((darkness_of(left, bottom) * (1 - right_share)) + (darkness_of(left + 1, bottom) * right_share)) *
      (1 - top_share)) +
      (((darkness_of(left, bottom + 1) * (1 - right_share)) + (darkness_of(left + 1, bottom + 1) * right_share)) *
        top_share)
  end

  # The direction in degrees that leads away from the edge of the shadow at that
  # place, to where it is lighter. Nil where it is equally dark all around.
  def direction_away(x, y)
    away_x = darkness_at(x - CELL_SIZE, y) - darkness_at(x + CELL_SIZE, y)
    away_y = darkness_at(x, y - CELL_SIZE) - darkness_at(x, y + CELL_SIZE)
    return if away_x.zero? && away_y.zero?

    Math.atan2(away_y, away_x) * 180 / Math::PI
  end

  # Which share of the city it has reached
  def progress
    @reached_at.size / (@columns * @rows)
  end

  private

  def start_from(sources)
    sources.each do |source|
      columns = (column_of(source[:x])..column_of(source[:x] + source[:w])).to_a
      rows = (row_of(source[:y])..row_of(source[:y] + source[:h])).to_a
      rows.each do |row|
        columns.each { |column| @front.push([ticks_through(column, row), (row * @columns) + column]) }
      end
    end
  end

  def column_of(x)
    ((x - @bounds[:x]) / CELL_SIZE).floor.clamp(0, @columns - 1)
  end

  def row_of(y)
    ((y - @bounds[:y]) / CELL_SIZE).floor.clamp(0, @rows - 1)
  end

  def spread
    while @front.first && @front.first[0] <= @ticks
      reached_at, index = @front.pop
      next if @reached_at[index]

      @reached_at[index] = reached_at
      @rising << index
      go_on_from(index, reached_at)
    end
  end

  def go_on_from(index, reached_at)
    column = index % @columns
    row = index.idiv(@columns)
    NEIGHBORS.each do |column_step, row_step, length|
      next_column = column + column_step
      next_row = row + row_step
      next unless next_column.between?(0, @columns - 1) && next_row.between?(0, @rows - 1)

      next_index = (next_row * @columns) + next_column
      next if @reached_at[next_index]

      @front.push([reached_at + (length * ticks_through(next_column, next_row)), next_index])
    end
  end

  # How many ticks the shadow takes to get through the cell
  def ticks_through(column, row)
    x = @bounds[:x] + ((column + 0.5) * CELL_SIZE)
    y = @bounds[:y] + ((row + 0.5) * CELL_SIZE)
    center = { x: x, y: y, w: 0, h: 0 }
    inside = @building_grid.near(x, y).any? { |building| Geometry.inside_rect?(center, building) }
    # From -1 to 1
    noise = (@big_noise.at(column, row) * 0.65) + (@small_noise.at(column, row) * 0.35)
    CELL_SIZE / (inside ? BUILDING_SPEED : STREET_SPEED) * (SPEED_VARIATION**noise)
  end

  def darken
    turn = @ticks % RISE_INTERVAL
    finished = false
    @rising.each do |index|
      next unless index % RISE_INTERVAL == turn

      share = (@ticks - @reached_at[index]) / RISE_TICKS
      finished ||= share >= 1
      share = share.clamp(0.0, 1.0)
      # Starts and ends slowly
      darkness = share * share * (3 - (2 * share))
      @darkness[index] = darkness
      yield index, darkness
    end
    @rising.reject! { |index| @darkness[index] >= 1 } if finished
  end

  def darkness_of(column, row)
    @darkness[(row.clamp(0, @rows - 1) * @columns) + column.clamp(0, @columns - 1)]
  end

  # Random values from -1 to 1 that change smoothly from cell to cell
  class Noise
    # size is how many cells apart the random values are that it is made of
    def initialize(columns, rows, size, random)
      @size = size
      @width = (columns / size).ceil + 2
      @values = Array.new(@width * ((rows / size).ceil + 2)) { (random.rand * 2) - 1 }
    end

    def at(column, row)
      x = column / @size
      y = row / @size
      left = x.floor
      bottom = y.floor
      right_share = smooth(x - left)
      top_share = smooth(y - bottom)
      index = (bottom * @width) + left
      low = mix(@values[index], @values[index + 1], right_share)
      high = mix(@values[index + @width], @values[index + @width + 1], right_share)
      mix(low, high, top_share)
    end

    private

    def smooth(share)
      share * share * (3 - (2 * share))
    end

    def mix(first, second, share)
      first + ((second - first) * share)
    end
  end
end
