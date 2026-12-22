require 'tests/test_helper'
require 'app/city_generator'
require 'app/game_map'
require 'app/swarm'

describe CityGenerator do
  define_helper :city_with do |seed|
    CityGenerator.new(width: 5000, height: 3000, seed: seed).generate
  end

  define_helper :overlapping do |rects|
    rects.combination(2).select { |a, b| Geometry.intersect_rect?(a, b, 0) }
  end

  test 'has big and small roads and buildings' do
    city = city_with(1)

    assert.equal! city[:roads].map { |road| road[:size] }.uniq.sort, %i[big small]
    assert.equal! city[:buildings].map { |building| building[:size] }.uniq.sort, %i[big small]
  end

  test 'gives the same city for the same seed only' do
    assert.equal! city_with(3), city_with(3)
    assert.false! city_with(3) == city_with(4)
  end

  test 'leaves room between buildings and keeps them off the roads' do
    [1, 2, 3].each do |seed|
      city = city_with(seed)
      with_half_alley = city[:buildings].map do |building|
        { x: building[:x] - 18, y: building[:y] - 18, w: building[:w] + 36, h: building[:h] + 36 }
      end

      assert.empty! overlapping(with_half_alley)
      assert.empty!(city[:buildings].select { |building| city[:roads].any? { |road| Geometry.intersect_rect?(building, road, 0) } })
      assert.true! city[:buildings].map { |building| [building[:w], building[:h]].max }.max <= CityGenerator::MAX_BUILDING_SIZE
    end
  end
end

describe 'Ways through a city' do
  let(:city) { CityGenerator.new(width: 5000, height: 3000, seed: 2).generate }
  let(:map) do
    GameMap.new(bounds: city[:bounds], walls: city[:buildings], view_distance: CityGenerator::MAX_BLOCK_SIZE)
  end

  define_helper :length_of_way do |routes, position|
    waypoint = routes.next_waypoint(position)
    waypoint && (Geometry.distance(position, waypoint) + waypoint[:distance])
  end

  test 'lead from everywhere to everywhere, hardly longer than the shortest way' do
    unlimited = GameMap.new(bounds: city[:bounds], walls: city[:buildings])
    target = map.nearest_open_spot(400, 400, 8)
    routes = map.routes_to(target, 8)
    shortest_routes = unlimited.routes_to(target, 8)

    map.open_spots(400, 8).each do |spot|
      length = length_of_way(routes, spot)
      shortest = length_of_way(shortest_routes, spot)
      assert.true! length && length <= (shortest * 1.1) + 1, "from #{spot} it is #{length} instead of #{shortest}"
    end
  end

  test 'get a swarm to its target' do
    swarm = Swarm.spawn(count: 60, center: { x: 2500, y: 1500 }, map: map)

    # In an alley, where the units can only get to it in pairs
    swarm.move_to({ x: 4300, y: 2500 })
    3000.times do
      swarm.tick
      break if swarm.all_arrived?
    end

    assert.true! swarm.all_arrived?, 'not all units arrived'
    assert.empty! swarm.units_in_walls
    assert.empty! swarm.overlapping_pairs
    furthest = swarm.units.map { |unit| Geometry.distance(unit, swarm.target) }.max
    assert.true! furthest < 400, "a unit stopped #{furthest.round} away"
  end
end
