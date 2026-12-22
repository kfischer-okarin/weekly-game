require 'app/game_map'
require 'app/swarm'

SCREEN = { x: 0, y: 0, w: 1280, h: 720 }.freeze
SWARM_SIZE = 400
# A wall down the middle with a gap two units wide, too narrow for their personal space
WALL_GAP = { y: 340, h: 40 }.freeze
WALLS = [
  { x: 624, y: 0, w: 32, h: WALL_GAP[:y] },
  { x: 624, y: WALL_GAP[:y] + WALL_GAP[:h], w: 32, h: 720 - WALL_GAP[:y] - WALL_GAP[:h] }
].freeze

def tick(args)
  $swarm = nil if args.tick_count.zero?
  $swarm ||= Swarm.spawn(count: SWARM_SIZE, center: { x: 320, y: 360 }, map: GameMap.new(bounds: SCREEN, walls: WALLS))

  mouse = args.inputs.mouse
  $swarm.move_to({ x: mouse.x, y: mouse.y }) if mouse.click

  $swarm.tick
  render(args, $swarm)
end

def render(args, swarm)
  args.outputs.background_color = [30, 30, 40]
  args.outputs.sprites << swarm.map.walls.map { |wall| wall.merge(path: :solid, r: 90, g: 90, b: 100) }
  render_target_marker(args, swarm.target) if swarm.target
  draw_circle_target(args)
  args.outputs.sprites << swarm.units.map { |unit| unit_sprite(unit) }
  args.outputs.labels << { x: 20, y: 40, text: 'Click to lead the swarm', r: 220, g: 220, b: 220 }
  args.outputs.debug << "FPS: #{args.gtk.current_framerate.to_sf}"
end

def render_target_marker(args, target)
  args.outputs.sprites << {
    x: target[:x], y: target[:y], w: 10, h: 10, anchor_x: 0.5, anchor_y: 0.5,
    path: :solid, r: 240, g: 200, b: 60, angle: 45
  }
end

# A white circle in the render target :circle, for sprites to tint. Twice as big
# as the units, so scaling it down smooths its edge.
def draw_circle_target(args)
  size = Swarm::UNIT_SIZE * 2
  radius = size / 2
  target = args.outputs[:circle]
  target.w = size
  target.h = size
  # Transparent white: black would darken the smoothed edge
  target.background_color = [255, 255, 255, 0]
  target.sprites << Array.new(size) do |row|
    half_width = Math.sqrt((radius**2) - ((row + 0.5 - radius)**2))
    { x: radius - half_width, y: row, w: half_width * 2, h: 1, path: :solid, r: 255, g: 255, b: 255 }
  end
end

def unit_sprite(unit)
  color = unit[:arrived] ? { r: 90, g: 160, b: 230 } : { r: 120, g: 220, b: 140 }
  {
    x: unit[:x], y: unit[:y], w: Swarm::UNIT_SIZE, h: Swarm::UNIT_SIZE, anchor_x: 0.5, anchor_y: 0.5,
    path: :circle, **color
  }
end

module GameCli
  def self.state
    {
      target: $swarm&.target,
      arrived: $swarm&.units&.count { |unit| unit[:arrived] },
      overlapping_pairs: $swarm&.overlapping_pairs&.size,
      units_in_walls: $swarm&.units_in_walls&.size
    }
  end
end
