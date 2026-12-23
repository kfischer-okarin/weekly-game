require 'tests/test_helper'
require 'app/visibility_graph'

describe VisibilityGraph do
  let(:bounds) { { x: 0, y: 0, w: 400, h: 300 } }

  define_helper :graph_around do |walls|
    VisibilityGraph.new(bounds: bounds, walls: walls, radius: 8)
  end

  # The waypoints that someone passes on the way, the target included
  define_helper :way do |graph, position, target|
    routes = graph.routes_to(target)
    waypoints = []
    while position && position.slice(:x, :y) != target && waypoints.size < 10
      position = routes.next_waypoint(position)
      waypoints << position&.slice(:x, :y)
    end
    waypoints
  end

  test 'has a point just off every wall corner that is inside the bounds' do
    graph = graph_around([{ x: 100, y: 0, w: 50, h: 200 }])

    assert.equal! graph.points, [{ x: 91, y: 209 }, { x: 159, y: 209 }]
  end

  test 'goes straight to the target when nothing is in the way' do
    graph = graph_around([{ x: 100, y: 0, w: 50, h: 200 }])

    assert.equal! way(graph, { x: 50, y: 250 }, { x: 300, y: 250 }), [{ x: 300, y: 250 }]
  end

  test 'goes around a wall along its corners' do
    graph = graph_around([{ x: 100, y: 0, w: 50, h: 200 }])

    assert.equal! way(graph, { x: 50, y: 50 }, { x: 300, y: 50 }),
                  [{ x: 91, y: 209 }, { x: 159, y: 209 }, { x: 300, y: 50 }]
  end

  test 'takes the shorter way around' do
    graph = graph_around([{ x: 100, y: 100, w: 50, h: 100 }])

    assert.equal! way(graph, { x: 50, y: 120 }, { x: 200, y: 120 }),
                  [{ x: 91, y: 91 }, { x: 159, y: 91 }, { x: 200, y: 120 }]
  end

  test 'knows the length of the way that is left' do
    graph = graph_around([{ x: 100, y: 0, w: 50, h: 200 }])

    waypoint = graph.routes_to({ x: 159, y: 109 }).next_waypoint({ x: 50, y: 50 })

    assert.equal! waypoint[:distance], 168
  end

  test 'finds the way for a circle that touches a corner diagonally' do
    graph = graph_around([{ x: 100, y: 0, w: 50, h: 200 }])

    assert.equal! way(graph, { x: 94, y: 206 }, { x: 300, y: 50 }).last, { x: 300, y: 50 }
  end

  test 'finds the way to a target that touches a corner diagonally' do
    graph = graph_around([{ x: 100, y: 0, w: 50, h: 200 }])
    routes = graph.routes_to({ x: 156, y: 206 })

    waypoint = routes.next_waypoint({ x: 50, y: 50 })

    assert.equal! waypoint&.slice(:x, :y), { x: 91, y: 209 }
  end

  test 'finds the way through several walls' do
    graph = graph_around([{ x: 100, y: 0, w: 20, h: 250 }, { x: 200, y: 50, w: 20, h: 250 }])

    assert.equal! way(graph, { x: 50, y: 50 }, { x: 300, y: 250 }),
                  [{ x: 91, y: 259 }, { x: 129, y: 259 }, { x: 191, y: 41 }, { x: 229, y: 41 }, { x: 300, y: 250 }]
  end

  test 'goes through gaps only when the circle fits' do
    fitting = graph_around([{ x: 100, y: 0, w: 20, h: 100 }, { x: 100, y: 116, w: 20, h: 184 }])
    too_narrow = graph_around([{ x: 100, y: 0, w: 20, h: 100 }, { x: 100, y: 113, w: 20, h: 187 }])

    assert.equal! way(fitting, { x: 50, y: 50 }, { x: 300, y: 50 }).last, { x: 300, y: 50 }
    assert.equal! way(too_narrow, { x: 50, y: 50 }, { x: 300, y: 50 }), [nil]
  end
end
