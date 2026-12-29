extends RefCounted
class_name RoomWriter

## Byte-stable re-serialisation (PLAN H.3): the two laws the pack store relies on are
##   parse(write(parse(x))) == parse(x)   (in hash terms)
##   write(parse(write(x)))  == write(x)
##
## The way to satisfy both *and* keep an author's comments (PLAN WP-3 detail: "the parser
## keeps the original line text so a comment can be reproduced on save") is to replay the
## lines the parser stored rather than rebuild them from fields. Only the `proof:` block
## is regenerated from the parsed dictionary, in a fixed key order.
##
## The writer deliberately does NOT mint a hash: 14.7 says an edit *drops* the proof, so
## silently writing a fresh digest here would hide an unproven room behind a plausible one.
## `tools/prove_all.gd` (WP-9/12) is what fills `hash:` in.


const PROOF_KEYS := ["hash", "solver", "min_moves", "min_ticks", "twitch", "solution"]


static func write_text(room: RoomParser.Room) -> String:
	## The whole file, one LF per line, file ends with a newline.
	return "\n".join(write_lines(room)) + "\n"


static func write_lines(room: RoomParser.Room) -> Array[String]:
	var out: Array[String] = []

	# Everything above `proof:` exactly as authored (the parser already trimmed trailing
	# whitespace and normalised newlines, which is what makes a second pass identical).
	for line in room.source_lines:
		out.append(_rtrim(line))

	if not room.proof.is_empty():
		out.append("proof:")
		for key in PROOF_KEYS:
			if room.proof.has(key):
				out.append("  %s: %s" % [key, room.proof[key]])
		# Keys the file carried but the fixed order does not know about: kept, sorted, so
		# nothing the parser understood is ever silently dropped.
		var extra := []
		for key in room.proof.keys():
			if not PROOF_KEYS.has(key):
				extra.append(key)
		extra.sort()
		for key in extra:
			out.append("  %s: %s" % [key, room.proof[key]])

	return out


static func _rtrim(s: String) -> String:
	var end := s.length()
	while end > 0 and (s.substr(end - 1, 1) == " " or s.substr(end - 1, 1) == "\t"):
		end -= 1
	return s.substr(0, end)
