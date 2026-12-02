class_name MainArena
extends Node3D

## MainArena: 3D Cyber Arena Hauptszene (Ego-Shooter / First-Person Perspective)
## Demonstriert VGLC-Vektor-Extrusion, allokationsfreie 3D-Pools, Ego-Kamera und Strafe-Kinematik.

const VGLCVectorParser = preload("res://core/vglc_vector_parser.gd")
const ObjectPool3D = preload("res://core/object_pool_3d.gd")
const Projectile3D = preload("res://scripts/projectile_3d.gd")
const Drone3D = preload("res://scripts/drone_3d.gd")
const Player3D = preload("res://scripts/player_3d.gd")
const DroneSwarm = preload("res://scripts/drone_swarm.gd")

const ArcadeNav = preload("res://addons/arcade_ui/arcade_nav.gd")
const ArcadeMenuShell = preload("res://addons/arcade_ui/arcade_menu_shell.gd")
const ArcadeNameModal = preload("res://addons/arcade_ui/arcade_name_modal.gd")
const ArcadePauseOverlay = preload("res://addons/arcade_ui/arcade_pause_overlay.gd")
const ArcadeMatchOverOverlay = preload("res://addons/arcade_ui/arcade_match_over_overlay.gd")
const ArcadeRankings = preload("res://addons/arcade_ui/arcade_rankings.gd")
const ArcadeTouchOverlay = preload("res://addons/arcade_ui/arcade_touch_overlay.gd")

@export var level_path: String = "res://levels/doom_e1m1_arena.vec"
@export var projectile_pool_size: int = 50
@export var drone_pool_size: int = 25

# Container
var arena_container: Node3D = null
var pool_container: Node3D = null

# Komponenten
var vector_parser: VGLCVectorParser = null
var projectile_pool: ObjectPool3D = null
var drone_pool: ObjectPool3D = null
var player: Player3D = null
var drone_swarm: DroneSwarm = null

# HUD
var hud_layer: CanvasLayer = null
var stats_label: Label = null
var game_over_panel: Panel = null
var crosshair: Control = null

# Singleplayer Couch UI
var in_lobby: bool = true
var player_name: String = "SURVIVOR"
var start_first_person: bool = true
var ui_canvas: CanvasLayer = null
var ui_shell: ArcadeMenuShell = null
var ui_view_btn: Button = null
var ui_name_btn: Button = null
var ui_lb_btn: Button = null
var ui_lb_label: Label = null
var ui_pause: ArcadePauseOverlay = null
var ui_match_over: ArcadeMatchOverOverlay = null
var ui_name_modal: ArcadeNameModal = null
var ui_touch: ArcadeTouchOverlay = null
var rankings: ArcadeRankings = null
var rankings_eternal := false
var shots_fired := 0
var survival_seconds := 0.0
var result_recorded := false

class Crosshair extends Control:
	func _draw() -> void:
		var col = Color(0.2, 1.0, 0.4, 0.85)
		draw_line(Vector2(-12, 0), Vector2(-4, 0), col, 2.0)
		draw_line(Vector2(4, 0), Vector2(12, 0), col, 2.0)
		draw_line(Vector2(0, -12), Vector2(0, -4), col, 2.0)
		draw_line(Vector2(0, 4), Vector2(0, 12), col, 2.0)
		draw_circle(Vector2.ZERO, 1.5, col)

func _ready() -> void:
	_setup_world_containers()
	_setup_lighting_and_environment()
	_load_vector_arena()
	_setup_object_pools()
	_setup_player()
	_setup_swarm()
	_setup_hud()
	_setup_couch_ui()
	_enter_lobby()

func _setup_world_containers() -> void:
	arena_container = Node3D.new()
	arena_container.name = "ArenaContainer"
	add_child(arena_container)

	pool_container = Node3D.new()
	pool_container.name = "PoolContainer"
	add_child(pool_container)

func _setup_lighting_and_environment() -> void:
	var dir_light = DirectionalLight3D.new()
	dir_light.rotation_degrees = Vector3(-55, 35, 0)
	dir_light.light_energy = 1.0
	dir_light.light_color = Color(0.9, 0.95, 1.0)
	dir_light.shadow_enabled = true
	add_child(dir_light)

	var env = WorldEnvironment.new()
	var sky_env = Environment.new()
	sky_env.background_mode = Environment.BG_COLOR
	sky_env.background_color = Color(0.04, 0.06, 0.1)
	sky_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky_env.ambient_light_color = Color(0.15, 0.18, 0.25)
	env.environment = sky_env
	add_child(env)

func _load_vector_arena() -> void:
	vector_parser = VGLCVectorParser.parse_file(level_path)
	if vector_parser == null:
		push_error("Fehler beim Laden der VGLC-Vektordatei!")
		return

	# 1. 3D-Boden generieren dynamisch basierend auf Level-Bounding-Box
	var bounds = vector_parser.get_bounds()
	var center = (bounds[0] + bounds[1]) * 0.5
	var size = (bounds[1] - bounds[0]) + Vector2(20.0, 20.0) # 10m Sicherheitsrand

	var floor_mesh = PlaneMesh.new()
	floor_mesh.size = size
	var floor_mat = StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.06, 0.08, 0.12)
	floor_mat.roughness = 0.8
	floor_mesh.material = floor_mat

	var floor_instance = MeshInstance3D.new()
	floor_instance.mesh = floor_mesh
	floor_instance.position = Vector3(center.x, 0.0, center.y)
	arena_container.add_child(floor_instance)

	# 2. Extrudierte 3D-Wände aus VGLC-Linedefs
	var wall_mesh = vector_parser.generate_wall_mesh()
	var wall_instance = MeshInstance3D.new()
	wall_instance.mesh = wall_mesh

	var wall_mat = StandardMaterial3D.new()
	wall_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	wall_mat.albedo_color = Color(0.18, 0.22, 0.3)
	wall_mat.emission_enabled = true
	wall_mat.emission = Color(0.1, 0.4, 0.7)
	wall_mat.emission_energy_multiplier = 0.5
	wall_instance.material_override = wall_mat
	arena_container.add_child(wall_instance)

	# 3. Wand-Kollisionskörper
	var wall_colliders = vector_parser.build_wall_collision_body()
	arena_container.add_child(wall_colliders)

func _setup_object_pools() -> void:
	projectile_pool = ObjectPool3D.new()
	projectile_pool.initialize(projectile_pool_size, func(): return Projectile3D.new(), pool_container)

	drone_pool = ObjectPool3D.new()
	drone_pool.initialize(drone_pool_size, func(): return Drone3D.new(), pool_container)

func _setup_player() -> void:
	player = Player3D.new()
	add_child(player)
	player.position = vector_parser.player_start_pos
	player.fired_projectile.connect(_on_player_fired)
	player.died.connect(_on_player_died)
	player.perspective_changed.connect(_on_perspective_changed)

func _setup_swarm() -> void:
	var spawners: Array[Vector3] = []
	for t in vector_parser.things:
		if t.type == 2:
			spawners.append(t.position)

	drone_swarm = DroneSwarm.new()
	drone_swarm.setup(drone_pool, projectile_pool, player, spawners)
	add_child(drone_swarm)

func _setup_hud() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.name = "HUDLayer"
	add_child(hud_layer)

	# Fadenkreuz im Bildschirmzentrum
	crosshair = Crosshair.new()
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	hud_layer.add_child(crosshair)

	var panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(1240, 80)
	panel.position = Vector2(20, 15)
	hud_layer.add_child(panel)

	stats_label = Label.new()
	stats_label.add_theme_font_size_override("font_size", 13)
	panel.add_child(stats_label)

	# Game Over Banner
	game_over_panel = Panel.new()
	game_over_panel.custom_minimum_size = Vector2(400, 160)
	game_over_panel.position = Vector2(440, 280)
	game_over_panel.visible = false

	var vbox = VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_KEEP_SIZE, 15)
	game_over_panel.add_child(vbox)

	var title = Label.new()
	title.text = "SYSTEM COMPROMISED!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(1.0, 0.2, 0.3))
	vbox.add_child(title)

	var sub = Label.new()
	sub.text = "Drücke [R] für einen Systemneustart."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(sub)

	hud_layer.add_child(game_over_panel)

func _setup_couch_ui() -> void:
	ui_canvas = CanvasLayer.new()
	ui_canvas.layer = 30
	add_child(ui_canvas)

	rankings = ArcadeRankings.new("cyber_arena")

	ui_shell = ArcadeMenuShell.new("CYBER ARENA 3D")
	ui_shell.set_singleplayer_mode(true, "PERSPEKTIVE", "PILOT & REGELN", "HIGHSCORES")
	ui_shell.apply_theme_preset(ArcadeTheme.Preset.CYBER_CYAN)
	ui_canvas.add_child(ui_shell)
	ui_shell.start_requested.connect(_start_game)

	# ARENA (= Perspektive)
	ui_view_btn = Button.new()
	ui_view_btn.custom_minimum_size = Vector2(420, 48)
	ui_view_btn.pressed.connect(func():
		start_first_person = not start_first_person
		_update_arena_ui()
		_update_summary()
	)
	ui_shell.arena_box.add_child(ui_view_btn)
	ui_shell.wire_subpage_focus(ArcadeMenuShell.Page.ARENA, [ui_view_btn])

	# MATCH (= Pilot-Name)
	ui_name_btn = Button.new()
	ui_name_btn.custom_minimum_size = Vector2(420, 48)
	ui_name_btn.pressed.connect(func(): ui_name_modal.open(0, player_name))
	ui_shell.match_box.add_child(ui_name_btn)
	ui_shell.wire_subpage_focus(ArcadeMenuShell.Page.MATCH, [ui_name_btn])

	# EXTRA (= Highscores)
	var lb_row := HBoxContainer.new()
	lb_row.alignment = BoxContainer.ALIGNMENT_CENTER
	lb_row.add_theme_constant_override("separation", 12)
	ui_shell.extra_box.add_child(lb_row)
	ui_lb_btn = Button.new()
	ui_lb_btn.text = "HIGHSCORES"
	ui_lb_btn.custom_minimum_size = Vector2(180, 40)
	ui_lb_btn.pressed.connect(func():
		rankings_eternal = not rankings_eternal
		_refresh_lb()
	)
	lb_row.add_child(ui_lb_btn)
	var lb_reset := Button.new()
	lb_reset.text = "RESET"
	lb_reset.custom_minimum_size = Vector2(150, 40)
	lb_reset.pressed.connect(func():
		rankings.reset_all()
		_refresh_lb()
	)
	lb_row.add_child(lb_reset)
	ui_lb_label = Label.new()
	ui_lb_label.custom_minimum_size = Vector2(540, 160)
	ui_lb_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ui_shell.extra_box.add_child(ui_lb_label)
	ArcadeNav.wire_row_focus([ui_lb_btn, lb_reset], true)
	ui_shell.wire_subpage_focus(ArcadeMenuShell.Page.EXTRA, [ui_lb_btn])

	# OVERLAYS
	ui_pause = ArcadePauseOverlay.new()
	ui_canvas.add_child(ui_pause)
	ui_pause.resumed.connect(func():
		get_tree().paused = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	)
	ui_pause.restarted.connect(func():
		get_tree().paused = false
		_start_game()
	)
	ui_pause.returned_to_lobby.connect(func():
		get_tree().paused = false
		_enter_lobby()
	)

	ui_match_over = ArcadeMatchOverOverlay.new()
	ui_canvas.add_child(ui_match_over)
	ui_match_over.rematch_pressed.connect(_start_game)
	ui_match_over.lobby_pressed.connect(_enter_lobby)

	ui_name_modal = ArcadeNameModal.new()
	ui_canvas.add_child(ui_name_modal)
	ui_name_modal.name_confirmed.connect(func(_s: int, new_name: String):
		player_name = new_name
		_update_match_ui()
		_update_summary()
	)

	ui_touch = ArcadeTouchOverlay.new()
	ui_canvas.add_child(ui_touch)
	ui_touch.set_gameplay_active(false)

	_update_arena_ui()
	_update_match_ui()
	_refresh_lb()
	_update_summary()

func _update_arena_ui() -> void:
	if ui_view_btn:
		ui_view_btn.text = "ANSICHT: %s" % ("EGO-PERSPEKTIVE" if start_first_person else "3D-AUFSICHT")

func _update_match_ui() -> void:
	if ui_name_btn:
		ui_name_btn.text = "PILOTNAME: %s (ÄNDERN)" % player_name

func _update_summary() -> void:
	if ui_shell:
		var v := "Ego" if start_first_person else "3D-Aufsicht"
		ui_shell.set_summary("Pilot: %s | Ansicht: %s" % [player_name, v])

func _refresh_lb() -> void:
	if ui_shell and rankings:
		ui_lb_btn.text = "ANSICHT: EWIG" if rankings_eternal else "ANSICHT: HIGHSCORES"
		var lb_box := ui_shell.extra_box.find_child("LbBox", true, false) as VBoxContainer
		if lb_box == null:
			var lb_scroll := ScrollContainer.new()
			lb_scroll.custom_minimum_size = Vector2(680, 220)
			lb_scroll.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			lb_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
			ui_shell.extra_box.add_child(lb_scroll)
			lb_box = VBoxContainer.new()
			lb_box.name = "LbBox"
			lb_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lb_box.add_theme_constant_override("separation", 6)
			lb_scroll.add_child(lb_box)
		if ui_lb_label:
			ui_lb_label.visible = false
		rankings.populate_view(lb_box, "kills", {"kills": "KILLS", "shots": "SCHÜSSE", "seconds": "SEKUNDEN"}, rankings_eternal, -1)

func _enter_lobby() -> void:
	in_lobby = true
	if hud_layer:
		hud_layer.visible = false
	if player:
		player.set_physics_process(false)
	if drone_swarm:
		drone_swarm.set_physics_process(false)
	if ui_match_over:
		ui_match_over.visible = false
	if ui_touch:
		ui_touch.set_gameplay_active(false)
	if ui_shell:
		ui_shell.visible = true
		ui_shell.show_page(ArcadeMenuShell.Page.MAIN)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _start_game() -> void:
	in_lobby = false
	if ui_shell:
		ui_shell.visible = false
	if ui_match_over:
		ui_match_over.visible = false
	if hud_layer:
		hud_layer.visible = true
	if ui_touch:
		ui_touch.set_gameplay_active(true)
	if player:
		player.set_physics_process(true)
		var target_mode := Player3D.ViewMode.FIRST_PERSON if start_first_person else Player3D.ViewMode.THIRD_PERSON_OVERVIEW
		if player.current_view != target_mode:
			player.toggle_view_mode()
	if drone_swarm:
		drone_swarm.set_physics_process(true)
	_restart_arena()

func _on_player_fired(spawn_pos: Vector3, shoot_dir: Vector3) -> void:
	var proj: Projectile3D = projectile_pool.acquire() as Projectile3D
	if proj:
		shots_fired += 1
		proj.fire(spawn_pos, shoot_dir)
		drone_swarm.register_projectile(proj)

func _on_player_died() -> void:
	if in_lobby or result_recorded:
		return
	result_recorded = true
	if player:
		player.set_physics_process(false)
	if drone_swarm:
		drone_swarm.set_physics_process(false)
	if ui_touch:
		ui_touch.set_gameplay_active(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var kills := drone_swarm.kills_count if drone_swarm else 0
	if rankings:
		rankings.record_result(player_name, {"kills": kills, "shots": shots_fired, "seconds": int(survival_seconds)})
		_refresh_lb()
	if ui_match_over:
		ui_match_over.open("💀 GAME OVER 💀", "Pilot: %s — Abschüsse: %d" % [player_name, kills])

func _on_perspective_changed(is_first_person: bool) -> void:
	if crosshair:
		crosshair.visible = is_first_person

func _process(delta: float) -> void:
	if not in_lobby and player and player.current_health > 0:
		survival_seconds += delta
	_update_hud_stats()

func _update_hud_stats() -> void:
	if stats_label == null:
		return

	var fps = Engine.get_frames_per_second()
	var p_act = projectile_pool.get_active_count() if projectile_pool else 0
	var p_cap = projectile_pool.get_capacity() if projectile_pool else 0
	var d_act = drone_pool.get_active_count() if drone_pool else 0
	var d_cap = drone_pool.get_capacity() if drone_pool else 0
	var checks = drone_swarm.broadphase_checks_last_frame if drone_swarm else 0
	var kills = drone_swarm.kills_count if drone_swarm else 0
	var hp = player.current_health if player else 0
	var view_str = "Ego-Perspektive" if (player and player.current_view == Player3D.ViewMode.FIRST_PERSON) else "3D-Aufsicht"

	stats_label.text = "Cyber Arena 3D [%s] | FPS: %d | HP: %d/10 | Kills: %d | Pools: Geschosse %d/%d, Drohnen %d/%d | Sphere-Checks/Frame: %d\n[Maus] Umschauen | [WASD] Bewegen & Strafen | [Klick/Leertaste] Schießen | [V] Perspektive (Ego/3D-Aufsicht) | [ESC] Maus freigeben | [R] Reset" % [
		view_str, fps, hp, kills, p_act, p_cap, d_act, d_cap, checks
	]

func _unhandled_input(event: InputEvent) -> void:
	if in_lobby:
		return
	if event.is_action_pressed("ui_cancel"):
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if ui_pause:
			ui_pause.open()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_R:
			_restart_arena()

func _restart_arena() -> void:
	shots_fired = 0
	survival_seconds = 0.0
	result_recorded = false
	game_over_panel.visible = false
	if drone_swarm:
		drone_swarm.reset_all()
	if player:
		player.position = vector_parser.player_start_pos
		player.current_health = player.max_health
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
