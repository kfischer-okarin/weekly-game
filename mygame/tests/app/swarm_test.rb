require 'tests/test_helper'
require 'app/game_map'
require 'app/swarm'

describe Swarm do
  let(:bounds) { { x: 0, y: 0, w: 1280, h: 720 } }
  let(:open_map) { GameMap.new(bounds: bounds) }
  let(:gap_map) do
    GameMap.new(bounds: bounds, walls: [{ x: 624, y: 0, w: 32, h: 340 }, { x: 624, y: 380, w: 32, h: 340 }])
  end

  define_helper :closest_distance do |swarm|
    swarm.units.combination(2).map { |a, b| Geometry.distance(a, b) }.min
  end

  # Stopped units rest without their full personal space, but keep most of it
  let(:resting_distance) { Swarm::UNIT_SIZE + (Swarm::PERSONAL_SPACE / 2) }

  test 'units walk at different speeds, like people do' do
    srand(1)
    speeds = Array.new(1000) { Swarm.random_speed }

    average = speeds.inject(:+) / speeds.size
    deviation = Math.sqrt(speeds.map { |speed| (speed - average)**2 }.inject(:+) / speeds.size)
    assert.true! (average / Swarm::NORMAL_SPEED).between?(0.97, 1.03), "average #{average}"
    assert.true! (deviation / Swarm::NORMAL_SPEED).between?(0.16, 0.22), "deviation #{deviation}"
    assert.true! speeds.min >= Swarm::MIN_SPEED && speeds.max <= Swarm::MAX_SPEED
  end

  test 'spawns units with their personal space, so they stay where they are' do
    swarm = Swarm.spawn(count: 40, center: { x: 320, y: 360 }, map: open_map)
    spawned = swarm.units.map { |unit| unit.slice(:x, :y) }

    30.times do
      swarm.tick
    end

    assert.equal! swarm.units.map { |unit| unit.slice(:x, :y) }, spawned
  end

  test 'units rest once the swarm has settled, and wake up for a new target' do
    swarm = Swarm.spawn(count: 40, center: { x: 300, y: 300 }, map: open_map)
    swarm.move_to({ x: 600, y: 400 })
    900.times do
      swarm.tick
    end
    assert.true! swarm.units.all? { |unit| unit[:resting] }, 'not all units rest'

    swarm.move_to({ x: 300, y: 300 })
    600.times do
      swarm.tick
    end

    assert.true! swarm.all_arrived?, 'not all units arrived'
    assert.empty!(swarm.units.reject { |unit| Geometry.distance(unit, { x: 300, y: 300 }) < 180 })
  end

  test 'a unit coming close wakes resting ones, so they still make room' do
    units = [Swarm.build_unit(x: 100, y: 100), Swarm.build_unit(x: 200, y: 100)]
    swarm = Swarm.new(units: units, map: open_map)
    60.times do
      swarm.tick
    end
    assert.true! units[0][:resting]

    units[1].merge!(x: 118, resting: false)
    30.times do
      swarm.tick
    end

    assert.true! units[0][:x] < 99, "the resting unit is still at #{units[0][:x]}"
  end

  test 'pushes overlapping units apart' do
    units = [Swarm.build_unit(x: 100, y: 100), Swarm.build_unit(x: 104, y: 102)]
    swarm = Swarm.new(units: units, map: open_map)

    swarm.tick

    assert.empty! swarm.overlapping_pairs
  end

  test 'pushes units in the same spot apart' do
    units = [Swarm.build_unit(x: 100, y: 100), Swarm.build_unit(x: 100, y: 100)]
    swarm = Swarm.new(units: units, map: open_map)

    swarm.tick

    assert.empty! swarm.overlapping_pairs
  end

  test 'does not turn being pushed apart into speed' do
    units = [Swarm.build_unit(x: 100, y: 100), Swarm.build_unit(x: 101, y: 100)]
    swarm = Swarm.new(units: units, map: open_map)

    swarm.tick

    speeds = swarm.units.map { |unit| Math.sqrt((unit[:vx]**2) + (unit[:vy]**2)) }
    assert.true! speeds.max <= Swarm::ACCELERATION + 0.01, "speeds #{speeds}"
  end

  test 'keeps units inside the bounds' do
    swarm = Swarm.new(units: [Swarm.build_unit(x: -50, y: 900)], map: open_map)

    swarm.tick

    assert.equal! swarm.units[0].slice(:x, :y), { x: 8, y: 712 }
  end

  test 'spreads units apart to their personal space when there is room' do
    units = [Swarm.build_unit(x: 100, y: 100), Swarm.build_unit(x: 116, y: 100)]
    swarm = Swarm.new(units: units, map: open_map)

    30.times do
      swarm.tick
    end

    assert.true! closest_distance(swarm) >= resting_distance, "closest distance #{closest_distance(swarm)}"
  end

  test 'gives up personal space but never overlaps in a corridor too narrow for it' do
    corridor = GameMap.new(bounds: { x: 0, y: 300, w: 1280, h: (Swarm::UNIT_SIZE * 2) + 4 })
    units = Array.new(12) { |i| Swarm.build_unit(x: 20 + (i * 20), y: i.even? ? 308 : 328) }
    swarm = Swarm.new(units: units, map: corridor)

    swarm.move_to({ x: 1000, y: 318 })
    overlap_ticks = 0
    600.times do
      swarm.tick
      overlap_ticks += 1 unless swarm.overlapping_pairs.empty?
    end

    assert.equal! overlap_ticks, 0
    assert.true! swarm.all_arrived?, 'not all units arrived'
  end

  test 'pushes units out of walls' do
    map = GameMap.new(bounds: bounds, walls: [{ x: 100, y: 0, w: 32, h: 720 }])
    swarm = Swarm.new(units: [Swarm.build_unit(x: 104, y: 300)], map: map)

    swarm.tick

    assert.equal! swarm.units[0].slice(:x, :y), { x: 92, y: 300 }
  end

  test 'squeezes through a gap too narrow for personal space without overlapping' do
    swarm = Swarm.spawn(count: 40, center: { x: 320, y: 360 }, map: gap_map)
    60.times do
      swarm.tick
    end

    swarm.move_to({ x: 900, y: 360 })
    overlap_ticks = 0
    1500.times do
      swarm.tick
      overlap_ticks += 1 unless swarm.overlapping_pairs.empty? && swarm.units_in_walls.empty?
    end

    assert.equal! overlap_ticks, 0
    assert.true! swarm.all_arrived?, 'not all units arrived'
    assert.empty!(swarm.units.select { |unit| unit[:x] < 656 })

    swarm.move_to({ x: 300, y: 360 })
    1500.times do
      swarm.tick
    end

    assert.empty!(swarm.units.select { |unit| unit[:x] > 624 })
  end

  test 'finds the way to a target behind several walls' do
    walls = [
      { x: 300, y: 0, w: 32, h: 600 }, { x: 600, y: 120, w: 32, h: 600 }, { x: 900, y: 0, w: 32, h: 600 }
    ]
    swarm = Swarm.spawn(count: 30, center: { x: 150, y: 150 }, map: GameMap.new(bounds: bounds, walls: walls))

    swarm.move_to({ x: 1100, y: 150 })
    1800.times do
      swarm.tick
    end

    assert.true! swarm.all_arrived?, 'not all units arrived'
    assert.empty!(swarm.units.select { |unit| unit[:x] < 932 })
  end

  test 'goes to the edge of a wall when the target is inside it' do
    swarm = Swarm.spawn(count: 1, center: { x: 500, y: 100 }, map: gap_map)

    swarm.move_to({ x: 630, y: 100 })
    300.times do
      swarm.tick
    end

    assert.equal! swarm.target, { x: 616, y: 100 }
    assert.true! swarm.all_arrived?, 'the unit did not arrive'
  end

  test 'spawns a big swarm inside the bounds and outside of walls' do
    swarm = Swarm.spawn(count: 300, center: { x: 320, y: 360 }, map: gap_map)

    assert.equal! swarm.units.size, 300
    assert.empty! swarm.units_in_walls
    assert.empty!(swarm.units.reject { |unit| unit[:x].between?(8, 1272) && unit[:y].between?(8, 712) })
  end

  test 'a crowd pressing against a wall never overlaps' do
    map = GameMap.new(bounds: bounds, walls: [{ x: 624, y: 0, w: 32, h: 720 }])
    units = Array.new(300) { |i| Swarm.build_unit(x: 200 + ((i % 15) * 24), y: 100 + (i.idiv(15) * 24)) }
    swarm = Swarm.new(units: units, map: map)

    swarm.move_to({ x: 1200, y: 360 })
    20.times do
      10.times do
        swarm.tick
      end
      assert.empty! swarm.overlapping_pairs
      assert.empty! swarm.units_in_walls
    end
  end

  test 'units arriving in a queue gather around the target instead of stopping in line' do
    target = { x: 900, y: 360 }
    # Averaged, because it varies: about 51 like this, 62 when they stop in line
    furthest_stops = Array.new(5) do
      units = Array.new(40) { |i| Swarm.build_unit(x: 480 - (i.idiv(2) * 24) + rand, y: (i.even? ? 348 : 372) + rand) }
      swarm = Swarm.new(units: units, map: open_map)
      swarm.move_to(target)
      600.times do
        swarm.tick
        break if swarm.units.count { |unit| unit[:arrived] } >= 12
      end
      swarm.units.select { |unit| unit[:arrived] }.map { |unit| Geometry.distance(unit, target) }.max
    end

    average = furthest_stops.inject(:+) / furthest_stops.size
    assert.true! average < 57, "the first units stopped up to #{average.round}px from the target"
  end

  test 'moving units do not push their way through the stopped crowd' do
    swarm = Swarm.spawn(count: 100, center: { x: 300, y: 360 }, map: open_map)
    swarm.move_to({ x: 900, y: 360 })
    # How far each unit got while surrounded by stopped ones
    pushed = Array.new(100, 0.0)

    600.times do
      before = swarm.units.map(&:dup)
      swarm.tick
      stopped = swarm.units.select { |unit| unit[:arrived] }
      swarm.units.each_with_index do |unit, index|
        next if unit[:arrived] || stopped.count { |other| Geometry.distance(unit, other) < 26 } < 4

        pushed[index] += Geometry.distance(unit, before[index])
      end
      break if swarm.all_arrived?
    end

    assert.true! pushed.max < 30, "a unit pushed through the crowd for #{pushed.max.round}px"
  end

  test 'a group does not push its way through the stopped crowd either' do
    crowd = Array.new(100) { |i| Swarm.build_unit(x: 792 + ((i % 10) * 24), y: 252 + (i.idiv(10) * 24)) }
    # Four next to each other, so that the inner ones never touch the crowd's sides
    group = Array.new(16) { |i| Swarm.build_unit(x: 768 - (i.idiv(4) * 20), y: 330 + ((i % 4) * 20)) }
    swarm = Swarm.new(units: crowd + group, map: open_map)
    swarm.move_to({ x: 900, y: 360 })
    crowd.each do |unit|
      unit[:arrived] = true
    end

    # Only while they are moving: stopped ones can still get pushed along
    furthest = 0
    300.times do
      swarm.tick
      furthest = [furthest, *group.reject { |unit| unit[:arrived] }.map { |unit| unit[:x] }].max
    end

    assert.true! swarm.all_arrived?, 'the group still pushes'
    # The crowd starts at 792
    assert.true! furthest < 824, "the group got to #{furthest.round}"
  end

  test 'the back of a big crowd stops soon after it cannot get closer' do
    swarm = Swarm.spawn(count: 250, center: { x: 300, y: 360 }, map: open_map)

    swarm.move_to({ x: 900, y: 360 })
    920.times do
      swarm.tick
      break if swarm.all_arrived?
    end

    assert.true! swarm.all_arrived?, "#{swarm.units.count { |unit| !unit[:arrived] }} units still push"
  end

  test 'a queue stops one after another instead of all at once' do
    corridor = GameMap.new(bounds: { x: 0, y: 300, w: 2000, h: 36 })
    units = Array.new(80) { |i| Swarm.build_unit(x: 20 + (i.idiv(2) * 20), y: i.even? ? 308 : 328) }
    swarm = Swarm.new(units: units, map: corridor)
    # This is only about how soon they notice that others stopped
    swarm.looks_ahead = false
    swarm.move_to({ x: 1900, y: 318 })
    # As if they had been stuck for a long time, when the first ones stop
    units.each do |unit|
      unit.merge!(waiting: 200, closest: 0)
    end
    units.last(2).each do |unit|
      unit[:arrived] = true
    end

    20.times do
      swarm.tick
    end

    stopped = units.count { |unit| unit[:arrived] }
    assert.true! stopped.between?(3, 25), "#{stopped} of 80 stopped within 20 ticks"
  end

  test 'a settled swarm comes to rest' do
    swarm = Swarm.spawn(count: 40, center: { x: 300, y: 300 }, map: open_map)
    swarm.move_to({ x: 600, y: 400 })
    1000.times do
      swarm.tick
      break if swarm.all_arrived?
    end
    500.times do
      swarm.tick
    end
    resting = swarm.units.map(&:dup)

    100.times do
      swarm.tick
    end

    assert.true! swarm.all_arrived?, 'not all units arrived'
    moved = swarm.units.zip(resting).map { |a, b| Geometry.distance(a, b) }.max
    assert.true! moved <= 0.01, "a unit moved #{moved}"
  end

  test 'a swarm settles around the target keeping its personal space' do
    swarm = Swarm.spawn(count: 30, center: { x: 300, y: 300 }, map: open_map)

    swarm.move_to({ x: 900, y: 400 })
    1200.times do
      swarm.tick
    end

    assert.true! swarm.all_arrived?, 'not all units arrived'
    assert.true! closest_distance(swarm) >= resting_distance, "closest distance #{closest_distance(swarm)}"
    assert.empty!(swarm.units.reject { |unit| Geometry.distance(unit, { x: 900, y: 400 }) < 180 })
  end
end
