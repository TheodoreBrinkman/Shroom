extends RefCounted
class_name EnemyKinds

## 7.2 / 7.3: the kind id is the only key, and this registry is the one place a pattern
## id becomes a behaviour object. The switch is here, once, and is a line per kind -
## the kinds themselves hold no knowledge of each other, and no kind's arithmetic appears
## in another's file (the request that split WP-7's monolith).
##
## A kind with no row here is not a bug to fix in this file: a `future` row (7.3) is a
## registered kind the validator refuses to build, so `make` answers null and the body
## never acts.

static func make(pattern: String) -> EnemyKind:
	match pattern:
		"patrol":
			return PatrolMotion.new()
		"bee":
			return BeeMotion.new()
		"spider":
			return SpiderMotion.new()
		"lobber":
			return LobberMotion.new()
		"chompah":
			return ChompahMotion.new()
	return null

