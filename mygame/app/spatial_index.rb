# Finds items that are close to each other without comparing every pair in Ruby.
#
# Items are hashes that work as engine rects (x, y, w, h and anchors). Items may
# move: neighbors_of answers for where they were at the last update, everything
# else for where they are now.
class SpatialIndex
  # reach is the center distance up to which items are neighbors
  def initialize(items, reach:)
    @items = items
    @reach = reach
    items_changed
  end

  # Has to be called after adding or removing items
  def items_changed
    @items.each_with_index do |item, id|
      item[:spatial_id] = id
    end
    update
  end

  def update
    @neighbors = @items.map { [] }
    boxes = @items.map { |item| reach_box(item) }
    Geometry.each_intersect_rect(boxes, boxes) do |box, other|
      item = box[:item]
      other_item = other[:item]
      @neighbors[item[:spatial_id]] << other_item if within_reach?(item, other_item)
    end
  end

  def neighbors_of(item)
    @neighbors[item[:spatial_id]]
  end

  # The other items up to that center distance away, also beyond the reach. Much
  # slower than neighbors_of, so only for a few items at a time.
  def within(item, distance)
    # Finds every rect that overlaps, so also some that are too far away
    area = { x: item[:x], y: item[:y], w: distance * 2, h: distance * 2, anchor_x: 0.5, anchor_y: 0.5 }
    Geometry.find_all_intersect_rect(area, @items).select do |other|
      !other.equal?(item) && ((item[:x] - other[:x])**2) + ((item[:y] - other[:y])**2) <= distance**2
    end
  end

  # The items in the rect around a line with that much space on each side, so
  # some of them can be far from the line itself
  def around_line(start, goal, space)
    area = {
      x: [start[:x], goal[:x]].min - space, y: [start[:y], goal[:y]].min - space,
      w: (goal[:x] - start[:x]).abs + (space * 2), h: (goal[:y] - start[:y]).abs + (space * 2)
    }
    Geometry.find_all_intersect_rect(area, @items)
  end

  # Every pair of items whose rects touch or overlap, once
  def touching_pairs
    pairs = []
    Geometry.each_intersect_rect(@items, @items) do |a, b|
      # The engine reports every pair in both orders
      pairs << [a, b] if a[:spatial_id] < b[:spatial_id]
    end
    pairs
  end

  private

  def within_reach?(item, other)
    ((item[:x] - other[:x])**2) + ((item[:y] - other[:y])**2) <= @reach**2
  end

  def reach_box(item)
    { x: item[:x], y: item[:y], w: @reach, h: @reach, anchor_x: 0.5, anchor_y: 0.5, item: item }
  end
end
