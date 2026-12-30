class_name MatchServers
extends RefCounted

# Asks the backend for a server to play a match on
# (supabase/functions/match, docs/dedicated-server-plan.md, §11). Every way of
# not getting one is the same answer, "", and the match is played on the
# leader's machine.

# A server's image can have to be downloaded to where it was placed.
const _READY_WITHIN_S: float = 90.0
const _ASK_AGAIN_S: float = 1.5
# The release a build from source should ask for, which has none of its own.
const VERSION_ENV: String = "MITTS_SERVER_VERSION"

# A test of the whole chain points it at a stand-in (tools/server_trip_runner.gd).
static var url: String = SupabaseConfig.URL + "/functions/v1/match"

var _cancelled: bool = false


# There is a server only for a release, whose image CI built beside it.
static func version() -> String:
	var given: String = OS.get_environment(VERSION_ENV)
	return given if not given.is_empty() or BuildInfo.VERSION == "dev" else BuildInfo.VERSION


# Whether `config` can be played on one: a server knows its players by SteamID.
static func can_host(config: MatchConfig) -> bool:
	return not version().is_empty() and config.problem().is_empty() \
			and not config.human_seats().is_empty()


# The server's "host:port" once it is up, or "".
func find(config: MatchConfig) -> String:
	var asked: Dictionary = await _call(HTTPClient.METHOD_POST, url,
			JSON.stringify({"version": version(), "config": config.to_dict()}))
	var id: String = str(asked.get("id", ""))
	if id.is_empty():
		push_warning("MatchServers: no server (%s)" % str(asked.get("why", asked.get("error", "no answer"))))
		return ""
	var give_up_ms: int = Time.get_ticks_msec() + int(_READY_WITHIN_S * 1000.0)
	while not _cancelled and Time.get_ticks_msec() < give_up_ms:
		var status: Dictionary = await _call(HTTPClient.METHOD_GET, "%s?id=%s" % [url, id.uri_encode()])
		var address: String = address_in(status)
		if not address.is_empty():
			return "" if _cancelled else address
		if status.get("state", "") == "failed":
			break
		await _tree().create_timer(_ASK_AGAIN_S).timeout
	push_warning("MatchServers: server %s did not come up" % id)
	return ""


# One that comes up for nobody gives up by itself (ServerAttendance).
func cancel() -> void:
	_cancelled = true


static func address_in(status: Dictionary) -> String:
	if status.get("state", "") != "ready":
		return ""
	return "%s:%d" % [status.get("host", ""), int(status.get("port", 0))]


# {} for anything but a JSON object.
func _call(method: HTTPClient.Method, to: String, body: String = "") -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = SupabaseConfig.REQUEST_TIMEOUT_S
	_tree().root.add_child(http)
	var answer: Dictionary = {}
	if http.request(to, ["apikey: " + SupabaseConfig.ANON_KEY, "Content-Type: application/json"],
			method, body) == OK:
		var done: Array = await http.request_completed
		var json := JSON.new()
		if json.parse((done[3] as PackedByteArray).get_string_from_utf8()) == OK \
				and json.data is Dictionary:
			answer = json.data
	http.queue_free()
	return answer


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree
