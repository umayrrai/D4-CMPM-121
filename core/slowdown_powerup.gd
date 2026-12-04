## Slowdown: reduces the train's tick rate (makes it move slower) temporarily.
class_name SlowdownPowerup
extends Powerup

const SLOW_MULTIPLIER := 1.5  # tick duration multiplier (1.5x slower)
const DURATION := 10.0  # real-time seconds

var time_active := 0.0


func activate(session: Session, _dragon: Dragon) -> void:
	time_active = 0.0
	session.slow_mode_enabled = true


func tick(session: Session, _dragon: Dragon) -> bool:
	session.slow_mode_active = true
	return false  # never expires on tick; duration tracked in Session


func update_time(delta: float) -> bool:
	time_active += delta
	return time_active >= DURATION


func name() -> String:
	return "slowdown"
