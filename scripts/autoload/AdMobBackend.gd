extends Node
# AdService.backend adapter for the godot-admob plugin (Android only).
# Contract used by AdService: `show_interstitial() -> bool` (awaitable; true only once an ad was really shown and
# closed), plus the optional `is_showing()` and `cancel()` hooks.
# Android release builds use production IDs when enabled in android_export.cfg.
# Flow: consent (UMP) -> SDK init -> preload one interstitial. The game never waits for a load: no ad ready -> false.
# Copied from Infinity Balls; only _in_round() was changed for Trade Empire.

signal _finished(shown: bool)
signal privacy_options_changed

const CFG_PATH := "res://addons/AdmobPlugin/android_export.cfg"
const RETRY_AFTER_MS := 30000       # min gap between failed load attempts (no fill / offline)
const STALE_AFTER_MS := 50 * 60 * 1000   # AdMob interstitials expire after ~1h
const SHOW_HARD_CAP_MS := 180000    # an ad that never reports "dismissed" must not freeze the game forever
const MUTE_BUSES := ["Music", "SFX"]
const UMP_PACKAGE := "com.google.android.ump."

var _admob: Node = null
var _android_runtime: Object
var _activity: Object
var _ump: Object
var _consent: Object
var _privacy_open := false
var _discard_load := false
var _ready_for_ads := false
var _loading := false
var _loaded := false
var _loaded_at := 0
var _last_fail := -RETRY_AFTER_MS
var _showing := false
var _shown_ok := false
var _last_result := false          # outcome of the latest request, kept for a result that arrives before the await
var _show_started := 0
var _generation := 0               # bumped by cancel(): results of an abandoned request are ignored
var _saved_paused := false
var _saved_mutes := {}


func setup() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		push_warning("AdMobBackend: %s missing, ads disabled" % CFG_PATH)
		return
	var real: bool = not OS.is_debug_build() and cfg.get_value("General", "is_real", false)
	var script := load("res://addons/AdmobPlugin/Admob.gd") as GDScript
	if script == null:
		return
	if not OS.is_debug_build() and not real:
		push_warning("AdMobBackend: release build is using test AdMob IDs")
	var admob: Node = script.new()
	admob.is_real = real
	admob.android_real_interstitial_id = str(cfg.get_value("Release", "interstitial_id", ""))
	admob.android_debug_interstitial_id = str(cfg.get_value("Debug", "interstitial_id", ""))
	admob.remove_interstitial_ads_after_displayed = true   # single-use: never show a cached ad twice
	admob.auto_configure_on_initialize = true
	add_child(admob)
	_attach(admob)
	_android_runtime = Engine.get_singleton("AndroidRuntime")
	if _android_runtime != null:
		_activity = _android_runtime.getActivity()
		_ump = JavaClassWrapper.wrap(UMP_PACKAGE + "UserMessagingPlatform")
		_consent = _ump.getConsentInformation(_activity)
	_admob.update_consent_info()   # asks Google whether this user (EEA / UK / some US states) needs the UMP form


## Connects the plugin node's signals. Split from setup() so BuildCheck can drive the adapter with a stub node.
func _attach(admob: Node) -> void:
	_admob = admob
	_admob.consent_info_updated.connect(_on_consent_info_updated)
	_admob.consent_info_update_failed.connect(_on_consent_info_failed)
	_admob.consent_form_loaded.connect(_on_consent_form_loaded)
	_admob.consent_form_failed_to_load.connect(_on_consent_form_failed)
	_admob.consent_form_dismissed.connect(_on_consent_form_dismissed)
	_admob.initialization_completed.connect(_on_initialized)
	_admob.interstitial_ad_loaded.connect(_on_loaded)
	_admob.interstitial_ad_failed_to_load.connect(_on_load_failed)
	_admob.interstitial_ad_showed_full_screen_content.connect(_on_showed)
	_admob.interstitial_ad_failed_to_show_full_screen_content.connect(_on_show_failed)
	_admob.interstitial_ad_dismissed_full_screen_content.connect(_on_dismissed)


## Ads are off for this player (Remove Ads bought or restored after the SDK was already set up, ads switched off in config).
func _disabled() -> bool:
	return SaveData.has_entitlement("remove_ads") or not Settings.b("ads", "enabled")


# --- consent (UMP) ---------------------------------------------------------------------------------------------------

func _consent_ok() -> bool:
	if _consent != null:
		return _consent.canRequestAds()
	var c = _admob.get_consent_status()
	return c != null and (c.status == UserConsent.Status.NOT_REQUIRED or c.status == UserConsent.Status.OBTAINED)


func _on_consent_info_updated() -> void:
	privacy_options_changed.emit()
	var c = _admob.get_consent_status()
	if c != null and c.status == UserConsent.Status.REQUIRED and _admob.is_consent_form_available():
		_admob.load_consent_form()
	elif _consent_ok():
		_admob.initialize()
	# else: consent still required and no form -> stay without ads


func _on_consent_info_failed(_err) -> void:
	privacy_options_changed.emit()
	if _consent_ok():   # offline launch: a consent decision from an earlier session still counts
		_admob.initialize()


var _form_waiting := false   # the consent form loaded during a round: shown once the player is back on a menu


func _on_consent_form_loaded() -> void:
	if _disabled():
		return   # Remove Ads was bought / restored while the form was loading: no popup for that player
	if _in_round():
		_form_waiting = true   # a slow form answer (or an SDK loaded at round start) must not cover the field mid-round
	else:
		_admob.show_consent_form()


## True while the game is not ready for a popup: no scene yet, or AdService is busy showing an ad.
## (Trade Empire has no rounds: the globe screen is always on.)
func _in_round() -> bool:
	var cur := get_tree().current_scene
	if cur == null:
		return true
	var service := get_parent()
	return service != null and service.has_method("is_busy") and service.is_busy()


func _on_consent_form_failed(_err) -> void:
	pass   # no ads this session; the form is retried on the next launch


func _on_consent_form_dismissed(_err) -> void:
	privacy_options_changed.emit()
	if _consent_ok():
		_admob.initialize()


func privacy_options_required() -> bool:
	if _disabled() or _consent == null:
		return false
	var requirement = _consent.getPrivacyOptionsRequirementStatus()
	return requirement != null and requirement.name() == "REQUIRED"


func show_privacy_options() -> void:
	if _privacy_open or _showing or _form_waiting or not privacy_options_required():
		return
	_privacy_open = true
	var show_form := func() -> void:
		var dismissed := func(error) -> void:
			_on_privacy_options_dismissed.call_deferred(error != null)
		var listener := JavaClassWrapper.create_sam_callback(UMP_PACKAGE + "ConsentForm$OnConsentFormDismissedListener", dismissed)
		_ump.showPrivacyOptionsForm(_activity, listener)
		if JavaClassWrapper.get_exception() != null:
			_on_privacy_options_dismissed.call_deferred(true)
	_activity.runOnUiThread(_android_runtime.createRunnableFromGodotCallable(show_form))


func _on_privacy_options_dismissed(failed: bool) -> void:
	_privacy_open = false
	if failed:
		push_warning("AdMobBackend: could not show the UMP privacy options form")
	else:
		_discard_load = _loading
		if _loaded:
			_admob.remove_interstitial_ad()
			_loaded = false
	_request_load()
	privacy_options_changed.emit()


func _on_initialized(_status) -> void:
	_ready_for_ads = true
	_request_load()


# --- loading ---------------------------------------------------------------------------------------------------------

func _request_load() -> void:
	if not _ready_for_ads or _loading or _loaded or _showing or _privacy_open or _disabled() or not _consent_ok():
		return
	_loading = true
	_admob.load_interstitial_ad()


func _on_loaded(_info, _resp) -> void:
	_loading = false
	if _discard_load:
		_discard_load = false
		_admob.remove_interstitial_ad()
		_request_load()
		return
	_loaded = true
	_loaded_at = Time.get_ticks_msec()


func _on_load_failed(_info, _err) -> void:
	_loading = false
	_discard_load = false
	_loaded = false
	_last_fail = Time.get_ticks_msec()   # no fill / offline: retry later, only when the player next reaches a round start


# --- showing ---------------------------------------------------------------------------------------------------------

## True only once the ad is really on screen. Before that AdService's AD_TIMEOUT applies, so an SDK that swallows the
## show request cannot hold the game frozen for the whole hard cap.
func is_showing() -> bool:
	return _showing and _shown_ok


func cancel() -> void:
	## AdService gave up waiting. If the ad never appeared, forget this request; should it still pop up later,
	## _on_showed() covers the game again until it is closed.
	_generation += 1
	if _showing and not _shown_ok:
		_end(false)


func show_interstitial() -> bool:
	if not _ready_for_ads or _showing or _privacy_open or _disabled() or not _consent_ok():
		return false
	var now := Time.get_ticks_msec()
	if _loaded and now - _loaded_at > STALE_AFTER_MS:
		_admob.remove_interstitial_ad()
		_loaded = false
	if not _loaded:
		if not _loading and now - _last_fail >= RETRY_AFTER_MS:
			_request_load()
		return false   # never make the round wait for a load
	_loaded = false
	_showing = true
	_shown_ok = false
	_last_result = false
	_show_started = now
	_begin_quiet()
	var gen := _generation
	_admob.show_interstitial_ad()
	if _showing:   # normally the result arrives later; if it already came during the call there is nothing left to wait for
		await _finished
	return _last_result and gen == _generation


func _process(_dt: float) -> void:
	if _form_waiting and not _in_round() and not _disabled():
		_form_waiting = false
		_admob.show_consent_form()
	if _showing and Time.get_ticks_msec() - _show_started > SHOW_HARD_CAP_MS:
		_end(_shown_ok)


func _on_showed(_info) -> void:
	if not _showing:
		# The request was abandoned (cancel / hard cap) but the ad appeared anyway: cover the game again until it closes.
		_showing = true
		_show_started = Time.get_ticks_msec()
		_begin_quiet()
	_shown_ok = true


func _on_show_failed(_info, _err) -> void:
	_end(false)


func _on_dismissed(_info) -> void:
	_end(true)


func _end(shown: bool) -> void:
	if not _showing:
		return
	_showing = false
	_last_result = shown
	if shown:
		SaveData.ad_elapsed = 0.0   # also for an ad AdService had already given up on: its next round must not show another one at once
	_end_quiet()
	_finished.emit(shown)
	_request_load()   # preload the next one right away


## While the ad covers the game: mute the music / sfx buses (not touching the saved volume options) and freeze the tree.
func _begin_quiet() -> void:
	var tree := get_tree()
	_saved_paused = tree.paused
	tree.paused = true
	_saved_mutes.clear()
	for b in MUTE_BUSES:
		var i := AudioServer.get_bus_index(b)
		if i >= 0:
			_saved_mutes[i] = AudioServer.is_bus_mute(i)
			AudioServer.set_bus_mute(i, true)


func _end_quiet() -> void:
	for i in _saved_mutes:
		AudioServer.set_bus_mute(i, _saved_mutes[i])
	_saved_mutes.clear()
	get_tree().paused = _saved_paused
