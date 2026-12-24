require 'app/city_generator'
require 'app/game_map'
require 'app/shadow'
require 'app/swarm'

# One round of the game: a crowd has to get through the city to the exit in the
# top right, while a shadow spreads from the bottom left. The shadow turns
# everyone it reaches into a blot.
class Escape
  EXIT_SIZE = 360
  # In how many ticks each unit gets checked once for shadow and exit
  CHECK_INTERVAL = 4

  attr_reader :city, :swarm, :shadow, :exit_zone, :start, :escaped, :ticks
  # Where units died: x, y, the :tick, the :angle in degrees away from the edge of
  # the shadow, and a :size around 1 to make them look different
  attr_reader :blots

  # city is a Hash with :width, :height and :seed, see CityGenerator
  def initialize(city:, swarm_size:)
    @city = CityGenerator.new(**city).generate
    bounds = @city[:bounds]
    map = GameMap.new(bounds: bounds, walls: @city[:buildings], view_distance: CityGenerator::MAX_BLOCK_SIZE)
    @start = point_on_big_road(bounds[:w] / 4, bounds[:h] / 4)
    @swarm = Swarm.spawn(count: swarm_size, center: @start, map: map)
    @swarm.units.each_with_index do |unit, index|
      unit[:check_turn] = index % CHECK_INTERVAL
    end
    @shadow = Shadow.new(
      bounds: bounds, buildings: @city[:buildings], sources: shadow_sources(bounds), seed: city[:seed]
    )
    @exit_zone = {
      x: bounds[:x] + bounds[:w] - EXIT_SIZE, y: bounds[:y] + bounds[:h] - EXIT_SIZE, w: EXIT_SIZE, h: EXIT_SIZE
    }
    @escaped = 0
    @blots = []
    @ticks = 0
  end

  # Yields the index and darkness of each cell of the shadow that got darker
  def tick(&block)
    @ticks += 1
    @shadow.tick(&block)
    @swarm.tick
    check_units
  end

  def lost
    @blots.size
  end

  def over?
    @swarm.units.empty?
  end

  private

  # The place in the middle of a big road that is closest to x, y
  def point_on_big_road(x, y)
    big_roads = @city[:roads].select { |road| road[:size] == :big }
    points = big_roads.map { |road| closest_point_on(road, x, y) }
    points.min_by { |point| Geometry.distance(point, { x: x, y: y }) }
  end

  def closest_point_on(road, x, y)
    if road[:w] < road[:h]
      { x: road[:x] + (road[:w] / 2), y: y.clamp(road[:y], road[:y] + road[:h]) }
    else
      { x: x.clamp(road[:x], road[:x] + road[:w]), y: road[:y] + (road[:h] / 2) }
    end
  end

  # The left and the bottom edge of the bottom left quarter
  def shadow_sources(bounds)
    [
      { x: bounds[:x], y: bounds[:y], w: 1, h: bounds[:h] / 2 },
      { x: bounds[:x], y: bounds[:y], w: bounds[:w] / 2, h: 1 }
    ]
  end

  def check_units
    due = @swarm.units.select { |unit| unit[:check_turn] == @ticks % CHECK_INTERVAL }
    saved = due.select { |unit| Geometry.inside_rect?({ x: unit[:x], y: unit[:y], w: 0, h: 0 }, @exit_zone) }
    caught = (due - saved).select { |unit| @shadow.deadly_at?(unit[:x], unit[:y]) }
    @escaped += saved.size
    @blots.concat(caught.map { |unit| blot_of(unit) })
    @swarm.remove(saved + caught)
  end

  def blot_of(unit)
    {
      x: unit[:x], y: unit[:y], tick: @ticks,
      angle: @shadow.direction_away(unit[:x], unit[:y]) || rand(360), size: 0.8 + (rand * 0.5)
    }
  end
end
