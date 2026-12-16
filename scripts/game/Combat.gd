class_name Combat
extends RefCounted
## Automatic combat (design.md §10.1 item 5, slice §11.1 "automatic combat only"). Everything is decided at departure
## from the voyage seed and stored in the voyage's "encounter"; the arrival settlement applies it once (World).
## Slice: weak pirates only (levels 1-5), no boarding and no capture, typhoons wait for M5 events.
##
## chance to meet pirates = min(maxChance, perDay * sea days)
## the player picks what the fleet does when they meet (at departure):
##   fight: rounds of fire. Damage a round = firepower * roll(0.7..1.3) * damagePerGun; a side breaks at half its hull.
##          won -> bounty gold; lost -> cargo loss lostCargoBp and the fleet runs to the nearest port it may enter
##   flee:  escape chance = clamp(0.5 + (fleet speed - pirate speed) / pirate speed * fleeSlope, 0.1, 0.9);
##          caught -> a fight with the fleet's fire at caughtFire
##   toll:  pirates take tollBp of every cargo lot, nothing else
## Draws are FNV-1a hashes of (seed, label): the same on every device.

const POLICIES := ["fight", "flee", "toll"]
const RESULTS := ["none", "won", "lost", "fled", "paid"]
const MAX_ROUNDS := 12


static func cfg(key: String) -> float:
	return float(Settings.data["combat"][key])


## Uniform 0..1 from the voyage seed and a label.
static func roll(seed: int, label: String) -> float:
	return float(PriceCalc.fnv1a32("%d|%s" % [seed, label])) / 4294967296.0


static func chance(sea_days: float, patrol: float = 0.0) -> float:
	if not Settings.data["combat"]["enabled"]:
		return 0.0
	return clampf(clampf(cfg("perDay") * sea_days, 0.0, cfg("maxChance")) + patrol, 0.0, 1.0)


static func fleet_firepower(f: Dictionary) -> float:
	var p := 0.0
	for i in f["ships"].size():
		p += Upgrades.ship_firepower(f, i)
	return p


static func fleet_hull(f: Dictionary) -> float:
	var h := 0.0
	for i in f["ships"].size():
		h += Upgrades.ship_hull(f, i)
	return h * float(f.get("hull_bp", 10000)) / 10000.0


## The pirate met on a voyage with `seed` (weak pirates of the slice).
static func pirate(seed: int) -> Dictionary:
	var lo: Array = Settings.data["combat"]["pirateFire"]
	var hl: Array = Settings.data["combat"]["pirateHull"]
	var sp: Array = Settings.data["combat"]["pirateSpeed"]
	return {"fire": lerpf(float(lo[0]), float(lo[1]), roll(seed, "p_fire")),
		"hull": lerpf(float(hl[0]), float(hl[1]), roll(seed, "p_hull")),
		"speed": lerpf(float(sp[0]), float(sp[1]), roll(seed, "p_speed"))}


## A fight: true when the pirate breaks first (a round where both break goes to the side with more hull left).
static func fight(seed: int, fire: float, hull: float, p: Dictionary) -> bool:
	var dmg := cfg("damagePerGun")
	var mine := hull
	var theirs := float(p["hull"])
	for r in MAX_ROUNDS:
		theirs -= fire * lerpf(0.7, 1.3, roll(seed, "f%d" % r)) * dmg
		mine -= float(p["fire"]) * lerpf(0.7, 1.3, roll(seed, "e%d" % r)) * dmg
		var they_break := theirs <= float(p["hull"]) * 0.5
		var i_break := mine <= hull * 0.5
		if they_break and i_break:
			return theirs / float(p["hull"]) < mine / hull
		if they_break or i_break:
			return they_break
	return mine / hull >= theirs / float(p["hull"])   # nobody broke: the pirate gives up unless it is ahead


static func flee_chance(fleet_speed: float, p: Dictionary) -> float:
	var ps := float(p["speed"])
	return clampf(0.5 + (fleet_speed - ps) / ps * cfg("fleeSlope"), 0.1, 0.9)


## The encounter of a voyage: {"met", "policy", "result", "cargo_bp", "bounty", "lost"}. cargo_bp = basis points of
## every cargo lot taken (floored per lot at settlement), bounty = cents paid at arrival, lost = run to the nearest port.
static func resolve(seed: int, f: Dictionary, sea_days: float, fleet_speed: float, policy: String, patrol: float = 0.0) -> Dictionary:
	var out := {"met": false, "policy": policy, "result": "none", "cargo_bp": 0, "bounty": 0, "lost": false}
	if roll(seed, "meet") >= chance(sea_days, patrol):
		return out
	out["met"] = true
	var p := pirate(seed)
	var fire := fleet_firepower(f)
	if policy == "toll":
		out.merge({"result": "paid", "cargo_bp": int(cfg("tollBp"))}, true)
		return out
	if policy == "flee":
		if roll(seed, "flee") < flee_chance(fleet_speed, p):
			out["result"] = "fled"
			return out
		fire *= cfg("caughtFire")
	if fight(seed, fire, fleet_hull(f), p):
		var b: Array = Settings.data["combat"]["bountyG"]
		out.merge({"result": "won", "bounty": int(round(lerpf(float(b[0]), float(b[1]), roll(seed, "bounty")))) * 100}, true)
	else:
		out.merge({"result": "lost", "cargo_bp": int(cfg("lostCargoBp")), "lost": true}, true)
	return out


## Risk shown before departure (design.md §8.2), without the voyage's own draws: the chance to meet pirates, the
## chance to come off badly with this policy (over `samples` seeds) and the cargo share at stake.
static func risk(f: Dictionary, sea_days: float, fleet_speed: float, policy: String, samples: int = 200) -> Dictionary:
	var bad := 0
	for i in samples:
		var s := PriceCalc.fnv1a32("risk|%d" % i)
		var p := pirate(s)
		var fire := fleet_firepower(f)
		if policy == "toll":
			bad += 1
			continue
		if policy == "flee":
			if roll(s, "flee") < flee_chance(fleet_speed, p):
				continue
			fire *= cfg("caughtFire")
		if not fight(s, fire, fleet_hull(f), p):
			bad += 1
	var loss_bp := int(cfg("tollBp")) if policy == "toll" else int(cfg("lostCargoBp"))
	return {"chance": chance(sea_days), "bad": float(bad) / float(samples), "loss_bp": loss_bp}


const LOAD_MAX_BOUNTY := 1000000   # cents (10,000G): loading limit, fixed so a save never depends on the settings
## Results each policy can end in.
const POLICY_RESULTS := {"fight": ["none", "won", "lost"], "flee": ["none", "fled", "won", "lost"], "toll": ["none", "paid"]}


## "" when a saved encounter is one this build can settle: {} (none, as saved by M2), the M2 test form {"lost": bool},
## or a full record whose fields agree with its result.
static func bad(e: Variant) -> String:
	if typeof(e) != TYPE_DICTIONARY:
		return "bad encounter"
	if e.is_empty():
		return ""
	if not e.has("result"):
		return "" if e.size() == 1 and typeof(e.get("lost")) == TYPE_BOOL else "bad encounter"
	var r := str(e["result"])
	if typeof(e["result"]) != TYPE_STRING or typeof(e.get("policy")) != TYPE_STRING or not str(e["policy"]) in POLICIES \
			or not r in POLICY_RESULTS[str(e["policy"])] or typeof(e.get("lost")) != TYPE_BOOL or typeof(e.get("met")) != TYPE_BOOL:
		return "bad encounter"
	for k in ["cargo_bp", "bounty"]:
		var v: Variant = e.get(k)
		if not (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) or float(v) != floorf(float(v)) or float(v) < 0.0 \
				or (k == "cargo_bp" and float(v) > 10000.0) or (k == "bounty" and float(v) > float(LOAD_MAX_BOUNTY)):
			return "bad encounter"
	var bp := int(e["cargo_bp"])
	var bounty := int(e["bounty"])
	var ok := false
	match r:
		"none":
			ok = not e["met"] and bp == 0 and bounty == 0 and not e["lost"]
		"won":
			ok = e["met"] and bp == 0 and bounty > 0 and not e["lost"]
		"lost":
			ok = e["met"] and bp > 0 and bounty == 0 and e["lost"]
		"fled":
			ok = e["met"] and bp == 0 and bounty == 0 and not e["lost"]
		"paid":
			ok = e["met"] and bp > 0 and bounty == 0 and not e["lost"]
	return "" if ok else "bad encounter"
