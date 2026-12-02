## The train's movement on the grid: no Nodes, no engine callbacks, testable headless.
## (The class keeps the starter's name, Dragon; DESIGN.md maps "train" to it.)
class_name Dragon
extends RefCounted

const MAX_QUEUED_TURNS := 2

var size: Vector2i
var body: Array[Vector2i] = []  # head first
var heading := Vector2i.RIGHT
var _turns: Array[Vector2i] = []  # turns wait here until the next tick (Command)
var _growth := 0  # cars still owed: each tick that pays one keeps the last car


func _init(grid_size: Vector2i, length := 4) -> void:
	size = grid_size
	@warning_ignore("integer_division")  # the middle cell, rounded down, on purpose
	var start := grid_size / 2
	for i in length:
		body.append(start - heading * i)


## Queue a turn. Ignored if it would reverse into the neck or repeat the last turn,
## so two quick key presses within one tick still behave.
func turn(direction: Vector2i) -> void:
	var last: Vector2i = heading if _turns.is_empty() else _turns.back()
	if direction == last or direction == -last or _turns.size() >= MAX_QUEUED_TURNS:
		return
	_turns.append(direction)


func next_cell() -> Vector2i:
	var direction: Vector2i = heading if _turns.is_empty() else _turns.front()
	return body[0] + direction


## Add cars to the end of the train, one per tick from the next tick on.
func grow(cars: int) -> void:
	_growth += cars


## Advance one cell, taking the next queued turn first. No wrap-around: Session ends the
## run when the head reaches a solid tile, so the train never needs to leave the board.
func tick() -> void:
	if not _turns.is_empty():
		heading = _turns.pop_front()
	body.push_front(body[0] + heading)
	if _growth > 0:
		_growth -= 1  # the last car stays put, so the train is one car longer
	else:
		body.pop_back()
