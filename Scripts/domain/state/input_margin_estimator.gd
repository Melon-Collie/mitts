class_name InputMarginEstimator
extends RefCounted

# Host-side, one a client: the input margin that client needs, from how early
# its inputs arrive. An input stamped with margin `m` that the host reads `slack`
# before its stamp needed `m - slack` of it, whatever `m` was, so the target
# follows a measurement and there is no loop to wind up.

# The share of inputs the margin gets there in time.
const COVERAGE: float = 0.995
# Over the measured need, for the sim clocks' slew.
const GUARD_S: float = 0.002
# A join's first inputs wait on the scene load.
const WARMUP_S: float = 1.0
# Enough for the coverage to be read off a handful of inputs, not one.
const READY_S: float = 20.0
const BIN_S: float = 0.001
const BINS: int = 64
# The histogram fades to half in HALF_LIFE_S, a step every FADE_S. At 90 inputs a
# second COVERAGE then leaves out nine or so: one hitch of 100 ms.
const HALF_LIFE_S: float = 15.0
const FADE_S: float = 2.0

var _bins: PackedFloat32Array = PackedFloat32Array()
var _weight: float = 0.0
var _seen: int = 0
var _fade: float = pow(0.5, FADE_S / HALF_LIFE_S)
var _inputs_per_s: float = 0.0
var _need_s: float = 0.0


func _init(inputs_per_s: int) -> void:
	_inputs_per_s = float(inputs_per_s)
	_bins.resize(BINS)


func note(margin_s: float, slack_s: float) -> void:
	if not is_finite(margin_s) or not is_finite(slack_s):
		return
	_seen += 1
	if _seen <= int(WARMUP_S * _inputs_per_s):
		return
	_bins[clampi(floori((margin_s - slack_s) / BIN_S), 0, BINS - 1)] += 1.0
	_weight += 1.0
	if _seen % int(FADE_S * _inputs_per_s) == 0:
		_need_s = _measure()
		for i: int in BINS:
			_bins[i] *= _fade
		_weight *= _fade


func is_ready() -> bool:
	return _seen >= int((WARMUP_S + READY_S) * _inputs_per_s)


# The margin that would have got COVERAGE of the recent inputs there in time, s.
func need_s() -> float:
	return _need_s


func target_s() -> float:
	return _need_s + GUARD_S


func _measure() -> float:
	var late: float = (1.0 - COVERAGE) * _weight
	var above: float = 0.0
	for i: int in range(BINS - 1, -1, -1):
		above += _bins[i]
		if above > late:
			return float(i + 1) * BIN_S
	return 0.0
