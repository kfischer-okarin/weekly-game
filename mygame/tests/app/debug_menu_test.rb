require 'tests/test_helper'
require 'app/debug_menu'

describe DebugMenu do
  let(:menu) do
    DebugMenu.new([{ id: :paths, label: 'Paths', on: false }, { id: :fps, label: 'FPS', on: true }])
  end

  define_helper :press do |key|
    menu.tick({ key_down: { zero: key == :zero, one: key == :one, two: key == :two } })
  end

  test 'opens and closes with 0' do
    assert.empty! menu.primitives(0, 720)

    press(:zero)
    texts = menu.primitives(0, 720).map { |primitive| primitive[:text].to_s }
    assert.true!(texts.any? { |text| text.include?('Paths') })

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
