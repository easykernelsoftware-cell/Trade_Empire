extends Node
# In-app purchases. The only code that grants purchased goods; the store itself sits behind a ShopBackend.
# Ported from Infinity Balls; Trade Empire products grant gold (`gold`, whole G) and entitlements only.
# Grant order: grant -> SaveData.save() -> announce. A token already in SaveData.granted_tokens is never granted twice.

signal purchase_completed(product_id: String)
signal purchase_failed(product_id: String, reason: String)
signal prices_ready

const Backend := preload("res://scripts/shop/ShopBackend.gd")
const MockBackend := preload("res://scripts/shop/MockShopBackend.gd")
const PlayBackend := preload("res://scripts/shop/GooglePlayBackend.gd")

var backend: Backend
var _unsaved_tokens: Dictionary = {}   # purchase token -> true: granted in memory, but the save that should hold it failed
var _granted_now: Dictionary = {}   # product id -> true: bought in this session; a purchase list asked for before the buy must not revoke it


func _ready() -> void:
	var b: Backend = null
	if OS.has_feature("android"):
		var catalog: Array = []
		for p in products():
			catalog.append({"id": str(p["id"]), "once": bool(p.get("once", false))})
		b = PlayBackend.create(catalog)
		if b == null:
			push_warning("ShopService: GodotGooglePlayBilling plugin not found; purchases are disabled in this build")
	use_backend(b if b != null else MockBackend.new())   # the mock only sells in debug builds (can_purchase)


func use_backend(b: Backend) -> void:
	backend = b
	backend.purchased.connect(_on_purchased)
	backend.failed.connect(_on_failed)
	backend.restored.connect(_on_restored)
	backend.prices_ready.connect(func() -> void: prices_ready.emit())
	backend.start()


## The store's own price string for a product, "" until the store answered (the shop then shows the catalog price).
func price_text(id: String) -> String:
	return backend.price_text(id)


func products() -> Array:
	return Settings.data["shop"]["products"]


func product(id: String) -> Dictionary:
	for p in products():
		if str(p.get("id", "")) == id:
			return p
	return {}


func is_owned(id: String) -> bool:
	return bool(SaveData.purchased.get(id, false))


## False for unknown products and one-time products already bought.
func is_available(id: String) -> bool:
	var p := product(id)
	if p.is_empty():
		return false
	if bool(p.get("once", false)) and is_owned(id):
		return false
	return true


## The mock store grants goods for free, so it is only usable in debug builds / the editor.
func can_purchase() -> bool:
	return OS.is_debug_build() or not (backend is MockBackend)


func buy(id: String) -> void:
	if not can_purchase():
		purchase_failed.emit(id, "store_unavailable")
		return
	if not is_available(id):
		purchase_failed.emit(id, "unavailable")
		return
	backend.buy(id)


## Re-reads the store's purchase list (call at app start): re-applies one-time goods the save lost.
func restore() -> void:
	backend.restore()


func _on_purchased(id: String, token: String) -> void:
	if SaveData.granted_tokens.has(token):
		# Granted earlier but never consumed / acknowledged (e.g. a crash in between). If that grant's save failed,
		# the goods are only in memory: write them first, or consuming now could lose them for good.
		if not _unsaved_tokens.has(token) or SaveData.save():
			_unsaved_tokens.erase(token)
			backend.finish(id, token)
		purchase_completed.emit(id)   # the UI is waiting on a result; the goods are already granted
		return
	var p := product(id)
	if p.is_empty():
		purchase_failed.emit(id, "unknown_product")
		return
	_grant(p)
	_granted_now[id] = true
	SaveData.granted_tokens[token] = id   # the product id (older saves hold true): carry_purchases() needs it to re-grant
	# Only consume/acknowledge once the grant is on disk; otherwise the store re-delivers it next launch.
	if SaveData.save():
		backend.finish(id, token)
	else:
		_unsaved_tokens[token] = true
		push_warning("ShopService: save failed, purchase %s left unacknowledged" % id)
	purchase_completed.emit(id)


func _on_failed(id: String, reason: String) -> void:
	purchase_failed.emit(id, reason)


func _on_restored(owned: Array) -> void:
	var owned_ids := {}
	for o in owned:
		var p := product(str(o.get("id", "")))
		if p.is_empty() or not bool(p.get("once", false)):
			continue   # consumables are never re-granted by a restore
		_apply_entitlements(p)
		SaveData.purchased[str(p["id"])] = true
		owned_ids[str(p["id"])] = true
	if backend.restore_is_complete:
		_revoke_missing(owned_ids)
	SaveData.save()


## Refunds: a one-time product the save lists as bought but the store no longer does loses its ownership and every entitlement
## no still-owned product grants. Gold it granted is kept. Reversible: a later answer that lists it re-applies it.
func _revoke_missing(owned_ids: Dictionary) -> void:
	var keep := {}
	for id in owned_ids.keys() + _granted_now.keys():   # everything that stays owned, bought-this-session included
		for e in product(str(id)).get("entitlements", []):
			keep[str(e)] = true
	for id in SaveData.purchased.keys():
		var p := product(str(id))
		if p.is_empty() or not bool(p.get("once", false)) or owned_ids.has(str(id)) or _granted_now.has(str(id)):
			continue   # unknown to this catalog version / bought this session (the list may predate it): leave it alone
		push_warning("ShopService: %s no longer owned (refunded?), revoking" % str(id))
		SaveData.purchased.erase(id)
		for e in p.get("entitlements", []):
			if not keep.has(str(e)):
				SaveData.entitlements.erase(str(e))
	# An entitlement no owned product grants (e.g. written into the save by hand) is not backed by the store either.
	for e in SaveData.entitlements.keys():
		if not keep.has(str(e)):
			push_warning("ShopService: entitlement %s has no owned product, removing" % str(e))
			SaveData.entitlements.erase(e)


## A cloud save chosen over this device's progress lacks the purchases made only here: grant them again onto it.
## `local_tokens` = this device's granted_tokens before the restore. Their tokens are kept either way, so a purchase the
## store delivers again is still never granted twice. Returns true when anything changed.
func carry_purchases(local_tokens: Dictionary) -> bool:
	var changed := false
	for token in local_tokens:
		if SaveData.granted_tokens.has(token):
			continue   # the cloud save has this purchase already
		var id: Variant = local_tokens[token]
		SaveData.granted_tokens[token] = id
		changed = true
		var p := product(str(id)) if typeof(id) == TYPE_STRING else {}
		if not p.is_empty():
			_grant(p)
	return changed


func _grant(p: Dictionary) -> void:
	var g := int(p.get("gold", 0))
	if g > 0:
		SaveData.gold += g * 100   # SaveData.gold is in 0.01 G units
		SaveData.paid_gold += g * 100   # kept through new_game()
	_apply_entitlements(p)
	if bool(p.get("once", false)):
		SaveData.purchased[str(p["id"])] = true


func _apply_entitlements(p: Dictionary) -> void:
	for e in p.get("entitlements", []):
		SaveData.entitlements[str(e)] = true
