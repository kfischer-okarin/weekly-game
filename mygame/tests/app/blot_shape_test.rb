require 'tests/test_helper'
require 'app/blot_shape'

describe BlotShape do
  let(:size) { BlotShape::SIZE }
  let(:opacities) { BlotShape.new(Random.new(3)).opacities }

  test 'is opaque in the middle and fades out before its picture ends' do
    rows = opacities.each_slice(size).to_a
    border = rows.first + rows.last + rows.map(&:first) + rows.map(&:last)

    assert.equal! rows[size.idiv(2)][size.idiv(2)], 1.0
    assert.true! border.all? { |opacity| opacity < 0.1 }, 'gets cut off'
    assert.true! opacities.count { |opacity| opacity > 0.1 && opacity < 0.9 } > size, 'has a hard edge'
  end

  test 'looks different each time' do
    random = Random.new(3)

    shapes = Array.new(3) { BlotShape.new(random).opacities }

    assert.equal! shapes.uniq.size, 3
  end
end
