## Magnet: pulls passengers toward the train head over a radius.
class_name MagnetPowerup
extends Powerup

const RADIUS := 1.5  # cells from train head (smaller radius)
const DURATION := 10.0  # real-time seconds

var time_active := 0.0


func activate(_session: Session, _dragon: Dragon) -> void:
	time_active = 0.0


func tick(session: Session, dragon: Dragon) -> bool:
	var head := dragon.body[0]

	# Pick up all passengers within radius of the train head
	if session.passenger != Session.NO_PASSENGER:
		var distance := head.distance_to(session.passenger)
		if distance <= RADIUS:
			session.score += 1
			session.dragon.grow(Session.CARS_PER_PASSENGER)
			session.place_passenger()
			session.boarded.emit(head)
			session.whistle_noise.emit()

	return false  # never expires on tick; duration tracked in Session


func update_time(delta: float) -> bool:
	time_active += delta
	return time_active >= DURATION


func name() -> String:
	return "magnet"
