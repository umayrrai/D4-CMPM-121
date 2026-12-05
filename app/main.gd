## Engine adapter: keeps the clock, passes keys to the Session, and draws what it holds.
## It never decides rules: those live in core/session.gd.
extends Node3D

const GRID := Vector2i(20, 20)  # small enough that the walls and your own cars matter
const TICK_SECONDS := 0.15
const CAMERA_OFFSET := Vector3(0, 7.5, 5.5)  # above and behind the head, close enough to see cars
const DIRECTIONS := {
	"ui_up": Vector2i.UP,
	"ui_down": Vector2i.DOWN,
	"ui_left": Vector2i.LEFT,
	"ui_right": Vector2i.RIGHT,
}
const START_TEXT := "Arrow keys to depart"
const OVER_TEXT := "Derailed!\n%d %s carried\n\nSpace or Enter to ride again"

var session: Session
var stage: Stage
var meshes := {}  # kit piece name -> Mesh, shared by everything that shows it (Flyweight)
var segments: Array[MeshInstance3D] = []
var passenger := MeshInstance3D.new()
var powerup := MeshInstance3D.new()
var powerup_light := OmniLight3D.new()  # light that follows the powerup for glow effect
var camera := Camera3D.new()
var score_label := Label.new()
var message := Label.new()
var powerup_bar := ProgressBar.new()  # UI bar for powerup duration
var powerup_label := Label.new()  # label for powerup name
var train_chuff := AudioStreamPlayer.new()
var train_whistle := AudioStreamPlayer.new()
var train_crash := AudioStreamPlayer.new()
var _clock := 0.0
var _time := 0.0  # for the waiting passenger's bob
var _powerup_materials := {}  # powerup type -> material for coloring
var _powerup_colors := {
	"magnet": Color("ff0000"),  # red
	"slowdown": Color("0080ff"),  # blue
	"packer": Color("ffff00"),  # yellow
}


func _ready() -> void:
	meshes = Stage.load_kit()
	_build_hud()
	passenger.mesh = meshes.get("passenger")
	add_child(passenger)
	# Create powerup with a simple sphere mesh (not passenger mesh)
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radial_segments = 8
	sphere_mesh.rings = 4
	sphere_mesh.radius = 0.3
	sphere_mesh.height = 0.6
	powerup.mesh = sphere_mesh
	_build_powerup_materials()
	add_child(powerup)
	# Setup powerup light for glow effect
	powerup_light.omni_range = 1.5
	powerup_light.omni_attenuation = 2.0
	powerup_light.light_energy = 2.0
	add_child(powerup_light)
	_build_sounds()
	_new_session()


## Input arrives as events, so even a tap shorter than one frame is never missed.
func _unhandled_input(event: InputEvent) -> void:
	if session.over:
		if event.is_action_pressed("ui_accept"):
			_new_session()
		return
	for action in DIRECTIONS:
		if event.is_action_pressed(action):
			session.turn(DIRECTIONS[action])
			message.visible = false


func _process(delta: float) -> void:
	if session == null:
		return
	_time += delta
	_clock += delta
	# Apply slowdown multiplier if slowdown powerup is active
	var effective_tick_seconds = TICK_SECONDS
	if session.slow_mode_active:
		effective_tick_seconds = TICK_SECONDS * SlowdownPowerup.SLOW_MULTIPLIER
	while _clock >= effective_tick_seconds:
		_clock -= effective_tick_seconds
		session.tick()
		_draw()
	# Update powerup timers based on real time (not affected by slowdown)
	session.update_powerup_timers(delta)
	passenger.position.y = 0.04 * sin(_time * 4.0)  # a small hop: someone waving the train down
	_follow(delta)


## A fresh run on the same board; the seed changes so passengers wait in new places.
func _new_session() -> void:
	session = Session.new(GRID, randi())
	session.derailed.connect(_on_derailed)
	session.chuff_noise.connect(_start_train_sound)
	session.whistle_noise.connect(train_whistle.play)
	session.crash_noise.connect(train_crash.play)
	session.powerup_activated.connect(_on_powerup_activated)
	session.powerup_placed.connect(_on_powerup_placed)
	train_chuff.stop()
	_clock = 0.0
	message.text = START_TEXT
	message.visible = true
	camera.position = _center(session.dragon.body[0]) + CAMERA_OFFSET
	_build_stage()
	# Set initial powerup color based on the type selected in place_powerup()
	if session.powerup_type != "":
		_on_powerup_placed(session.powerup_location, session.powerup_type)
	_draw()


func _on_derailed() -> void:
	message.text = OVER_TEXT % [session.score, "passenger" if session.score == 1 else "passengers"]
	message.visible = true
	train_chuff.stop()


## Sky, light, and tiles live in app/stage.gd; the camera follows the head.
func _build_stage() -> void:
	if stage:
		stage.queue_free()
	stage = Stage.new(session.board.tiles, meshes)
	add_child(stage)
	if not camera.get_parent():
		add_child(camera)


func _build_sounds() -> void:
	var stream: AudioStreamWAV = load("res://sfx/train_chuff.wav")
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = int(stream.get_length() * stream.mix_rate)
	train_chuff.stream = stream
	train_chuff.volume_db = -30
	add_child(train_chuff)

	var streamWhistle: AudioStreamWAV = load("res://sfx/train_whistle.wav")
	train_whistle.stream = streamWhistle
	train_whistle.volume_db = -20
	train_whistle.max_polyphony = 4
	train_whistle.pitch_scale = 2
	add_child(train_whistle)

	var streamCrash: AudioStreamWAV = load("res://sfx/train_crash.wav")
	train_crash.stream = streamCrash
	add_child(train_crash)


func _start_train_sound() -> void:
	if not train_chuff.playing:
		train_chuff.play()


## The score in a corner and one message in the middle, over the 3D view.
func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	for label in [score_label, message]:
		label.add_theme_font_size_override("font_size", 28)
		label.add_theme_constant_override("outline_size", 8)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		hud.add_child(label)
	score_label.position = Vector2(20, 12)
	message.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	message.offset_bottom = -40  # low on the screen, so the train stays in view
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	message.add_theme_font_size_override("font_size", 40)

	# Add powerup duration bar
	hud.add_child(powerup_bar)
	powerup_bar.position = Vector2(20, 60)
	powerup_bar.size = Vector2(200, 20)
	powerup_bar.max_value = 100
	powerup_bar.value = 0
	powerup_bar.visible = false

	# Add powerup name label
	hud.add_child(powerup_label)
	powerup_label.position = Vector2(20, 85)
	powerup_label.add_theme_font_size_override("font_size", 16)
	powerup_label.add_theme_constant_override("outline_size", 4)
	powerup_label.add_theme_color_override("font_outline_color", Color.BLACK)
	powerup_label.visible = false


## Ease toward the head each frame, so the camera glides while the train steps.
func _follow(delta: float) -> void:
	var target := _center(session.dragon.body[0]) + CAMERA_OFFSET
	camera.position = camera.position.lerp(target, 1 - exp(-3 * delta))
	camera.look_at(camera.position - CAMERA_OFFSET)


func _draw() -> void:
	score_label.text = "Passengers: %d" % session.score
	passenger.visible = session.passenger != Session.NO_PASSENGER
	passenger.position = _center(session.passenger)

	# Render powerup if one exists (bobbing animation)
	powerup.visible = session.powerup_location != Session.NO_PASSENGER
	powerup.position = _center(session.powerup_location)
	powerup.position.y = 0.04 * sin(_time * 4.0)  # bob up and down
	powerup_light.visible = powerup.visible
	powerup_light.position = powerup.position  # follow the powerup

	# Update powerup bar display
	if session.current_powerup_type != "":
		powerup_bar.visible = true
		powerup_label.visible = true
		# Calculate bar value based on real time (10 seconds total)
		powerup_bar.value = (powerup_bar.max_value * session.current_powerup_time_remaining) / 10.0
		powerup_label.text = session.current_powerup_type.capitalize()
	else:
		powerup_bar.visible = false
		powerup_label.visible = false

	var body := session.dragon.body
	while segments.size() < body.size():
		var segment := MeshInstance3D.new()
		add_child(segment)
		segments.append(segment)
	var placed := Kit.layout(body)
	for i in segments.size():
		var segment := segments[i]
		segment.visible = i < body.size()
		if not segment.visible:
			continue
		segment.mesh = meshes[Kit.Piece.keys()[placed[i][0]].to_lower()]
		segment.position = _center(body[i])
		segment.rotation = Vector3(0, placed[i][1] * PI / 2, 0)
	if session.over:
		_derail()


## The crash, drawn: the locomotive jumps the track and tips over, and the first cars
## lurch after it.
func _derail() -> void:
	for i in mini(3, session.dragon.body.size()):
		var tip := 0.6 / (i + 1)
		segments[i].rotation.z += tip if i % 2 == 0 else -tip
		segments[i].position.y += 0.15 / (i + 1)


func _center(cell: Vector2i) -> Vector3:
	return Vector3(cell.x + 0.5, 0, cell.y + 0.5)


## Create materials for each powerup type with distinct colors.
func _build_powerup_materials() -> void:
	var colors := {
		"magnet": Color("ff0000"),  # red
		"slowdown": Color("0080ff"),  # blue
		"packer": Color("ffff00"),  # yellow
		"default": Color("ffffff"),  # white
	}

	for key in colors:
		var material := StandardMaterial3D.new()
		material.albedo_color = colors[key]
		material.emission = colors[key]
		material.emission_energy_multiplier = 1.5  # make it glow
		_powerup_materials[key] = material

	# Set default material initially
	powerup.set_surface_override_material(0, _powerup_materials["default"])


## Handle powerup activation: set material color based on powerup type and bar color.
func _on_powerup_activated(powerup_type: String) -> void:
	if powerup_type in _powerup_materials:
		powerup.set_surface_override_material(0, _powerup_materials[powerup_type])
	else:
		powerup.set_surface_override_material(0, _powerup_materials["default"])

	# Update light color to match the powerup
	if powerup_type in _powerup_colors:
		var color = _powerup_colors[powerup_type]
		powerup_light.light_color = color
		powerup_bar.add_theme_color_override("fill", color)
		powerup_label.add_theme_color_override("font_color", color)
	powerup_bar.value = powerup_bar.max_value  # start full


## Handle new powerup placement: set material color based on powerup type.
func _on_powerup_placed(_location: Vector2i, powerup_type: String) -> void:
	if powerup_type in _powerup_materials:
		powerup.set_surface_override_material(0, _powerup_materials[powerup_type])
	else:
		powerup.set_surface_override_material(0, _powerup_materials["default"])

	# Update light color to match the powerup
	if powerup_type in _powerup_colors:
		var color = _powerup_colors[powerup_type]
		powerup_light.light_color = color
	else:
		powerup_light.light_color = Color.WHITE
