# Harness backlog

Friction that came up while Claude Code worked on this game: with the test runner, `scripts/game`, the docs and the instructions, not with the game itself. Each item says whether it belongs in the template, `kfischer-okarin/dragonruby-template`, too. All of it was seen with DragonRuby 7.24 on macOS.

| | Item | Backport to the template? |
|---|---|---|
| 1 | The user's open game loads half-finished files | Yes |
| 2 | Measuring without a window | Yes, the runner; the measurements belong to the game |
| 3 | A game window that does not take the keyboard focus | Yes |

## 1. The user's open game loads half-finished files

DragonRuby reloads every file as soon as it is saved. While a person plays the game in a window and an agent edits several files in the same folder, the open game loads states in between that do not fit together; that broke it twice here. Instances from `scripts/game start` run from a snapshot and do not have this problem, but a game opened with `./dragonruby` still does. Two ways out. Either the person's game runs from a snapshot, too, and a command such as `scripts/game update` brings over all changed files at once when the agent is done; that needs room for a second instance per folder. Or the agent edits in a private copy (`rsync` without `.git`, `samples`, `docs`, `logs` and `mygame/tmp`) and copies the finished files back, as it did here so far. That has two traps: RuboCop silently reports nothing for the copy, apparently because its path contains a `tmp` folder, so lint in the project itself; and the copy can go stale when the person changes files in the meantime. **Template: yes,** this happens in every game where someone plays while an agent works.

## 2. Measuring without a window

Balancing and performance questions ("how many escape?", "how long does a tick take?", "did this change the behavior?") always needed the same throwaway script: load the game classes in a file under `mygame/tmp/`, use a fixed seed, run N ticks as fast as possible, print numbers. The tests are no good place for that, and `./run-tests` cannot run twice at the same time, because every run writes `logs/tests.log`. A `scripts/probe <file>` could run such a file through `./dragonruby mygame --test`, with a log per run, and print only the lines the probe asked for. A second part that was written from scratch each time is timing methods: wrap them with `alias_method` and `define_method`, keep a stack to separate a method's own time from that of the methods it calls, and compare with a run without the wrappers, because wrapping methods that run thousands of times per tick distorts the result a lot. Headless frame rates are no good measure, but the time per tick in Ruby is. **Template: yes for the runner and the timing helper.** What gets measured (jams, trips, rounds) belongs to each game.

## 3. A game window that does not take the keyboard focus

`scripts/game start` without `--headless` opens a window in front and then tries to give the focus back with `osascript`. That failed here with "Could not hand focus back to firefox. Keystrokes now reach the game window.", so whatever the person was typing went into the game. Because of that, checks only ran headless, which leaves one gap: real frame rates cannot be measured that way, headless ones are lower. First find out why it fails: `return_focus_to` hides the error of `osascript`, so print it. The process name `firefox` may not be the name that `tell application` expects, in which case `tell application "System Events" to set frontmost of process …` or the bundle id could work. Even better would be a window that never becomes active. **Template: yes,** the script is the same there.
