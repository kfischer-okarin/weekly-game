# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Development commands

```sh
# Run all tests (exit code 1 when a test fails or the run ends without a summary)
./run-tests

# Run a single test file (path relative to mygame/)
./run-tests tests/app/some_test.rb

# Lint (Ruby and gems come from mise.toml and the Gemfile)
bundle exec rubocop
```

The DragonRuby engine is not part of the repository: it gets copied into the root of the main checkout (see README.md), and `./dragonruby` must be there for tests and the game to run.

Worktrees live in `worktrees/<branch>`, which git ignores (`git worktree add worktrees/<branch> -b <branch>`). `scripts/game` and `./run-tests` in a worktree use the engine of the main checkout, and each worktree has its own instance, port and errors. Changes there do not reach the game the user has open from the main checkout. The engine's `docs/` and `samples/` are only in the main checkout, too.

You may create worktrees in this repository yourself, without asking, even when the user's general instructions say not to use them. Remove only those you created, once their branch is merged.

With `shaders=true` in `mygame/metadata/game_metadata.txt` the engine needs a GPU renderer, which no headless SDL video driver provides (`dummy` and `offscreen` both fail with "Couldn't create render context"). Then `./run-tests` opens a window for a moment, and `scripts/game start --headless` refuses to start; both say why. Shaders also require the DragonRuby Pro license.

## Driving the running game

`scripts/game` controls a running game through DragonRuby's development web server. Run it without arguments for all commands. There are two ways to use it:

- **Your own instance**, for trying out and checking your work: `scripts/game start --headless`, then commands without `--attach`.
- **The user's open game**, for working together: `scripts/game --attach <command>`. This is how you show the user something inside the game they are looking at: move the camera or the mouse there, set up a situation, press keys. It uses the game on `webserver.port` from `mygame/metadata/cvars.txt` (9001). Use it when the user wants to see something or asks about what is on their screen, not for your own checks. `reset` restarts their game, so ask before using it, unless they asked for that.

```sh
scripts/game start --headless   # without --headless the game gets a window; games with shaders cannot run headless
scripts/game press-key r w+d    # keyboard keys through the engine's input path; + presses keys together
scripts/game press-button right a   # the same for controller buttons
scripts/game click 640,360      # mouse, in game coordinates; move-mouse only moves it
scripts/game state              # tick plus whatever GameCli.state returns
scripts/game wait-until '<ruby expression>' [seconds]
scripts/game screenshot <name>  # saves mygame/tmp/game/screenshots/<name>.png
scripts/game reset [setup]      # restarts from tick 0, then runs GameCli.setup(:setup)
scripts/game stop
```

- `start` picks a random unused port from 9100 to 9199, and later commands find it, so `--port` is not needed.
- Each folder has at most one instance, and at most three run at once on this machine. When `start` refuses because of that, stop one you started; do not raise the limit yourself.
- An instance that uses more than 2048 MB of memory gets stopped, and the next command says so. Find out why it grew before starting it again.
- Wait on game state with `wait-until`, never with `sleep`.
- `press-key`, `press-button` and `click` take `--hold TICKS` first, e.g. `press-key --hold 30 left_arrow`. An unknown key or button name lists all known ones.
- The mouse stays where `click` and `move-mouse` leave it, so a game that reacts to the mouse position keeps reacting until it is moved away.
- `eval` code runs inside the engine's `GTK::Api::Kernel` module: methods defined with `def` cannot be called there, not even in the same eval, so keep helpers in globals as lambdas.
- A game can define a top-level `GameCli` module with `self.state` (a Hash added to `state`) and `self.setup(name)` (named starting points for `reset`). See README.md.

## Entry point

Define `tick`, `reset` and the other engine hooks inside `module Main`, not as top-level methods, which would land on `Object`. Methods in `Main` take no `args` parameter and call `args`, `inputs`, `outputs`, `state`, `events` and `audio` directly. Array primitives such as `[640, 500, 'Hello']` raise there (checked in 7.24), so use Hashes. See "`Main` Scoping" in `docs/api/runtime.md`.

## Testing

`mygame/tests.rb` loads every file under `mygame/tests/` except `test_helper.rb`. Test files start with `require 'tests/test_helper'`.

`lib/spec_dsl.rb` is a small RSpec-like DSL on top of DragonRuby's test runner:

- `describe`/`context` group examples, `test`/`they` define them. `it 'name' do` is a syntax error in DragonRuby, which parses `it` as the implicit block parameter
- `before_each`, `let`, `subject`, `define_helper`; `tested_method :name` defines a `call_with(...)` helper that calls it on `subject`
- focus with `fdescribe`/`fcontext`/`ftest`/`fthey`, skip with `xdescribe`/`xcontext`/`xtest`/`xthey`
- assertions on `assert`: `equal!`, `empty!`, `includes!`, `includes_no!`, `raises!` (`lib/assertions.rb`)
- mocks: `a_mock { responding_to(:name) { always_returning value } }`, asserted with `was_called!`, `was_not_called!`, `received_call!` (`lib/mocks.rb`)

## Ruby that DragonRuby supports

DragonRuby runs mruby with `RUBY_VERSION` 3.0, and `.rubocop.yml` targets that. Checked in DragonRuby 6.58 and 7.24:

- Works: endless methods (but not with `yield`), `...` forwarding (also after leading arguments), `_1` and `it` block parameters, beginless ranges, `Hash#except`/`#slice`/`#transform_values`, `Array#filter_map`, `Enumerable#tally`, `clamp(min, max)`, `String#delete_prefix`, `Array#to_h` with a block
- Syntax errors: anonymous `&`/`*`/`**` forwarding, `{ x: }` hash shorthand, all pattern matching (`case/in`, `=>`, `x in Pattern`)
- Missing: `Array#intersect?`, `Array#sort_by!`, `Range#step`, `Hash#sum`, `Integer#digits`, `clamp(range)`, `rand(range)`, `Data`, `Regexp`, `Struct.new(keyword_init: true)`
- Take no count: `max(n)`, `max_by(n)`, `min_by(n)` (use `sort_by` with `first(n)`), `Array#shift(n)` and `Array#pop(n)` (use `slice!(start, length)`)
- Raises: `super` in a method from `define_singleton_method`; it works in `def object.name`
- Wrong without an error: `Integer#/` returns a Float (`7 / 2` is `3.5`, use `idiv`); `Hash#to_h` ignores its block and returns the hash unchanged; `send(name, *args, **{})` passes the empty hash as an extra positional argument; a keyword argument's default cannot use an earlier keyword argument (`def m(a:, b: a)` calls a method `a`); `module_function` without arguments does nothing (use `extend self`)

## Names the engine already uses

The top-level constants `Mat2`-`Mat4`, `Vec2`-`Vec4`, `Matrix`, `Geometry`, `Easing`, `Layout` and `Grid` belong to the engine (reopening `Mat3` as a module fails with "Mat3 is not a module"), and render targets cannot be named `:pixel` or `:solid`.

## Render targets, blending and shaders

Read `guides/dragonruby-rendering.md` before drawing into render targets, combining blend modes, writing shaders, or drawing thousands of sprites per frame.
