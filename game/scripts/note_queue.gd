extends Node
signal queue_changed
## Offline reader note queue. Notes are saved atomically to user://reader/notes_queue.json
## and uploaded to library/notes/ when content sync is configured and online.

const Store := preload("res://scripts/store.gd")
const Sync := preload("res://scripts/content_sync.gd")

const MAX_QUOTE := 600
const MAX_NOTE := 4000
const MAX_RETRY := 5

var store
var sync
var flushing := false

func queue_path() -> String:
	return store.base + "reader/notes_queue.json"

func _queue() -> Array:
	var q = Store.read_json(queue_path())
	return q if typeof(q) == TYPE_ARRAY else []

func _save_queue(q: Array) -> void:
	Store.write_json(queue_path(), q)
	queue_changed.emit()

func pending_count() -> int:
	return _queue().size()

func add_note(volume_id: String, chapter_id: String, quote: String, note: String) -> Dictionary:
	var q := quote.strip_edges()
	var n := note.strip_edges()
	if q.length() > MAX_QUOTE:
		q = q.substr(0, MAX_QUOTE)
	if n.length() > MAX_NOTE:
		n = n.substr(0, MAX_NOTE)
	var it := {
		"id": "%s-%s" % [Time.get_datetime_string_from_system(true).replace(":", "").replace("-", ""), Store.random_id()],
		"volume_id": volume_id,
		"chapter_id": chapter_id,
		"quote": q,
		"note": n,
		"created_at": Time.get_datetime_string_from_system(true) + "Z",
		"tries": 0,
	}
	var arr := _queue()
	arr.append(it)
	_save_queue(arr)
	return it

## Uploads queued notes to the configured content repo. Safe to call offline (keeps queue intact).
func flush() -> int:
	if flushing or sync == null or not sync.configured():
		return 0
	flushing = true
	var sent := 0
	var left := []
	for it in _queue():
		var name := Sync.PREFIX + "notes/%s.json" % it["id"]
		var put := JSON.stringify({
			"message": "reader note " + str(it["id"]),
			"branch": "main",
			"content": Marshalls.raw_to_base64(JSON.stringify(it, "\t").to_utf8_buffer()),
		})
		var r: Dictionary = await sync.request(HTTPClient.METHOD_PUT, "/repos/%s/contents/%s" % [Sync.REPO, name], put)
		if r["code"] in [200, 201, 422]:
			sent += 1
		else:
			it["tries"] = int(it.get("tries", 0)) + 1
			if int(it["tries"]) < MAX_RETRY:
				left.append(it)
	_save_queue(left)
	flushing = false
	return sent
