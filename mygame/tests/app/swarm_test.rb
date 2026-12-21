require 'tests/test_helper'
require 'app/swarm'

describe Swarm do
  let(:bounds) { { x: 0, y: 0, w: 1280, h: 720 } }

  test 'pushes overlapping units apart' do
    units = [Swarm.build_unit(x: 100, y: 100), Swarm.build_unit(x: 104, y: 102)]
    swarm = Swarm.new(units: units, bounds: bounds)

    swarm.tick

    assert.empty! swarm.overlapping_pairs
  end

  test 'keeps units inside the bounds' do
    swarm = Swarm.new(units: [Swarm.build_unit(x: -50, y: 900)], bounds: bounds)

    swarm.tick

    assert.equal! swarm.units[0].slice(:x, :y), { x: 8, y: 712 }
  end

  test 'a swarm settles around the target without overlaps' do
    swarm = Swarm.spawn(count: 30, center: { x: 300, y: 300 }, bounds: bounds)

    swarm.move_to({ x: 900, y: 400 })
    600.times do
      swarm.tick
    end

    assert.true! swarm.all_arrived?, 'not all units arrived'
    assert.empty! swarm.overlapping_pairs
    far_units = swarm.units.reject { |unit| (unit[:x] - 900).abs < 120 && (unit[:y] - 400).abs < 120 }
    assert.empty! far_units
  end
end
