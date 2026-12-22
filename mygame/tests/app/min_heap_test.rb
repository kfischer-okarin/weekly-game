require 'tests/test_helper'
require 'app/min_heap'

describe MinHeap do
  test 'hands out entries from the smallest to the biggest' do
    heap = MinHeap.new
    numbers = Array.new(100) { rand(50) }
    numbers.each do |number|
      heap.push([number])
    end

    assert.equal! heap.first, [numbers.min]
    assert.equal! Array.new(100) { heap.pop[0] }, numbers.sort
    assert.equal! heap.first, nil
  end
end
