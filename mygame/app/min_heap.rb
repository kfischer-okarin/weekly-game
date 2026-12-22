# Holds arrays and hands out the one with the smallest first element
class MinHeap
  def initialize
    @entries = []
  end

  def first
    @entries[0]
  end

  def push(entry)
    index = @entries.size
    @entries << entry
    while index.positive?
      parent = (index - 1) >> 1
      break if @entries[parent][0] <= entry[0]

      @entries[index] = @entries[parent]
      index = parent
    end
    @entries[index] = entry
  end

  def pop
    smallest = @entries[0]
    last = @entries.pop
    sink(last) unless @entries.empty?
    smallest
  end

  private

  # Puts the entry in at the top and lets it sink to its place
  def sink(entry)
    index = 0
    size = @entries.size
    while (child = (index * 2) + 1) < size
      child += 1 if child + 1 < size && @entries[child + 1][0] < @entries[child][0]
      break if entry[0] <= @entries[child][0]

      @entries[index] = @entries[child]
      index = child
    end
    @entries[index] = entry
  end
end
