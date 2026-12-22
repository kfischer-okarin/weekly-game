require 'app/real_world'

# Lets units look where they are going: they walk around others before they bump
# into them, and slow down when they cannot.
#
# This follows two rules that describe how people walk (Moussaïd, Helbing and
# Theraulaz 2011): they take the direction that gets them closest to where they
# want to go, given what is in the way there. And they walk only so fast that
# they could still stop before the first thing in the way.
class LookAhead
  # How far units look. The paper leaves it open; further takes more time.
  HORIZON = RealWorld.meters(2.5)
  # Units keep at least this many ticks to the first thing in their way: half a
  # second for people (Moussaïd et al. 2011)
  STOPPING_TIME = RealWorld.seconds(0.5)
  # They never get slower than this, or nobody would dare to go first where many
  # want to get through
  MIN_SPEED = 0.6
  # The directions to choose from, in degrees from the direct way
  ANGLES = [15, -15, 35, -35, 60, -60].freeze
  TURNS = ANGLES.map { |angle| [Math.cos(angle * Math::PI / 180), Math.sin(angle * Math::PI / 180)] }.freeze
  # With this many units right next to it, a unit is in a crowd. There is no use
  # in looking for a way around then, only for how fast it can go.
  CROWD_NEIGHBORS = 3
  # How far to the side has to be room to go there
  SIDE_ROOM = 24

  def initialize(index:, map:, unit_size:)
    @index = index
    @map = map
    @unit_size = unit_size
  end

  # Where the unit should walk to get into the direction way_x, way_y (length 1).
  # Returns the turn from there as [cos, sin], and the speed it can walk at.
  def look(unit, way_x, way_y)
    crowded = @index.neighbors_of(unit).size >= CROWD_NEIGHBORS
    others = crowded ? @index.neighbors_of(unit) : @index.within(unit, HORIZON)
    free = free_distance(unit, way_x, way_y, others)
    turn = [1.0, 0.0]
    turn, free = best_turn(unit, way_x, way_y, others, free) if free < HORIZON && !crowded
    [turn, (free / STOPPING_TIME).clamp(MIN_SPEED, unit[:speed])]
  end

  private

  def best_turn(unit, way_x, way_y, others, free_straight)
    best = [1.0, 0.0]
    best_free = free_straight
    best_left = distance_left(free_straight, 1.0)
    TURNS.each do |cos, sin|
      x = (way_x * cos) - (way_y * sin)
      y = (way_x * sin) + (way_y * cos)
      next unless @map.room_for?(unit[:x] + (x * SIDE_ROOM), unit[:y] + (y * SIDE_ROOM), @unit_size / 2)

      free = free_distance(unit, x, y, others)
      left = distance_left(free, cos)
      next if left >= best_left

      best = [cos, sin]
      best_free = free
      best_left = left
    end
    [best, best_free]
  end

  # How far it still is to the horizon on the direct way, after going as far as
  # possible in a direction (Moussaïd et al. 2011, squared)
  def distance_left(free, cos)
    (HORIZON**2) + (free**2) - (2 * HORIZON * free * cos)
  end

  # How far the unit can walk at its speed in that direction until it touches
  # another one, if the others keep walking like now
  def free_distance(unit, way_x, way_y, others)
    speed = unit[:speed]
    velocity_x = way_x * speed
    velocity_y = way_y * speed
    first = HORIZON / speed
    others.each do |other|
      time = time_until_touching(unit, other, velocity_x - other[:vx], velocity_y - other[:vy])
      first = time if time < first
    end
    first * speed
  end

  # velocity is how the unit moves relative to the other one
  def time_until_touching(unit, other, velocity_x, velocity_y)
    dx = other[:x] - unit[:x]
    dy = other[:y] - unit[:y]
    approach = (dx * velocity_x) + (dy * velocity_y)
    return Float::INFINITY if approach <= 0

    gap = (dx * dx) + (dy * dy) - (@unit_size * @unit_size)
    return 0 if gap <= 0

    speed = (velocity_x * velocity_x) + (velocity_y * velocity_y)
    root = (approach * approach) - (speed * gap)
    root.negative? ? Float::INFINITY : (approach - Math.sqrt(root)) / speed
  end
end
