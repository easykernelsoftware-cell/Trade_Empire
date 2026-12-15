extends RefCounted
# Store backend interface. ShopService talks only to this; the real Google Play backend (S3) implements the same two calls.

signal purchased(product_id: String, token: String)
signal failed(product_id: String, reason: String)
signal restored(owned: Array)   # [{"id": product_id, "token": token}, ...] purchases the store still lists for this account
signal prices_ready   # the store's price strings are known (price_text)

## True when `restored` lists EVERY one-time product the account still holds (a real store answer), so ShopService may revoke
## the ones missing from it (refunds). False for backends whose list can be incomplete (the mock forgets its purchases on restart).
var restore_is_complete: bool = false


## Connects to the store; a no-op for backends that need no connection.
func start() -> void:
	pass


## The store's own price string ("" = unknown, the caller falls back to the catalog price).
func price_text(_product_id: String) -> String:
	return ""


## ShopService calls this after a purchase was granted and saved: consume / acknowledge it in the store.
func finish(_product_id: String, _token: String) -> void:
	pass


func buy(_product_id: String) -> void:
	pass


## Asks the store which purchases the account holds; answers with `restored`.
func restore() -> void:
	pass
