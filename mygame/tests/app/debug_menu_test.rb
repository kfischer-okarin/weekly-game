require 'tests/test_helper'
require 'app/debug_menu'

describe DebugMenu do
  let(:menu) do
    DebugMenu.new([{ id: :paths, label: 'Paths', on: false }, { id: :fps, label: 'FPS', on: true }])
  end

  define_helper :press do |key|
    key_down = a_mock do
      %i[zero one two].each do |name|
        responding_to(name) { always_returning name == key }
      end
    end
    menu.tick(a_mock { responding_to(:key_down) { always_returning key_down } })
  end

  test 'opens and closes with 0' do
    assert.empty! menu.primitives(0, 720)

    press(:zero)
    assert.true! menu.primitives(0, 720).any? { |primitive| primitive[:text].to_s.include?('Paths') }

    press(:zero)
    assert.empty! menu.primitives(0, 720)
  end

  test 'switches the toggles with the number keys while it is open' do
    press(:zero)
    press(:one)
    press(:two)

    assert.true! menu.on?(:paths)
    assert.false! menu.on?(:fps)
  end

  test 'ignores the number keys while it is closed' do
    press(:one)

    assert.false! menu.on?(:paths)
  end

  test 'keeps toggles on when it gets closed' do
    press(:zero)
    press(:one)
    press(:zero)

    assert.true! menu.on?(:paths)
  end
end
