extends "res://scripts/shop/ShopBackend.gd"
# Google Play Billing through the official GodotGooglePlayBilling plugin (godot-sdk-integrations/godot-google-play-billing, v3.x API:
# `BillingClient.new()` + signals). The plugin is looked up at run time, so the project still loads where it is not installed
# (desktop, or an Android build made before the plugin was added): create() then returns null and ShopService falls back to the mock.
#
# Purchase life cycle: buy -> store dialog -> on_purchase_updated -> `purchased` (ShopService grants + saves) -> finish():
#   consumable -> consume_purchase (also acknowledges)   one-time product -> acknowledge_purchase (skipped when already acknowledged)
# An unfinished purchase stays in the store's list and comes back through query_purchases at the next start, so a crash
# between "grant" and "finish" costs nothing (ShopService ignores a token it has already granted but still calls finish()).

const SELF_PATH := "res://scripts/shop/GooglePlayBackend.gd"
# Documented BillingClient values; looked up from the plugin script first (see _enum), these are only the fallback.
const RC_OK := 0
const RC_USER_CANCELED := 1
const RC_ITEM_ALREADY_OWNED := 7
const PURCHASED := 1
const BUY_STALE_MSEC := 600000   # a purchase dialog with no answer for this long is given up, so a lost answer cannot lock the store

var _client: Object
var _catalog: Dictionary = {}   # product id -> {"id", "once"}
var _prices: Dictionary = {}   # product id -> store price string, e.g. "₩1,200"
var _products_ready: bool = false
var _buying: String = ""   # product id of the purchase dialog that is open
var _buying_msec: int = 0   # when that dialog was opened
var _open: Dictionary = {}   # purchase token -> {"id", "once", "acked"}: granted or about to be, not yet consumed / acknowledged


## Builds the backend around the installed plugin, or returns null when the plugin is not there.
static func create(catalog: Array) -> Object:
	var client: Object = _new_plugin_client()
	if client == null:
		return null
	var b: Object = load(SELF_PATH).new()
	b.setup(client, catalog)
	return b


static func _new_plugin_client() -> Object:
	if ClassDB.class_exists("BillingClient"):
		return ClassDB.instantiate("BillingClient")
	for c in ProjectSettings.get_global_class_list():   # the plugin ships BillingClient as a GDScript class_name
		if str(c.get("class", "")) == "BillingClient":
			return load(str(c["path"])).new()
	return null


## catalog: [{"id": String, "once": bool}, ...]. A client is injected so tests can pass a fake one.
func setup(client: Object, catalog: Array) -> void:
	restore_is_complete = true   # query_purchases answers with every active purchase; refunded ones drop out of it
	_client = client
	for p in catalog:
		_catalog[str(p["id"])] = p
	_client.connected.connect(_on_connected)
	_client.disconnected.connect(_on_disconnected)
	_client.connect_error.connect(_on_connect_error)
	_client.query_product_details_response.connect(_on_product_details)
	_client.query_purchases_response.connect(_on_purchases_queried)
	_client.on_purchase_updated.connect(_on_purchase_updated)
	_client.consume_purchase_response.connect(_on_finished)
	_client.acknowledge_purchase_response.connect(_on_finished)


func start() -> void:
	_client.start_connection()


func price_text(product_id: String) -> String:
	return str(_prices.get(product_id, ""))


func buy(product_id: String) -> void:
	if _buying != "" and Time.get_ticks_msec() - _buying_msec >= BUY_STALE_MSEC:
		_drop_buying()   # neither a result nor a disconnect ever came
	if _buying != "":   # one dialog at a time: the open one keeps its result, the new request is refused
		failed.emit(product_id, "busy")
		return
	if not _products_ready or not _client.is_ready():
		_client.start_connection()   # self-heal for the next attempt
		failed.emit(product_id, "store_unavailable")
		return
	_buying = product_id
	_buying_msec = Time.get_ticks_msec()
	var r: Dictionary = _client.purchase(product_id)
	var code := int(r.get("response_code", -99))
	if code != RC_OK:
		_buying = ""
		if code == RC_ITEM_ALREADY_OWNED:   # refused before any dialog opened (no on_purchase_updated follows): re-read what the account owns
			_client.query_purchases(_enum("ProductType", "INAPP", 0))
		failed.emit(product_id, _reason(code))


func restore() -> void:
	if _products_ready:
		_client.query_purchases(_enum("ProductType", "INAPP", 0))


## ShopService calls this once the goods are granted and saved.
func finish(_product_id: String, token: String) -> void:
	var o: Variant = _open.get(token)
	if o == null:
		return
	if bool(o["once"]):
		if bool(o["acked"]):
			_open.erase(token)
		else:
			_client.acknowledge_purchase(token)
	else:
		_client.consume_purchase(token)


# ---- plugin signals ----
func _on_connected() -> void:
	_client.query_product_details(PackedStringArray(_catalog.keys()), _enum("ProductType", "INAPP", 0))


func _on_disconnected() -> void:
	_products_ready = false
	_drop_buying()


func _on_connect_error(code: int, message: String) -> void:
	_products_ready = false
	push_warning("GooglePlayBackend: connect error %d %s" % [code, message])
	_drop_buying()


## The connection went away while a purchase dialog was open: its result may never arrive, so release the shop now.
## A purchase that did go through is still delivered by query_purchases after the next connect.
func _drop_buying() -> void:
	if _buying == "":
		return
	var pid := _buying
	_buying = ""
	failed.emit(pid, "store_unavailable")


func _on_product_details(r: Dictionary) -> void:
	if int(r.get("response_code", -99)) != RC_OK:
		push_warning("GooglePlayBackend: product details failed %s" % str(r.get("debug_message", "")))
		_client.query_purchases(_enum("ProductType", "INAPP", 0))   # granting needs no prices: purchases left unfinished by an earlier session are still recovered
		return
	var list: Array = r.get("product_details", [])
	if OS.is_debug_build() and not list.is_empty():
		print("GooglePlayBackend: product_details[0] = ", list[0])   # the plugin docs do not list these keys; check them in the log
	for d in list:
		var id := str(_dig(d, "product_id"))
		var price := str(_dig(d, "formatted_price"))
		if _catalog.has(id) and price != "":
			_prices[id] = price
	_products_ready = true
	prices_ready.emit()
	_client.query_purchases(_enum("ProductType", "INAPP", 0))   # picks up purchases that were never finished


func _on_purchases_queried(r: Dictionary) -> void:
	if int(r.get("response_code", -99)) != RC_OK:
		return
	var owned: Array = []
	for p in r.get("purchases", []):
		if int(p.get("purchase_state", 0)) != _enum("PurchaseState", "PURCHASED", PURCHASED):
			continue   # PENDING: nothing is granted until the store reports PURCHASED
		for id in p.get("product_ids", []):
			var def: Dictionary = _catalog.get(str(id), {})
			if def.is_empty():
				continue
			if bool(def["once"]) and bool(p.get("is_acknowledged", false)):
				owned.append({"id": str(id), "token": str(p.get("purchase_token", ""))})   # finished long ago: restore only
			else:
				_process(str(id), p)
				if bool(def["once"]):   # granted just now, but still owned: the list must be complete (restore_is_complete)
					owned.append({"id": str(id), "token": str(p.get("purchase_token", ""))})
	restored.emit(owned)


func _on_purchase_updated(r: Dictionary) -> void:
	var code := int(r.get("response_code", -99))
	if code == RC_OK:
		var list: Array = r.get("purchases", [])
		var mine := list.is_empty()   # an update about other products (an earlier PENDING one completing) leaves the open dialog alone
		for p in list:
			for id in p.get("product_ids", []):
				if str(id) == _buying:
					mine = true
			if int(p.get("purchase_state", 0)) == _enum("PurchaseState", "PURCHASED", PURCHASED):
				for id in p.get("product_ids", []):
					_process(str(id), p)
		if _buying != "" and mine:   # dialog closed OK but the purchase is still PENDING: release the shop; it is granted once PURCHASED arrives
			var pid := _buying
			_buying = ""
			failed.emit(pid, "pending")
		return
	var id := _buying
	_buying = ""
	if code == RC_ITEM_ALREADY_OWNED:
		_client.query_purchases(_enum("ProductType", "INAPP", 0))   # the save lost it: re-read what the account owns
	if id != "":   # a late error for a dialog _drop_buying already released: the shop was told then
		failed.emit(id, _reason(code))


func _on_finished(r: Dictionary) -> void:
	if int(r.get("response_code", -99)) == RC_OK:
		_open.erase(str(r.get("token", "")))
	else:
		push_warning("GooglePlayBackend: finish failed %s (retried at next start)" % str(r.get("debug_message", "")))


# ---- helpers ----
func _process(id: String, p: Dictionary) -> void:
	var def: Dictionary = _catalog.get(id, {})
	if def.is_empty():
		return
	var token := str(p.get("purchase_token", ""))
	_open[token] = {"id": id, "once": bool(def["once"]), "acked": bool(p.get("is_acknowledged", false))}
	if _buying == id:
		_buying = ""
	purchased.emit(id, token)


func _reason(code: int) -> String:
	match code:
		RC_USER_CANCELED:
			return "user_canceled"
		RC_ITEM_ALREADY_OWNED:
			return "already_owned"
		2, 3, 12, -1, -3:   # SERVICE_UNAVAILABLE, BILLING_UNAVAILABLE, NETWORK_ERROR, SERVICE_DISCONNECTED, SERVICE_TIMEOUT
			return "store_unavailable"
		_:
			return "error"


## First value stored under `key` anywhere inside a dictionary / array tree ("" when absent).
func _dig(v: Variant, key: String) -> Variant:
	if typeof(v) == TYPE_DICTIONARY:
		if v.has(key):
			return v[key]
		for k in v:
			var r: Variant = _dig(v[k], key)
			if str(r) != "":
				return r
	elif typeof(v) == TYPE_ARRAY:
		for e in v:
			var r: Variant = _dig(e, key)
			if str(r) != "":
				return r
	return ""


## Enum value from the plugin's own script (so a renumbered release still works); `fallback` when it cannot be read.
func _enum(enum_name: String, key: String, fallback: int) -> int:
	var s: Variant = _client.get_script()
	if s is Script:
		var m: Dictionary = (s as Script).get_script_constant_map()
		if m.has(enum_name) and typeof(m[enum_name]) == TYPE_DICTIONARY and m[enum_name].has(key):
			return int(m[enum_name][key])
	return fallback
