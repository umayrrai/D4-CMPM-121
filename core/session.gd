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

const CARS_PER_PASSENGER := 1
const NO_PASSENGER := Vector2i(-1, -1)  # every free cell is full of train: nowhere to wait

var board: Board
var dragon: Dragon
var passenger := NO_PASSENGER  # the cell where the next passenger waits
var score := 0  # passengers picked up this run
var started := false  # nothing moves until the first arrow key
var over := false  # set by a crash; tick() does nothing after it
var rng := RandomNumberGenerator.new()


## rng_seed fixes where passengers appear, so tests can predict it; the game passes a
## different one each run.
func _init(grid_size: Vector2i, rng_seed := 0) -> void:
	rng.seed = rng_seed
	board = Board.new()
	board.size = grid_size
	board.tiles = _generate_terrain(grid_size, rng_seed)
	dragon = Dragon.new(grid_size)
	place_passenger()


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
