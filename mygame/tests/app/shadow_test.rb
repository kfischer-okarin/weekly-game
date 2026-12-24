require 'tests/test_helper'
require 'app/shadow'

describe Shadow do
  let(:bounds) { { x: 0, y: 0, w: 960, h: 640 } }

  define_helper :shadow_from_left do |buildings = [], seed = 1|
    Shadow.new(bounds: bounds, buildings: buildings, sources: [{ x: 0, y: 0, w: 1, h: 640 }], seed: seed)
  end

  define_helper :spread do |shadow, ticks|
    ticks.times do
      shadow.tick do
        # Only the shadow itself matters here
      end
    end
    shadow
  end

  test 'spreads from where it starts until it covers everything' do
    shadow = spread(shadow_from_left, 200)
    assert.true! shadow.darkness_at(20, 320) > 0.9, "only #{shadow.darkness_at(20, 320)} at the start"
    assert.equal! shadow.darkness_at(940, 320), 0.0

    spread(shadow, 3000)
    assert.equal! shadow.progress, 1.0
    assert.true! shadow.deadly_at?(940, 620)
  end

  test 'gets dark bit by bit' do
    shadow = shadow_from_left
    before = 0.0
    300.times do
      spread(shadow, 1)
      darkness = shadow.darkness_at(100, 320)
      assert.true! darkness >= before && darkness < before + 0.12, "from #{before} to #{darkness}"
      before = darkness
    end
    assert.equal! before, 1.0
  end

  test 'is slower over buildings' do
    building = { x: 0, y: 0, w: 960, h: 640 }

    in_the_open = spread(shadow_from_left, 400).progress
    over_building = spread(shadow_from_left([building]), 400).progress

    assert.true! over_building < in_the_open * 0.7, "#{over_building} over a building, #{in_the_open} in the open"
  end

  test 'has an uneven outline that is the same for the same seed' do
    # How many cells of each row are dark
    outline = lambda do |seed|
      shadow = spread(shadow_from_left([], seed), 300)
      Array.new(20) { |row| (0...30).count { |column| shadow.deadly_at?((column * 32) + 16, (row * 32) + 16) } }
    end

    assert.true! outline.call(1).uniq.size > 4, "outline #{outline.call(1)}"
    assert.equal! outline.call(1), outline.call(1)
    assert.false! outline.call(1) == outline.call(2)
  end

  test 'knows which direction leads away from its edge' do
    from_left = spread(shadow_from_left, 150)
    from_right = Shadow.new(bounds: bounds, buildings: [], sources: [{ x: 959, y: 0, w: 1, h: 640 }], seed: 1)
    spread(from_right, 150)

    assert.true! from_left.direction_away(60, 320).abs < 60, "#{from_left.direction_away(60, 320)} from the left"
    assert.true! from_right.direction_away(900, 320).abs > 120, "#{from_right.direction_away(900, 320)} from the right"
    assert.equal! from_left.direction_away(900, 320), nil
  end

  test 'tells which cells got darker' do
    shadow = shadow_from_left
    changes = {}
    300.times do
      shadow.tick { |index, darkness| changes[index] = darkness }
    end

    assert.false! changes.empty?
    index = (10 * shadow.columns) + 1
    assert.equal! changes[index], 1.0
  end
end
