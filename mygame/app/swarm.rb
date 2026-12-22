require 'app/spatial_index'

# A group of square units that move toward a shared target without overlapping.
#
# Units are hashes with their center in x/y. Each tick every unit works out
# the velocity it wants, toward the target plus away from neighbors that are
# closer than their personal space, and turns its velocity toward it. Then the
# units move one after another, each until it touches something, so they never
# run into each other; only units that already start out overlapping get pushed
# apart. Personal space gives way when there is no room for it. A unit stops when it
# reaches the target or comes within personal space of a unit that already
# stopped close enough to it, so the swarm settles into a clump instead of
# jostling forever.
class Swarm
  UNIT_SIZE = 16
  MAX_SPEED = 3.0
  ACCELERATION = 0.4
  SLOWDOWN_DISTANCE = 48
  # Gap between the edges of neighbors when they have room for it
  PERSONAL_SPACE = 8
  PREFERRED_DISTANCE = UNIT_SIZE + PERSONAL_SPACE
  # Center distance up to which units react to each other at all
  NEIGHBOR_REACH = PREFERRED_DISTANCE + 2
  # How fast a unit wants to move away from a neighbor it touches; it wants
  # less the more personal space is left, and nothing once all of it is.
  # Also the most it wants in total, however many neighbors crowd it.
  SEPARATION_SPEED = 1.5
  # Only units that start out overlapping need collision passes. They stop once
  # nothing overlaps; rows of units need many to pass a push along.
  MAX_COLLISION_PASSES = 40
  # Units touching edge to edge differ from UNIT_SIZE by float rounding
  OVERLAP_TOLERANCE = 0.01
  # Overlapping units get pushed this much further apart than touching, so the
  # tiny leftovers of passes pushing rows of pressed units back and forth stay
  # below OVERLAP_TOLERANCE
  SEPARATION_MARGIN = 0.1
  # How far from the target a unit may stop, relative to the clump's expected radius
  SETTLE_RADIUS_FACTOR = 0.8
  # Below this speed a unit next to a stopped one counts as blocked by it and
  # stops too, wherever it is, e.g. at the end of a clump stretched out in a narrow space
  BLOCKED_SPEED = 0.3
  # Units that stopped outside the settle radius keep creeping toward the
  # target at this speed where there is room, so the clump gathers around the
  # target instead of growing toward where units came from, e.g. into a gap
  CREEP_SPEED = 0.5
  # A stopped unit stays put until a neighbor takes more than this much of its
  # personal space, so small shifts do not ripple through a settled clump
  REST_SLACK = 2
  # After this many tries in a row, spawning places a unit without personal space
  MAX_SPAWN_MISSES = 200

  attr_reader :units, :target, :bounds, :walls

  # walls are rects ({ x:, y:, w:, h: }) that units cannot enter or push
  def initialize(units:, bounds:, walls: [])
    @units = units
    @bounds = bounds
    @walls = walls
    @target = nil
    @index = SpatialIndex.new(units, reach: NEIGHBOR_REACH)
  end

  # Scatters units around center, each with its personal space unless the
  # bounds are too full for that
  def self.spawn(count:, center:, bounds:, walls: [])
    units = []
    radius = 0.0
    misses = 0
    while units.size < count
      angle = rand * 2 * Math::PI
      distance = rand * radius
      unit = build_unit(x: center[:x] + (Math.cos(angle) * distance), y: center[:y] + (Math.sin(angle) * distance))
      too_full = misses > MAX_SPAWN_MISSES
      if in_the_open?(unit, bounds, walls) && (too_full || units.none? { |other| crowds?(unit, other) })
        units << unit
        misses = 0
      else
        radius += 1 if radius < bounds[:w] + bounds[:h]
        misses += 1
      end
    end
    new(units: units, bounds: bounds, walls: walls)
  end

  def self.in_the_open?(unit, bounds, walls)
    Geometry.inside_rect?(unit, bounds) && walls.none? { |wall| Geometry.intersect_rect?(unit, wall, 0) }
  end

  def self.crowds?(unit, other)
    (unit[:x] - other[:x]).abs < PREFERRED_DISTANCE && (unit[:y] - other[:y]).abs < PREFERRED_DISTANCE
  end

  def self.build_unit(x:, y:)
    { x: x, y: y, w: UNIT_SIZE, h: UNIT_SIZE, anchor_x: 0.5, anchor_y: 0.5, vx: 0.0, vy: 0.0, arrived: true }
  end

  def move_to(target)
    @target = target
    @units.each { |unit| unit[:arrived] = false }
  end

  def tick
    starts = @units.map { |unit| [unit[:x], unit[:y]] }
    # All before any moves, so every unit steers by where the others were
    @units.each do |unit|
      steer(unit)
    end
    move_units
    MAX_COLLISION_PASSES.times do
      break unless resolve_collisions
    end
    keep_actual_velocities(starts)
    @index.update
    update_arrivals
  end

  def all_arrived?
    @units.all? { |unit| unit[:arrived] }
  end

  def overlapping_pairs
    @units.combination(2).select { |a, b| overlap(a, b) }
  end

  def units_in_walls
    @units.select { |unit| @walls.any? { |wall| wall_overlap(unit, wall) } }
  end

  private

  # Turns the unit's velocity toward the one it wants, by at most ACCELERATION
  def steer(unit)
    wanted_x, wanted_y = wanted_velocity(unit)
    change_x, change_y = limit_length(wanted_x - unit[:vx], wanted_y - unit[:vy], ACCELERATION)
    unit[:vx] += change_x
    unit[:vy] += change_y
  end

  def wanted_velocity(unit)
    goal_x, goal_y = goal_velocity(unit)
    return [goal_x, goal_y] if ignores_personal_space?(unit)

    away_x, away_y = separation_velocity(unit)
    limit_length(goal_x + away_x, goal_y + away_y, MAX_SPEED)
  end

  # Stopped units do while they are not crowded. Moving ones do when they are
  # stuck: keeping their distance, they can hold each other back at a gap.
  def ignores_personal_space?(unit)
    unit[:arrived] ? !crowded?(unit) : blocked?(unit)
  end

  def crowded?(unit)
    closest_allowed = PREFERRED_DISTANCE - REST_SLACK
    @index.neighbors_of(unit).any? do |other|
      (other[:x] - unit[:x]).abs < closest_allowed && (other[:y] - unit[:y]).abs < closest_allowed
    end
  end

  # Toward the target: slowing down near it while moving, creeping when it
  # stopped outside the settle radius, and not at all when it stopped inside
  def goal_velocity(unit)
    return [0.0, 0.0] unless @target

    distance = distance_to_target(unit)
    speed = if !unit[:arrived]
              MAX_SPEED * (distance / SLOWDOWN_DISTANCE).clamp(0.2, 1.0)
            elsif distance > settle_radius && !way_blocked?(unit)
              CREEP_SPEED
            else
              0.0
            end
    return [0.0, 0.0] if speed.zero? || distance.zero?

    [(@target[:x] - unit[:x]) / distance * speed, (@target[:y] - unit[:y]) / distance * speed]
  end

  # Whether a neighbor on the target's side leaves no room to get closer
  def way_blocked?(unit)
    target_x = @target[:x] - unit[:x]
    target_y = @target[:y] - unit[:y]
    @index.neighbors_of(unit).any? do |other|
      dx = other[:x] - unit[:x]
      dy = other[:y] - unit[:y]
      dx.abs < PREFERRED_DISTANCE && dy.abs < PREFERRED_DISTANCE &&
        ((dx * target_x) + (dy * target_y)).positive?
    end
  end

  # Away from every neighbor closer than PREFERRED_DISTANCE, faster the less
  # personal space is left
  def separation_velocity(unit)
    away_x = 0.0
    away_y = 0.0
    @index.neighbors_of(unit).each do |other|
      dx = unit[:x] - other[:x]
      dy = unit[:y] - other[:y]
      missing = PREFERRED_DISTANCE - [dx.abs, dy.abs].max
      distance = Math.sqrt((dx * dx) + (dy * dy))
      next if missing <= 0 || distance.zero?

      speed = SEPARATION_SPEED * missing / PERSONAL_SPACE
      away_x += dx / distance * speed
      away_y += dy / distance * speed
    end
    limit_length(away_x, away_y, SEPARATION_SPEED)
  end

  def limit_length(x, y, max)
    length = Math.sqrt((x * x) + (y * y))
    return [x, y] if length <= max

    [x * max / length, y * max / length]
  end

  # Moves units one after another, each until it touches something. The ones
  # closest to the target go first and make room for the ones behind them.
  def move_units
    front_to_back = @target ? @units.sort_by { |unit| distance_to_target(unit) } : @units
    front_to_back.each do |unit|
      advance(unit, :x, unit[:vx])
      advance(unit, :y, unit[:vy])
    end
  end

  def advance(unit, axis, amount)
    before = unit[axis]
    shift_within_bounds(unit, axis, amount)
    across = axis == :x ? :y : :x
    @index.neighbors_of(unit).each do |other|
      next if (other[across] - unit[across]).abs >= UNIT_SIZE - OVERLAP_TOLERANCE

      unit[axis] = stop_at_edges(before, unit[axis], other[axis] - UNIT_SIZE, other[axis] + UNIT_SIZE)
    end
  end

  # A blocked unit loses its speed, which is also how it notices it is stuck.
  # Collisions never add speed: units pushed apart would fly off otherwise.
  def keep_actual_velocities(starts)
    @units.zip(starts).each do |unit, (start_x, start_y)|
      steered_speed = speed_of(unit)
      unit[:vx], unit[:vy] = limit_length(unit[:x] - start_x, unit[:y] - start_y, steered_speed)
    end
  end

  def speed_of(unit)
    Math.sqrt((unit[:vx] * unit[:vx]) + (unit[:vy] * unit[:vy]))
  end

  # Pushes each overlapping pair apart and units out of walls; returns whether
  # anything overlapped
  def resolve_collisions
    found_overlap = false
    @index.touching_pairs.each do |a, b|
      next unless overlap(a, b)

      separate(a, b)
      found_overlap = true
    end
    @walls.each do |wall|
      @index.touching(wall).each do |unit|
        axis, push = wall_overlap(unit, wall)
        next unless axis

        shift_within_bounds(unit, axis, push)
        found_overlap = true
      end
    end
    found_overlap
  end

  # Pushes apart along the axis where they overlap least, or along the other
  # axis when the bounds block that one
  def separate(a, b)
    axis, push = overlap(a, b)
    missing = push_apart(a, b, axis, push)
    return if missing.abs <= OVERLAP_TOLERANCE

    other_axis = axis == :x ? :y : :x
    push_apart(a, b, other_axis, push_along(a, b, other_axis))
  end

  # Moves a by -push/2 and b by +push/2 along axis; when the bounds stop one
  # of them, the other moves further. Returns the push the bounds prevented.
  def push_apart(a, b, axis, push)
    shift_a = shift_within_bounds(a, axis, -push / 2)
    shift_b = shift_within_bounds(b, axis, push + shift_a)
    shift_a += shift_within_bounds(a, axis, -(push - (shift_b - shift_a)))
    push - (shift_b - shift_a)
  end

  # Moves the unit along axis until the bounds or a wall it runs into stop it;
  # returns the distance it actually moved
  def shift_within_bounds(unit, axis, amount)
    before = unit[axis]
    unit[axis] = (before + amount).clamp(*bounds_range(axis))
    @walls.each do |wall|
      unit[axis] = stop_at_wall(unit, axis, before, wall)
    end
    unit[axis] - before
  end

  # Where along axis the unit ends up when moving there from before
  def stop_at_wall(unit, axis, before, wall)
    other_axis, size = axis == :x ? %i[y w] : %i[x h]
    half = UNIT_SIZE / 2
    overlap_across = [unit[other_axis] + half, wall[other_axis] + wall[other_axis == :x ? :w : :h]].min -
                     [unit[other_axis] - half, wall[other_axis]].max
    return unit[axis] if overlap_across <= OVERLAP_TOLERANCE

    stop_at_edges(before, unit[axis], wall[axis] - half, wall[axis] + wall[size] + half)
  end

  # Where a move from before to after ends when nothing may enter the space
  # between the edges; a unit already inside it can move freely, to get out
  def stop_at_edges(before, after, near_edge, far_edge)
    if before <= near_edge + OVERLAP_TOLERANCE && after > near_edge
      near_edge
    elsif before >= far_edge - OVERLAP_TOLERANCE && after < far_edge
      far_edge
    else
      after
    end
  end

  # Returns [axis, signed push for b] for overlapping units, nil otherwise
  def overlap(a, b)
    overlap_x = UNIT_SIZE - (b[:x] - a[:x]).abs
    overlap_y = UNIT_SIZE - (b[:y] - a[:y]).abs
    return nil if overlap_x <= OVERLAP_TOLERANCE || overlap_y <= OVERLAP_TOLERANCE

    axis = overlap_x < overlap_y ? :x : :y
    [axis, push_along(a, b, axis)]
  end

  # Returns [axis, signed push for the unit] when it overlaps the wall, nil
  # otherwise; the push leads out of the side the unit overlaps least
  def wall_overlap(unit, wall)
    half = UNIT_SIZE / 2
    overlap_x = [unit[:x] + half, wall[:x] + wall[:w]].min - [unit[:x] - half, wall[:x]].max
    overlap_y = [unit[:y] + half, wall[:y] + wall[:h]].min - [unit[:y] - half, wall[:y]].max
    return nil if overlap_x <= OVERLAP_TOLERANCE || overlap_y <= OVERLAP_TOLERANCE

    if overlap_x < overlap_y
      [:x, unit[:x] < wall[:x] + (wall[:w] / 2) ? -overlap_x : overlap_x]
    else
      [:y, unit[:y] < wall[:y] + (wall[:h] / 2) ? -overlap_y : overlap_y]
    end
  end

  # How far b has to move away from a along axis to stop overlapping on it,
  # with SEPARATION_MARGIN to spare, signed by direction; only meaningful when
  # they overlap on that axis
  def push_along(a, b, axis)
    delta = b[axis] - a[axis]
    amount = UNIT_SIZE + SEPARATION_MARGIN - delta.abs
    delta.negative? ? -amount : amount
  end

  # Lowest and highest center coordinate along axis that keeps a unit inside
  def bounds_range(axis)
    half = UNIT_SIZE / 2
    if axis == :x
      [@bounds[:x] + half, @bounds[:x] + @bounds[:w] - half]
    else
      [@bounds[:y] + half, @bounds[:y] + @bounds[:h] - half]
    end
  end

  def update_arrivals
    return unless @target

    @units.each do |unit|
      next if unit[:arrived]

      distance = distance_to_target(unit)
      unit[:arrived] = distance < UNIT_SIZE / 2 ||
                       ((distance < settle_radius || blocked?(unit)) && near_arrived_unit?(unit))
    end
  end

  # How far from the target units may stop next to a stopped unit
  def settle_radius
    PREFERRED_DISTANCE * Math.sqrt(@units.size) * SETTLE_RADIUS_FACTOR
  end

  def blocked?(unit)
    speed_of(unit) < BLOCKED_SPEED
  end

  def distance_to_target(unit)
    dx = @target[:x] - unit[:x]
    dy = @target[:y] - unit[:y]
    Math.sqrt((dx * dx) + (dy * dy))
  end

  def near_arrived_unit?(unit)
    reach = PREFERRED_DISTANCE + 1
    @index.neighbors_of(unit).any? do |other|
      other[:arrived] &&
        (other[:x] - unit[:x]).abs <= reach && (other[:y] - unit[:y]).abs <= reach
    end
  end
end
