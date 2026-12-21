# A group of square units that move toward a shared target without overlapping.
#
# Units are hashes with their center in x/y. Each tick they steer toward the
# target, move, and then get pushed apart wherever they overlap. A unit stops
# when it reaches the target or bumps into a unit that already stopped close
# enough to it, so the swarm settles into a clump instead of jostling forever.
class Swarm
  UNIT_SIZE = 16
  MAX_SPEED = 3.0
  ACCELERATION = 0.4
  SLOWDOWN_DISTANCE = 48
  COLLISION_PASSES = 4
  # Units touching edge to edge differ from UNIT_SIZE by float rounding
  OVERLAP_TOLERANCE = 0.01
  # How far from the target a unit may stop, relative to the clump's expected radius
  SETTLE_RADIUS_FACTOR = 0.8

  attr_reader :units, :target, :bounds

  def initialize(units:, bounds:)
    @units = units
    @bounds = bounds
    @target = nil
  end

  def self.spawn(count:, center:, bounds:)
    units = Array.new(count) do
      angle = rand * 2 * Math::PI
      distance = rand * UNIT_SIZE * Math.sqrt(count)
      build_unit(x: center[:x] + (Math.cos(angle) * distance), y: center[:y] + (Math.sin(angle) * distance))
    end
    new(units: units, bounds: bounds)
  end

  def self.build_unit(x:, y:)
    { x: x, y: y, vx: 0.0, vy: 0.0, arrived: true }
  end

  def move_to(target)
    @target = target
    @units.each { |unit| unit[:arrived] = false }
  end

  def tick
    @units.each do |unit|
      steer(unit)
      move(unit)
    end
    COLLISION_PASSES.times do
      resolve_collisions
    end
    @units.each do |unit|
      keep_in_bounds(unit)
    end
    update_arrivals
  end

  def all_arrived?
    @units.all? { |unit| unit[:arrived] }
  end

  def overlapping_pairs
    @units.combination(2).select { |a, b| overlap(a, b) }
  end

  private

  def steer(unit)
    if unit[:arrived] || !@target
      unit[:vx] = 0.0
      unit[:vy] = 0.0
      return
    end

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

  def move(unit)
    unit[:x] += unit[:vx]
    unit[:y] += unit[:vy]
  end

  # Pushes each overlapping pair apart along the axis where they overlap least
  def resolve_collisions
    @units.each_with_index do |a, i|
      ((i + 1)...@units.size).each do |j|
        b = @units[j]
        amount = overlap(a, b)
        next unless amount

        axis, push = amount
        half = push / 2
        a[axis] -= half
        b[axis] += half
      end
    end
  end

  # Returns [axis, signed push for b] for overlapping units, nil otherwise
  def overlap(a, b)
    dx = b[:x] - a[:x]
    dy = b[:y] - a[:y]
    overlap_x = UNIT_SIZE - dx.abs
    overlap_y = UNIT_SIZE - dy.abs
    return nil if overlap_x <= OVERLAP_TOLERANCE || overlap_y <= OVERLAP_TOLERANCE

    if overlap_x < overlap_y
      [:x, dx.negative? ? -overlap_x : overlap_x]
    else
      [:y, dy.negative? ? -overlap_y : overlap_y]
    end
  end

  def keep_in_bounds(unit)
    half = UNIT_SIZE / 2
    unit[:x] = unit[:x].clamp(@bounds[:x] + half, @bounds[:x] + @bounds[:w] - half)
    unit[:y] = unit[:y].clamp(@bounds[:y] + half, @bounds[:y] + @bounds[:h] - half)
  end

  def update_arrivals
    return unless @target

    settle_radius = UNIT_SIZE * Math.sqrt(@units.size) * SETTLE_RADIUS_FACTOR
    @units.each do |unit|
      next if unit[:arrived]

      distance = distance_to_target(unit)
      unit[:arrived] = distance < UNIT_SIZE / 2 ||
                       (distance < settle_radius && touches_arrived_unit?(unit))
    end
  end

  def distance_to_target(unit)
    dx = @target[:x] - unit[:x]
    dy = @target[:y] - unit[:y]
    Math.sqrt((dx * dx) + (dy * dy))
  end

  def touches_arrived_unit?(unit)
    reach = UNIT_SIZE + 1
    @units.any? do |other|
      other[:arrived] && !other.equal?(unit) &&
        (other[:x] - unit[:x]).abs <= reach && (other[:y] - unit[:y]).abs <= reach
    end
  end
end
