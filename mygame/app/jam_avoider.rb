# Finds other ways for units whose way to the target is full of others.
#
# Works in rounds of one to two seconds. First it looks where units stand in
# the way, because they are held up or because they stopped there for good. Then
# it searches the ways to the target again, with these places counting as
# longer. Then the units compare that to their own way, in turns, so that the
# work is spread over many ticks and not everyone reacts at the same moment.
class JamAvoider
  # Up to how many ticks pass between two rounds
  ROUND_PAUSE = 20
  # How many of the graph's points the search reaches per tick
  POINTS_PER_TICK = 50
  # How many straight lines to the target get checked for units per tick, and how
  # many units measure or compare their ways
  LINES_PER_TICK = 4
  UNITS_PER_TICK = 25
  # Every how many ticks to check who is held up, and how much a check counts
  # against the ones before
  CHECK_INTERVAL = 5
  CHECK_WEIGHT = 0.2
  # Slower than this counts as held up
  SLOW_SPEED = 1.0
  # Each unit that has to go first is worth this much longer a way: in a narrow
  # street units leave in pairs, one length of personal space after the other
  HELD_UP_DELAY = 12
  # Stopped units do not go on at all, but step aside a bit
  STOPPED_DELAY = 24
  # Fewer units than this at a corner are no jam
  MIN_JAM_SIZE = 8
  # Corners up to this far apart are on both sides of the same narrow street
  SAME_STREET_DISTANCE = 64
  # Up to how far beside a straight line units are in the way
  LINE_WIDTH = 24
  # Another way has to be this much shorter, or everyone would run back and forth
  WORTHWHILE_SHARE = 0.8
  # With more neighbors than this a unit is in the middle and cannot get out
  MAX_NEIGHBORS = 4

  # Units whose way costs less than ignored_distance stay on it: they are about
  # to stop anyway
  def initialize(units:, graph:, target:, index:, ignored_distance:)
    @units = units
    @graph = graph
    @target = target
    @index = index
    @ignored_distance = ignored_distance
    @ticks = 0
    # For the graph's points with a jam a list of [distance to the point, delay]
    # for each unit there
    @jams = {}
    # For the graph's points that see the target, what the units standing on
    # the straight line there are worth
    @last_delays = {}
    @points_at_target = graph.points_in_view(target)
    @units.each do |unit|
      unit[:held_up] = 0.0
    end
    go_to_step(:pause)
  end

  # Where the jams are: the graph's points with how many units stand there
  def jams
    @jams.map { |index, waiting| @graph.points[index].merge(units: waiting.size) }
  end

  # Yields each unit that should take another way, with its new waypoint
  def tick(&block)
    check_who_is_held_up if (@ticks % CHECK_INTERVAL).zero?
    @ticks += 1

    case @step
    when :pause then start_round if (@ticks % ROUND_PAUSE).zero?
    when :measure_lines then measure_lines
    when :measure_ways then measure_ways
    when :search then search
    when :compare then compare_ways(&block)
    end
  end

  private

  def go_to_step(step)
    @step = step
    @turn = 0
  end

  # Yields the part of the list that is due in this turn, and goes on to the
  # next step after the last one
  def in_turns(list, count, next_step, &block)
    (list[@turn * count, count] || []).each(&block)
    @turn += 1
    go_to_step(next_step) if @turn * count >= list.size
  end

  def check_who_is_held_up
    @units.each do |unit|
      slow = !unit[:arrived] && (unit[:vx]**2) + (unit[:vy]**2) < SLOW_SPEED**2
      unit[:held_up] += ((slow ? 1.0 : 0.0) - unit[:held_up]) * CHECK_WEIGHT
    end
  end

  def start_round
    return if @units.all? { |unit| unit[:arrived] }

    find_jams
    @last_delays = {}
    go_to_step(:measure_lines)
  end

  def measure_lines
    in_turns(@points_at_target, LINES_PER_TICK, :measure_ways) do |index|
      delay = delay_on_line(@graph.points[index], @target)
      @last_delays[index] = delay if delay.positive?
    end
    @longest_way = 0
  end

  # How far the search has to go
  def measure_ways
    return go_to_step(:pause) if @jams.empty? && @last_delays.empty?

    in_turns(@units, UNITS_PER_TICK, :search) do |unit|
      @longest_way = [@longest_way, cost_of_way(unit)].max unless unit[:arrived]
    end
    @routes = nil
  end

  def search
    @routes ||= @graph.routes_to(
      @target, delays: @jams.transform_values { |waiting| waiting.map(&:last).inject(:+) }, last_delays: @last_delays
    )
    @routes.reach_points(POINTS_PER_TICK, up_to: @longest_way * WORTHWHILE_SHARE)
    go_to_step(:compare) if @routes.reached?(@longest_way * WORTHWHILE_SHARE)
  end

  def find_jams
    @jams = {}
    @units.each do |unit|
      delay = delay_by(unit)
      index = unit[:waypoint][:index]
      next if delay.zero? || index.nil?

      @graph.points_close_to(index, SAME_STREET_DISTANCE).each do |close_index|
        (@jams[close_index] ||= []) << [Geometry.distance(unit, @graph.points[close_index]), delay]
      end
    end
    @jams.reject! { |_, waiting| waiting.size < MIN_JAM_SIZE }
  end

  # What a unit is worth for those behind it
  def delay_by(unit)
    return STOPPED_DELAY if unit[:arrived]

    unit[:held_up] >= 0.5 ? HELD_UP_DELAY : 0
  end

  # What all units standing on a straight line are worth together
  def delay_on_line(start, goal)
    length = Geometry.distance(start, goal)
    return 0 if length.zero?

    way_x = (goal[:x] - start[:x]) / length
    way_y = (goal[:y] - start[:y]) / length
    total = 0
    @index.around_line(start, goal, LINE_WIDTH).each do |unit|
      dx = unit[:x] - start[:x]
      dy = unit[:y] - start[:y]
      along = (dx * way_x) + (dy * way_y)
      beside = (dx * way_y) - (dy * way_x)
      total += delay_by(unit) if along.positive? && along < length && beside.abs <= LINE_WIDTH
    end
    total
  end

  def compare_ways
    in_turns(@units, UNITS_PER_TICK, :pause) do |unit|
      waypoint = better_waypoint(unit)
      yield unit, waypoint if waypoint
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

    other_cost = Geometry.distance(unit, other) + delay_on_line(unit, other) + other[:cost]
    other if other_cost < worthwhile_cost
  end

  # The length of the unit's way plus what the units in the way are worth. In
  # the jam that it is in, only the ones ahead of it count.
  def cost_of_way(unit)
    waypoint = unit[:waypoint]
    distance = Geometry.distance(unit, waypoint)
    cost = distance + waypoint[:distance]
    return cost + delay_on_line(unit, waypoint) unless waypoint[:index]

    ahead = (@jams[waypoint[:index]] || []).select { |other_distance, _| other_distance < distance }
    cost += ahead.map(&:last).inject(0, :+)
    while (upcoming = waypoint[:next]) && upcoming[:index]
      waypoint = upcoming
      cost += (@jams[waypoint[:index]] || []).map(&:last).inject(0, :+)
    end
    cost + (@last_delays[waypoint[:index]] || 0)
  end
end
