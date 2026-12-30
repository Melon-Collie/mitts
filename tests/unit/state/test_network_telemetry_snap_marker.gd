extends GutTest

# A skater snapped across the ice is marked by itself, whether or not the player
# pressed the lag button, with what tells a dropped input stream from a
# prediction that went wrong.

var _saved: NetworkTelemetry = null
var _telemetry: NetworkTelemetry = null


func before_each() -> void:
	_saved = NetworkTelemetry.instance
	_telemetry = NetworkTelemetry.new()
	NetworkTelemetry.instance = _telemetry


func after_each() -> void:
	NetworkTelemetry.instance = _saved


func _snaps() -> Array:
	return _telemetry.session.to_dict()["auto_markers"].filter(
			func(m: Dictionary) -> bool: return m["trigger"] == "reconcile_snap")


func test_the_largest_snap_of_a_window_is_marked_with_its_inputs() -> void:
	NetworkTelemetry.record_reconcile(0.1, 4)
	NetworkTelemetry.record_reconcile(5.9, 93)
	NetworkTelemetry.record_reconcile(0.2, 5)
	_telemetry.tick(1.0)
	assert_eq(_snaps().size(), 1)
	assert_almost_eq(_snaps()[0]["snap_m"] as float, 5.9, 1e-4)
	assert_eq(_snaps()[0]["unacked_inputs"], 93)


func test_ordinary_corrections_are_not() -> void:
	NetworkTelemetry.record_reconcile(NetworkTelemetry.RECONCILE_SNAP_MARKER_M * 0.5, 4)
	_telemetry.tick(1.0)
	NetworkTelemetry.record_reconcile(0.1, 4)
	_telemetry.tick(1.0)
	assert_eq(_snaps().size(), 0)
