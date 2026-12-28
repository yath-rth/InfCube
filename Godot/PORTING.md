# InfCube: Unity to Godot port contract

Source of truth: `Assets/Scenes/GameView 2.unity` (the only enabled build scene), Unity 6000.3.6f1, URP.
Target: Godot 4.6.1, Forward+, GDScript (typed). Reproduce behaviour, including quirks; list anything
that cannot match in the "Known differences" section of your area's notes.

## Conventions
- Coordinates: `scripts/unity.gd` (`Unity.vec`, `Unity.flip`, `Unity.quat`, `Unity.yaw`). 1 unit = 1 unit.
- Network payloads and saves are in Unity space.
- Unity layer N is Godot physics layer N+1 (named in project.godot). Fixed step is 50 Hz.
- Unity singletons (`X.instance`) become `static var instance` on a `class_name` script, set in `_enter_tree`/`_ready`
  and cleared in `_exit_tree`. No autoloads except `ColorState` below.
- Unity "disabled component" still runs Awake but not Start/Update/OnEnable. "Inactive object" runs nothing.
- Hex/serialized colours in Unity are sRGB; the project is linear.

## Ownership and interfaces
| Area | Folder | Delivers |
|---|---|---|
| Rendering | `rendering/` | `environment.tscn` (sky, light, post), `camera_rig.tscn` (`class_name CameraRig`), `materials/*.tres`, `meshes/*`, `game_color_manager.gd` |
| Effects | `effects/` | `random_particles.tscn`, `wind.tscn`, `movement_particles.tscn`, `network_movement_particles.tscn`, `death_particles.tscn`, `coin_particles.tscn`, `highscore_particles.tscn` |
| UI | `ui/` | `canvas.tscn` (`class_name GameUI`), `shop_ui.tscn`, `leaderboard_ui.tscn`, tween helpers |
| Gameplay + net + save | `game/`, `net/`, `save/` | everything under Assets/Scripts that is not UI/rendering, plus `tests/` |

`main.tscn` is assembled at integration; every area ships its own runnable demo/test scene instead of editing it.
Only the integrator edits `project.godot`, `main.tscn`, `scripts/` and this file; request changes in your report.

### CameraRig
`enum View { GAME, MAIN_MENU, SHOP }`; `func set_priority(view: View, priority: int)`; `var game_view: Node3D`
(the player script moves this one in world space); `var camera: Camera3D`. Reproduces the CinemachineBrain blend.

### Materials
`rendering/materials/{player,tile,tile_outline,trail,coin,ghost_tile,player_ghost,background_particles,player_particles,highscore_particles}.tres`
Shared resources: changing `player.tres` through `GameColors.set_player_color(Color)` recolours everything, as `Player.mat` does.
Meshes: `rendering/meshes/rounded_cube.tres` = the all_models.fbx mesh used by tiles and players, at Unity scale and with the
material slots (0 = body, 1 = outline).

### Effects
Each root script is `class_name UnityParticles extends Node3D` with `play()`, `stop()`, `clear()`; showing/hiding the node
matches SetActive (restarts Play On Awake).

### GameUI (names follow the serialized fields of GameManager.cs)
Nodes exposed as vars: `score_text, end_screen_score_text, high_score_text, coins_text, score_text_obj, other_ui_obj,
main_menu_obj, shop_menu_obj, leaderboard_obj, transition, auth_ui, username_input, password_input`.
Signals: `shop_pressed, leaderboard_pressed, settings_pressed, close_pressed, pause_pressed, tap_to_start_pressed, login_pressed,
register_pressed, turn_pressed`. Methods: `play_open_transition()`, `play_close_transition()` (GameManager.Start / GameOver).
Only wire buttons that have a persistent OnClick call in the Unity scene.

### Gameplay
`SceneManager.game_state` (static int: 0 menu, 1 playing, 2 shop, 3 leaderboard), `GameManager`, `PathSpawner`, `Player`,
`NetworkPlayer`, `ConnectionManager`, `MatchMaking`, `Auth`, `PointsManager`, `SaveManager`, `ObjectPooler`, `Tile`.
Server address: `http://localhost:8080` and `ws://localhost:8080/game`, overridable with `--server=host:port` after `--`
or the `INFCUBE_SERVER` environment variable.
