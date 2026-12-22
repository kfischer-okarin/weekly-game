# Finds items that are close to each other without comparing every pair in Ruby.
#
# Items are hashes that work as engine rects (x, y, w, h and anchors). The list
# must stay the same, but items may move: neighbors_of answers for where they
# were at the last update, everything else for where they are now.
class SpatialIndex
  # reach is the center distance on both axes up to which items are neighbors
  def initialize(items, reach:)
    @items = items
    @reach = reach
    @items.each_with_index do |item, id|
      item[:spatial_id] = id
    end
    update
  end

  def update
    @neighbors = @items.map { [] }
    boxes = @items.map { |item| reach_box(item) }
    Geometry.each_intersect_rect(boxes, boxes) do |box, other|
      @neighbors[box[:item][:spatial_id]] << other[:item]
    end
  end

  def neighbors_of(item)
    @neighbors[item[:spatial_id]]
  end

  # Every pair of items that touch or overlap, once
  def touching_pairs
    pairs = []
    Geometry.each_intersect_rect(@items, @items) do |a, b|
      # The engine reports every pair in both orders
      pairs << [a, b] if a[:spatial_id] < b[:spatial_id]
    end
    pairs
  end

  # Items that touch or overlap the rect. Not each_intersect_rect: with rects
  # much bigger than the items it reports some items twice.
  def touching(rect)
    Geometry.find_all_intersect_rect(rect, @items)
  end

  private

  def reach_box(item)
    { x: item[:x], y: item[:y], w: @reach, h: @reach, anchor_x: 0.5, anchor_y: 0.5, item: item }
  end
end
