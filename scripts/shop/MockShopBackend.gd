extends "res://scripts/shop/ShopBackend.gd"
# Desktop / editor backend: every purchase succeeds (asynchronously, like the real store) unless fail_next is set.
# Keeps its own list of owned one-time products so restore() behaves like the store.

var fail_next: String = ""   # set to a reason to make the next buy() fail once
var owned: Array = []   # [{"id", "token"}]
var _n: int = 0


func buy(product_id: String) -> void:
	if fail_next != "":
		var reason := fail_next
		fail_next = ""
		failed.emit.call_deferred(product_id, reason)
		return
	_n += 1
	var token := "mock-%d-%d" % [Time.get_ticks_usec(), _n]
	owned.append({"id": product_id, "token": token})
	purchased.emit.call_deferred(product_id, token)


func restore() -> void:
	restored.emit.call_deferred(owned.duplicate(true))
