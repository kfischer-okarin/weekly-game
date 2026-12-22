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
    distance = ->(a, b) { [(a[:x] - b[:x]).abs, (a[:y] - b[:y]).abs].max }

    items.each do |item|
      expected = items.select { |other| !other.equal?(item) && distance.call(item, other) <= 26 }
      assert.equal! ids(index.neighbors_of(item)), ids(expected)
    end
    expected_pairs = items.combination(2).select { |a, b| distance.call(a, b) <= 16 }
    assert.equal! index.touching_pairs.map { |pair| ids(pair) }.sort, expected_pairs.map { |pair| ids(pair) }.sort
  end

  test 'finds new neighbors after an update' do
    items = [square(100, 100), square(200, 100)]
    index = SpatialIndex.new(items, reach: 26)
    assert.empty! index.neighbors_of(items[0])

    items[1][:x] = 120
    index.update

    assert.equal! ids(index.neighbors_of(items[0])), [1]
  end

  test 'finds the items touching a big rect' do
    items = Array.new(200) { square(rand * 400, rand * 400) }
    index = SpatialIndex.new(items, reach: 26)

    found = index.touching({ x: 184, y: 0, w: 32, h: 340 })

    expected = items.select { |item| (item[:x] - 200).abs <= 24 && item[:y] <= 348 }
    assert.equal! ids(found), ids(expected)
  end
end
