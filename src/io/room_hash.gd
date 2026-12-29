extends RefCounted
class_name RoomHash

## 14.7 room hash: SHA-256 over the room's own lines in file order - `name`, `size`,
## `theme`, the whole `grid:` block, every entity line **and every comment** - with the
## `proof:` block excluded (a block cannot contain its own hash).
##
## This is the WP-3 freeze. Normalisation is exactly two things and nothing else:
##   1. newline style -> LF only;
##   2. trailing whitespace on each line -> trimmed.
## Leading indent, blank lines, comment text, entity order and casing are all *hashed*,
## which is why moving one `#` in a comment, renaming the room or swapping two entity
## lines invalidates the proof and the accepted records at the same moment (16.4).


static func hash_text(text: String) -> String:
	## Returns the lowercase hex digest for a whole room file.
	return _join(normalised_lines(text)).sha256_text()


static func hash_line(text: String) -> String:
	## The exact string a room file writes into `hash:`.
	return "sha256:" + hash_text(text)


static func normalised_lines(text: String) -> Array[String]:
	## The hashed line list: everything above `proof:`, trailing whitespace trimmed.
	## Exposed so tests and the validator can show *which* line list was hashed.
	var out: Array[String] = []
	var lines := _split_lf(text)
	for line in lines:
		if line.strip_edges(true, true) == "proof:":
			break
		out.append(_rtrim(line))
	return out


static func of_lines(lines: Array[String]) -> String:
	## Hash of an already-normalised line list (what the writer re-reads after a save).
	return _join(lines).sha256_text()


static func _split_lf(text: String) -> Array[String]:
	var out: Array[String] = []
	for raw in text.split("\n"):
		out.append(raw.replace("\r", ""))
	while out.size() > 0 and out[out.size() - 1] == "":
		out.remove_at(out.size() - 1)
	return out


static func _join(lines: Array[String]) -> String:
	## One LF between lines, no trailing newline in the hashed bytes.
	var s := ""
	for i in lines.size():
		if i > 0:
			s += "\n"
		s += lines[i]
	return s


static func _rtrim(s: String) -> String:
	var end := s.length()
	while end > 0 and (s.substr(end - 1, 1) == " " or s.substr(end - 1, 1) == "\t"):
		end -= 1
	return s.substr(0, end)
