# A menu to turn things on and off that only help with development. The 0 key
# opens and closes it, the other number keys switch its toggles while it is
# open. What is on stays on when the menu is closed.
class DebugMenu
  KEYS = %i[one two three four five six seven eight nine].freeze
  LINE_HEIGHT = 26
  WIDTH = 420

  # toggles are Hashes with an :id, a :label and whether it is :on, in the order
  # of their number keys
  def initialize(toggles)
    @toggles = toggles
    @open = false
  end

  def tick(keyboard)
    @open = !@open if keyboard.key_down.zero
    return unless @open

    @toggles.zip(KEYS).each do |toggle, key|
      toggle[:on] = !toggle[:on] if keyboard.key_down.send(key)
    end
  end

  def on?(toggle_id)
    @toggles.any? { |toggle| toggle[:id] == toggle_id && toggle[:on] }
  end

  # What to draw, with the top left corner of the menu at x, y
  def primitives(x, y)
    return [] unless @open

    height = ((@toggles.size + 1) * LINE_HEIGHT) + 20
    background = { x: x, y: y - height, w: WIDTH, h: height, path: :solid, r: 0, g: 0, b: 0, a: 200 }
    toggle_lines = @toggles.each_with_index.map { |toggle, index| toggle_line(toggle, x, y, index + 1) }
    [background, line('Debug menu (0 closes it)', x, y, 0, 160), *toggle_lines]
  end

  private

  def toggle_line(toggle, x, y, number)
    text = "#{number}  [#{toggle[:on] ? 'x' : ' '}]  #{toggle[:label]}"
    line(text, x, y, number, toggle[:on] ? 255 : 190)
  end

  def line(text, x, y, index, brightness)
    {
      x: x + 12, y: y - 10 - (index * LINE_HEIGHT), text: text, size_px: 20,
      r: brightness, g: brightness, b: brightness
    }
  end
end
