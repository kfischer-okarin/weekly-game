# A group of square units that move toward a shared target without overlapping.
#
# Units are hashes with their center in x/y. Each tick they steer toward the
# target, move, drift away from neighbors that come closer than their personal
# space, and then get pushed apart wherever they overlap. Personal space gives
# way when there is no room for it; overlaps never do. A unit stops when it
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
  # Most a unit drifts per tick to regain its personal space: below MAX_SPEED,
  # so steering still squeezes units together when it has to
  SPREAD_SPEED = 1.0
  # Collision passes stop early once nothing overlaps; long chains of pressed
  # units need many passes to pass a push along
  MAX_COLLISION_PASSES = 40
  # Units touching edge to edge differ from UNIT_SIZE by float rounding
  OVERLAP_TOLERANCE = 0.01
  # How far from the target a unit may stop, relative to the clump's expected radius
  SETTLE_RADIUS_FACTOR = 0.8
  # Below this speed a unit next to a stopped one counts as blocked by it and
  # stops too, wherever it is, e.g. at the end of a clump stretched out in a narrow space
  BLOCKED_SPEED = 0.3
  # Units that stopped outside the settle radius keep creeping toward the
  # target at this speed where there is room, so the clump gathers around the
  # target instead of growing toward where units came from, e.g. into a gap
  CREEP_SPEED = 0.5

  attr_reader :units, :target, :bounds, :walls

  # walls are rects ({ x:, y:, w:, h: }) that units cannot enter or push
  def initialize(units:, bounds:, walls: [])
    @units = units
    @bounds = bounds
    @walls = walls
    @target = nil
  end

  def self.spawn(count:, center:, bounds:, walls: [])
    units = Array.new(count) do
      angle = rand * 2 * Math::PI
      distance = rand * UNIT_SIZE * Math.sqrt(count)
      build_unit(x: center[:x] + (Math.cos(angle) * distance), y: center[:y] + (Math.sin(angle) * distance))
    end
    new(units: units, bounds: bounds, walls: walls)
  end

  def self.build_unit(x:, y:)
    { x: x, y: y, vx: 0.0, vy: 0.0, arrived: true }
  end

  def move_to(target)
    @target = target
    @units.each { |unit| unit[:arrived] = false }
  end

  def tick
    starts = @units.map { |unit| [unit[:x], unit[:y]] }
    @units.each do |unit|
      steer(unit)
      move(unit)
    end
    keep_personal_space
    @units.each do |unit|
      keep_in_bounds(unit)
    end
    MAX_COLLISION_PASSES.times do
      break unless resolve_collisions
    end
    keep_actual_velocities(starts)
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

  def steer(unit)
    if !@target || (unit[:arrived] && distance_to_target(unit) <= settle_radius)
      unit[:vx] = 0.0
      unit[:vy] = 0.0
      return
    end
    return creep(unit) if unit[:arrived]

    dx = @target[:x] - unit[:x]
    dy = @target[:y] - unit[:y]
    distance = Math.sqrt((dx * dx) + (dy * dy))
    return if distance.zero?

    speed = MAX_SPEED * (distance / SLOWDOWN_DISTANCE).clamp(0.2, 1.0)
    steer_x = ((dx / distance) * speed) - unit[:vx]
    steer_y = ((dy / distance) * speed) - unit[:vy]
    steer_length = Math.sqrt((steer_x * steer_x) + (steer_y * steer_y))
    if steer_length > ACCELERATION
      steer_x = steer_x * ACCELERATION / steer_length
      steer_y = steer_y * ACCELERATION / steer_length
    end
    unit[:vx] += steer_x
    unit[:vy] += steer_y
  end

  def creep(unit)
    distance = distance_to_target(unit)
    unit[:vx] = (@target[:x] - unit[:x]) / distance * CREEP_SPEED
    unit[:vy] = (@target[:y] - unit[:y]) / distance * CREEP_SPEED
  end

  def move(unit)
    unit[:x] += unit[:vx]
    unit[:y] += unit[:vy]
  end

  # A blocked unit loses its speed instead of pressing into the crowd with
  # full force every tick, which collisions could not push back in time
  def keep_actual_velocities(starts)
    @units.zip(starts).each do |unit, (start_x, start_y)|
      unit[:vx] = unit[:x] - start_x
      unit[:vy] = unit[:y] - start_y
    end
  end

  # Moves units that are closer than PREFERRED_DISTANCE away from each other,
  # each by at most SPREAD_SPEED per tick
  def keep_personal_space
    drifts = Array.new(@units.size) { [0.0, 0.0] }
    @units.each_with_index do |a, i|
      ((i + 1)...@units.size).each do |j|
        drift_x, drift_y = spread_drift(a, @units[j])
        drifts[i][0] -= drift_x
        drifts[i][1] -= drift_y
        drifts[j][0] += drift_x
        drifts[j][1] += drift_y
      end
    end
    @units.zip(drifts).each do |unit, drift|
      apply_drift(unit, *drift)
    end
  end

  # How far b should move away from a (a moves the opposite way), splitting
  # the missing distance between them
  def spread_drift(a, b)
    dx = b[:x] - a[:x]
    dy = b[:y] - a[:y]
    missing = PREFERRED_DISTANCE - [dx.abs, dy.abs].max
    distance = Math.sqrt((dx * dx) + (dy * dy))
    return [0.0, 0.0] if missing <= 0 || distance.zero?

    scale = missing / 2 / distance
    [dx * scale, dy * scale]
  end

  def apply_drift(unit, drift_x, drift_y)
    length = Math.sqrt((drift_x * drift_x) + (drift_y * drift_y))
    return if length.zero?

    scale = [1.0, SPREAD_SPEED / length].min
    unit[:x] += drift_x * scale
    unit[:y] += drift_y * scale
  end

  # Pushes each overlapping pair apart and units out of walls; returns whether
  # anything overlapped
  def resolve_collisions
    found_overlap = false
    @units.each_with_index do |a, i|
      ((i + 1)...@units.size).each do |j|
        b = @units[j]
        next unless overlap(a, b)

        separate(a, b)
        found_overlap = true
      end
    end
    @units.each do |unit|
      @walls.each do |wall|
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

  # Where along axis the unit ends up when moving there from before: at the
  # wall's edge if it was outside the wall and the move crosses into it
  def stop_at_wall(unit, axis, before, wall)
    other_axis, size = axis == :x ? %i[y w] : %i[x h]
    half = UNIT_SIZE / 2
    overlap_across = [unit[other_axis] + half, wall[other_axis] + wall[other_axis == :x ? :w : :h]].min -
                     [unit[other_axis] - half, wall[other_axis]].max
    return unit[axis] if overlap_across <= OVERLAP_TOLERANCE

    near_edge = wall[axis] - half
    far_edge = wall[axis] + wall[size] + half
    if before <= near_edge + OVERLAP_TOLERANCE && unit[axis] > near_edge
      near_edge
    elsif before >= far_edge - OVERLAP_TOLERANCE && unit[axis] < far_edge
      far_edge
    else
      unit[axis]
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
  # signed by direction; only meaningful when they overlap on that axis
  def push_along(a, b, axis)
    delta = b[axis] - a[axis]
    amount = UNIT_SIZE - delta.abs
    delta.negative? ? -amount : amount
  end

  def keep_in_bounds(unit)
    unit[:x] = unit[:x].clamp(*bounds_range(:x))
    unit[:y] = unit[:y].clamp(*bounds_range(:y))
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
    Math.sqrt((unit[:vx] * unit[:vx]) + (unit[:vy] * unit[:vy])) < BLOCKED_SPEED
  end

  def distance_to_target(unit)
    dx = @target[:x] - unit[:x]
    dy = @target[:y] - unit[:y]
    Math.sqrt((dx * dx) + (dy * dy))
  end

  def near_arrived_unit?(unit)
    reach = PREFERRED_DISTANCE + 1
    @units.any? do |other|
      other[:arrived] && !other.equal?(unit) &&
        (other[:x] - unit[:x]).abs <= reach && (other[:y] - unit[:y]).abs <= reach
    end
  end
end
