# Finds other ways for units whose way to the target is jammed.
#
# Works in rounds of one to two seconds. First it looks where units are held up
# and searches the ways to the target again, with these places counting as
# longer. Then the units compare that to their own way, in turns, so that the
# work is spread over many ticks and not everyone reacts at the same moment.
class JamAvoider
  # Up to how many ticks pass between two rounds
  ROUND_PAUSE = 20
  # How many of the graph's points the search reaches per tick
  POINTS_PER_TICK = 50
  # In how many ticks all units get to compare their ways
  COMPARE_TURNS = 30
  # Every how many ticks to check who is held up, and how much a check counts
  # against the ones before
  CHECK_INTERVAL = 5
  CHECK_WEIGHT = 0.2
  # Slower than this counts as held up
  SLOW_SPEED = 1.0
  # Each unit that has to go first is worth this much longer a way: in a narrow
  # street units leave in pairs, one length of personal space after the other
  DELAY_PER_UNIT = 12
  # Fewer units ahead than this are no jam
  MIN_JAM_SIZE = 8
  # Corners up to this far apart are on both sides of the same narrow street
  SAME_STREET_DISTANCE = 64
  # Another way has to be this much shorter, or everyone would run back and forth
  WORTHWHILE_SHARE = 0.8
  # With more neighbors than this a unit is in the middle and cannot get out
  MAX_NEIGHBORS = 4

  # ignored_distance is how close to the target jams do not matter, because the
  # units want to stop there
  def initialize(units:, graph:, target:, index:, ignored_distance:)
    @units = units
    @graph = graph
    @target = target
    @index = index
    @ignored_distance = ignored_distance
    @ticks = 0
    @units_ahead = {}
    @routes = nil
    @units.each { |unit| unit[:held_up] = 0.0 }
  end

  # Where the jams are: the graph's points with how many units are held up there
  def jams
    @units_ahead.map { |index, distances| @graph.points[index].merge(units: distances.size) }
  end

  # Yields each unit that should take another way, with its new waypoint
  def tick(&block)
    check_who_is_held_up if (@ticks % CHECK_INTERVAL).zero?
    @ticks += 1

    if @routes.nil?
      start_round if (@ticks % ROUND_PAUSE).zero?
    elsif !@routes.reached?(@longest_way * WORTHWHILE_SHARE)
      @routes.reach_points(POINTS_PER_TICK, up_to: @longest_way * WORTHWHILE_SHARE)
    else
      compare_ways(@compare_turn, &block)
      @compare_turn += 1
      @routes = nil if @compare_turn == COMPARE_TURNS
    end
  end

  private

  def check_who_is_held_up
    @units.each do |unit|
      slow = !unit[:arrived] && (unit[:vx]**2) + (unit[:vy]**2) < SLOW_SPEED**2
      unit[:held_up] += ((slow ? 1.0 : 0.0) - unit[:held_up]) * CHECK_WEIGHT
    end
  end

  def start_round
    find_jams
    return if @units_ahead.empty?

    @compare_turn = 0

    delays = @units_ahead.transform_values { |distances| distances.size * DELAY_PER_UNIT }
    @routes = @graph.routes_to(@target, delays: delays)
    @longest_way = @units.reject { |unit| unit[:arrived] }.map { |unit| cost_of_way(unit) }.max || 0
  end

  # For the points of the graph where units are held up: how far from the point
  # each of them is
  def find_jams
    @units_ahead = {}
    @units.each do |unit|
      waypoint = unit[:waypoint]
      next if unit[:arrived] || unit[:held_up] < 0.5 || waypoint[:index].nil? || waypoint[:distance] < @ignored_distance

      @graph.points_close_to(waypoint[:index], SAME_STREET_DISTANCE).each do |index|
        (@units_ahead[index] ||= []) << Geometry.distance(unit, @graph.points[index])
      end
    end
    @units_ahead.reject! { |_, distances| distances.size < MIN_JAM_SIZE }
  end

  def compare_ways(turn)
    unit_index = turn
    while unit_index < @units.size
      unit = @units[unit_index]
      waypoint = better_waypoint(unit)
      yield unit, waypoint if waypoint
      unit_index += COMPARE_TURNS
    end
  end

  # The start of another way that is worth it, if there is one
  def better_waypoint(unit)
    return if unit[:arrived] || unit[:unreachable] || @index.neighbors_of(unit).size > MAX_NEIGHBORS

    cost = cost_of_way(unit)
    return if cost < @ignored_distance

    worthwhile_cost = cost * WORTHWHILE_SHARE
    other = @routes.cheap_waypoint(unit, worthwhile_cost)
    return if other.nil? || other[:index] == unit[:waypoint][:index]

    other if Geometry.distance(unit, other) + other[:cost] < worthwhile_cost
  end

  # The length of the unit's way plus what the jams on it are worth. In the jam
  # that it is in, only the units ahead of it count.
  def cost_of_way(unit)
    waypoint = unit[:waypoint]
    distance = Geometry.distance(unit, waypoint)
    ahead = (@units_ahead[waypoint[:index]] || []).count { |other| other < distance }
    cost = distance + waypoint[:distance] + (ahead * DELAY_PER_UNIT)
    while (waypoint = waypoint[:next])
      units = @units_ahead[waypoint[:index]]
      cost += units.size * DELAY_PER_UNIT if units
    end
    cost
  end
end
