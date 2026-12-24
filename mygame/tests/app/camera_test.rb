require 'tests/test_helper'
require 'app/camera'

describe Camera do
  let(:camera) do
    Camera.new(screen: { x: 0, y: 0, w: 1280, h: 720 }, world: { x: 0, y: 0, w: 10_000, h: 6000 }, zoom: 0.25,
               x: 5000, y: 3000)
  end

  define_helper :mouse_at do |x, y, has_focus = true|
    { x: x, y: y, has_focus: has_focus }
  end

  define_helper :tick_with do |mouse, ticks|
    camera.tick(mouse_at(640, 360))
    ticks.times do
      camera.tick(mouse)
    end
  end

  test 'converts between screen and world' do
    assert.equal! camera.to_world({ x: 640, y: 360 }), { x: 5000, y: 3000 }
    assert.equal! camera.to_world({ x: 740, y: 360 }), { x: 5400, y: 3000 }
    assert.equal! camera.to_screen({ x: 5400, y: 3000, w: 40, h: 80 }), { x: 740, y: 360, w: 10, h: 20 }
  end

  test 'stays where it is while the mouse is away from the edges' do
    tick_with(mouse_at(300, 300), 60)

    assert.equal! [camera.x, camera.y], [5000, 3000]
  end

  test 'scrolls toward the edge that the mouse is at' do
    tick_with(mouse_at(1279, 360), 30)

    assert.true! camera.x > 5200, "x is #{camera.x}"
    assert.equal! camera.y, 3000
  end

  test 'scrolls diagonally in a corner' do
    tick_with(mouse_at(0, 0), 30)

    assert.true! camera.x < 4800 && camera.y < 2800, "at #{camera.x}, #{camera.y}"
  end

  test 'starts and stops smoothly' do
    tick_with(mouse_at(1279, 360), 1)
    first_step = camera.x - 5000
    30.times do
      camera.tick(mouse_at(1279, 360))
    end
    before = camera.x
    camera.tick(mouse_at(640, 360))
    last_steps = camera.x - before

    assert.true! first_step.positive? && first_step < 10, "first step #{first_step}"
    assert.true! last_steps > 20, "stopped at once after #{last_steps}"
  end

  test 'stays inside the world' do
    tick_with(mouse_at(1279, 719), 600)

    assert.equal! [camera.x, camera.y], [10_000 - 2560, 6000 - 1440]
  end

  test 'does not scroll before the mouse has moved' do
    30.times do
      camera.tick(mouse_at(0, 0))
    end

    assert.equal! [camera.x, camera.y], [5000, 3000]
  end

  test 'scrolls where the keys lead, even with the mouse at another edge' do
    camera.tick(mouse_at(640, 360))
    30.times do
      camera.tick(mouse_at(0, 360), { x: 1, y: 0 })
    end

    assert.true! camera.x > 5200, "x is #{camera.x}"
    assert.equal! camera.y, 3000
  end

  test 'does not scroll while the mouse is outside of the window' do
    tick_with(mouse_at(1279, 360, false), 30)

    assert.equal! camera.x, 5000
  end
end
