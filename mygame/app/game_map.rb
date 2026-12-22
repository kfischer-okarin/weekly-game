require 'app/rect_grid'
require 'app/visibility_graph'

# The area things move in: its outer bounds and the walls inside it, all rects
# ({ x:, y:, w:, h: }). Everything that moves in it is a circle. Works out the
# ways around the walls by itself.
class GameMap
  # Getting out of one wall can lead into another one
  MAX_PUSHES = 10

  # Walls up to this far away from a circle's center are quick to find
  WALL_REACH = 64

  attr_reader :bounds, :walls

  # Big maps need a view_distance, see VisibilityGraph
  def initialize(bounds:, walls: [], view_distance: nil)
    @bounds = bounds
    @walls = walls
    @view_distance = view_distance
    @wall_grid = RectGrid.new(walls, reach: WALL_REACH)
    @graphs = {}
  end

  # The shortest ways to the target for circles of that size, see
  # VisibilityGraph::Routes
  def routes_to(target, radius)
    graph_for(radius).routes_to(target)
  end

  # The VisibilityGraph for circles of that size. The first time it takes a
  # while on big maps.
  def graph_for(radius)
    @graphs[radius] ||= VisibilityGraph.new(
      bounds: @bounds, walls: @walls, radius: radius, view_distance: @view_distance
    )
  end

  # Spots in a grid with that spacing where a circle has room, all of them or
  # only those up to a distance from the center on both axes
  def open_spots(spacing, radius, center: nil, distance: nil)
    columns = coordinates(@bounds[:x], @bounds[:w], spacing)
    rows = coordinates(@bounds[:y], @bounds[:h], spacing)
    if center
      columns = columns.select { |x| (x - center[:x]).abs <= distance }
      rows = rows.select { |y| (y - center[:y]).abs <= distance }
    end
    spots = rows.flat_map { |y| columns.map { |x| { x: x, y: y } } }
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
    walls = radius + reach <= WALL_REACH ? @wall_grid.near(x, y) : @walls
    walls.each do |wall|
      limits << wall_limit(x, y, radius, wall)
    end
    limits.select { |_, _, room| room <= reach }
  end

  private

  # Evenly spaced and centered, so that even narrow bounds have some
  def coordinates(start, length, spacing)
    count = (length / spacing).ceil
    first = start + ((length - ((count - 1) * spacing)) / 2)
    Array.new(count) { |index| first + (index * spacing) }
  end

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
