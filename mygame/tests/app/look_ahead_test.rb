require 'tests/test_helper'
require 'app/game_map'
require 'app/look_ahead'
require 'app/spatial_index'
require 'app/swarm'

describe LookAhead do
  let(:map) { GameMap.new(bounds: { x: 0, y: 0, w: 1280, h: 720 }) }

  # What the first of the units does, wanting to walk to the right
  define_helper :look_of_first do |units, game_map = map|
    index = SpatialIndex.new(units, reach: 26)
    LookAhead.new(index: index, map: game_map, unit_size: 16).look(units[0], 1.0, 0.0)
  end

  define_helper :unit_at do |x, y, vx = 0.0, vy = 0.0|
    Swarm.build_unit(x: x, y: y).merge(vx: vx, vy: vy)
  end

  test 'walks straight on at full speed when nothing is in the way' do
    turn, speed = look_of_first([unit_at(100, 100), unit_at(100, 200)])

    assert.equal! turn, [1.0, 0.0]
    assert.equal! speed, 3.0
  end

  test 'walks around someone standing in the way' do
    turn, = look_of_first([unit_at(100, 100), unit_at(150, 100)])

    assert.true! turn[1].abs > 0.2, "turned by #{turn}"
  end

  test 'passes on the side with more room' do
    turn, = look_of_first([unit_at(100, 100), unit_at(150, 106)])

    assert.true! turn[1].negative?, "turned by #{turn}"
  end

  test 'does not turn into a wall' do
    beside_wall = GameMap.new(bounds: { x: 0, y: 0, w: 1280, h: 720 }, walls: [{ x: 0, y: 0, w: 1280, h: 90 }])
    units = [unit_at(100, 100), unit_at(140, 106)]

    turn_in_the_open, = look_of_first(units)
    turn, = look_of_first(units, beside_wall)

    assert.true! turn_in_the_open[1].negative?, "turned by #{turn_in_the_open} in the open"
    assert.true! turn[1].positive?, "turned by #{turn}"
  end

  test 'follows someone who walks as fast without turning or slowing down' do
    turn, speed = look_of_first([unit_at(100, 100), unit_at(125, 100, 3.0)])

    assert.equal! turn, [1.0, 0.0]
    assert.equal! speed, 3.0
  end

  test 'slows down in a crowd with someone right in front' do
    crowd = [unit_at(100, 100), unit_at(122, 100), unit_at(112, 121), unit_at(112, 79)]

    _, speed = look_of_first(crowd)

    assert.true! speed < 1.5, "walks at #{speed}"
  end
end

describe 'A swarm that looks ahead' do
  # In how many percent of the ticks walking units touch another one
  define_helper :touching_percentage do |looks_ahead|
    srand(1)
    map = GameMap.new(bounds: { x: 0, y: 0, w: 2400, h: 720 })
    swarm = Swarm.spawn(count: 100, center: { x: 300, y: 360 }, map: map)
    swarm.looks_ahead = looks_ahead
    swarm.move_to({ x: 2100, y: 360 })
    touching = 0
    400.times do
      swarm.tick
      touching += swarm.units.combination(2).count { |a, b| Geometry.distance(a, b) < 16.3 }
    end
    touching / 400
  end

  test 'bumps into each other less' do
    with = touching_percentage(true)
    without = touching_percentage(false)

    assert.true! with < without / 2, "#{with} pairs touch, #{without} without looking ahead"
  end
end
