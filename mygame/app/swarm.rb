require 'app/jam_avoider'
require 'app/look_ahead'
require 'app/spatial_index'

# A group of round units that move toward a shared target without overlapping.
#
# Units are hashes with their center in x/y. Each tick every unit works out
# the velocity it wants, toward the next waypoint on its way to the target (the
# map knows the ways around its walls) plus away from neighbors that are
# closer than their personal space, and turns its velocity toward it. Then the
# units move one after another, each until it touches something, so they never
# run into each other; only units that already start out overlapping get pushed
# apart. Personal space gives way when there is no room for it. A unit stops when
# it reaches the target, or when it is next to a stopped unit and has not gotten
# any closer for a while. So stopping spreads outward from the target, but every
# unit first gets as close as it can.
class Swarm
  # Diameter: units are circles
  UNIT_SIZE = 16
  UNIT_RADIUS = UNIT_SIZE.idiv(2)
  NORMAL_SPEED = 3.0
  # Standard deviation of the speeds that units want to walk at, as a share of
  # NORMAL_SPEED: 0.26 m/s at an average of 1.34 (Kemloh Wagoum et al. 2011)
  SPEED_VARIATION = 0.26 / 1.34
  # No unit walks slower or faster than this. NEIGHBOR_REACH depends on the
  # maximum: two units must not get from out of reach to touching in one tick.
  MIN_SPEED = 1.8
  MAX_SPEED = 4.2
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
  # How often a movement gets redirected along what it runs into
  MAX_SLIDES = 4
  # Leftovers of redirecting a movement that are too small to matter
  ROUNDING_ERROR = 1e-6
  # How far from the target a unit may stop, relative to how far the swarm would
  # reach with all its personal space. Less, because stopped units stand closer
  # together, and a clump that spreads too far plugs the gap units come from.
  SETTLE_RADIUS_FACTOR = 0.8
  # A unit next to a stopped one stops too when it got no closer to the target
  # for this many ticks. Further out it takes longer, because the crowd in front
  # may still move up.
  PATIENCE = 15
  OUTER_PATIENCE = 60
  # It takes a unit this many ticks up to three times as many to notice that one
  # next to it has stopped
  MIN_REACTION_TICKS = 8
  # With this many stopped units around it, a unit is inside the crowd and stops.
  # At the edge of the crowd there are up to three.
  SURROUNDING_UNITS = 4
  # A unit is inside the crowd, too, when it passed stopped ones on both sides:
  # up to this far away, and this much further from the target than the unit
  PASSING_REACH = 60
  PASSED_DISTANCE = 12
  # A unit that gets no closer slows down over this many ticks, to this share of
  # its speed
  CALM_DOWN_TICKS = 40
  MIN_EAGERNESS = 0.4
  # By how much a unit has to get closer for it to count
  PROGRESS = 2
  # Side length of the squares that the space around the target is measured in
  SPOT_SIZE = 40
  # How many of them get measured per tick
  SPOTS_AT_ONCE = 15
  # How many units per tick look around in case a new target comes
  UNITS_PREPARING_AT_ONCE = 5
  # In how many ticks each unit looks for its way once
  WAYPOINT_INTERVAL = 10
  # Below this speed a moving unit counts as stuck
  BLOCKED_SPEED = 0.3
  # Up to this gap between their edges units count as touching when they are stuck
  TOUCHING_SLACK = 1
  # A unit gives way for this many ticks up to twice as many
  MIN_GIVE_WAY_TICKS = 10
  # Units that stopped outside the settle radius keep creeping toward the
  # target at this speed where there is room, so the clump gathers around the
  # target instead of growing toward where units came from, e.g. into a gap
  CREEP_SPEED = 0.5
  # A stopped unit stays put until a neighbor takes more than this much of its
  # personal space, so small shifts do not ripple through a settled clump
  REST_SLACK = 2
  # A stopped unit rests after it moved less than this for that many ticks
  REST_TOLERANCE = 0.5
  REST_DELAY = 30
  # In how many ticks each unit looks ahead once, and up to how far from where the
  # swarm is going to stop
  LOOK_INTERVAL = 8
  LOOK_AHEAD_MARGIN = 80
  # After this many tries in a row, spawning places a unit without personal space
  MAX_SPAWN_MISSES = 200

  attr_reader :units, :target, :map
  # Whether units take another way when theirs is jammed
  attr_accessor :avoids_jams
  # Whether units walk around others before they bump into them, see LookAhead
  attr_accessor :looks_ahead

  # Units that start in a wall or outside the map's bounds get moved out
  def initialize(units:, map:)
    @avoids_jams = true
    @looks_ahead = true
    @units = units
    @map = map
    @target = nil
    @ticks = 0
    @units.each do |unit|
      unit.merge!(map.nearest_open_spot(unit[:x], unit[:y], UNIT_RADIUS))
    end
    @index = SpatialIndex.new(units, reach: NEIGHBOR_REACH)
    @look_ahead = LookAhead.new(index: @index, map: map, unit_size: UNIT_SIZE)
  end

  # Scatters units around center, each with its personal space unless the
  # map is too full for that
  def self.spawn(count:, center:, map:)
    units = []
    radius = 0.0
    misses = 0
    while units.size < count
      angle = rand * 2 * Math::PI
      distance = rand * radius
      unit = build_unit(
        x: center[:x] + (Math.cos(angle) * distance), y: center[:y] + (Math.sin(angle) * distance), speed: random_speed
      )
      too_full = misses > MAX_SPAWN_MISSES
      if map.room_for?(unit[:x], unit[:y], UNIT_RADIUS) && (too_full || units.none? { |other| crowds?(unit, other) })
        units << unit
        misses = 0
      else
        radius += 1 if radius < map.bounds[:w] + map.bounds[:h]
        misses += 1
      end
    end
    new(units: units, map: map)
  end

  def self.crowds?(unit, other)
    ((unit[:x] - other[:x])**2) + ((unit[:y] - other[:y])**2) < PREFERRED_DISTANCE**2
  end

  # Normally distributed around NORMAL_SPEED
  def self.random_speed
    # Box-Muller transform
    deviation = Math.sqrt(-2 * Math.log(1 - rand)) * Math.cos(2 * Math::PI * rand)
    (NORMAL_SPEED * (1 + (SPEED_VARIATION * deviation))).clamp(MIN_SPEED, MAX_SPEED)
  end

  # speed is how fast the unit walks when nothing is in its way
  def self.build_unit(x:, y:, speed: NORMAL_SPEED)
    {
      x: x, y: y, w: UNIT_SIZE, h: UNIT_SIZE, anchor_x: 0.5, anchor_y: 0.5, speed: speed,
      vx: 0.0, vy: 0.0, arrived: true, resting: false, giving_way: 0
    }
  end

  # Leads the swarm to the target, or as close as units can get to it when it
  # is in a wall
  def move_to(target)
    @target = @map.nearest_open_spot(target[:x], target[:y], UNIT_RADIUS)
    @routes = @map.routes_to(@target, UNIT_RADIUS)
    start_measuring_space
    @units.each do |unit|
      unit[:waypoint] = nil
      update_waypoint(unit)
      unit.merge!(
        arrived: false, resting: false, giving_way: 0, waiting: 0, closest: distance_to_target(unit),
        arrived_at: 0, reaction_ticks: MIN_REACTION_TICKS + rand(MIN_REACTION_TICKS * 2),
        turn: [1.0, 0.0], safe_speed: unit[:speed]
      )
    end
    @jam_avoider = JamAvoider.new(
      units: @units, graph: @map.graph_for(UNIT_RADIUS), target: @target, index: @index,
      ignored_distance: PREFERRED_DISTANCE * Math.sqrt(@units.size) / 2, normal_speed: NORMAL_SPEED
    )
  end

  # Takes units out of the swarm. The ones around them get to know, because they
  # may have more room now.
  def remove(units)
    return if units.empty?

    units.each do |unit|
      unit[:removed] = true
      @index.neighbors_of(unit).each do |other|
        wake(other)
      end
    end
    # The same list, because others use it, too
    @units.replace(@units.reject { |unit| unit[:removed] })
    @index.items_changed
    @jam_avoider&.forget_removed
  end

  # Where units are held up on their way, see JamAvoider
  def jams
    @avoids_jams && @jam_avoider ? @jam_avoider.jams : []
  end

  def tick
    @ticks += 1
    prepare_for_new_target
    measure_more_space(SPOTS_AT_ONCE) if @target
    # Resting units cost nothing, so a crowd that stands still is free
    awake = @units.reject { |unit| unit[:resting] }
    return if awake.empty?

    move_all(awake)
    return unless @target

    @jam_avoider.tick { |unit, waypoint| take_other_way(unit, waypoint) } if avoids_jams
    update_waypoints(awake)
    update_arrivals(awake)
  end

  def all_arrived?
    @units.all? { |unit| unit[:arrived] }
  end

  def overlapping_pairs
    @units.combination(2).select { |a, b| overlap?(a, b) }
  end

  def units_in_walls
    @units.reject { |unit| @map.room_for?(unit[:x], unit[:y], UNIT_RADIUS - OVERLAP_TOLERANCE) }
  end

  private

  # The other way is longer, so what counts as getting closer starts over
  def take_other_way(unit, waypoint)
    unit[:waypoint] = waypoint
    unit.merge!(giving_way: 0, waiting: 0, closest: distance_to_target(unit))
  end

  def move_all(units)
    starts = units.map { |unit| [unit[:x], unit[:y]] }
    # Each of these for all units before the next one, so that every unit
    # reacts to the same situation, whatever its place in the list
    update_giving_way(units)
    steer_units(units)
    move_units(units)
    push_overlapping_apart
    keep_actual_velocities(units, starts)
    @index.update
    units.each { |unit| update_rest(unit) }
  end

  # Stopped units that stay in the same place for a while go to rest. When a
  # unit does move, it wakes the ones around it, because they may have to react.
  # Settled crowds never stop moving by tiny amounts, which do not count.
  def update_rest(unit)
    if unit[:rest_spot] && distance_between(unit, unit[:rest_spot]) < REST_TOLERANCE
      unit[:still_ticks] += 1
      return unless unit[:arrived] && unit[:still_ticks] >= REST_DELAY

      unit.merge!(resting: true, vx: 0.0, vy: 0.0)
    else
      unit[:rest_spot] = { x: unit[:x], y: unit[:y] }
      unit[:still_ticks] = 0
      @index.neighbors_of(unit).each { |other| wake(other) }
    end
  end

  def wake(unit)
    return unless unit[:resting]

    unit[:resting] = false
    unit[:still_ticks] = 0
  end

  # Turns each unit's velocity toward the one it wants, by at most ACCELERATION
  def steer_units(units)
    units.each do |unit|
      wanted_x, wanted_y = wanted_velocity(unit)
      change_x, change_y = limit_length(wanted_x - unit[:vx], wanted_y - unit[:vy], ACCELERATION)
      unit[:vx] += change_x
      unit[:vy] += change_y
    end
  end

  def wanted_velocity(unit)
    return separation_velocity(unit, units_in_front(unit)) if unit[:giving_way].positive?

    goal_x, goal_y = goal_velocity(unit)
    return [goal_x, goal_y] if ignores_personal_space?(unit)

    away_x, away_y = separation_velocity(unit, @index.neighbors_of(unit))
    limit_length(goal_x + away_x, goal_y + away_y, unit[:speed])
  end

  # When units are stuck against each other, the one closer to the target goes
  # first and the other one steps back for a moment. Otherwise units side by
  # side in front of a gap wedge each other in for good.
  def update_giving_way(units)
    units.each do |unit|
      if unit[:giving_way].positive?
        unit[:giving_way] -= 1
      elsif !unit[:arrived] && blocked?(unit) && stuck_behind_another?(unit)
        # Random, so that neighbors do not all press forward again at once
        unit[:giving_way] = MIN_GIVE_WAY_TICKS + rand(MIN_GIVE_WAY_TICKS)
      end
    end
  end

  def stuck_behind_another?(unit)
    units_in_front(unit).any? do |other|
      !other[:arrived] && blocked?(other) && distance_between(unit, other) < UNIT_SIZE + TOUCHING_SLACK
    end
  end

  def units_in_front(unit)
    distance = distance_to_target(unit)
    @index.neighbors_of(unit).select { |other| distance_to_target(other) < distance }
  end

  # Stopped units do while they are not crowded. Moving ones do when they are
  # stuck: keeping their distance, they can hold each other back at a gap.
  def ignores_personal_space?(unit)
    unit[:arrived] ? !crowded?(unit) : blocked?(unit) && !near_arrived_unit?(unit)
  end

  def crowded?(unit)
    @index.neighbors_of(unit).any? { |other| distance_between(unit, other) < PREFERRED_DISTANCE - REST_SLACK }
  end

  # Toward the target: slowing down near it while moving, creeping when it
  # stopped outside the settle radius, and not at all when it stopped inside
  def goal_velocity(unit)
    return [0.0, 0.0] unless @target

    distance = distance_to_target(unit)
    speed = if !unit[:arrived]
              unit[:speed] * (distance / SLOWDOWN_DISTANCE).clamp(0.2, 1.0) * eagerness(unit)
            elsif distance > @settle_radius && !way_blocked?(unit)
              CREEP_SPEED
            else
              0.0
            end
    return [0.0, 0.0] if speed.zero? || distance.zero?

    direction_x, direction_y = direction_between(unit, unit[:waypoint])
    return [direction_x * speed, direction_y * speed] unless looks_ahead_now?(unit, distance)

    if ((@ticks + unit[:spatial_id]) % LOOK_INTERVAL).zero?
      unit[:turn], unit[:safe_speed] = @look_ahead.look(unit, direction_x, direction_y)
    end
    cos, sin = unit[:turn]
    speed = [speed, unit[:safe_speed]].min
    [((direction_x * cos) - (direction_y * sin)) * speed, ((direction_x * sin) + (direction_y * cos)) * speed]
  end

  # Not where the swarm stops: units have to get close to each other there
  def looks_ahead_now?(unit, distance)
    @looks_ahead && !unit[:arrived] && distance > @settle_radius + LOOK_AHEAD_MARGIN
  end

  # Which share of its speed a unit uses: less the longer it gets no closer, so
  # a crowd that cannot move up calms down instead of pushing on
  def eagerness(unit)
    1.0 - ((1.0 - MIN_EAGERNESS) * [unit[:waiting] / CALM_DOWN_TICKS, 1.0].min)
  end

  # Whether a neighbor in the direction the unit has to go leaves no room there
  def way_blocked?(unit)
    target_x = unit[:waypoint][:x] - unit[:x]
    target_y = unit[:waypoint][:y] - unit[:y]
    @index.neighbors_of(unit).any? do |other|
      distance_between(unit, other) < PREFERRED_DISTANCE &&
        (((other[:x] - unit[:x]) * target_x) + ((other[:y] - unit[:y]) * target_y)).positive?
    end
  end

  # Away from each of the others that is closer than PREFERRED_DISTANCE, faster
  # the less personal space is left
  def separation_velocity(unit, others)
    away_x = 0.0
    away_y = 0.0
    others.each do |other|
      dx = unit[:x] - other[:x]
      dy = unit[:y] - other[:y]
      distance = Math.sqrt((dx * dx) + (dy * dy))
      missing = PREFERRED_DISTANCE - distance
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
  def move_units(units)
    front_to_back = @target ? units.sort_by { |unit| distance_to_target(unit) } : units
    front_to_back.each { |unit| advance(unit) }
  end

  def advance(unit)
    reach = speed_of(unit)
    return if reach.zero?

    limits = limits_by_map(unit, reach)
    @index.neighbors_of(unit).each do |other|
      limit = limit_by_unit(unit, other)
      limits << limit if limit[2] <= reach
    end
    move_x, move_y = limit_movement(unit[:vx], unit[:vy], limits)
    unit[:x] += move_x
    unit[:y] += move_y
  end

  def limits_by_map(unit, reach)
    @map.limits_at(unit[:x], unit[:y], UNIT_RADIUS, reach)
  end

  # In the form of GameMap#limits_at
  def limit_by_unit(unit, other)
    away_x, away_y, distance = direction_between(other, unit)
    [away_x, away_y, distance - UNIT_SIZE]
  end

  # What is left of a movement when it may not go further toward anything than
  # there is room. The rest of it stays, so units slide along what they touch.
  def limit_movement(move_x, move_y, limits)
    MAX_SLIDES.times do
      free = true
      limits.each do |away_x, away_y, room|
        excess = -((move_x * away_x) + (move_y * away_y)) - [room, 0].max
        next if excess <= ROUNDING_ERROR

        move_x += away_x * excess
        move_y += away_y * excess
        free = false
      end
      return [move_x, move_y] if free
    end
    shorten_movement(move_x, move_y, limits)
  end

  # For a unit wedged between things, where sliding along one runs into another
  def shorten_movement(move_x, move_y, limits)
    share = 1.0
    limits.each do |away_x, away_y, room|
      toward = -((move_x * away_x) + (move_y * away_y))
      room = [room, 0].max
      share = [share, room / toward].min if toward > room + ROUNDING_ERROR
    end
    [move_x * share, move_y * share]
  end

  # A blocked unit loses its speed, which is also how it notices it is stuck.
  # Collisions never add speed: units pushed apart would fly off otherwise.
  def keep_actual_velocities(units, starts)
    units.zip(starts).each do |unit, (start_x, start_y)|
      steered_speed = speed_of(unit)
      unit[:vx], unit[:vy] = limit_length(unit[:x] - start_x, unit[:y] - start_y, steered_speed)
    end
  end

  def speed_of(unit)
    Math.sqrt((unit[:vx] * unit[:vx]) + (unit[:vy] * unit[:vy]))
  end

  # Only needed for units that start out overlapping
  def push_overlapping_apart
    MAX_COLLISION_PASSES.times do
      overlapping = @index.touching_pairs.select { |a, b| overlap?(a, b) }
      return if overlapping.empty?

      overlapping.each do |a, b|
        separate(a, b)
        wake(a)
        wake(b)
      end
    end
  end

  # Moves both units by half of what is missing; when a wall stops one of them,
  # the other moves further
  def separate(a, b)
    away_x, away_y, distance = direction_between(a, b)
    missing = UNIT_SIZE + SEPARATION_MARGIN - distance
    missing -= push(b, away_x, away_y, missing / 2)
    missing -= push(a, -away_x, -away_y, missing)
    push(b, away_x, away_y, missing)
  end

  # Pushes the unit until a wall stops it; returns how far it got
  def push(unit, direction_x, direction_y, distance)
    limits = limits_by_map(unit, distance)
    move_x, move_y = limit_movement(direction_x * distance, direction_y * distance, limits)
    unit[:x] += move_x
    unit[:y] += move_y
    (move_x * direction_x) + (move_y * direction_y)
  end

  def overlap?(a, b)
    distance_between(a, b) < UNIT_SIZE - OVERLAP_TOLERANCE
  end

  # A new target needs the ways of all units at once. Seeing what is around them
  # takes most of the time for that, so they do it beforehand, in turns.
  def prepare_for_new_target
    return if @units.empty?

    graph = @map.graph_for(UNIT_RADIUS)
    UNITS_PREPARING_AT_ONCE.times do |offset|
      graph.visible_points(@units[((@ticks * UNITS_PREPARING_AT_ONCE) + offset) % @units.size])
    end
  end

  # Looking for the way takes too long to do it for every unit in every tick, so
  # they take turns. Close to a corner it matters to turn in time, though.
  def update_waypoints(units)
    units.each do |unit|
      waypoint = unit[:waypoint]
      close_to_corner = waypoint[:distance].positive? && distance_between(unit, waypoint) < UNIT_SIZE
      update_waypoint(unit) if close_to_corner || ((@ticks + unit[:spatial_id]) % WAYPOINT_INTERVAL).zero?
    end
  end

  # Without a way to the target the unit goes straight toward it as far as it can
  def update_waypoint(unit)
    known = unit[:waypoint] unless unit[:unreachable]
    waypoint = known ? @routes.following_waypoint(unit, known) : @routes.next_waypoint(unit)
    unit[:unreachable] = waypoint.nil?
    unit[:waypoint] = waypoint || @target.merge(distance: 0)
  end

  def update_arrivals(units)
    units.each do |unit|
      next if unit[:arrived]

      distance = distance_to_target(unit)
      update_waiting(unit, distance)
      patience = distance < @settle_radius ? PATIENCE : OUTER_PATIENCE
      unit[:arrived] = distance < UNIT_SIZE / 2 ||
                       (unit[:waiting] > patience && notices_stopped_unit?(unit)) ||
                       inside_stopped_crowd?(unit) ||
                       (unit[:unreachable] && blocked?(unit))
      unit[:arrived_at] = @ticks if unit[:arrived]
    end
  end

  # Units need a moment until they notice that one next to them has stopped.
  # Without that, a whole queue would stop at once with the first of them.
  def notices_stopped_unit?(unit)
    noticed_until = @ticks - unit[:reaction_ticks]
    @index.neighbors_of(unit).any? do |other|
      other[:arrived] && other[:arrived_at] <= noticed_until &&
        distance_between(unit, other) <= PREFERRED_DISTANCE + 1
    end
  end

  # Stopped units step aside when they get crowded, so without this a unit could
  # push its way through all of them, getting closer all the time
  def inside_stopped_crowd?(unit)
    stopped_neighbors = @index.neighbors_of(unit).count { |other| other[:arrived] }
    stopped_neighbors >= SURROUNDING_UNITS || (stopped_neighbors.positive? && passed_on_both_sides?(unit))
  end

  # Whether the unit has passed stopped ones to its left and to its right. That
  # also finds units in the middle of a group that pushes into the crowd, which
  # have more moving than stopped ones around them.
  def passed_on_both_sides?(unit)
    passed_from = distance_to_target(unit) + PASSED_DISTANCE
    way_x, way_y = direction_between(unit, unit[:waypoint])
    stopped = @index.within(unit, PASSING_REACH).select { |other| other[:arrived] }
    passed = stopped.select { |other| distance_to_target(other) > passed_from }
    # How far each of them is to the left of the unit's way, negative for right
    sides = passed.map { |other| (way_x * (other[:y] - unit[:y])) - (way_y * (other[:x] - unit[:x])) }
    sides.any? { |side| side > UNIT_RADIUS } && sides.any? { |side| side < -UNIT_RADIUS }
  end

  # Counts for how many ticks the unit has not gotten closer to the target.
  # Units stuck in the back count too, so once they notice that the ones in front
  # of them stopped, they stop as well instead of pushing on.
  def update_waiting(unit, distance)
    if distance < unit[:closest] - PROGRESS
      unit[:closest] = distance
      unit[:waiting] = 0
    else
      unit[:waiting] += 1
    end
  end

  # How far from the target units may stop next to a stopped unit: as far as
  # the swarm reaches when it fills the open space around the target. The way
  # there counts, so the other side of a wall is further away than it looks.
  #
  # Finding the ways from many spots takes a while, so this only starts it and
  # measure_more_space goes on in the following ticks.
  def start_measuring_space
    area = @units.size * (PREFERRED_DISTANCE**2)
    @needed_spots = (area / (SPOT_SIZE**2)).ceil
    # About half of the area can be walls
    spots = @map.open_spots(SPOT_SIZE, UNIT_RADIUS, center: @target, distance: Math.sqrt(area) + SPOT_SIZE)
    @unmeasured_spots = spots.sort_by { |spot| distance_between(spot, @target) }
    @spot_distances = []
    @settle_radius = 0
    measure_more_space(SPOTS_AT_ONCE * 4)
  end

  def measure_more_space(count)
    return if @unmeasured_spots.empty?

    @unmeasured_spots.slice!(0, count).each do |spot|
      spot[:waypoint] = @routes.next_waypoint(spot)
      @spot_distances << distance_to_target(spot) if spot[:waypoint]
    end
    @spot_distances.sort!
    furthest = @spot_distances[@needed_spots] || @spot_distances.last || 0
    @settle_radius = furthest * SETTLE_RADIUS_FACTOR

    # All others are further away than what is needed even in a straight line
    enough = @spot_distances.size > @needed_spots
    @unmeasured_spots.clear if enough && distance_between(@unmeasured_spots.first || @target, @target) >= furthest
  end

  def blocked?(unit)
    speed_of(unit) < BLOCKED_SPEED
  end

  def near_arrived_unit?(unit)
    @index.neighbors_of(unit).any? do |other|
      other[:arrived] && distance_between(unit, other) <= PREFERRED_DISTANCE + 1
    end
  end

  # The length of the way there, around walls
  def distance_to_target(unit)
    distance_between(unit, unit[:waypoint]) + unit[:waypoint][:distance]
  end

  def distance_between(start, goal)
    dx = goal[:x] - start[:x]
    dy = goal[:y] - start[:y]
    Math.sqrt((dx * dx) + (dy * dy))
  end

  # Returns [x, y, distance], with x, y as the direction (length 1)
  def direction_between(start, goal)
    distance = distance_between(start, goal)
    # In the same spot any direction is as good as another
    return [1.0, 0.0, 0.0] if distance.zero?

    [(goal[:x] - start[:x]) / distance, (goal[:y] - start[:y]) / distance, distance]
  end
end
