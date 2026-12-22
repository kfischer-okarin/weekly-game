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
    swarm = Swarm.spawn(count: 150, center: { x: 600, y: 315 }, map: map)
    swarm.avoids_jams = avoids_jams
    swarm.move_to({ x: 1700, y: 315 })
    through = {}
    900.times do
      swarm.tick
      swarm.units.each do |unit|
        through[unit[:spatial_id]] = true if unit[:x].between?(1000, 1040) && unit[:y] > 600
      end
    end
    assert.empty! swarm.units_in_walls
    through.size
  end

  test 'sends some units another way when theirs is jammed' do
    through = units_through_upper_gap(true)

    assert.true! through.between?(10, 100), "#{through} took the other way"
  end

  test 'lets everyone take the shortest way when it is turned off' do
    assert.equal! units_through_upper_gap(false), 0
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
