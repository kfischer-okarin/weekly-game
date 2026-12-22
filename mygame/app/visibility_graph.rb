# The shortest ways around walls for a circle of a certain size.
#
# A shortest way only ever turns at wall corners. So the graph's points sit just
# off the corners, linked wherever the circle fits through in a straight line.
class VisibilityGraph
  # How much further from the corners than touching them the points are, and how
  # much of a wall a straight line may graze, so rounding never closes a gap
  # that the circle fits through exactly
  MARGIN = 1

  attr_reader :points, :links

  def initialize(bounds:, walls:, radius:)
    @bounds = grow(bounds, -radius)
    @blocked_areas = walls.map { |wall| grow(wall, radius - MARGIN) }
    @points = walls.flat_map { |wall| corners(grow(wall, radius + MARGIN)) }.select { |point| open?(point) }
    @links = links_between_points
  end

  # The Routes for everyone who wants to get to the target
  def routes_to(target)
    Routes.new(self, target, distances_to(target))
  end

  # Whether a circle can move from one point to the other in a straight line
  def clear_line?(start, goal)
    @blocked_areas.none? { |area| crosses?(start, goal, area) }
  end

  # The blocked areas have square corners, which a circle can cut a bit. Lines
  # from inside an area are never clear, so this moves the position out of it.
  def nearest_clear_spot(position)
    @blocked_areas.each do |area|
      position = move_out(position, area) if crosses?(position, position, area)
    end
    position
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

  def corners(rect)
    right = rect[:x] + rect[:w]
    top = rect[:y] + rect[:h]
    [
      { x: rect[:x], y: rect[:y] }, { x: right, y: rect[:y] },
      { x: rect[:x], y: top }, { x: right, y: top }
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
    @points.each_with_index do |point, index|
      @points.each_with_index do |other, other_index|
        next if other_index <= index || !clear_line?(point, other)

        distance = Geometry.distance(point, other)
        links[index] << [other_index, distance]
        links[other_index] << [index, distance]
      end
    end
    links
  end

  # The length of the shortest way from each point to the target, nil where
  # there is none (Dijkstra's algorithm)
  def distances_to(target)
    distances = @points.map { |point| Geometry.distance(point, target) if clear_line?(point, target) }
    open = @points.each_index.to_a
    loop do
      closest = open.select { |index| distances[index] }.min_by { |index| distances[index] }
      return distances unless closest

      open.delete(closest)
      @links[closest].each do |index, length|
        distance = distances[closest] + length
        distances[index] = distance if distances[index].nil? || distance < distances[index]
      end
    end
  end

  # Whether the line goes through the inside of the area: cuts it down to the
  # part that is within the area's x range, then within its y range
  def crosses?(start, goal, area)
    from_x, to_x = share_within(start[:x], goal[:x], area[:x], area[:x] + area[:w])
    return false unless from_x

    from_y, to_y = share_within(start[:y], goal[:y], area[:y], area[:y] + area[:h])
    return false unless from_y

    [from_x, from_y, 0].max < [to_x, to_y, 1].min
  end

  # Between which shares of the way from start to goal (0 is start, 1 is goal)
  # a coordinate is between low and high, nil if it never is
  def share_within(start, goal, low, high)
    if start == goal
      return start > low && start < high ? [-Float::INFINITY, Float::INFINITY] : nil
    end

    [(low - start) / (goal - start).to_f, (high - start) / (goal - start).to_f].sort
  end

  # The shortest ways from everywhere to one target
  class Routes
    def initialize(graph, target, distances)
      @graph = graph
      @direct = { x: target[:x], y: target[:y], distance: 0 }
      # The graph's points with how far the way from there to the target is
      reachable = graph.points.zip(distances).select { |_, distance| distance }
      @waypoints = reachable.map { |point, distance| point.merge(distance: distance) }
    end

    # Where to go in a straight line from the position: the target itself or the
    # next corner, with the :distance that is left from there. nil if there is
    # no way to the target.
    def next_waypoint(position)
      position = @graph.nearest_clear_spot(position)
      return @direct if @graph.clear_line?(position, @direct)

      best = nil
      best_length = nil
      @waypoints.each do |waypoint|
        distance = Geometry.distance(position, waypoint)
        length = distance + waypoint[:distance]
        # At a corner already, the next one is what matters
        next if distance < MARGIN || (best && length >= best_length)
        next unless @graph.clear_line?(position, waypoint)

        best = waypoint
        best_length = length
      end
      best
    end
  end
end
