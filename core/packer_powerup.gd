## Train Packer: shrinks the train by removing cars without reducing score.
## Useful for maneuvering in tight spaces. Minimum length is 3 (head + 1 straight + tail).
class_name PackerPowerup
extends Powerup

const MINIMUM_LENGTH := 3
const SHRINK_AMOUNT := 3  # remove 3 cars total (small amount, not all excess)
const SHRINK_RATE := 1  # cars removed per tick
const DURATION := 10.0  # real-time seconds

var time_active := 0.0
var cars_to_remove := 0


func activate(_session: Session, dragon: Dragon) -> void:
	time_active = 0.0
	# Calculate how many cars to remove (up to 3, but respecting minimum)
	cars_to_remove = mini(SHRINK_AMOUNT, dragon.body.size() - MINIMUM_LENGTH)


func tick(_session: Session, dragon: Dragon) -> bool:
	# Remove one car per tick from the tail, if we still need to remove
	if cars_to_remove > 0 and dragon.body.size() > MINIMUM_LENGTH:
		dragon.body.pop_back()
		cars_to_remove -= 1

	return false  # never expires on tick; duration tracked in Session


func update_time(delta: float) -> bool:
	time_active += delta
	return time_active >= DURATION


func name() -> String:
	return "packer"
