require 'app/visibility_graph'

# The area things move in: its outer bounds and the walls inside it, all rects
# ({ x:, y:, w:, h: }). Everything that moves in it is a circle. Works out the
# ways around the walls by itself.
class GameMap
  # Getting out of one wall can lead into another one
  MAX_PUSHES = 10

  attr_reader :bounds, :walls

  def initialize(bounds:, walls: [])
    @bounds = bounds
    @walls = walls
    @graphs = {}
  end

  # The shortest ways to the target for circles of that size, see
  # VisibilityGraph::Routes
  def routes_to(target, radius)
    @graphs[radius] ||= VisibilityGraph.new(bounds: @bounds, walls: @walls, radius: radius)
    @graphs[radius].routes_to(target)
  end

  # Spots in a grid with that spacing where a circle has room
  def open_spots(spacing, radius)
    columns = (@bounds[:w] / spacing).ceil
    rows = (@bounds[:h] / spacing).ceil
    # Centered in the bounds, so that even narrow ones have spots
    left = @bounds[:x] + ((@bounds[:w] - ((columns - 1) * spacing)) / 2)
    bottom = @bounds[:y] + ((@bounds[:h] - ((rows - 1) * spacing)) / 2)
    spots = Array.new(columns * rows) do |index|
      { x: left + ((index % columns) * spacing), y: bottom + (index.idiv(columns) * spacing) }
    end
    spots.select { |spot| room_for?(spot[:x], spot[:y], radius) }
  end

  # Whether a circle there is inside the bounds and touches no wall
  def room_for?(x, y, radius)
    limits_at(x, y, radius, 0).empty?
  end

  # The closest place to x, y where a circle does not overlap walls or bounds
  def nearest_open_spot(x, y, radius)
    MAX_PUSHES.times do
      limit = limits_at(x, y, radius, 0).min_by { |_, _, room| room }
      break unless limit && limit[2].negative?

      away_x, away_y, room = limit
      x -= away_x * room
      y -= away_y * room
    end
    { x: x, y: y }
  end

  # What limits a circle's movement within reach: a list of
  # [away_x, away_y, room], where away is the direction straight away from the
  # wall or bound (length 1) and room how far the circle can move toward it.
  # Negative room means that they overlap by that much.
  def limits_at(x, y, radius, reach)
    limits = bounds_limits(x, y, radius)
    @walls.each do |wall|
      limits << wall_limit(x, y, radius, wall)
    end
    limits.select { |_, _, room| room <= reach }
  end

  private

  def bounds_limits(x, y, radius)
    [
      [1, 0, x - radius - @bounds[:x]],
      [-1, 0, @bounds[:x] + @bounds[:w] - radius - x],
      [0, 1, y - radius - @bounds[:y]],
      [0, -1, @bounds[:y] + @bounds[:h] - radius - y]
    ]
  end

  def wall_limit(x, y, radius, wall)
    dx = x - x.clamp(wall[:x], wall[:x] + wall[:w])
    dy = y - y.clamp(wall[:y], wall[:y] + wall[:h])
    distance = Math.sqrt((dx * dx) + (dy * dy))
    return limit_inside_wall(x, y, radius, wall) if distance.zero?

    [dx / distance, dy / distance, distance - radius]
  end

  # With its center inside the wall, a circle gets out through the closest side
  def limit_inside_wall(x, y, radius, wall)
    away_x, away_y, depth = [
      [-1, 0, x - wall[:x]],
      [1, 0, wall[:x] + wall[:w] - x],
      [0, -1, y - wall[:y]],
      [0, 1, wall[:y] + wall[:h] - y]
    ].min_by { |side| side[2] }
    [away_x, away_y, -depth - radius]
  end
end
