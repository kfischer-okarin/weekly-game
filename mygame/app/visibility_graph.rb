require 'app/min_heap'
require 'app/rect_grid'

# The shortest ways around walls for a circle of a certain size.
#
# A shortest way only ever turns at wall corners. So the graph's points sit just
# off the corners, linked wherever the circle fits through in a straight line.
#
# On big maps that would be far too many links. With a view_distance only points
# up to that far apart get linked, so ways can be a little longer than the
# shortest one. It has to be longer than the longest wall.
class VisibilityGraph
  # How much further from the corners than touching them the points are, and how
  # much of a wall a straight line may graze, so rounding never closes a gap
  # that the circle fits through exactly
  MARGIN = 1
  # Lines get checked in pieces of up to this length, each against the walls
  # near it
  LINE_PIECE = 200
  # With a view_distance, points up to this far apart always get linked when
  # they can, others only when a shortest way could turn at both of them
  ALWAYS_LINKED_DISTANCE = 250
  # Side length of the cells that share a list of visible points
  VIEW_CELL_SIZE = 64

  attr_reader :points, :links, :view_distance

  def initialize(bounds:, walls:, radius:, view_distance: nil)
    @bounds = grow(bounds, -radius)
    @view_distance = view_distance
    @blocked_areas = RectGrid.new(walls.map { |wall| grow(wall, radius - MARGIN) }, reach: LINE_PIECE / 2)
    @corners = walls.flat_map { |wall| corners(grow(wall, radius + MARGIN)) }.select { |corner| open?(corner) }
    @corners.each_with_index do |corner, index|
      corner[:index] = index
    end
    @corner_grid = RectGrid.new(@corners, reach: view_distance) if view_distance
    @points = @corners.map { |corner| corner.slice(:x, :y) }
    @links = links_between_points
    @visible_from_cells = {}
  end

  # The Routes for everyone who wants to get to the target. delays tells for
  # indexes of points how much longer the ways past them count, e.g. for jams,
  # and last_delays the same for going straight from there to the target.
  def routes_to(target, delays: {}, last_delays: {})
    Routes.new(self, target, delays, last_delays)
  end

  # Indexes of the points up to that far away on both axes, the point itself
  # included
  def points_close_to(index, distance)
    point = @points[index]
    corners = @corner_grid ? @corner_grid.near(point[:x], point[:y]) : @corners
    corners = corners.select { |corner| (corner[:x] - point[:x]).abs <= distance }
    corners = corners.select { |corner| (corner[:y] - point[:y]).abs <= distance }
    corners.map { |corner| corner[:index] }
  end

  # Whether a circle can move from one point to the other in a straight line
  def clear_line?(start, goal)
    dx = goal[:x] - start[:x]
    dy = goal[:y] - start[:y]
    pieces = [([dx.abs, dy.abs].max / LINE_PIECE).ceil, 1].max
    pieces.times do |piece|
      share = (piece + 0.5) / pieces
      areas = @blocked_areas.near(start[:x] + (dx * share), start[:y] + (dy * share))
      return false if areas.any? { |area| crosses?(start, goal, area) }
    end
    true
  end

  # The blocked areas have square corners, which a circle can cut a bit. Lines
  # from inside an area are never clear, so this moves the position out of it.
  def nearest_clear_spot(position)
    @blocked_areas.near(position[:x], position[:y]).each do |area|
      position = move_out(position, area) if crosses?(position, position, area)
    end
    position
  end

  # Indexes of the points that are probably visible from there. With a
  # view_distance these are the ones visible from the middle of a small cell
  # around the position, which are worked out only once.
  def visible_points(position)
    return @points.each_index.to_a unless @view_distance

    column = (position[:x] / VIEW_CELL_SIZE).floor
    row = (position[:y] / VIEW_CELL_SIZE).floor
    @visible_from_cells[(column * 100_000) + row] ||= points_in_view(
      nearest_clear_spot({ x: (column + 0.5) * VIEW_CELL_SIZE, y: (row + 0.5) * VIEW_CELL_SIZE })
    )
  end

  # Indexes of all points in view_distance with a clear line from there
  def points_in_view(position)
    position = nearest_clear_spot(position)
    candidates = @view_distance ? @corner_grid.near(position[:x], position[:y]) : @corners
    candidates.select { |corner| in_view?(position, corner) && clear_line?(position, corner) }
              .map { |corner| corner[:index] }
  end

  def in_view?(start, goal)
    @view_distance.nil? ||
      ((goal[:x] - start[:x]).abs <= @view_distance && (goal[:y] - start[:y]).abs <= @view_distance)
  end

  private

  def move_out(position, area)
    x = position[:x]
    y = position[:y]
    right = area[:x] + area[:w]
    top = area[:y] + area[:h]
    [
      [x - area[:x], { x: area[:x], y: y }], [right - x, { x: right, y: y }],
      [y - area[:y], { x: x, y: area[:y] }], [top - y, { x: x, y: top }]
    ].min_by(&:first).last
  end

  def grow(rect, amount)
    { x: rect[:x] - amount, y: rect[:y] - amount, w: rect[:w] + (amount * 2), h: rect[:h] + (amount * 2) }
  end

  # Tiny rects, for RectGrid. The away values tell on which side of the wall
  # the corner is: 1 for right or top, -1 for left or bottom.
  def corners(rect)
    right = rect[:x] + rect[:w]
    top = rect[:y] + rect[:h]
    [
      { x: rect[:x], y: rect[:y], w: 1, h: 1, away_x: -1, away_y: -1 },
      { x: right, y: rect[:y], w: 1, h: 1, away_x: 1, away_y: -1 },
      { x: rect[:x], y: top, w: 1, h: 1, away_x: -1, away_y: 1 },
      { x: right, y: top, w: 1, h: 1, away_x: 1, away_y: 1 }
    ]
  end

  def open?(point)
    point[:x].between?(@bounds[:x], @bounds[:x] + @bounds[:w]) &&
      point[:y].between?(@bounds[:y], @bounds[:y] + @bounds[:h]) &&
      clear_line?(point, point)
  end

  # For each point a list of [index of the other point, distance]
  def links_between_points
    links = @points.map { [] }
    @corners.each do |corner|
      index = corner[:index]
      others = @view_distance ? @corner_grid.near(corner[:x], corner[:y]) : @corners
      others.each do |other|
        other_index = other[:index]
        next if other_index <= index || !worth_linking?(corner, other) || !clear_line?(corner, other)

        distance = Geometry.distance(@points[index], @points[other_index])
        links[index] << [other_index, distance]
        links[other_index] << [index, distance]
      end
    end
    links
  end

  def worth_linking?(corner, other)
    return true unless @view_distance

    dx = other[:x] - corner[:x]
    dy = other[:y] - corner[:y]
    return false if dx.abs > @view_distance || dy.abs > @view_distance

    (dx.abs <= ALWAYS_LINKED_DISTANCE && dy.abs <= ALWAYS_LINKED_DISTANCE) ||
      (turning_point?(corner, dx, dy) && turning_point?(other, dx, dy))
  end

  # Whether a way in that direction could turn around the corner's wall there,
  # which means the line passes by the wall instead of leading away from it
  def turning_point?(corner, way_x, way_y)
    way_x * corner[:away_x] * way_y * corner[:away_y] <= 0
  end

  # Whether the line goes through the inside of the area
  def crosses?(start, goal, area)
    start_x = start[:x]
    start_y = start[:y]
    goal_x = goal[:x]
    goal_y = goal[:y]
    left = area[:x]
    bottom = area[:y]
    right = left + area[:w]
    top = bottom + area[:h]
    return false if (start_x <= left && goal_x <= left) || (start_x >= right && goal_x >= right) ||
                    (start_y <= bottom && goal_y <= bottom) || (start_y >= top && goal_y >= top)

    # Otherwise it misses the area only if all corners are on the same side of it
    dx = goal_x - start_x
    dy = goal_y - start_y
    return true if dx.zero? || dy.zero?

    sides = [
      (dx * (bottom - start_y)) - (dy * (left - start_x)), (dx * (bottom - start_y)) - (dy * (right - start_x)),
      (dx * (top - start_y)) - (dy * (left - start_x)), (dx * (top - start_y)) - (dy * (right - start_x))
    ]
    sides.min.negative? && sides.max.positive?
  end

  # The shortest ways from everywhere to one target.
  #
  # Works its way outward from the target only as far as someone asks for, with
  # Dijkstra's algorithm.
  class Routes
    def initialize(graph, target, delays, last_delays)
      @graph = graph
      @delays = delays
      # Otherwise there would be no way to a target that touches a wall's corner
      target = graph.nearest_clear_spot(target)
      @direct = { x: target[:x], y: target[:y], distance: 0, cost: 0 }
      # Waypoints by the index of their point, for all points reached so far
      @waypoints = {}
      # [cost, index, next waypoint, distance] of the points to go on with
      @frontier = MinHeap.new
      graph.points_in_view(@direct).each do |index|
        add_to_frontier(index, Geometry.distance(graph.points[index], @direct), @direct, last_delays[index] || 0)
      end
    end

    # Works ahead, so that questions about positions with ways up to that cost
    # are answered quickly. Does nothing once it got there.
    def reach_points(count, up_to:)
      count.times do
        return if reached?(up_to)

        reach_next_point
      end
    end

    # Whether all ways up to that cost are found
    def reached?(cost)
      @frontier.first.nil? || @frontier.first[0] > cost
    end

    # Where to go in a straight line from the position: the target itself or the
    # next corner. nil if there is no way to the target. Tells the :distance that
    # is left from there, its :cost, which is the distance with all delays, the
    # :next waypoint after it, and for corners the :index of the point.
    def next_waypoint(position)
      position = @graph.nearest_clear_spot(position)
      return @direct if clear_way?(position, @direct)

      best_waypoint(position, @graph.visible_points(position)) ||
        (@graph.view_distance && best_waypoint(position, @graph.points_in_view(position)))
    end

    # Like next_waypoint, but only for ways past corners with a :cost up to the
    # limit. Quick after reach_points got that far.
    def cheap_waypoint(position, limit)
      position = @graph.nearest_clear_spot(position)
      best_waypoint(position, @graph.visible_points(position), limit)
    end

    # Like next_waypoint, but quick for someone who already has a waypoint: goes
    # on to the ones after it once they are in sight
    def following_waypoint(position, waypoint)
      position = @graph.nearest_clear_spot(position)
      upcoming = waypoint
      upcoming = upcoming[:next] while upcoming[:next] && clear_way?(position, upcoming[:next])
      return upcoming if !upcoming.equal?(waypoint) || clear_way?(position, waypoint)

      next_waypoint(position)
    end

    private

    def clear_way?(position, waypoint)
      @graph.in_view?(position, waypoint) && @graph.clear_line?(position, waypoint)
    end

    # The one of the points with a clear line that has the shortest way
    def best_waypoint(position, indexes, limit = Float::INFINITY)
      distances = {}
      indexes.each do |index|
        distance = Geometry.distance(position, @graph.points[index])
        # At a corner already, the next one is what matters
        distances[index] = distance if distance >= MARGIN
      end
      until distances.empty?
        index = closest_to_target(distances, limit)
        return nil unless index
        return @waypoints[index] if @graph.clear_line?(position, @waypoints[index])

        distances.delete(index)
      end
    end

    # Which of the points has the shortest way to the target, given how far each
    # is away. Does not search for ways that cost more than the limit.
    def closest_to_target(distances, limit)
      cost_by = ->(index) { distances[index] + @waypoints[index][:cost] }
      best = distances.keys.select { |index| @waypoints[index] }.min_by(&cost_by)
      # All points not reached yet cost at least as much as the cheapest open one
      while @frontier.first && @frontier.first[0] <= limit && (best.nil? || @frontier.first[0] < cost_by.call(best))
        index = reach_next_point
        next unless index && distances[index]

        best = index if best.nil? || cost_by.call(index) < cost_by.call(best)
      end
      best
    end

    # Returns its index, nil if it was reached on a better way before
    def reach_next_point
      cost, index, next_waypoint, distance = @frontier.pop
      return nil if @waypoints[index]

      point = @graph.points[index]
      waypoint = {
        x: point[:x], y: point[:y], index: index, distance: distance, cost: cost, next: next_waypoint
      }
      @waypoints[index] = waypoint
      @graph.links[index].each do |other_index, length|
        add_to_frontier(other_index, length, waypoint) unless @waypoints[other_index]
      end
      index
    end

    def add_to_frontier(index, length, next_waypoint, delay = 0)
      cost = next_waypoint[:cost] + length + delay + (@delays[index] || 0)
      @frontier.push([cost, index, next_waypoint, next_waypoint[:distance] + length])
    end
  end
end
