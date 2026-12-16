class_name Contracts
extends RefCounted
## Transport contracts (design.md §8.3, slice §11.1 "transport contracts only", §7.2 Joseon's first route). Kept in
## World.contracts: {"id", "from", "to", "good", "qty", "fee" (cents), "state": open|active, "fleet": 0|fleet id}.
##
## - Every port where one of the player's fleets is docked offers contracts from that port, kept at offersPerPort.
##   A port on the faction's first route offers the other end first (Joseon: Busan <-> Izuhara, ginseng/rice out,
##   silver/copper back). Other destinations: ports within maxNm the faction may enter, picked by a hash.
## - Accepting loads the client's goods free (a cargo lot with "contract": id, cost 0); they cannot be sold.
## - The voyage to the contract's port costs nothing (the client pays, so a fleet with no gold can still work).
## - Arriving there delivers the contract lots: fee * delivered / qty goes to World.gold_due (pirates may have taken
##   some). A contract whose cargo is gone ends. No deadline in the slice.
## fee (G) = (feeBaseG + feePerNmG * baked nm) x contractPortMult when either end is contract-only for the faction
## (the only way to trade there, §7.2 Joseon), rounded. Elsewhere a contract pays less than trading the same leg: a
## low-risk fallback, not a second income on top of the hold (design.md §5.4).


static func cfg(key: String) -> float:
	return float(Settings.data["contract"][key])


static func fee_cents(from_id: String, to_id: String, faction_id: String = "") -> int:
	var g := cfg("feeBaseG") + cfg("feePerNmG") * GameData.routes.distance_nm(from_id, to_id)
	for pid in [from_id, to_id]:
		if faction_id != "" and str(GameData.port(pid).get("access", {}).get(faction_id, "")) == "contract":
			g *= cfg("contractPortMult")
			break
	return int(round(g)) * 100


static func get_contract(w: World, id: int) -> Dictionary:
	for c in w.contracts:
		if int(c["id"]) == id:
			return c
	return {}


static func open_at(w: World, port_id: String) -> Array:
	return w.contracts.filter(func(c: Dictionary) -> bool: return str(c["state"]) == "open" and str(c["from"]) == port_id)


static func active_for(w: World, fleet_id: int) -> Array:
	return w.contracts.filter(func(c: Dictionary) -> bool: return str(c["state"]) == "active" and int(c["fleet"]) == fleet_id)


## Contract units a fleet carries (all lots marked with a contract).
static func units(f: Dictionary) -> int:
	var n := 0
	for lot in f["cargo"]:
		if lot.has("contract"):
			n += int(lot["qty"])
	return n


## Ports a contract from `port_id` may go to, nearest first.
static func destinations(faction_id: String, port_id: String) -> Array:
	var out: Array = []
	if AccessRules.entry_block(faction_id, port_id, ["sloop"]) == "sea_locked":
		return out   # a fleet lying in a closed sea (edited save) is offered nothing
	for p in GameData.ports:
		var q := str(p["port_id"])
		var nm := GameData.routes.distance_nm(port_id, q)
		if q != port_id and nm > 0.0 and nm <= cfg("maxNm") and AccessRules.entry_block(faction_id, q, ["sloop"]) == "":
			out.append(q)
	out.sort_custom(func(a: String, b: String) -> bool:
		return GameData.routes.distance_nm(port_id, a) < GameData.routes.distance_nm(port_id, b))
	return out


## True when a port with a docked fleet has fewer offers than offersPerPort (a save from before M3-5, say).
static func missing(w: World) -> bool:
	for f in w.fleets:
		if str(f["state"]) == "docked" and open_at(w, str(f["port"])).size() < int(cfg("offersPerPort")) \
				and not destinations(SaveData.faction, str(f["port"])).is_empty():
			return true
	return false


## Tops up the offers at every port where one of the fleets is docked. Deterministic (hash of port and id).
static func refresh(w: World, faction_id: String) -> void:
	if faction_id == "":
		return
	var ports: Array = []
	for f in w.fleets:
		if str(f["state"]) == "docked" and not str(f["port"]) in ports:
			ports.append(str(f["port"]))
	# offers stay only where a fleet lies: the list stays small (at most 2 per docked fleet + 1 accepted per fleet)
	w.contracts = w.contracts.filter(func(c: Dictionary) -> bool: return str(c["state"]) == "active" or (str(c["from"]) in ports
		and AccessRules.sea_open(faction_id, str(c["from"])) and AccessRules.sea_open(faction_id, str(c["to"]))))
	for pid in ports:
		var guard := 0
		while open_at(w, pid).size() < int(cfg("offersPerPort")) and guard < 8:
			guard += 1
			var c := _make(w, faction_id, pid)
			if c.is_empty():
				break
			w.contracts.append(c)


static func _make(w: World, faction_id: String, port_id: String) -> Dictionary:
	var dests := destinations(faction_id, port_id)
	if dests.is_empty():
		return {}
	var id := w.next_id
	var h := PriceCalc.fnv1a32("contract|%s|%d" % [port_id, id])
	var to := str(dests[h % dests.size()])
	var fr: Array = GameData.faction(faction_id).get("first_route", [])
	var taken := open_at(w, port_id).map(func(c: Dictionary) -> String: return str(c["to"]))
	if port_id in fr:
		var other := str(fr[1] if str(fr[0]) == port_id else fr[0])
		if other in dests and not other in taken:
			to = other
	var goods: Array = GameData.port(port_id).get("trades", []).filter(func(g: Variant) -> bool:
		return float(GameData.market(port_id, str(g)).get("factor", 1.0)) <= 1.0)   # what the port exports
	if goods.is_empty():
		goods = GameData.port(port_id).get("trades", [])
	var good := "rice"
	if not goods.is_empty():
		var k := (h >> 8) % goods.size()
		for i in goods.size():   # another offer to the same port carries another good when there is one
			good = str(goods[(k + i) % goods.size()])
			if open_at(w, port_id).filter(func(c: Dictionary) -> bool: return str(c["to"]) == to and str(c["good"]) == good).is_empty():
				break
	w.next_id += 1
	return {"id": id, "from": port_id, "to": to, "good": good, "qty": int(cfg("qty")), "fee": fee_cents(port_id, to, faction_id),
		"state": "open", "fleet": 0}


## What accepting contract `id` with fleet `fleet_id` would do: {"ok", "reason"}. Reasons: no_contract,
## no_fleet_here (the fleet is not docked at its port), has_contract (one contract per fleet at a time: keeps the
## contract count small and a hold from carrying two fees on one leg), no_space, and with `faction_id` the AccessRules
## reasons for the contract's port (a sea closed since the offer was made, M4).
static func plan_accept(w: World, fleet_id: int, id: int, faction_id: String = "") -> Dictionary:
	var c := get_contract(w, id)
	var f := w.fleet(fleet_id)
	if c.is_empty() or str(c["state"]) != "open":
		return {"ok": false, "reason": "no_contract"}
	if f.is_empty() or str(f["state"]) != "docked" or str(f["port"]) != str(c["from"]):
		return {"ok": false, "reason": "no_fleet_here"}
	if not active_for(w, fleet_id).is_empty():
		return {"ok": false, "reason": "has_contract"}
	if int(c["qty"]) > Voyage.capacity(f["ships"], f.get("upgrades", [])) - w.cargo_units(f):
		return {"ok": false, "reason": "no_space"}
	if faction_id != "":
		for pid in [str(c["from"]), str(c["to"])]:   # both ends: a sea may have closed since the offer was made
			var block := AccessRules.entry_block(faction_id, pid, f["ships"])
			if block != "":
				return {"ok": false, "reason": block}
	return {"ok": true, "reason": ""}


static func accept(w: World, fleet_id: int, id: int, faction_id: String) -> Dictionary:
	var p := plan_accept(w, fleet_id, id, faction_id)
	if not p["ok"]:
		return p
	var c := get_contract(w, id)
	c["state"] = "active"
	c["fleet"] = fleet_id
	w.fleet(fleet_id)["cargo"].append({"good": str(c["good"]), "port": str(c["from"]), "day": w.day(), "qty": int(c["qty"]),
		"cost": 0, "sea_days": 0.0, "contract": id})
	refresh(w, faction_id)
	return p


## True when fleet `f` carries contract cargo for `to_id` (that voyage is paid by the client).
static func paid_voyage(w: World, f: Dictionary, to_id: String) -> bool:
	for c in active_for(w, int(f["id"])):
		if str(c["to"]) == to_id and _held(f, int(c["id"])) > 0:
			return true
	return false


static func _held(f: Dictionary, id: int) -> int:
	var n := 0
	for lot in f["cargo"]:
		if lot.has("contract") and int(lot["contract"]) == id:
			n += int(lot["qty"])
	return n


## Ends this fleet's contracts whose cargo is all gone (pirates): no fee.
static func drop_empty(w: World, f: Dictionary) -> void:
	for c in active_for(w, int(f["id"])):
		if _held(f, int(c["id"])) == 0:
			w.contracts.erase(c)


## At an arrival in `port_id` (World settlement): deliver this fleet's contracts for that port, end contracts whose
## cargo is gone. Returns [{"id", "delivered", "qty", "paid"}]; the paid cents go to w.gold_due.
static func settle(w: World, f: Dictionary, port_id: String) -> Array:
	var done: Array = []
	for c in active_for(w, int(f["id"])):
		var id := int(c["id"])
		var held := _held(f, id)
		if held > 0 and str(c["to"]) != port_id:
			continue
		var paid := int(c["fee"]) * held / int(c["qty"]) if int(c["qty"]) > 0 else 0
		w.gold_due += paid
		f["cargo"] = f["cargo"].filter(func(l: Dictionary) -> bool: return not (l.has("contract") and int(l["contract"]) == id))
		w.contracts.erase(c)
		done.append({"id": id, "delivered": held, "qty": int(c["qty"]), "paid": paid})
	return done


## "" when saved contracts fit the world (ids below next_id, states, active ones on an existing fleet, every contract
## lot on its contract's fleet).
static func bad(d: Dictionary) -> String:
	if not d.has("contracts"):
		for f in d["fleets"]:
			for lot in f["cargo"]:
				if lot.has("contract"):
					return "contract lot without contracts"
		return ""
	if typeof(d["contracts"]) != TYPE_ARRAY or d["contracts"].size() > 64:
		return "bad contracts"
	var fleets := {}
	for f in d["fleets"]:
		fleets[int(f["id"])] = f
	var active := {}   # contract id -> its dictionary
	var per_fleet := {}
	var ids := {}
	for c in d["contracts"]:
		if typeof(c) != TYPE_DICTIONARY:
			return "bad contract"
		for k in ["id", "qty", "fee", "fleet"]:
			var v: Variant = c.get(k)
			if not (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) or float(v) != floorf(float(v)) or float(v) < 0.0 or float(v) > 1e9:
				return "bad contract"
		if float(c["id"]) < 1.0 or float(c["id"]) >= float(d["next_id"]) or ids.has(int(c["id"])) or int(c["qty"]) <= 0 \
				or int(c["qty"]) > Market.MAX_ORDER or GameData.port(str(c.get("from", ""))).is_empty() \
				or GameData.port(str(c.get("to", ""))).is_empty() or GameData.good(str(c.get("good", ""))).is_empty():
			return "bad contract"
		ids[int(c["id"])] = true
		match str(c.get("state", "")):
			"open":
				if int(c["fleet"]) != 0:
					return "bad contract"
			"active":
				if not fleets.has(int(c["fleet"])) or per_fleet.has(int(c["fleet"])):
					return "contract on a missing fleet or a second contract on a fleet"
				per_fleet[int(c["fleet"])] = true
				active[int(c["id"])] = c
			_:
				return "bad contract"
	var carried := {}   # contract id -> units in its lots
	for f in d["fleets"]:
		for lot in f["cargo"]:
			if lot.has("contract"):
				var cid: Variant = lot["contract"]
				if not (typeof(cid) == TYPE_INT or typeof(cid) == TYPE_FLOAT) or float(cid) != floorf(float(cid)) \
						or not active.has(int(cid)):
					return "bad contract lot"
				var c: Dictionary = active[int(cid)]
				if int(c["fleet"]) != int(f["id"]) or float(lot["cost"]) != 0.0 or str(lot["good"]) != str(c["good"]) \
						or str(lot["port"]) != str(c["from"]):
					return "bad contract lot"
				carried[int(cid)] = int(carried.get(int(cid), 0)) + int(lot["qty"])
	for cid in active:
		var n := int(carried.get(cid, 0))
		if n < 1 or n > int(active[cid]["qty"]):
			return "contract cargo does not match its contract"
	return ""
