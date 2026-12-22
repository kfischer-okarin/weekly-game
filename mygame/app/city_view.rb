# Draws a city from CityGenerator. Works out all sprites once, and then only
# picks the visible ones.
class CityView
  STREET_COLOR = { r: 58, g: 60, b: 66 }.freeze
  SIDEWALK_COLOR = { r: 104, g: 106, b: 108 }.freeze
  LINE_COLOR = { r: 214, g: 190, b: 110 }.freeze
  LINE_WIDTH = 8
  # Walls and roof of the buildings
  BUILDING_COLORS = {
    small: [
      [{ r: 142, g: 82, b: 66 }, { r: 172, g: 104, b: 84 }], [{ r: 128, g: 108, b: 84 }, { r: 164, g: 142, b: 112 }],
      [{ r: 98, g: 112, b: 92 }, { r: 126, g: 142, b: 116 }], [{ r: 124, g: 116, b: 122 }, { r: 156, g: 148, b: 154 }]
    ],
    big: [
      [{ r: 70, g: 88, b: 112 }, { r: 92, g: 114, b: 142 }], [{ r: 80, g: 82, b: 96 }, { r: 106, g: 108, b: 124 }],
      [{ r: 62, g: 98, b: 104 }, { r: 82, g: 126, b: 132 }]
    ]
  }.freeze
  # How far the walls stick out below the roof
  WALL_WIDTH = 10
  SHADOW_LENGTH = { small: 14, big: 30 }.freeze

  def initialize(city)
    # Later ones cover earlier ones
    @sprites = lines(city[:roads]) + city[:blocks].map { |block| solid(block, SIDEWALK_COLOR) } +
               city[:buildings].map { |building| shadow(building) } +
               city[:buildings].flat_map.with_index { |building, index| building_sprites(building, index) }
  end

  # The sprites that the camera sees, on a background in STREET_COLOR
  def sprites(camera)
    Geometry.find_all_intersect_rect(camera.view, @sprites).map { |sprite| camera.to_screen(sprite) }
  end

  private

  def solid(rect, color)
    { x: rect[:x], y: rect[:y], w: rect[:w], h: rect[:h], path: :solid, **color }
  end

  # A line in the middle of the big roads
  def lines(roads)
    roads.select { |road| road[:size] == :big }.map do |road|
      line = if road[:w] < road[:h]
               road.merge(x: road[:x] + ((road[:w] - LINE_WIDTH) / 2), w: LINE_WIDTH)
             else
               road.merge(y: road[:y] + ((road[:h] - LINE_WIDTH) / 2), h: LINE_WIDTH)
             end
      solid(line, LINE_COLOR)
    end
  end

  def shadow(building)
    length = SHADOW_LENGTH[building[:size]]
    moved = building.merge(x: building[:x] + length, y: building[:y] - length)
    solid(moved, { r: 0, g: 0, b: 0, a: 70 })
  end

  def building_sprites(building, index)
    colors = BUILDING_COLORS[building[:size]]
    # Neighbors come one after another, so skip around in the colors
    walls, roof = colors[(index * 7).idiv(3) % colors.size]
    roof_rect = {
      x: building[:x] + WALL_WIDTH, y: building[:y] + WALL_WIDTH,
      w: building[:w] - (WALL_WIDTH * 2), h: building[:h] - (WALL_WIDTH * 2)
    }
    [solid(building, walls), solid(roof_rect, roof)]
  end
end
