# GDScript style

The launcher's screens are typed GDScript on Godot 4.7.2. These rules start from Godot's official GDScript
style guide and add what this project needs. `tools/lint.py` and the project's warning settings enforce the
parts a tool can check; review covers the rest.

## Typing (enforced by Godot)

`project.godot` turns these GDScript warnings into errors, so a script that breaks them does not load:

| Setting | What it rejects |
|---|---|
| `untyped_declaration` | a variable, constant, parameter or return without a type |
| `inference_on_variant` | `:=` where the inferred type would be `Variant` |
| `unsafe_property_access`, `unsafe_method_access` | reading a property or calling a method Godot cannot check |
| `unsafe_cast` | `as` from `Variant` to a concrete type |
| `unsafe_call_argument` | passing a `Variant` where a typed parameter is expected |

In practice:

- Declare every type: `var count: int = 0`, `func load_rows(page: int) -> Array[Dictionary]:`.
- `:=` is fine when the right side has a known type (`var names := PackedStringArray()`), not for values
  from `JSON.parse_string`, `Dictionary.get` or `Callable.call`.
- Values from JSON are `Variant`. Check them with `is`, then assign them to a typed variable:

  ```gdscript
  var parsed: Variant = JSON.parse_string(line)
  if not parsed is Dictionary:
  	return
  var message: Dictionary = parsed
  ```

- Convert numbers the same way: `var id: int = value` after `value is int`, not `int(value)` on a `Variant`.
- Use typed arrays (`Array[String]`) and typed loop variables (`for row: Dictionary in rows:`).

## Naming and layout

- Files and folders: `snake_case` (`mods_service_client.gd`, `main.tscn`).
- Classes: `PascalCase`, with `class_name` for every reusable type. Scripts used by one scene only may stay
  anonymous.
- Functions and variables: `snake_case`; private members start with `_`.
- Constants and enum values: `CONSTANT_CASE`. Signals: past tense (`response_received`).
- Indent with tabs. Two blank lines between functions. Lines up to 120 characters.
- Order inside a file: `class_name`, `extends`, doc comment, signals, enums, constants, exported and public
  variables, private variables, `@onready` variables, built-in callbacks (`_init`, `_ready`, `_process`), public
  methods, private methods, static helpers.
- Doc comments use `##`. Explain why, not what the next line does.

## Size and structure

- No `.gd` file over 400 lines (lint). Split by responsibility before that.
- Layout lives in `.tscn` scenes. Scripts hold presentation and the service client, nothing else.
- GDScript never computes what the engine computes: discovery, chain order, conflicts, record values and
  identity codes come finished from `eawr_mods_service`. Screens only show its rows.

## Processes, files and network

- Process creation is limited to `project/src/service/pipe_transport.gd` (the service),
  `project/src/manager/game_launcher.gd` (the game) and `project/src/diff/external_open.gd` (the player's own
  "Edit files with" program, on a copy the launcher made). The first two start without a console window (lint).
- Network classes are allowed only under `project/src/workshop/` (lint). Steam name lookup is ON by default
  and sends only installed Workshop item numbers to Steam's public service. Turning it off stops all lookup
  requests; the rest of the launcher opens no network connections.
- The launcher writes only under Godot's user-data folder, and never a profile file: it asks the service to save.
- The launch-loop handoff writes only the next-action path supplied by the launcher (in launcher user data),
  using a temporary file and rename. It never writes under a game or mod root.
- No absolute paths, user names or machine names in tracked files (lint).

## Tests

- Tests are `project/tests/test_*.gd` scripts that extend `TestCase`. Every `test_*` method runs on a fresh
  instance; record failures with `check`, `check_equal` and `check_contains`.
- Tests are synchronous and deterministic: use `ReplayTransport` instead of a real service and replace
  `ModsServiceClient.clock` instead of waiting.
- No network, no real mod files, no retail data. A test that needs files creates a synthetic tree itself.
