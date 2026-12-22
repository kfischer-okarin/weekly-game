# Finds the rects near a position without checking all of them every time.
#
# Divides the space into square cells and remembers for each one which rects
# are near it, so the rects must stay the same.
class RectGrid
  CELL_SIZE = 128

  # reach is how far away from a position rects are found for sure
  def initialize(rects, reach:)
    @rects = rects
    @reach = reach
    @cells = {}
  end

  # All rects within reach on both axes, and maybe some a bit further away
  def near(x, y)
    column = (x / CELL_SIZE).floor
    row = (y / CELL_SIZE).floor
    @cells[(column * 100_000) + row] ||= find_near_cell(column, row)
  end

  private

  def find_near_cell(column, row)
    size = CELL_SIZE + (@reach * 2)
    area = { x: (column * CELL_SIZE) - @reach, y: (row * CELL_SIZE) - @reach, w: size, h: size }
    Geometry.find_all_intersect_rect(area, @rects)
  end
end
