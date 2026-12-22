require 'tests/test_helper'
require 'app/spatial_index'

describe SpatialIndex do
  define_helper :square do |x, y|
    { x: x, y: y, w: 16, h: 16, anchor_x: 0.5, anchor_y: 0.5 }
  end

  define_helper :ids do |items|
    items.map { |item| item[:spatial_id] }.sort
  end

  test 'finds the same neighbors and touching pairs as comparing all pairs' do
    items = Array.new(200) { square(rand * 400, rand * 400) }
    index = SpatialIndex.new(items, reach: 26)

    items.each do |item|
      expected = items.select { |other| !other.equal?(item) && Geometry.distance(item, other) <= 26 }
      assert.equal! ids(index.neighbors_of(item)), ids(expected)
    end
    box_distance = ->(a, b) { [(a[:x] - b[:x]).abs, (a[:y] - b[:y]).abs].max }
    expected_pairs = items.combination(2).select { |a, b| box_distance.call(a, b) <= 16 }
    assert.equal! index.touching_pairs.map { |pair| ids(pair) }.sort, expected_pairs.map { |pair| ids(pair) }.sort
  end

  test 'finds items further away than the reach' do
    items = Array.new(200) { square(rand * 400, rand * 400) }
    index = SpatialIndex.new(items, reach: 26)

    expected = items.drop(1).select { |other| Geometry.distance(items[0], other) <= 60 }

    assert.equal! ids(index.within(items[0], 60)), ids(expected)
  end

  test 'finds new neighbors after an update' do
    items = [square(100, 100), square(200, 100)]
    index = SpatialIndex.new(items, reach: 26)
    assert.empty! index.neighbors_of(items[0])

    items[1][:x] = 120
    index.update

    assert.equal! ids(index.neighbors_of(items[0])), [1]
  end
end
