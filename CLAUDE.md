# Godot 4 Development Rules

## 1. Engine & Language Standards
- **Target Godot 4.x+ APIs only.** Never use Godot 3 syntax (e.g., use `Tween` via `create_tween()`, `CharacterBody2D/3D` instead of `KinematicBody`, `@export` and `@onready` annotations instead of `export` and `onready`).
- **Enforce Static Typing.** Always type variables, function parameters, and return types (e.g., `var speed: float = 200.0`, `func take_damage(amount: int) -> void:`).
- **Naming Conventions:**
  - Files & folders: `snake_case` (e.g., `player_controller.gd`, `main_menu.tscn`)
  - Nodes & Classes (`class_name`): `PascalCase` (e.g., `HealthComponent`)
  - Variables & Functions: `snake_case` (prefix private members with `_`)
  - Signals: `past_tense_snake_case` describing what happened (e.g., `health_depleted`, `item_collected`)
  - Constants & Enums: `SCREAMING_SNAKE_CASE`

## 2. Scene Architecture & Decoupling
- **Call Down, Signal Up.** Parent nodes may call methods directly on their children. Child nodes must NEVER reference parents via `get_parent()` or `../`—emit signals upward instead.
- **Avoid Fragile Node Paths.** Do not use hardcoded `$Path/To/Deep/Node` strings. Use `@export` node references, `%SceneUniqueNames`, or `@onready` variables for direct children.
- **Composition over Inheritance.** Build modular, reusable child components (e.g., `HitboxComponent`, `VelocityComponent`) rather than deep class inheritance trees or monolithic "God scripts."
- **Data-Driven Design.** Use custom `Resource` classes (`extends Resource`) for shared stats, item definitions, and save data instead of hardcoding dictionaries or creating unnecessary `Node` objects.
- **Keep Autoloads Minimal.** Only use Autoload singletons for truly global systems (e.g., `EventBus`, `AudioManager`, `SceneLoader`). Do not dump gameplay state into global scripts.

## 3. Lifecycle & Performance
- **Respect `_physics_process` vs `_process`.** Put all movement, collision, and physics logic inside `_physics_process(delta)` and always multiply continuous rates by `delta`. Keep visual updates and non-physics timers in `_process(delta)`.
- **Input Handling.** Use `_unhandled_input(event)` for gameplay actions so UI controls can consume clicks first. Use `Input.get_vector()` for 2D/3D directional movement.
- **Node Creation & Cleanup.** Always call `queue_free()` instead of `free()`. Avoid instantiating heavy scenes repeatedly during gameplay—use object pooling or `InstancePlaceholder` where appropriate.
- **Fail Safely.** Guard against null references (`is_instance_valid()`) and missing exported dependencies cleanly rather than letting scripts crash mid-frame.

## 4. AI Workflow & Editing Rules
- **Verify Before Refactoring.** Before renaming a method, signal, or node, search the project for string-based references (e.g., `.tscn` signal connections, `AnimationPlayer` method tracks, `call_deferred` strings).
- **Small, Atomic Steps.** Implement one isolated feature or fix at a time. Explain the scene tree changes needed alongside any script edits.
