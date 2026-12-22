require 'tests/test_helper'
require 'app/real_world'

describe RealWorld do
  test 'converts distances and durations' do
    assert.equal! RealWorld.meters(0.48).round(6), 16
    assert.equal! RealWorld.seconds(4), 60
  end
end
