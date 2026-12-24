# Shows a part of a world bigger than the screen, and scrolls smoothly when the
# mouse is near an edge of the screen, or with keys.
class Camera
  # How close to the edge of the screen the mouse starts to scroll, in pixels
  EDGE_SIZE = 90
  # In pixels per tick, with the mouse right at the edge or a key held down
  MAX_SCROLL_SPEED = 14
  # Which share of the difference to the wanted speed it changes per tick
  SMOOTHNESS = 0.1

  # Center of the visible part, in the world
  attr_reader :x, :y, :zoom

  # screen and world are rects. A zoom of 0.25 shows things at a quarter of
  # their size.
  def initialize(screen:, world:, zoom:, x:, y:)
    @screen = screen
    @world = world
    @zoom = zoom
    @speed_x = 0.0
    @speed_y = 0.0
    @x = x
    @y = y
    stay_in_world
  end

  # key_direction is where the held keys lead, with a length of 1, or nil. Keys
  # win over the mouse, which may just happen to be at an edge.
  def tick(mouse, key_direction = nil)
    # Until it moves for the first time, the mouse seems to be in a corner
    @first_mouse_position ||= [mouse.x, mouse.y]
    @mouse_moved ||= @first_mouse_position != [mouse.x, mouse.y]

    wanted_x, wanted_y = key_direction ? key_speeds(key_direction) : mouse_speeds(mouse)
    @speed_x += (wanted_x - @speed_x) * SMOOTHNESS
    @speed_y += (wanted_y - @speed_y) * SMOOTHNESS
    @x += @speed_x / @zoom
    @y += @speed_y / @zoom
    stay_in_world
  end

  # The visible part of the world
  def view
    width = @screen[:w] / @zoom
    height = @screen[:h] / @zoom
    { x: @x - (width / 2), y: @y - (height / 2), w: width, h: height }
  end

  def to_world(point)
    { x: @x + ((point.x - (@screen[:w] / 2)) / @zoom), y: @y + ((point.y - (@screen[:h] / 2)) / @zoom) }
  end

  # The same Hash with its position and size on the screen
  def to_screen(thing)
    on_screen = thing.merge(x: screen_x(thing[:x]), y: screen_y(thing[:y]))
    if thing[:w]
      on_screen[:w] = thing[:w] * @zoom
      on_screen[:h] = thing[:h] * @zoom
    end
    on_screen
  end

  def screen_x(world_x)
    ((world_x - @x) * @zoom) + (@screen[:w] / 2)
  end

  def screen_y(world_y)
    ((world_y - @y) * @zoom) + (@screen[:h] / 2)
  end

  private

  def key_speeds(direction)
    [direction.x * MAX_SCROLL_SPEED, direction.y * MAX_SCROLL_SPEED]
  end

  def mouse_speeds(mouse)
    return [0, 0] unless @mouse_moved && mouse.has_focus

    [edge_speed(mouse.x, @screen[:w]), edge_speed(mouse.y, @screen[:h])]
  end

  # Faster the closer the mouse is to the edge
  def edge_speed(position, size)
    if position < EDGE_SIZE
      -MAX_SCROLL_SPEED * closeness(position)
    elsif position > size - EDGE_SIZE
      MAX_SCROLL_SPEED * closeness(size - position)
    else
      0
    end
  end

  def closeness(distance_to_edge)
    1 - (distance_to_edge.clamp(0, EDGE_SIZE) / EDGE_SIZE)
  end

  def stay_in_world
    x = within_world(@x, :x, :w)
    y = within_world(@y, :y, :h)
    @speed_x = 0.0 if x != @x
    @speed_y = 0.0 if y != @y
    @x = x
    @y = y
  end

  # Centered when the world is smaller than the screen
  def within_world(position, axis, size)
    half_view = @screen[size] / @zoom / 2
    low = @world[axis] + half_view
    high = @world[axis] + @world[size] - half_view
    low > high ? (low + high) / 2 : position.clamp(low, high)
  end
end
