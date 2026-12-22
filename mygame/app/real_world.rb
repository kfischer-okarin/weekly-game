# Converts values from the real world, e.g. from research about crowds, into the
# units of the simulation.
#
# This only gives sensible values to start from. What matters is that the game is
# fun and feels good, so change values based on it whenever that helps.
#
# Units are 16 pixels wide and stand for people of 0.48 meters (Weidmann 1993,
# as used by van Toll et al. 2012). At this scale they walk about four times as
# fast as people do. One way to look at it is that time runs four times faster,
# so everything that takes time is four times shorter here.
module RealWorld
  extend self

  PIXELS_PER_METER = 16 / 0.48
  TIME_FACTOR = 4
  TICKS_PER_SECOND = 60

  def meters(meters)
    meters * PIXELS_PER_METER
  end

  # A duration in ticks
  def seconds(seconds)
    seconds * TICKS_PER_SECOND / TIME_FACTOR
  end
end
