# My Game

## How to checkout the game
1. Extract the DragonRuby version you want to use somewhere
2. Delete original `mygame` folder (or alternatively rename it into `mygame-template` if you want to keep the files around)
3. Clone your game (this repository) via git
4. Copy the DragonRuby engine into your game repository (don't forget the hidden `.dragonruby` folder)

## How to update the DragonRuby version
1. Execute following command in your repository
   ```sh
   git clean -f -x -d
   ```
   This will recursively delete all unknown & ignored files in your repository (i.e. the engine).

   Be aware that this might also delete all other ignored files in your repository (like maybe save games) - so if you want
   to keep anything make sure that you backup those files first
2. Copy the new version of the DragonRuby engine into your game repository (don't forget the hidden `.dragonruby` folder)

## How to drive the running game from the shell
`scripts/game` starts its own instance of the game and controls it through the development web server. Run it without
arguments for the full list of commands.

```sh
scripts/game start              # or --headless: no window (not with shaders)
scripts/game press-key r w+d    # keyboard keys, through the engine's input path; + presses keys together
scripts/game press-key --hold 30 left_arrow   # for 30 ticks
scripts/game press-button right a             # controller buttons, --hold works here, too
scripts/game click 640,360      # mouse, in game coordinates, with --button right and --hold if needed
scripts/game move-mouse 1279,360              # leaves the mouse there
scripts/game wait-until 'Kernel.tick_count > 600'
scripts/game state
scripts/game screenshot menu/01-open
scripts/game pixel menu/01-open 640,360
scripts/game stop
```

`doctor` also reports when the game has written an error to `errors/last.txt` since the start.

The instance runs from a copy of the project in `/tmp/dragonruby-game-instances-<user id>/snapshots`, which `start` brings up
to date. So you can go on editing while it runs, but it does not reload changed files: `stop` it and `start` it again.
`start` and `doctor` say when the project has changed since the copy was made. Files the instance saves stay in the copy
until the next `start`, except for screenshots, which are moved to `mygame/tmp/game/screenshots`.

The instance gets a random unused port from 9100 to 9199, so it does not get in the way of a game you start yourself,
which uses `webserver.port` from `mygame/metadata/cvars.txt`. The script remembers the port, so later commands find it.
To choose the port, put `--port` before `start`: `scripts/game --port 9012 start`. The script passes the port to the
engine through `mygame/user_cvars.txt` in the copy, which DragonRuby reads after `metadata/cvars.txt` (undocumented,
checked in DragonRuby 7.24).

Each folder can have one instance. At most three may run at once, counting all folders whose `scripts/game` started one;
set the environment variable `GAME_MAX_INSTANCES` to change that. An instance that uses more than 2048 MB of memory gets
stopped, and the next command says so; `GAME_MAX_MEMORY_MB` changes that limit. Games you start yourself do not count and
are not watched.

### Working together in your open game
Start the game as usual with `./dragonruby`, and Claude Code can show you things in it: with `--attach` before a command,
`scripts/game` uses that game instead of its own instance, e.g. `scripts/game --attach click 640,360` or
`scripts/game --attach screenshot bug/01`. Every command except `start` and `stop` works that way. It looks for the game
on `webserver.port`; add `--port N` when yours listens on another port.

It needs `curl`, `jq`, `lsof`, `rsync` and `python3`.

### Game hooks
The game can define an optional top-level `GameCli` module:

```ruby
module GameCli
  # Added to what `scripts/game state` prints
  def self.state
    { scene: $game.class.name }
  end

  # Called by `scripts/game reset <name>` after the game restarted from tick 0
  def self.setup(name)
    case name
    when :empty_level then $game.enemies.clear
    else raise "Unknown setup #{name}"
    end
  end
end
```
