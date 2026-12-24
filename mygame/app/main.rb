require 'app/camera'
require 'app/city_view'
require 'app/debug_menu'
require 'app/escape'
require 'app/shadow_view'

SCREEN = { x: 0, y: 0, w: 1280, h: 720 }.freeze
SWARM_SIZE = 400
# Another seed gives another city, and another shadow
CITY = { width: 10_240, height: 5760, seed: 1 }.freeze
ZOOM = 0.25

def tick(args)
  $debug_menu ||= new_debug_menu
  start_game if args.tick_count.zero? || $game.nil? || args.inputs.keyboard.key_down.r

  $debug_menu.tick(args.inputs.keyboard)
  mouse = args.inputs.mouse
  # Arrow keys and WASD
  $camera.tick(mouse, args.inputs.keyboard.directional_vector)
  $game.swarm.move_to($camera.to_world(mouse)) if mouse.click && !$game.over?

  $game.swarm.avoids_jams = $debug_menu.on?(:avoid_jams)
  $game.swarm.looks_ahead = $debug_menu.on?(:look_ahead)
  $game.tick do |index, darkness|
    $shadow_view.change(index, darkness)
  end
  render(args)
end

def new_debug_menu
  DebugMenu.new(
    [
      { id: :simulation_state, label: 'Simulation state (moving, stopped)', on: false },
      { id: :ways, label: 'Ways to the target, jams in red', on: false },
      { id: :frame_rate, label: 'Frame rate', on: true },
      { id: :avoid_jams, label: 'Units avoid jams', on: true },
      { id: :look_ahead, label: 'Units look ahead', on: true }
    ]
  )
end

def start_game
  $game = Escape.new(city: CITY, swarm_size: SWARM_SIZE)
  bounds = $game.city[:bounds]
  $city_view = CityView.new($game.city)
  $shadow_view = ShadowView.new(shadow: $game.shadow, bounds: bounds, unit_size: Swarm::UNIT_SIZE)
  $camera = Camera.new(screen: SCREEN, world: bounds, zoom: ZOOM, x: $game.start[:x], y: $game.start[:y])
end

def render(args)
  outputs = args.outputs
  outputs.background_color = CityView::STREET_COLOR.values
  # Twice as big as they get on the screen, so scaling them down smooths their edges
  draw_circle_target(args, :circle, (Swarm::UNIT_SIZE * ZOOM * 2).ceil)
  draw_circle_target(args, :blot, (Swarm::UNIT_SIZE * ZOOM * 6).ceil)
  outputs.primitives << $city_view.sprites($camera)
  outputs.primitives << exit_primitives
  outputs.primitives << [way_lines, jam_markers] if $debug_menu.on?(:ways)
  outputs.primitives << target_marker($game.swarm.target) if $game.swarm.target
  outputs.primitives << unit_sprites
  $shadow_view.draw(args, $camera, $game.blots, $game.ticks)
  outputs.primitives << score_primitives
  outputs.primitives << game_over_primitives if $game.over?
  outputs.primitives << $debug_menu.primitives(20, 680)
  outputs.debug << "FPS: #{args.gtk.current_framerate.to_sf}" if $debug_menu.on?(:frame_rate)
end

# Glows brighter and darker
def exit_primitives
  zone = $camera.to_screen($game.exit_zone)
  glow = 70 + (30 * Math.sin($game.ticks / 20))
  [
    zone.merge(path: :solid, r: 90, g: 255, b: 150, a: glow),
    label(zone[:x] + (zone[:w] / 2), zone[:y] + (zone[:h] / 2), 'EXIT', 26)
  ]
end

# From each moving unit to its next waypoint, and on from there to the target
def way_lines
  moving = $game.swarm.units.reject { |unit| unit[:arrived] }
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
  $game.swarm.jams.map do |jam|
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

# A white circle that fills the render target with that name, for sprites to tint
def draw_circle_target(args, name, size)
  radius = size / 2
  target = args.outputs[name]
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
  Geometry.find_all_intersect_rect($camera.view, $game.swarm.units).map do |unit|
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

def score_primitives
  score = "In the city #{$game.swarm.units.size}    Escaped #{$game.escaped}    Lost #{$game.lost}"
  help = 'Click to lead them to the exit in the top right. ' \
         'Scroll with the mouse at an edge, arrow keys or WASD. R starts again.'
  [
    dark_box(420, 676, 440, 36, 150), label(640, 694, score, 22),
    dark_box(0, 0, 1280, 32, 150), label(640, 16, help, 18)
  ]
end

def game_over_primitives
  result = $game.escaped.zero? ? 'The shadow took everyone' : "#{$game.escaped} of #{SWARM_SIZE} escaped"
  [dark_box(340, 290, 600, 140, 210), label(640, 385, result, 40), label(640, 330, 'Press R to try again', 22)]
end

def dark_box(x, y, width, height, alpha)
  { x: x, y: y, w: width, h: height, path: :solid, r: 0, g: 0, b: 0, a: alpha }
end

def label(x, y, text, size)
  { x: x, y: y, text: text, size_px: size, anchor_x: 0.5, anchor_y: 0.5, r: 240, g: 240, b: 240 }
end

module GameCli
  def self.state
    return {} unless $game

    {
      ticks: $game.ticks,
      target: $game.swarm.target,
      in_city: $game.swarm.units.size,
      escaped: $game.escaped,
      lost: $game.lost,
      shadow: $game.shadow.progress.round(3),
      camera: { x: $camera.x.round, y: $camera.y.round }
    }
  end
end
