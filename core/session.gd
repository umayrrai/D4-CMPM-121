## One run at the game: the board and the train on it, from the first tick until the
## run ends. Rules that involve more than the train (passengers, score, what the train
## can run into) belong here, so Dragon stays about movement and app/ only draws.
class_name Session
extends RefCounted

## A passenger was picked up at this cell (the score has already gone up).
signal boarded(cell: Vector2i)
## The train derailed: the run is over and the score is final.

signal derailed

signal chuff_noise
signal whistle_noise
signal crash_noise

## A powerup was activated (powerup type name).
signal powerup_activated(powerup_type: String)
## A new powerup was placed on the board (location, powerup type).
signal powerup_placed(location: Vector2i, powerup_type: String)

const CARS_PER_PASSENGER := 1
const NO_PASSENGER := Vector2i(-1, -1)  # every free cell is full of train: nowhere to wait
const POWERUP_SPAWN_INTERVAL := 30.0  # spawn new powerup every 30 seconds (fixed)
const TICK_SECONDS := 0.15  # ticks per second (should match app/main.gd)

var board: Board
var dragon: Dragon
var passenger := NO_PASSENGER  # the cell where the next passenger waits
var powerup_location := NO_PASSENGER  # the cell where the next powerup waits
var powerup_type := ""  # the type of powerup at the current location (magnet, slowdown, packer)
var score := 0  # passengers picked up this run
var started := false  # nothing moves until the first arrow key
var over := false  # set by a crash; tick() does nothing after it
var rng := RandomNumberGenerator.new()
var active_powerups: Array[Powerup] = []
var slow_mode_enabled := false  # set by slowdown powerup
var slow_mode_active := false  # tick-by-tick flag
var current_powerup_type := ""  # track which powerup is currently active
var current_powerup_time_remaining := 0.0  # real-time seconds left for active powerup
var _time_since_last_powerup_spawn := 0.0  # real-time seconds for powerup spawning (fixed interval)


## rng_seed fixes where passengers appear, so tests can predict it; the game passes a
## different one each run.
func _init(grid_size: Vector2i, rng_seed := 0) -> void:
	rng.seed = rng_seed
	board = Board.new()
	board.size = grid_size
	board.tiles = _generate_terrain(grid_size, rng_seed)
	dragon = Dragon.new(grid_size)
	place_passenger()
	place_powerup()
	_time_since_last_powerup_spawn = 0.0  # initialize spawn timer


## Steer the train. The first call also starts the run, even if the train is already
## heading that way.
func turn(direction: Vector2i) -> void:
	if over:
		return
	if not started:
		started = true
		chuff_noise.emit()
	dragon.turn(direction)


## One step of the rules: move, then crash or pick up. A cell the last car is leaving
## this tick is safe, because Dragon.tick has already moved that car on.
func tick() -> void:
	var next := dragon.next_cell()
	if not started or over:
		return
	if board.is_solid(next):
		end_game()
		return

	dragon.tick()
	var head := dragon.body[0]
	if board.is_solid(head) or head in dragon.body.slice(1):
		end_game()
		return

	if head == passenger:
		score += 1
		dragon.grow(CARS_PER_PASSENGER)
		place_passenger()
		boarded.emit(head)
		whistle_noise.emit()

	# Check for powerup pickup
	if head == powerup_location:
		_activate_powerup()
		place_powerup()

	# Tick all active powerups; remove those that expire
	slow_mode_active = false
	for i in range(active_powerups.size() - 1, -1, -1):
		var powerup = active_powerups[i]
		if powerup.tick(self, dragon):
			active_powerups.remove_at(i)
			# If this was the active powerup, clear the type
			if powerup.name() == current_powerup_type:
				current_powerup_type = ""
				current_powerup_time_remaining = 0.0
		elif powerup.name() == "slowdown":
			slow_mode_active = true

	# Track powerup spawn timer (fixed 30 second interval)
	_time_since_last_powerup_spawn += TICK_SECONDS
	if _time_since_last_powerup_spawn >= POWERUP_SPAWN_INTERVAL:
		place_powerup()
		powerup_placed.emit(powerup_location, powerup_type)
		_time_since_last_powerup_spawn = 0.0


## Update powerup timers based on real-time delta (not affected by slowdown).
## Called from app/main.gd every frame.
func update_powerup_timers(delta: float) -> void:
	# Update real-time duration for all active powerups
	for i in range(active_powerups.size() - 1, -1, -1):
		var powerup = active_powerups[i]
		if powerup.update_time(delta):
			active_powerups.remove_at(i)
			# If this was the active powerup, clear the type
			if powerup.name() == current_powerup_type:
				current_powerup_type = ""
				current_powerup_time_remaining = 0.0
		elif powerup.name() == current_powerup_type:
			# Update the time remaining for the active powerup
			if powerup is SlowdownPowerup:
				current_powerup_time_remaining = (
					SlowdownPowerup.DURATION - (powerup as SlowdownPowerup).time_active
				)
			elif powerup is MagnetPowerup:
				current_powerup_time_remaining = (
					MagnetPowerup.DURATION - (powerup as MagnetPowerup).time_active
				)
			elif powerup is PackerPowerup:
				current_powerup_time_remaining = (
					PackerPowerup.DURATION - (powerup as PackerPowerup).time_active
				)


func end_game() -> void:
	over = true
	derailed.emit()
	crash_noise.emit()


## Put the next passenger on a random free cell: open floor with no train on it.
func place_passenger() -> void:
	var free: Array[Vector2i] = []
	for cell in board.tiles:
		if not board.is_solid(cell) and cell not in dragon.body:
			free.append(cell)
	passenger = NO_PASSENGER if free.is_empty() else free[rng.randi_range(0, free.size() - 1)]


## Generate terrain: asphalt ground with random obstacles (cones, dumpsters, barriers).
## Ensures borders are walls, start cell and cell ahead are asphalt (walkable).
func _generate_terrain(grid_size: Vector2i, seed: int) -> Dictionary:
	var terrain := {}
	var gen_rng := RandomNumberGenerator.new()
	gen_rng.seed = seed

	# Start cell is at middle
	var start := grid_size / 2
	var ahead := start + Vector2i.RIGHT

	# Borders are walls; inside is asphalt with random obstacles
	for x in grid_size.x:
		for y in grid_size.y:
			var cell := Vector2i(x, y)
			var edge := x == 0 or y == 0 or x == grid_size.x - 1 or y == grid_size.y - 1

			if edge:
				terrain[cell] = "wall"
			elif cell == start or cell == ahead:
				# Start and ahead must be clear
				terrain[cell] = "asphalt"
			else:
				# 97% asphalt, 1% cone, 1% dumpster, 1% barrier (much sparser)
				var roll := gen_rng.randf()
				if roll < 0.97:
					terrain[cell] = "asphalt"
				elif roll < 0.98:
					terrain[cell] = "cone"
				elif roll < 0.99:
					terrain[cell] = "dumpster"
				else:
					terrain[cell] = "barrier"

	return terrain


## Put the next powerup on a random free cell, away from train, passengers, and other powerups.
## Also pre-selects the powerup type for consistent display.
func place_powerup() -> void:
	var free: Array[Vector2i] = []
	for cell in board.tiles:
		if not board.is_solid(cell) and cell not in dragon.body and cell != passenger:
			free.append(cell)
	powerup_location = (
		NO_PASSENGER if free.is_empty() else free[rng.randi_range(0, free.size() - 1)]
	)

	# Pre-select the powerup type so it displays with correct color immediately
	var roll := rng.randf()
	if roll < 0.33:
		powerup_type = "magnet"
	elif roll < 0.66:
		powerup_type = "slowdown"
	else:
		powerup_type = "packer"


## Activate the powerup at the current location using the pre-selected type.
func _activate_powerup() -> void:
	var powerup: Powerup

	# Create the pre-selected powerup type
	match powerup_type:
		"magnet":
			powerup = MagnetPowerup.new()
		"slowdown":
			powerup = SlowdownPowerup.new()
		"packer":
			powerup = PackerPowerup.new()
		_:
			powerup = MagnetPowerup.new()  # default fallback

	powerup.activate(self, dragon)
	active_powerups.append(powerup)
	current_powerup_type = powerup.name()
	current_powerup_time_remaining = 10.0  # 10 seconds in real time
	powerup_activated.emit(powerup.name())
