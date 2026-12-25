# Harness backlog

Friction that came up while Claude Code worked on this game: with the test runner, `scripts/game`, the docs and the instructions, not with the game itself. Each item says whether it belongs in the template, `kfischer-okarin/dragonruby-template`, too. All of it was seen with DragonRuby 7.24 on macOS.

| | Item | Backport to the template? |
|---|---|---|
| 1 | Limits for test runs and game instances | Yes |
| 2 | A sandbox, so an open game does not load half-finished files | Yes |
| 3 | Measuring without a window | Yes, the runner; the measurements belong to the game |
| 4 | `scripts/game doctor` misses errors in the game | Yes |
| 5 | A game window that does not take the keyboard focus | Yes |
| 6 | Instructions that contradict each other | No, that is the personal Claude Code setup |

## 1. Limits for test runs and game instances

`./run-tests` and `scripts/game start` run the engine without any limit, so a test with an endless loop or runaway memory only ends when someone notices. On 22 December 2026 the Mac crashed while seven game processes ran at once: the panic log showed all compressed memory in use and 36 swap files. The cause was never found, because the same runs stay below 100 MB each when repeated, so this is a safety net and not a fix. (macOS had also logged a memory shortage the evening before, with OrbStack as the biggest process, so the game may not have been the only reason.) What worked since then is a small wrapper script: start the engine in the background, read its memory with `ps -o rss= -p <pid>` every 0.2 seconds, kill only that process above 2 GB or after a time limit, and print the peak. Besides that, never more than three game processes at once. Build this into `./run-tests` (with an exit code that says it was killed) and `scripts/game start` (a watcher that ends with the instance), with limits that can be changed for slow tests. **Template: yes,** any game can have a runaway loop, and agents start many runs.

## 2. A sandbox, so an open game does not load half-finished files

DragonRuby reloads every file as soon as it is saved. While a person plays the game in a window and an agent edits several files in the same folder, the open game loads states in between that do not fit together; that broke it twice here. `scripts/game --port` does not help, because the second instance still runs from the same files. The workaround is a private copy: `rsync` the project to a temporary folder without `.git`, `samples`, `docs`, `logs` and `mygame/tmp`, develop and test there on another port, and copy the finished files back. Two traps: RuboCop silently reports nothing for that copy, apparently because its path contains a `tmp` folder, so lint in the project itself; and the copy can go stale when the person changes files in the meantime. A `scripts/game sandbox` command could create the copy, pick a free port, show the differences and bring files back, refusing when the original has changed. **Template: yes,** this happens in every game where someone plays while an agent works.

## 3. Measuring without a window

Balancing and performance questions ("how many escape?", "how long does a tick take?", "did this change the behavior?") always needed the same throwaway script: load the game classes in a file under `mygame/tmp/`, use a fixed seed, run N ticks as fast as possible, print numbers. The tests are no good place for that, and `./run-tests` cannot run twice at the same time, because every run writes `logs/tests.log`. A `scripts/probe <file>` could run such a file through `./dragonruby mygame --test`, with the limits from item 1 and a log per run, and print only the lines the probe asked for. A second part that was written from scratch each time is timing methods: wrap them with `alias_method` and `define_method`, keep a stack to separate a method's own time from that of the methods it calls, and compare with a run without the wrappers, because wrapping methods that run thousands of times per tick distorts the result a lot. Headless frame rates are no good measure, but the time per tick in Ruby is. **Template: yes for the runner and the timing helper.** What gets measured (jams, trips, rounds) belongs to each game.

## 4. `scripts/game doctor` misses errors in the game

When the game raised an error in its very first tick, `scripts/game start` waited 30 seconds and then only said "Instance did not become ready", and `doctor` even reported "ok no game error since start". Only a screenshot showed the exception. Both commands look at `mygame/errors/last.txt`, but for this error the engine announced `logs/exceptions/current.txt` in its console instead. To see it again, put an array primitive into `Main.tick`, for example `outputs.labels << [640, 500, 'Hello']`. Find out which errors land in which file, let `doctor`, `press` and `start` check both, and print the message right away. `doctor` could also notice that the tick count does not move. **Template: yes,** the script is the same there.

## 5. A game window that does not take the keyboard focus

`scripts/game start` without `--headless` opens a window in front and then tries to give the focus back with `osascript`. That failed here with "Could not hand focus back to firefox. Keystrokes now reach the game window.", so whatever the person was typing went into the game. Because of that, checks only ran headless, which leaves one gap: real frame rates cannot be measured that way, headless ones are lower. First find out why it fails: `return_focus_to` hides the error of `osascript`, so print it. The process name `firefox` may not be the name that `tell application` expects, in which case `tell application "System Events" to set frontmost of process …` or the bundle id could work. Even better would be a window that never becomes active. **Template: yes,** the script is the same there.

## 6. Instructions that contradict each other

Two pairs of automatic instructions pull an agent in opposite directions. First, a reminder after most longer commands ("One of your commands was slow…") asks to split work and run it at the same time; that led to the seven processes from item 1 and works against a limit of three. Second, a `UserPromptSubmit` hook wants file changes to go through Edit and Write, while the general instructions for auto mode allow changing files from the shell. Where the reminder comes from has not been checked; the hook should be in the Claude Code settings of the user or a plugin. Decide which rule wins and write that down in one place, for example "at most three game processes at once, whatever a reminder says". **Template: no for the instructions themselves,** they are part of the personal Claude Code setup and affect every project. Only the limit of three game processes would be a useful line in the template's `CLAUDE.md`.
