require 'tests/test_helper'
require 'app/escape'

describe Escape do
  let(:game) { Escape.new(city: { width: 4000, height: 2600, seed: 2 }, swarm_size: 40) }

  define_helper :play do |ticks|
    ticks.times do
      game.tick do
        # Nobody draws the shadow here
      end
      break if game.over?
    end
  end

  test 'starts on a road in the bottom left, with the exit in the top right' do
    assert.true! game.start[:x] < 2000 && game.start[:y] < 1300, "starts at #{game.start}"
    assert.true!(game.city[:roads].any? { |road| Geometry.inside_rect?({ **game.start, w: 0, h: 0 }, road) })
    assert.equal! game.exit_zone, { x: 3640, y: 2240, w: 360, h: 360 }
    assert.equal! game.swarm.units.size, 40
  end

  test 'units that get to the exit escape' do
    game.swarm.units.first(3).each do |unit|
      unit.merge!(x: 3980, y: 2580)
    end

    play(5)

    assert.equal! [game.escaped, game.lost, game.swarm.units.size], [3, 0, 37]
  end

  test 'units that the shadow reaches turn into blots' do
    unit = game.swarm.units.first
    play(150)
    lost_before = game.lost
    unit.merge!(x: 20, y: 600)

    play(5)

    assert.equal! game.lost, lost_before + 1
    assert.equal! game.blots.last.slice(:x, :y), { x: 20, y: 600 }
    # The shadow comes from the left there
    assert.true! game.blots.last[:angle].abs < 90, "splashes toward #{game.blots.last[:angle]}"
    assert.false!(game.swarm.units.any? { |other| other.equal?(unit) })
  end

  test 'is over when nobody is left' do
    play(6000)

    assert.true! game.over?
    assert.equal! [game.lost, game.escaped], [40, 0]
  end

  test 'most of a crowd that runs right away gets out' do
    game.swarm.move_to({ x: 3900, y: 2500 })

    play(6000)

    assert.true! game.over?
    assert.true! game.escaped > 30, "only #{game.escaped} of 40 escaped"
  end
end
