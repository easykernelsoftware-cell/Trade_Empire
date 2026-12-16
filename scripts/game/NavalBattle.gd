class_name NavalBattle
extends RefCounted
## A deterministic, four-second-game-day-independent duel. The saved battle stores only scalars.
## Heading is the player's movement input. Guns fire when an enemy crosses the broadside arc.

const WIDTH := 1000.0
const HEIGHT := 580.0
const RANGE := 320.0
const BOARD_RANGE := 115.0
const TURN_RATE := 2.4
const GUN_INTERVAL := 1.2
const LIMIT := 45.0
const SKILLS := ["volley", "smoke", "board"]


static func start(fleet: Dictionary, voyage: Dictionary) -> Dictionary:
	var seed := int(voyage["seed"])
	var foe := Combat.pirate(seed)
	return {
		"phase": "offer", "x": 270.0, "y": 340.0, "angle": 0.0,
		"enemy_x": 730.0, "enemy_y": 240.0, "enemy_angle": PI,
		"wind": Combat.roll(seed, "wind") * TAU, "time": 0.0,
		"hp": Combat.fleet_hull(fleet), "enemy_hp": foe["hull"],
		"gun": 0.0, "enemy_gun": 0.0, "smoke": 0.0, "volley": false, "smoke_used": false, "volley_cd": 0.0,
	}


static func choose(voyage: Dictionary, choice: String) -> String:
	if choice == "toll":
		return "paid"
	if choice == "flee":
		var seed := int(voyage["seed"])
		if Combat.roll(seed, "flee") < Combat.flee_chance(float(voyage["speed"]), Combat.pirate(seed)):
			return "fled"
	voyage["battle"]["phase"] = "fight"
	return ""


static func step(b: Dictionary, fleet: Dictionary, voyage: Dictionary, delta: float, heading: float) -> String:
	if b["phase"] != "fight" or delta <= 0.0:
		return ""
	var foe := Combat.pirate(int(voyage["seed"]))
	b["time"] = float(b["time"]) + delta
	b["gun"] = maxf(0.0, float(b["gun"]) - delta)
	b["volley_cd"] = maxf(0.0, float(b["volley_cd"]) - delta)
	b["enemy_gun"] = maxf(0.0, float(b["enemy_gun"]) - delta)
	b["smoke"] = maxf(0.0, float(b["smoke"]) - delta)
	var player := Vector2(float(b["x"]), float(b["y"]))
	var enemy := Vector2(float(b["enemy_x"]), float(b["enemy_y"]))
	var aim := (player - enemy).angle()
	var enemy_wants := aim + PI * 0.5 if enemy.distance_to(player) < RANGE * 0.75 else aim
	b["angle"] = rotate_toward(float(b["angle"]), heading, TURN_RATE * delta)
	b["enemy_angle"] = rotate_toward(float(b["enemy_angle"]), enemy_wants, TURN_RATE * delta)
	player = _move(player, float(b["angle"]), float(b["wind"]), float(voyage["speed"]), delta)
	enemy = _move(enemy, float(b["enemy_angle"]), float(b["wind"]), float(foe["speed"]), delta)
	b["x"] = player.x
	b["y"] = player.y
	b["enemy_x"] = enemy.x
	b["enemy_y"] = enemy.y
	_fire(b, player, enemy, fleet, foe)
	if float(b["enemy_hp"]) <= 0.0:
		return "won"
	if float(b["hp"]) <= 0.0:
		return "lost"
	if float(b["smoke"]) > 0.0 and player.distance_to(enemy) > RANGE + 100.0:
		return "fled"
	if float(b["time"]) >= LIMIT:
		return "lost"
	return ""


static func _move(point: Vector2, angle: float, wind: float, speed: float, delta: float) -> Vector2:
	var drift := 1.0 + 0.3 * cos(angle - wind)
	return (point + Vector2.from_angle(angle) * speed * 18.0 * drift * delta).clamp(Vector2(20, 20), Vector2(WIDTH - 20, HEIGHT - 20))


static func _fire(b: Dictionary, player: Vector2, enemy: Vector2, fleet: Dictionary, foe: Dictionary) -> void:
	var line := enemy - player
	if line.length() > RANGE:
		return
	var angle := line.angle()
	var player_arc := absf(sin(angle - float(b["angle"])))
	var enemy_arc := absf(sin(angle - float(b["enemy_angle"])))
	if player_arc >= 0.7 and float(b["gun"]) == 0.0:
		var bonus := 1.65 if b["volley"] else 1.0
		b["enemy_hp"] = maxf(0.0, float(b["enemy_hp"]) - Combat.fleet_firepower(fleet) * 2.0 * player_arc * bonus)
		b["gun"] = GUN_INTERVAL
		b["volley"] = false
	if enemy_arc >= 0.7 and float(b["enemy_gun"]) == 0.0 and float(b["smoke"]) <= 0.0:
		b["hp"] = maxf(0.0, float(b["hp"]) - float(foe["fire"]) * 2.0 * enemy_arc)
		b["enemy_gun"] = GUN_INTERVAL


static func can_board(b: Dictionary, seed: int) -> bool:
	var gap := Vector2(float(b["x"]) - float(b["enemy_x"]), float(b["y"]) - float(b["enemy_y"]))
	return gap.length() <= BOARD_RANGE and float(b["enemy_hp"]) <= float(Combat.pirate(seed)["hull"]) * 0.5


static func skill(b: Dictionary, voyage: Dictionary, action: String) -> String:
	if b["phase"] != "fight":
		return "wrong_phase"
	match action:
		"volley":
			if b["volley"] or float(b["volley_cd"]) > 0.0:
				return "skill_pending"
			b["volley"] = true
			b["volley_cd"] = 6.0
		"smoke":
			if bool(b["smoke_used"]):
				return "skill_pending"
			b["smoke"] = 4.0
			b["smoke_used"] = true
		"board":
			return "captured" if can_board(b, int(voyage["seed"])) else "board_range"
		_:
			return "unknown_skill"
	return ""


static func captured_ship(seed: int) -> String:
	return ["sloop", "caravel", "junk"][int(Combat.roll(seed, "capture_ship") * 3.0)]


static func registration_level(ship: String) -> int:
	return int({"sloop": 1, "caravel": 3, "junk": 5}.get(ship, 99))


static func repair_cents(fleet: Dictionary) -> int:
	var damage := 10000 - int(fleet.get("hull_bp", 10000))
	var cents := 0
	for ship in fleet["ships"]:
		cents += Shipyard.price_cents(ship) * damage / 40000
	return cents


## Optimistic upper bound: the shortest voyage, a successful boarding at every encounter,
## immediate disposal or registration, and no time in battle.
static func capture_ceiling_pm(level: int) -> float:
	const SAMPLES := 4096
	var value := 0
	for i in SAMPLES:
		var ship := captured_ship(PriceCalc.fnv1a32("prize|%d" % i))
		var price := Shipyard.price_cents(ship)
		value += price * (2 if level >= registration_level(ship) else 1) / 5
	var chance := Combat.chance(10.0 / World.day_seconds())
	return float(value) / SAMPLES / 100.0 * chance * 6.0


static func encounter(voyage: Dictionary, result: String) -> Dictionary:
	var out := {"met": true, "policy": "fight", "result": result, "cargo_bp": 0, "bounty": 0, "lost": false}
	match result:
		"captured", "won":
			var bounds: Array = Settings.data["combat"]["bountyG"]
			var r := Combat.roll(int(voyage["seed"]), "bounty")
			out["result"] = "won"
			out["bounty"] = int(round(lerpf(float(bounds[0]), float(bounds[1]), r))) * 100
		"lost":
			out["cargo_bp"] = int(Combat.cfg("lostCargoBp"))
			out["lost"] = true
		"fled":
			out["policy"] = "flee"
		"paid":
			out["policy"] = "toll"
			out["cargo_bp"] = int(Combat.cfg("tollBp"))
	return out


static func valid(b: Variant) -> bool:
	if not b is Dictionary or not b.get("phase") in ["offer", "fight"] or not b.get("volley") is bool or not b.get("smoke_used") is bool:
		return false
	for key in ["x", "y", "angle", "enemy_x", "enemy_y", "enemy_angle", "wind", "time", "hp", "enemy_hp", "gun", "enemy_gun", "smoke", "volley_cd"]:
		if not World._is_num(b.get(key)):
			return false
	return float(b["hp"]) >= 0.0 and float(b["enemy_hp"]) >= 0.0 and float(b["time"]) >= 0.0
