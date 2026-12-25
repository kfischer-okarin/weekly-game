# What scripts/game shows about the game, see README.md
module GameCli
  def self.state
    return {} unless $game

    {
      ticks: $game.ticks,
      target: $game.swarm.target,
      in_city: $game.swarm.units.size,
      escaped: $game.escaped,
      lost: $game.lost,
      shadow: $game.shadow.progress.round(3),
      camera: { x: $camera.x.round, y: $camera.y.round }
    }
  end
end
