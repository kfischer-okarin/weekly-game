require 'app/real_world'

# Finds other ways for units whose way to the target is full of others.
#
# Works in rounds of one to two seconds. First it looks where units queue,
# because they are held up or because they stopped there for good. Then it
# searches the ways to the target again, with these places counting as longer.
# Then the units compare that to their own way, in turns, so that the work is
# spread over many ticks and not everyone reacts at the same moment.
#
# How units decide is based on research about pedestrians, see the comments with
# authors and year, and Credits for the full references.
class JamAvoider
  # Up to how many ticks pass between two rounds
  ROUND_PAUSE = 20
  # How many of the graph's points the search reaches per tick
  POINTS_PER_TICK = 50
  # How many straight lines to the target get checked for units per tick, and how
  # many units measure or compare their ways
  LINES_PER_TICK = 4
  UNITS_PER_TICK = 25

  # Every how many ticks to check the speed of the units, and how much a check
  # counts against the ones before. Together that is the average over about 1.7
  # real seconds: people watch others for 1 to 3 seconds to see how fast a queue
  # moves (Kemloh Wagoum et al. 2011).
  CHECK_INTERVAL = 5
  CHECK_WEIGHT = 0.2
  # Slower than this share of the normal speed counts as held up
  HELD_UP_SHARE = 0.5
  # Queues count as moving at least at this speed: even the ones that stopped
  # step aside a bit
  MIN_QUEUE_SPEED = 0.3
  # Around the target there is more room, so others get past stopped units at
  # about this speed
  PASSING_SPEED = 1.0
  # Fewer units than this at a corner are no jam
  MIN_JAM_SIZE = 8
  # Corners up to this far apart are on both sides of the same narrow street
  SAME_STREET_DISTANCE = 64
  # Up to how far beside a straight line units are in the way, and how much of
  # the line each of them takes up then: two fit next to each other
  LINE_WIDTH = 24
  LENGTH_PER_UNIT = 12

  # How far ahead on their way units notice jams. People only know how full it is
  # close to them, everything further away counts as empty (van Toll et al. 2012).
  # The paper leaves the distance open; this is about as far as a street is long.
  AWARENESS_DISTANCE = RealWorld.meters(25)
  # People caught in a jam look for another way after 10 seconds, which varies
  # from person to person, and wait 1 second longer after each time without
  # success (Kemloh Wagoum et al. 2011). How much it varies is our choice: a lot,
  # so that a few impatient ones go first and others can follow them.
  PATIENCE = RealWorld.seconds(10)
  PATIENCE_VARIATION = 0.9
  PATIENCE_GAIN = RealWorld.seconds(1)
  # Units that took another way stay on it for at least as long as they would wait
  # in a jam. In the paper they only decide again when they enter another room or
  # get stuck, to keep them from changing their mind all the time.
  #
  # Another way has to take at most this share of the time. People change when
  # (g1 - g2) / (g1 + g2) is more than 0.15, with g = 1 / travel time (Kemloh
  # Wagoum et al. 2011, for people who do not know the place).
  WORTHWHILE_SHARE = (1 - 0.15) / (1 + 0.15)
  # When someone takes another way, others who see it think about it again, and
  # some follow (Crociani et al. 2016). How far they see, how soon they react and
  # that the way has to be only a bit better for them is our choice.
  FOLLOWING_DISTANCE = RealWorld.meters(2.5)
  FOLLOWING_DELAY = RealWorld.seconds(1)
  FOLLOWING_SHARE = 0.95
  # How much longer a way gets for the next ones with each unit that takes it in
  # the same round, so that not everyone follows
  LENGTH_PER_FOLLOWER = 12
  # How many followers think about their way per tick
  FOLLOWERS_PER_TICK = 4

  # With more neighbors than this a unit is in the middle and cannot get out
  MAX_NEIGHBORS = 4

  # Units whose way costs less than ignored_distance stay on it: they are about
  # to stop anyway. normal_speed is how fast units walk with nothing in the way.
  def initialize(units:, graph:, target:, index:, ignored_distance:, normal_speed:)
    @units = units
    @graph = graph
    @target = target
    @index = index
    @ignored_distance = ignored_distance
    @normal_speed = normal_speed
    @ticks = 0
    # For the graph's points with a jam the :length and :speed of the queue there
    # and how many :units are in it
    @queues = {}
    # For the graph's points that see the target, how much longer the units on the
    # straight line there make it
    @last_delays = {}
    @points_at_target = graph.points_in_view(target)
    # [tick, unit] of those who saw someone take another way
    @followers = []
    @units.each do |unit|
      variation = 1 + (((rand * 2) - 1) * PATIENCE_VARIATION)
      unit.merge!(
        average_speed: normal_speed, held_up_since: nil, patience: PATIENCE * variation, decided_until: 0
      )
    end
    go_to_step(:pause)
  end

  # Where the jams are: the graph's points with how many units are there
  def jams
    @queues.map { |index, queue| @graph.points[index].merge(units: queue[:units]) }
  end

  # Has to be called after units were removed from the swarm
  def forget_removed
    @followers.reject! { |_, unit| unit[:removed] }
  end

  # Yields each unit that should take another way, with its new waypoint
  def tick(&block)
    @ticks += 1
    check_speeds if (@ticks % CHECK_INTERVAL).zero?

    case @step
    when :pause then start_round if (@ticks % ROUND_PAUSE).zero?
    when :measure_lines then measure_lines
    when :measure_ways then measure_ways
    when :search then search
    when :compare then compare_ways(&block)
    end
    let_others_follow(&block)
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

  def check_speeds
    @units.each do |unit|
      speed = Math.sqrt((unit[:vx]**2) + (unit[:vy]**2))
      unit[:average_speed] += (speed - unit[:average_speed]) * CHECK_WEIGHT
      if held_up?(unit)
        unit[:held_up_since] ||= @ticks
      else
        unit[:held_up_since] = nil
      end
    end
  end

  def held_up?(unit)
    unit[:average_speed] < @normal_speed * HELD_UP_SHARE
  end

  def start_round
    return if @units.all? { |unit| unit[:arrived] }

    find_queues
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
    return go_to_step(:pause) if @queues.empty? && @last_delays.empty?

    in_turns(@units, UNITS_PER_TICK, :search) do |unit|
      @longest_way = [@longest_way, cost_of_way(unit)].max unless unit[:arrived]
    end
    @new_routes = nil
  end

  def search
    @new_routes ||= @graph.routes_to(
      @target, delays: @queues.transform_values { |queue| delay_in(queue) }, last_delays: @last_delays
    )
    @new_routes.reach_points(POINTS_PER_TICK, up_to: @longest_way * FOLLOWING_SHARE)
    return unless @new_routes.reached?(@longest_way * FOLLOWING_SHARE)

    @routes = @new_routes
    @taken = Hash.new(0)
    go_to_step(:compare)
  end

  def find_queues
    waiting = {}
    @units.each do |unit|
      index = unit[:waypoint][:index]
      next if index.nil? || !(unit[:arrived] || held_up?(unit))

      speed = [unit[:average_speed], MIN_QUEUE_SPEED].max
      @graph.points_close_to(index, SAME_STREET_DISTANCE).each do |close_index|
        (waiting[close_index] ||= []) << [Geometry.distance(unit, @graph.points[close_index]), speed]
      end
    end
    jams = waiting.select { |_, entries| entries.size >= MIN_JAM_SIZE }
    @queues = jams.transform_values { |entries| queue_of(entries) }
  end

  # A few units standing further away do not make a queue longer, so its length
  # comes from the average distance: twice that when units stand evenly spread
  def queue_of(entries)
    distances = entries.map(&:first)
    length = [average(distances) * 2, distances.max].min
    { length: length, speed: average(entries.map(&:last)), units: entries.size }
  end

  def average(numbers)
    numbers.inject(:+) / numbers.size
  end

  # How much longer a queue makes the way, seen from that far away from its front.
  # What counts is not how many are in it, but how fast it moves: the time is the
  # distance through the queue divided by its speed (Kemloh Wagoum et al. 2011).
  # Returns the distance that one could walk in the time that is lost.
  def delay_in(queue, distance = Float::INFINITY)
    [queue[:length], distance].min * slowdown(queue[:speed])
  end

  def slowdown(speed)
    [(@normal_speed / speed) - 1, 0].max
  end

  # The same for the units that stand on a straight line
  def delay_on_line(start, goal)
    length = Geometry.distance(start, goal)
    return 0 if length.zero?

    way_x = (goal[:x] - start[:x]) / length
    way_y = (goal[:y] - start[:y]) / length
    speeds = []
    @index.around_line(start, goal, LINE_WIDTH).each do |unit|
      next unless unit[:arrived] || held_up?(unit)

      dx = unit[:x] - start[:x]
      dy = unit[:y] - start[:y]
      along = (dx * way_x) + (dy * way_y)
      beside = (dx * way_y) - (dy * way_x)
      next unless along.positive? && along < length && beside.abs <= LINE_WIDTH

      speeds << (unit[:arrived] ? PASSING_SPEED : [unit[:average_speed], MIN_QUEUE_SPEED].max)
    end
    return 0 if speeds.empty?

    [speeds.size * LENGTH_PER_UNIT, length].min * slowdown(average(speeds))
  end

  def compare_ways
    in_turns(@units, UNITS_PER_TICK, :pause) do |unit|
      next unless thinks_about_way?(unit)

      waypoint = better_waypoint(unit, WORTHWHILE_SHARE)
      if waypoint
        take_way(unit, waypoint) { yield unit, waypoint }
      elsif unit[:held_up_since]
        unit[:patience] += PATIENCE_GAIN
      end
    end
  end

  # Those who still walk freely see a jam ahead and can decide before they get
  # into it. In a jam people wait until they lose their patience.
  def thinks_about_way?(unit)
    return false unless can_change_way?(unit)

    unit[:held_up_since].nil? || @ticks - unit[:held_up_since] >= unit[:patience]
  end

  def can_change_way?(unit)
    !unit[:arrived] && !unit[:unreachable] && unit[:decided_until] <= @ticks &&
      @index.neighbors_of(unit).size <= MAX_NEIGHBORS
  end

  def take_way(unit, waypoint)
    left = unit[:waypoint][:index]
    yield
    @taken[waypoint[:index]] += 1
    unit[:held_up_since] = nil
    unit[:decided_until] = @ticks + unit[:patience]
    @index.within(unit, FOLLOWING_DISTANCE).each do |other|
      next if other[:arrived] || other[:unreachable] || other[:waypoint][:index] != left

      @followers << [@ticks + FOLLOWING_DELAY, other]
    end
  end

  # Those who saw someone take another way
  def let_others_follow
    FOLLOWERS_PER_TICK.times do
      return if @followers.empty? || @followers.first[0] > @ticks

      unit = @followers.shift[1]
      next unless can_change_way?(unit)

      waypoint = better_waypoint(unit, FOLLOWING_SHARE)
      take_way(unit, waypoint) { yield unit, waypoint } if waypoint
    end
  end

  # The start of another way that takes at most that share of the time, if there
  # is one
  def better_waypoint(unit, share)
    cost = cost_of_way(unit)
    return if cost < @ignored_distance

    other = @routes.cheap_waypoint(unit, cost * share)
    return if other.nil? || other[:index] == unit[:waypoint][:index]

    other_cost = Geometry.distance(unit, other) + delay_on_line(unit, other) + other[:cost] +
                 (@taken[other[:index]] * LENGTH_PER_FOLLOWER)
    other if other_cost < cost * share
  end

  # The length of the unit's way plus what the queues on it are worth, as far as
  # the unit notices them. Of the queue it is in, only the part ahead counts.
  def cost_of_way(unit)
    waypoint = unit[:waypoint]
    distance = Geometry.distance(unit, waypoint)
    cost = distance + waypoint[:distance]
    return cost + delay_on_line(unit, waypoint) unless waypoint[:index]

    queue = @queues[waypoint[:index]]
    cost += delay_in(queue, distance) if queue
    # How far away the current waypoint is on the way
    ahead = distance
    while (upcoming = waypoint[:next]) && upcoming[:index]
      ahead += waypoint[:distance] - upcoming[:distance]
      return cost if ahead > AWARENESS_DISTANCE

      waypoint = upcoming
      queue = @queues[waypoint[:index]]
      cost += delay_in(queue) if queue
    end
    cost + (@last_delays[waypoint[:index]] || 0)
  end
end
