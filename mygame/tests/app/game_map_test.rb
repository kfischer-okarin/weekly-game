require 'tests/test_helper'
require 'app/game_map'

describe GameMap do
  let(:map) do
    GameMap.new(bounds: { x: 0, y: 0, w: 400, h: 300 }, walls: [{ x: 100, y: 0, w: 50, h: 200 }])
  end

  test 'has room for circles that stay clear of walls and bounds' do
    assert.true! map.room_for?(50, 50, 8)
    assert.false! map.room_for?(95, 50, 8)
    assert.false! map.room_for?(395, 50, 8)
  end

  test 'has more room diagonally next to a corner than a square would' do
    assert.true! map.room_for?(94, 206, 8)
    assert.false! map.room_for?(95, 205, 8)
  end

  test 'moves a spot out of walls and bounds the shortest way' do
    assert.equal! map.nearest_open_spot(110, 50, 8), { x: 92, y: 50 }
    assert.equal! map.nearest_open_spot(-20, 500, 8), { x: 8, y: 292 }
    assert.equal! map.nearest_open_spot(50, 50, 8), { x: 50, y: 50 }
  end

  test 'finds open spots all over the map except in walls' do
    spots = map.open_spots(100, 8)

    assert.equal! spots, [
      { x: 50, y: 50 }, { x: 250, y: 50 }, { x: 350, y: 50 },
      { x: 50, y: 150 }, { x: 250, y: 150 }, { x: 350, y: 150 },
      { x: 50, y: 250 }, { x: 150, y: 250 }, { x: 250, y: 250 }, { x: 350, y: 250 }
    ]
  end

  test 'finds open spots in a map narrower than their spacing' do
    corridor = GameMap.new(bounds: { x: 0, y: 0, w: 100, h: 20 })

    assert.equal! corridor.open_spots(40, 8), [{ x: 10, y: 10 }, { x: 50, y: 10 }, { x: 90, y: 10 }]
  end

  test 'limits movement toward a wall by the room that is left' do
    assert.equal! map.limits_at(90, 50, 8, 5), [[-1, 0, 2]]
  end
end
