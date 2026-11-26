extends AudioStreamPlayer

# Short mechanical recordings. See assets/audio/ATTRIBUTION.txt for credits.
const UPSHIFT = preload("res://assets/audio/shift_up.wav")
const DOWNSHIFT = preload("res://assets/audio/shift_down.wav")
const NEUTRAL = preload("res://assets/audio/shift_neutral.wav")

func play_shift(before: int, after: int) -> void:
	if before == after:
		return
	if after == 0:
		stream = NEUTRAL
		volume_db = -23.0
	elif after < before or (before == 0 and after == 1):
		stream = DOWNSHIFT
		volume_db = -20.0
	else:
		stream = UPSHIFT
		volume_db = -16.0
	play()
