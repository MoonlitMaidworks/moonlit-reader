extends Node
## Optional Wi-Fi content sync client. Talks only to api.github.com for your configured repo
## YOUR_ORG/YOUR_CONTENT_REPO, scoped strictly under library/.
##  - library/index.json lists volumes, cast and questions with version, size and sha256.
##  - Volumes (with their new or changed pictures) download only on Wi-Fi unless cellular is allowed.
##    Everything is size + sha256 + format checked before it replaces the last good copy.
##  - Reading positions are never touched here.
## The token is never shown or logged; errors keep only the HTTP status code.

const Store := preload("res://scripts/store.gd")
const Library := preload("res://scripts/library.gd")
const SECRET_PATH := "res://scripts/sync_config.gd"
const K2 := [144, 29, 211, 86, 5, 172, 63, 238, 119, 44, 190, 8, 251, 101, 72, 157, 36, 222, 13, 95, 180, 67, 204, 51, 129, 250, 22, 113, 168, 39, 217, 74]
const REPO := "YOUR_ORG/YOUR_CONTENT_REPO"
const PREFIX := "library/"

signal sync_done(result: Dictionary)

var store
var library
var api_base := "https://api.github.com"
var network_override := ""   # tests: "wifi" or "cellular"
var token := ""
var timeout_s := 30.0
var transport: Callable      # tests: func(method, path, body) -> {code, body}
var busy := false
var _update_busy := false

## A value from the build-time secret script ("" in the clean source tree).
static func build_secret(name: String) -> String:
	if not ResourceLoader.exists(SECRET_PATH):
		return ""
	var s = load(SECRET_PATH)
	return "" if s == null else str(s.call(name))

static func load_token() -> String:
	return build_secret("token")

func _ready() -> void:
	if token == "":
		token = load_token()

func enabled() -> bool:
	return token != "" or transport.is_valid()

static func safe_path(p: String) -> bool:
	return p.begins_with(PREFIX) and not p.contains("..") and not p.contains("?") and not p.contains("#") and not p.contains("%") and not p.contains(" ")

static func _match(pattern: String, s: String) -> bool:
	var re := RegEx.create_from_string("^(?:" + pattern + ")$")
	return re.search(s) != null

static func valid_file(e) -> bool:
	return typeof(e) == TYPE_DICTIONARY and safe_path(str(e.get("path", ""))) and str(e.get("sha256", "")).length() == 64 and int(e.get("size", 0)) > 0

static func valid_item(e) -> bool:
	if not valid_file(e):
		return false
	var kind := str(e.get("type", ""))
	if kind == "volume":
		if not _match("vol[0-9]{1,3}", str(e.get("id", ""))) or str(e.get("version", "")) == "":
			return false
		for a in e.get("assets", []):
			if not valid_file(a) or not str(a.get("kind", "")) in ["plates", "covers"] or not _match("[A-Za-z0-9_-]+\\.(jpg|png)", str(a.get("name", ""))):
				return false
		return true
	return kind in ["cast", "questions"]

static func sha256(bytes: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(bytes)
	return h.finish().hex_encode()

func may_download() -> bool:
	var t := network_override if network_override != "" else network_type()
	return t == "wifi" or store.cellular_ok()

## "wifi" (Wi-Fi or Ethernet, also any desktop), "cellular", "none", "other" or "unknown".
static func network_type() -> String:
	if OS.get_name() != "Android":
		return "wifi"
	if not Engine.has_singleton("AndroidRuntime"):
		return "unknown"
	var rt = Engine.get_singleton("AndroidRuntime")
	var ctx = rt.getApplicationContext() if rt != null else null
	var cm = ctx.getSystemService("connectivity") if ctx != null else null
	if cm == null:
		return "other"
	var net = cm.getActiveNetwork()
	if net == null:
		return "none"
	var caps = cm.getNetworkCapabilities(net)
	if caps == null:
		return "other"
	if caps.hasTransport(1) or caps.hasTransport(3):
		return "wifi"
	if caps.hasTransport(0):
		return "cellular"
	return "other"

## Returns {code, body}. code 0 = no connection. Never logs headers or the token.
func request(method: int, path: String, body := "") -> Dictionary:
	if transport.is_valid():
		return transport.call(method, path, body)
	var none := {"code": 0, "body": PackedByteArray()}
	var repo_prefix := "/repos/%s/contents/" % REPO
	if token == "" or not path.begins_with(repo_prefix) or not safe_path(path.trim_prefix(repo_prefix)):
		return none
	var req := HTTPRequest.new()
	req.timeout = timeout_s
	req.max_redirects = 0
	add_child(req)
	var headers := PackedStringArray([
		"Authorization: Bearer " + token,
		"X-GitHub-Api-Version: 2022-11-28",
		"User-Agent: MoonlitReader",
		"Accept: " + ("application/vnd.github.raw+json" if method == HTTPClient.METHOD_GET else "application/vnd.github+json"),
	])
	if body != "":
		headers.append("Content-Type: application/json")
	if req.request(api_base + path, headers, method, body) != OK:
		req.queue_free()
		return none
	var r: Array = await req.request_completed
	req.queue_free()
	if int(r[0]) != HTTPRequest.RESULT_SUCCESS:
		return none
	return {"code": int(r[1]), "body": r[3]}

func _get_file(repo_path: String) -> Dictionary:
	return await request(HTTPClient.METHOD_GET, "/repos/%s/contents/%s" % [REPO, repo_path])

## Downloads one listed file; returns its bytes only if size and sha256 match, else null.
func _fetch(e: Dictionary):
	var r: Dictionary = await _get_file(str(e["path"]))
	if r["code"] != 200:
		return null
	var b: PackedByteArray = r["body"]
	return b if b.size() == int(e["size"]) and sha256(b) == str(e["sha256"]) else null

func status_text() -> String:
	if not enabled():
		return "Sync is off in this build."
	var last := str(store.get_value("last_sync", ""))
	var s := "Not synced yet" if last == "" else "Last synced " + last
	match str(store.get_value("sync_note", "")):
		"waiting_wifi": s += " · update waiting for Wi-Fi"
		"offline": s += " · no connection just now"
		"error": s += " · last sync had a problem"
	return s

func run_sync() -> Dictionary:
	var res := {"index": "skipped", "updated": [], "cast": false, "questions": false, "rejected": 0, "waiting_wifi": 0}
	if not enabled():
		res["index"] = "off"
		return res
	if busy:
		res["index"] = "busy"
		return res
	busy = true
	await _pass(res)
	var note := ""
	if res["index"] == "offline":
		note = "offline"
	elif res["index"] in ["error", "bad index"] or res["rejected"] > 0:
		note = "error"
	elif res["waiting_wifi"] > 0:
		note = "waiting_wifi"
	store.set_value("sync_note", note)
	if res["index"] in ["ok", "none yet"]:
		var t := Time.get_datetime_dict_from_system()
		store.set_value("last_sync", "%02d/%02d %02d:%02d" % [t.month, t.day, t.hour, t.minute])
	busy = false
	sync_done.emit(res)
	return res

func _pass(res: Dictionary) -> void:
	var r: Dictionary = await _get_file(PREFIX + "index.json")
	if r["code"] in [200, 404]:
		await check_app_update()
	if r["code"] == 404:
		res["index"] = "none yet"
		return
	if r["code"] != 200:
		res["index"] = "offline" if r["code"] == 0 else "error"
		return
	var j := JSON.new()
	if j.parse(r["body"].get_string_from_utf8()) != OK or typeof(j.data) != TYPE_DICTIONARY or typeof(j.data.get("items")) != TYPE_ARRAY:
		res["index"] = "bad index"
		return
	res["index"] = "ok"
	for e in j.data["items"]:
		if not valid_item(e):
			res["rejected"] += 1
			continue
		match str(e["type"]):
			"volume": await _volume(e, res)
			"cast", "questions": await _side_file(e, res)

## library/app_update.json -> {version_code, version_name, notes, download_url, sha256, published_at}.
## {} if it is not usable. A download_url that is not a plain https:// link is dropped (never opened).
static func parse_app_update(text: String) -> Dictionary:
	var j := JSON.new()
	if j.parse(text) != OK or typeof(j.data) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = j.data
	var code = d.get("version_code")
	if not typeof(code) in [TYPE_INT, TYPE_FLOAT] or float(code) != floor(float(code)) or int(code) < 1:
		return {}
	if typeof(d.get("version_name")) != TYPE_STRING:
		return {}
	var name: String = str(d["version_name"]).strip_edges()
	if name == "" or name.length() > 32:
		return {}
	var url := ""
	var raw_url = d.get("download_url", d.get("url", ""))
	if typeof(raw_url) == TYPE_STRING and safe_download_url(raw_url):
		url = raw_url
	var sha := str(d.get("sha256", "")) if typeof(d.get("sha256", "")) == TYPE_STRING else ""
	if not _match("[0-9A-Fa-f]{64}", sha):
		sha = ""
	var notes := str(d.get("notes", "")) if typeof(d.get("notes", "")) == TYPE_STRING else ""
	var published := str(d.get("published_at", "")) if typeof(d.get("published_at", "")) == TYPE_STRING else ""
	return {"version_code": int(code), "version_name": name, "notes": notes.strip_edges().left(300),
		"download_url": url, "sha256": sha.to_upper(), "published_at": published.left(40)}

## Only https:// links with a host and no spaces or control characters may be opened.
static func safe_download_url(url: String) -> bool:
	if not url.begins_with("https://") or url.length() <= 8 or url.length() > 2000:
		return false
	for i in url.length():
		var c := url.unicode_at(i)
		if c <= 32 or c == 127:
			return false
	var host := url.substr(8).split("/")[0].split("?")[0].split("#")[0]
	return host != "" and not host.contains("@")

## Fetches library/app_update.json and remembers the latest valid notice in the saved state, so the
## banner survives restarts. Returns {status: ok|none|invalid|offline|error|off|busy}.
## Offline or a server error keeps what we knew; a removed (404) or unusable file clears it.
## Tiny file, so it is checked on any network.
func check_app_update() -> Dictionary:
	if not enabled():
		return {"status": "off"}
	if _update_busy:
		return {"status": "busy"}
	_update_busy = true
	var r: Dictionary = await _get_file(PREFIX + "app_update.json")
	_update_busy = false
	var status := ""
	if r["code"] == 404:
		store.save_app_update({})
		status = "none"
	elif r["code"] == 200:
		var u := parse_app_update(r["body"].get_string_from_utf8())
		store.save_app_update(u)
		status = "ok" if not u.is_empty() else "invalid"
	else:
		status = "offline" if r["code"] == 0 else "error"
	return {"status": status}

func _side_file(e: Dictionary, res: Dictionary) -> void:
	var kind := str(e["type"])
	var target: String = library.dir() + kind + ".json"
	if FileAccess.file_exists(target) and sha256(FileAccess.get_file_as_bytes(target)) == str(e["sha256"]):
		return
	# questions are tiny and time sensitive, so they arrive on any network
	if kind == "cast" and not may_download():
		res["waiting_wifi"] += 1
		return
	var b = await _fetch(e)
	if b == null:
		res["rejected"] += 1
		return
	var j := JSON.new()
	var want := "volumes" if kind == "cast" else "questions"
	if j.parse(b.get_string_from_utf8()) != OK or typeof(j.data) != TYPE_DICTIONARY or not j.data.has(want) or not Store.write_bytes(target, b):
		res["rejected"] += 1
		return
	res[kind] = true

func _volume(e: Dictionary, res: Dictionary) -> void:
	var id := str(e["id"])
	var have: Dictionary = library.load_volume(id)
	if not have.is_empty() and Library.version_cmp(str(e["version"]), str(have["version"])) <= 0:
		return
	if not may_download():
		res["waiting_wifi"] += 1
		return
	var b = await _fetch(e)
	var j := JSON.new()
	if b == null or j.parse(b.get_string_from_utf8()) != OK or not Library.valid_volume(j.data) \
			or str(j.data["id"]) != id or str(j.data["version"]) != str(e["version"]):
		res["rejected"] += 1
		return
	var staged := []   # [target path, bytes]: nothing is replaced until every file has checked out
	for a in e.get("assets", []):
		var target: String = library.dir() + "%s/%s" % [a["kind"], a["name"]]
		var current: String = library.image_path(str(a["kind"]), str(a["name"]))
		if current != "" and sha256(FileAccess.get_file_as_bytes(current)) == str(a["sha256"]):
			continue
		var bytes = await _fetch(a)
		if bytes == null:
			res["rejected"] += 1
			return
		staged.append([target, bytes])
	var names := {}
	for a in e.get("assets", []):
		names["%s/%s" % [a["kind"], a["name"]]] = true
	for c in j.data["chapters"]:
		for blk in c["blocks"]:
			if blk["type"] == "plate" and not names.has("plates/" + str(blk["image"])) and library.image_path("plates", str(blk["image"])) == "":
				res["rejected"] += 1
				return
	for s in staged:
		if not Store.write_bytes(s[0], s[1]):
			res["rejected"] += 1
			return
	if not Store.write_bytes(library.dir() + "volumes/%s.json" % id, b):
		res["rejected"] += 1
		return
	var log := str(e.get("changelog", j.data.get("changelog", ""))).strip_edges().replace("\n", " ")
	store.set_badge(id, log if log != "" else ("New volume" if have.is_empty() else "Text corrections"))
	res["updated"].append(id)
