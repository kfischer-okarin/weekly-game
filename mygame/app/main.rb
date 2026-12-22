require 'app/camera'
require 'app/city_generator'
require 'app/city_view'
require 'app/debug_menu'
require 'app/game_map'
require 'app/swarm'

SCREEN = { x: 0, y: 0, w: 1280, h: 720 }.freeze
SWARM_SIZE = 400
# Another seed gives another city
CITY = { width: 10_240, height: 5760, seed: 1 }.freeze
ZOOM = 0.25

def tick(args)
  start_game if args.tick_count.zero? || $swarm.nil?

  $debug_menu.tick(args.inputs.keyboard)
  mouse = args.inputs.mouse
  $camera.tick(mouse)
  $swarm.move_to($camera.to_world(mouse)) if mouse.click

  $swarm.avoids_jams = $debug_menu.on?(:avoid_jams)
  $swarm.looks_ahead = $debug_menu.on?(:look_ahead)
  $swarm.tick
  render(args)
end

def start_game
  city = CityGenerator.new(**CITY).generate
  $city_view = CityView.new(city)
  map = GameMap.new(bounds: city[:bounds], walls: city[:buildings], view_distance: CityGenerator::MAX_BLOCK_SIZE)
  # On the first road, which leads through the whole city
  start = Geometry.rect_center_point(city[:roads].first)
  $swarm = Swarm.spawn(count: SWARM_SIZE, center: { x: start.x, y: start.y }, map: map)
  $camera = Camera.new(screen: SCREEN, world: city[:bounds], zoom: ZOOM, x: start.x, y: start.y)
  $debug_menu = DebugMenu.new(
    [
      { id: :simulation_state, label: 'Simulation state (moving, stopped)', on: false },
      { id: :ways, label: 'Ways to the target, jams in red', on: false },
      { id: :frame_rate, label: 'Frame rate', on: true },
      { id: :avoid_jams, label: 'Units avoid jams', on: true },
      { id: :look_ahead, label: 'Units look ahead', on: true }
    ]
  )
end

def render(args)
  outputs = args.outputs
  outputs.background_color = CityView::STREET_COLOR.values
  outputs.primitives << $city_view.sprites($camera)
  outputs.primitives << [way_lines, jam_markers] if $debug_menu.on?(:ways)
  outputs.primitives << target_marker($swarm.target) if $swarm.target
  draw_circle_target(args)
  outputs.primitives << unit_sprites
  outputs.primitives << {
    x: 20, y: 40, text: 'Click to lead the swarm, move the mouse to an edge to scroll, 0 for the debug menu',
    r: 235, g: 235, b: 235
  }
  outputs.primitives << $debug_menu.primitives(20, 680)
  outputs.debug << "FPS: #{args.gtk.current_framerate.to_sf}" if $debug_menu.on?(:frame_rate)
end

# From each moving unit to its next waypoint, and on from there to the target
def way_lines
  moving = $swarm.units.reject { |unit| unit[:arrived] }
  # There is only one waypoint per place
  waypoints = {}
  moving.each do |unit|
    waypoint = unit[:waypoint]
    while waypoint && !waypoints[[waypoint[:x], waypoint[:y]]]
      waypoints[[waypoint[:x], waypoint[:y]]] = waypoint
      waypoint = waypoint[:next]
    end
  end
  moving.map { |unit| line_between(unit, unit[:waypoint], { r: 120, g: 220, b: 255, a: 60 }) } +
    waypoints.values.select { |waypoint| waypoint[:next] }
             .map { |waypoint| line_between(waypoint, waypoint[:next], { r: 120, g: 220, b: 255 }) }
end

def line_between(start, goal, color)
  {
    x: $camera.screen_x(start[:x]), y: $camera.screen_y(start[:y]),
    x2: $camera.screen_x(goal[:x]), y2: $camera.screen_y(goal[:y]), **color
  }
end

# Bigger the more units stand there
def jam_markers
  $swarm.jams.map do |jam|
    size = [12 + (jam[:units] / 3), 40].min
    {
      x: $camera.screen_x(jam[:x]), y: $camera.screen_y(jam[:y]), w: size, h: size, anchor_x: 0.5, anchor_y: 0.5,
      path: :circle, r: 240, g: 50, b: 40, a: 110
    }
  end
end

def target_marker(target)
  {
    x: $camera.screen_x(target[:x]), y: $camera.screen_y(target[:y]), w: 10, h: 10, anchor_x: 0.5, anchor_y: 0.5,
    path: :solid, r: 240, g: 200, b: 60, angle: 45
  }
end

# A white circle in the render target :circle, for sprites to tint. Twice as big
# as the units on the screen, so scaling it down smooths its edge.
def draw_circle_target(args)
  size = (Swarm::UNIT_SIZE * ZOOM * 2).ceil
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

def unit_sprites
  show_state = $debug_menu.on?(:simulation_state)
  size = Swarm::UNIT_SIZE * ZOOM
  Geometry.find_all_intersect_rect($camera.view, $swarm.units).map do |unit|
    {
      x: $camera.screen_x(unit[:x]), y: $camera.screen_y(unit[:y]), w: size, h: size, anchor_x: 0.5, anchor_y: 0.5,
      path: :circle, **unit_color(unit, show_state)
    }
  end
end

def unit_color(unit, show_state)
  return { r: 240, g: 236, b: 224 } unless show_state

  unit[:arrived] ? { r: 90, g: 160, b: 255 } : { r: 120, g: 240, b: 140 }
end

module GameCli
  def self.state
    {
      target: $swarm&.target,
      arrived: $swarm&.units&.count { |unit| unit[:arrived] },
      overlapping_pairs: $swarm&.overlapping_pairs&.size,
      units_in_walls: $swarm&.units_in_walls&.size,
      camera: $camera && { x: $camera.x.round, y: $camera.y.round }
    }
  end
end
