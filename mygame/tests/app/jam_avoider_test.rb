require 'tests/test_helper'
require 'app/game_map'
require 'app/swarm'

describe JamAvoider do
  # A wall with a narrow gap on the direct way and another one further up
  let(:map) do
    GameMap.new(
      bounds: { x: 0, y: 0, w: 2000, h: 1000 },
      walls: [{ x: 1000, y: 0, w: 40, h: 300 }, { x: 1000, y: 330, w: 40, h: 470 }, { x: 1000, y: 830, w: 40, h: 170 }]
    )
  end

  # How many units got through the upper gap
  define_helper :units_through_upper_gap do |avoids_jams|
    srand(1)
    swarm = Swarm.spawn(count: 220, center: { x: 600, y: 300 }, map: map)
    swarm.avoids_jams = avoids_jams
    swarm.move_to({ x: 1700, y: 315 })
    through = {}
    1200.times do
      swarm.tick
      swarm.units.each do |unit|
        through[unit[:spatial_id]] = true if unit[:x].between?(1000, 1040) && unit[:y] > 600
      end
    end
    assert.empty! swarm.units_in_walls
    through.size
  end

  test 'sends some units another way when theirs is jammed' do
    # The upper gap is the shortest way for a few of them
    without_avoiding = units_through_upper_gap(false)
    with_avoiding = units_through_upper_gap(true)

    assert.true! without_avoiding < 15, "#{without_avoiding} took the upper gap anyway"
    assert.true! with_avoiding.between?(without_avoiding + 10, 150),
                 "#{with_avoiding} took the upper gap instead of #{without_avoiding}"
  end

  test 'sends units around others that stopped in their way' do
    srand(1)
    # They fill the lower gap and the space in front of it
    stopped = Array.new(48) { |i| Swarm.build_unit(x: 850 + (i.idiv(3) * 22), y: 293 + ((i % 3) * 22)) }
    walking = Array.new(12) { |i| Swarm.build_unit(x: 500 + (i.idiv(3) * 24), y: 290 + ((i % 3) * 24)) }
    swarm = Swarm.new(units: stopped + walking, map: map)
    swarm.move_to({ x: 1700, y: 315 })
    stopped.each do |unit|
      unit[:arrived] = true
    end

    through_upper_gap = {}
    900.times do
      swarm.tick
      walking.each_with_index do |unit, index|
        through_upper_gap[index] = true if unit[:x].between?(1000, 1040) && unit[:y] > 600
      end
    end

    assert.true! through_upper_gap.size >= 8, "only #{through_upper_gap.size} of 12 went around"
  end

  # A swarm in front of the lower gap, with what the JamAvoider needs to know
  # about each unit. The queue starts right at the gap.
  define_helper :queue_moving_at do |speed|
    units = Array.new(30) { |i| Swarm.build_unit(x: 980 - (i.idiv(2) * 20), y: i.even? ? 305 : 325) }
    swarm = Swarm.new(units: units, map: map)
    swarm.move_to({ x: 1700, y: 315 })
    units.each do |unit|
      unit[:average_speed] = speed
    end
    avoider = swarm.instance_variable_get(:@jam_avoider)
    avoider.send(:find_queues)
    [avoider, units]
  end

  define_helper :distance_left do |unit|
    Geometry.distance(unit, unit[:waypoint]) + unit[:waypoint][:distance]
  end

  test 'judges a queue by how fast it moves, not only by how long it is' do
    slow_avoider, slow_units = queue_moving_at(0.4)
    fast_avoider, fast_units = queue_moving_at(1.4)

    slow_cost = slow_avoider.send(:cost_of_way, slow_units.last)
    fast_cost = fast_avoider.send(:cost_of_way, fast_units.last)

    assert.true! slow_cost > fast_cost * 1.5, "slow #{slow_cost.round}, fast #{fast_cost.round}"
  end

  test 'counts only the part of the queue that is ahead' do
    avoider, units = queue_moving_at(0.4)
    first, last = [units.first, units.last].map { |unit| avoider.send(:cost_of_way, unit) - distance_left(unit) }

    assert.true! first < last / 3, "first #{first.round}, last #{last.round}"
  end

  test 'units do not know about jams far ahead of them' do
    avoider, = queue_moving_at(0.4)
    way_through = avoider.instance_variable_get(:@queues).keys
    far_unit = Swarm.build_unit(x: 100, y: 315)
    corner = { x: 991, y: 309, index: way_through.first, distance: 700, next: { x: 1700, y: 315, distance: 0 } }
    # The jam is at the corner after the next one
    far_unit[:waypoint] = { x: 110, y: 315, index: -1, distance: 1581, next: corner }

    cost = avoider.send(:cost_of_way, far_unit)

    assert.true! (cost - 1591).abs < 1, "it costs #{cost.round} instead of 1591"
  end

  test 'units that see another one turn off think about it, too' do
    avoider, units = queue_moving_at(0.4)
    followers = avoider.instance_variable_get(:@followers)
    avoider.instance_variable_set(:@taken, Hash.new(0))

    avoider.send(:take_way, units.last, { index: 0 }) do
      # Nobody has to do anything about it here
    end

    noticed_by = followers.map { |_, unit| unit[:spatial_id] }
    assert.true! noticed_by.include?(28), 'the one next to it did not notice'
    assert.false! noticed_by.include?(0), 'the first in the queue noticed'
  end

  test 'leaves a small swarm alone' do
    swarm = Swarm.spawn(count: 10, center: { x: 600, y: 315 }, map: map)
    swarm.move_to({ x: 1700, y: 315 })

    400.times do
      swarm.tick
      assert.empty! swarm.jams
    end
  end
end
