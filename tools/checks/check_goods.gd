extends RefCounted
## M4-3: the 24 v1.0 goods (design.md §6.1) with grade, price, decay and a sourced origin / shipping port / demand
## record. A link without a source is marked "게임용 각색" (user decision 2026-12-16).

const V1_GOODS := ["ginseng", "rice", "silver", "copper", "lacquerware", "raw_silk", "silk", "porcelain", "ginger", "tea",
	"pepper", "clove", "nutmeg", "cinnamon", "saffron", "turmeric", "cotton", "carpet", "chintz", "coffee", "tin", "gems",
	"pearls", "indigo"]
const GRADES := ["common", "fine", "rare"]
const ADAPTED := "게임용 각색"

var t: Node


func run(tester: Node) -> void:
	t = tester
	var ids: Array = GameData.goods.map(func(g: Dictionary) -> String: return str(g["id"]))
	var want := V1_GOODS.duplicate()
	ids.sort()
	want.sort()
	t.check(ids == want, "the catalogue is the 24 v1.0 goods of design.md §6.1 (%d) %s" % [ids.size(), _diff(ids, want)])
	var bad: Array = []
	for g in GameData.goods:
		var n: Dictionary = g["name"]
		if not str(g.get("grade", "")) in GRADES or str(n.get("en", "")).strip_edges() == "" or str(n.get("ko", "")).strip_edges() == "":
			bad.append(str(g["id"]))
	t.check(bad.is_empty(), "every good has an English and Korean name and a grade (common / fine / rare) %s" % [bad])
	var bad_decay: Array = GameData.goods.filter(func(g: Dictionary) -> bool: return not decay_ok(str(g["id"]), float(g["decay"]))) \
		.map(func(g: Dictionary) -> String: return "%s %s" % [g["id"], g["decay"]])
	t.check(bad_decay.is_empty() and decay_ok("rice", 0.0) and not decay_ok("rice", 0.05) and not decay_ok("coffee", 0.001),
		"decay per sea day follows §6.1: rice 0-0.2 %%, tea and coffee 0.5 %%, other goods 0 %s" % [bad_decay])
	var no_src: Array = GameData.goods.filter(func(g: Dictionary) -> bool: return not source_ok(str(g.get("source", "")))) \
		.map(func(g: Dictionary) -> String: return str(g["id"]))
	t.check(no_src.is_empty(), "every good names its origin, shipping port and demand, each with a document or marked %s %s" % [ADAPTED, no_src])
	var cases := {"": false, "산지: Clove / 선적항: 암본 — 게임용 각색": false,
		"산지: Clove / 선적항: 암본 — 게임용 각색 / 수요: 믈라카": false,
		"산지: clove / 선적항: 암본 — 게임용 각색 / 수요: 믈라카 — 게임용 각색": false,
		"산지: 말루쿠 — 게임용 각색 / 선적항: 암본 — 게임용 각색 / 수요: 믈라카 — 게임용 각색": true,
		"산지: XYZ / 선적항: ABC / 수요: DEF": false,
		"산지: Clove(말루쿠) / 선적항: 암본 — 게임용 각색 / 수요: 믈라카 — 게임용 각색 / 수요: 인도 — 게임용 각색": false,
		"산지: Clove / 선적항: 암본 — 게임용 각색 / 수요: 믈라카 — 게임용 각색": false,
		"산지: 말루쿠 — Clove / 선적항: 암본 — 게임용 각색 / 수요: 믈라카 — 게임용 각색": true}
	var wrong: Array = []
	for s in cases:
		if source_ok(s) != cases[s]:
			wrong.append(s)
	t.check(wrong.is_empty(), "the goods source check rejects missing parts and undocumented links %s" % [wrong])


## "산지: ... / 선적항: <port> / 수요: ...": each part exactly once, naming its place in Korean, with a document
## (a Latin article title, capitalised, or a title in 「」) or "게임용 각색". Whether the document supports the link
## is the human review of §11.4, not this check.
static func source_ok(src: String) -> bool:
	var doc := RegEx.create_from_string("[A-Z][A-Za-z]{2,}|「[^」]{2,}」")
	var place := RegEx.create_from_string("[가-힣]{2,}")
	var parts := {}
	for part in src.split(" / "):
		for key in ["산지: ", "선적항: ", "수요: "]:
			if part.begins_with(key):
				if parts.has(key):
					return false   # one record per part
				parts[key] = part.substr(key.length())
	if parts.size() != 3:
		return false
	for key in parts:
		var s := str(parts[key])
		if place.search(s.replace(ADAPTED, "")) == null or (doc.search(s) == null and not s.contains(ADAPTED)):
			return false
	return true


static func decay_ok(gid: String, d: float) -> bool:
	match gid:
		"rice":
			return d >= 0.0 and d <= 0.002
		"tea", "coffee":
			return is_equal_approx(d, 0.005)
	return d == 0.0


func _diff(a: Array, b: Array) -> String:
	var extra := a.filter(func(x: Variant) -> bool: return not x in b)
	var missing := b.filter(func(x: Variant) -> bool: return not x in a)
	return "" if extra.is_empty() and missing.is_empty() else "extra %s missing %s" % [extra, missing]
