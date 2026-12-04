## Base class for powerups. Each powerup is a strategy that modifies game rules.
## Powerups are owned by Session and activated when the train head reaches them.
class_name Powerup
extends RefCounted


## Called when the powerup is picked up. Apply initial effects here.
func activate(_session: Session, _dragon: Dragon) -> void:
	pass


## Called once per tick while the powerup may be active.
## Return true when the powerup should be removed (duration expired or effect complete).
func tick(_session: Session, _dragon: Dragon) -> bool:
	return true  # default: remove immediately


## Called each frame with real-time delta for powerups that track real time.
## Return true when the powerup should be removed.
func update_time(_delta: float) -> bool:
	return false  # default: not expired


## Human-readable name for debugging and signals.
func name() -> String:
	return "powerup"
