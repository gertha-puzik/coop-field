extends Node

const ENDPOINT := "https://phainonsmilk.ru/cfg/console/water"
const DEFAULTS := {"slow1": 30, "slow2": 45, "slow3": 60, "slow4": 80,
	"sink1": 10, "sink2": 15, "sink3": 35, "sink4": 45, "swimDepth": 4}

var values := DEFAULTS.duplicate()
var connected := false
var endpoint := ENDPOINT
var http := HTTPRequest.new()
var interval := Timer.new()

func _ready() -> void:
	add_child(http)
	http.max_redirects = 0
	http.timeout = 4
	http.body_size_limit = 16384
	http.use_threads = true
	http.request_completed.connect(_received)
	add_child(interval)
	interval.timeout.connect(refresh)
	interval.start(5.0)
	refresh()

func refresh() -> void:
	if http.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED:
		if http.request(endpoint, ["Cache-Control: no-cache", "Accept: application/json"]) != OK:
			connected = false

func _received(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	connected = false
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var packet: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not packet is Dictionary or not packet.get("rules") is Dictionary:
		return
	var next := {}
	for key: String in DEFAULTS:
		var number: Variant = packet.rules.get(key)
		if not (number is float or number is int) or not is_finite(float(number)):
			return
		var minimum := 1 if key == "swimDepth" else 0
		var maximum := 4 if key == "swimDepth" else 99
		if float(number) < minimum or float(number) > maximum or float(number) != int(number):
			return
		next[key] = int(number)
	values = next
	connected = true

func speed_factor(depth: int) -> float:
	return 1.0 - float(values.get("slow%d" % depth, 0)) * 0.01

func immersion(depth: int) -> float:
	return 0.46 * float(values.get("sink%d" % depth, 0)) * 0.01

func can_swim(depth: int) -> bool:
	return depth >= int(values.swimDepth)
