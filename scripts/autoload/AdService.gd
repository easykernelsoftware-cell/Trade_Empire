extends Node
## Interstitial ads. Rule (ported from Infinity Balls): no ad until `intervalSeconds` of play have passed; after an ad is
## shown the clock restarts. "Remove Ads" buyers never see one. The clock (SaveData.ad_elapsed) is persisted.
## The saved notification for a manual arrival calls `show_if_due()` after confirmation.
##
## The ad SDK plugs in through `backend`: any object with `func show_interstitial() -> bool` (awaitable).
## Without a backend (desktop, no plugin) nothing is shown and the game goes on.

const AD_TIMEOUT := 30.0

var backend: Object = null
var _foreground_epoch := 0
var _busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_backend()


## Real SDK only on an Android build that bundles the plugin; "Remove Ads" owners never load it (no consent popup either).
func _ensure_backend() -> void:
	if backend == null and Engine.has_singleton("AdmobPlugin") and Settings.b("ads", "enabled") \
			and not SaveData.has_entitlement("remove_ads"):
		var b := preload("res://scripts/autoload/AdMobBackend.gd").new()
		add_child(b)
		b.setup()
		backend = b


func _process(delta: float) -> void:
	if SaveData.read_only or not Settings.b("ads", "enabled") or SaveData.has_entitlement("remove_ads"):
		return
	if not SaveData.in_foreground() or get_tree().paused or SaveData.faction == "":
		return
	if _foreground_epoch != SaveData.foreground_epoch:
		_foreground_epoch = SaveData.foreground_epoch
		return
	SaveData.ad_elapsed += delta


func is_due() -> bool:
	if not SaveData.in_foreground() or SaveData.read_only or not Settings.b("ads", "enabled") or SaveData.has_entitlement("remove_ads"):
		return false
	return SaveData.ad_elapsed >= Settings.f("ads", "intervalSeconds")


func is_busy() -> bool:
	return _busy


func _ad_on_screen() -> bool:
	return backend != null and backend.has_method("is_showing") and backend.is_showing()


func _run_ad(res: Dictionary) -> void:
	res["shown"] = await backend.show_interstitial()
	res["done"] = true


## Shows an interstitial when one is due. Returns true if an ad was shown. Never blocks longer than AD_TIMEOUT
## waiting for an ad that does not appear.
func show_if_due() -> bool:
	if _busy:
		return false
	_ensure_backend()
	if backend == null or not is_due():
		return false
	_busy = true
	var tree := get_tree()
	var res := {"done": false, "shown": false}
	_run_ad(res)
	var waited := 0.0
	while not res["done"] and (waited < AD_TIMEOUT or _ad_on_screen()):
		await tree.create_timer(0.25, true).timeout
		waited += 0.25
	if not res["done"] and backend.has_method("cancel"):
		backend.cancel()   # abandoned request: a late ad must not pop up later
	if res["shown"]:
		SaveData.ad_elapsed = 0.0
		SaveData.save()
	_busy = false
	return bool(res["shown"])
