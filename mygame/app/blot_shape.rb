# A random blot with a fuzzy, uneven outline. Its front, to the right, is more
# ragged than its back.
class BlotShape
  # Width and height of its picture in pixels
  SIZE = 32
  # How wide its edge is, over which it fades out. This and the ones below are
  # shares of half its size.
  FUZZINESS = 0.65
  RADIUS = 0.48
  # By how much the outline goes in and out at most
  UNEVENNESS_BACK = 0.08
  UNEVENNESS_FRONT = 0.22
  # The outline is made of waves, with this many of them around the blot
  WAVES = [2, 3, 5, 7].freeze

  def initialize(random)
    @waves = WAVES.map { |count| { count: count, start: random.rand * 2 * Math::PI } }
  end

  # How opaque each pixel is, from 0 to 1, row by row
  def opacities
    Array.new(SIZE * SIZE) do |index|
      opacity_at(from_center(index % SIZE), from_center(index.idiv(SIZE)))
    end
  end

  private

  # From -1 to 1
  def from_center(pixel)
    ((pixel + 0.5) / (SIZE / 2)) - 1
  end

  def opacity_at(x, y)
    distance = Math.sqrt((x * x) + (y * y))
    share = (((outline_at(Math.atan2(y, x)) - distance) / FUZZINESS) + 0.5).clamp(0.0, 1.0)
    share * share * (3 - (2 * share))
  end

  # How far the outline is from the center in that direction
  def outline_at(angle)
    front = (1 + Math.cos(angle)) / 2
    unevenness = UNEVENNESS_BACK + ((UNEVENNESS_FRONT - UNEVENNESS_BACK) * front)
    heights = @waves.map { |wave| Math.sin((angle * wave[:count]) + wave[:start]) }
    RADIUS + (unevenness * heights.sum / @waves.size)
  end
end
