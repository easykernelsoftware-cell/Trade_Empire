extends Node
## UI language. English strings in the code are the translation keys; Label/Button text is auto-translated by
## Godot, strings built with format codes go through tr() first. The choice is stored in user://options.cfg.
## Ported from Infinity Balls (structure only); M1 ships Korean and English.

const CFG_PATH := "user://options.cfg"
## [code, native name] - shown as-is in the language picker.
const LANGS := [
	["ko", "한국어"],
	["en", "English"],
]
## key -> Korean. Port and faction names are keyed by id (port.<port_id>, faction.<id>) - see data/ports.json.
const T := {
	"Choose your nation": "세력을 고르세요",
	"Start here": "여기서 시작",
	"Start port: %s": "시작 항구: %s",
	"Ming": "명",
	"Joseon": "조선",
	"Japan": "일본",
	"China (Ming)": "중국 (명)",
	"Korea (Joseon)": "한국 (조선)",
	"Silk and porcelain cost less to buy": "비단·도자기 매입할증 −5%p",
	"Ginseng costs less; faster on East Asian coasts": "인삼 매입할증 −5%p, 동아시아 연안 항해 +10%",
	"Silver and copper cost less to buy": "은·구리 매입할증 −5%p",
	"Fleet": "함대",
	"Cargo": "화물",
	"Market": "시세",
	"Ledger": "장부",
	"Settings": "설정",
	"Choose a port": "항구를 고르세요",
	"Coming in a later update": "다음 업데이트에서 열립니다",
	"New game": "새 게임",
	"Could not save. Check free storage and try again.": "저장하지 못했습니다. 저장 공간을 확인하고 다시 시도해 주세요.",
	"Start a new game? Your current progress is lost.": "새 게임을 시작할까요? 지금 진행 상황은 사라집니다.",
	"Language": "언어",
	"Close": "닫기",
	"YES": "예",
	"NO": "아니오",
	"Not signed in": "로그인 안 됨",
	"Checking...": "확인 중...",
	"Choose which save to keep": "남길 저장을 고르세요",
	"Cloud unavailable. Try again later.": "클라우드를 쓸 수 없습니다. 나중에 다시 시도하세요.",
	"Last backup: %s": "마지막 백업: %s",
	"Connected": "연결됨",
	"Sign in": "로그인",
	"Sync now": "지금 동기화",
	"Cloud save found": "클라우드 저장을 찾았습니다",
	"The cloud save differs from the one on this device.": "클라우드 저장이 이 기기의 저장과 다릅니다.",
	"Cloud": "클라우드",
	"This device": "이 기기",
	"Play time %s · Gold %s · Level %d · Saved %s": "플레이 %s · 금 %s · 레벨 %d · 저장 %s",
	"Keeping this device replaces the cloud save.": "이 기기를 남기면 클라우드 저장이 바뀝니다.",
	"Use cloud save": "클라우드 저장 사용",
	"Keep this device": "이 기기 저장 유지",
}

var lang: String = "ko"
var _ko: Translation


func _ready() -> void:
	_build()
	lang = _load_lang()
	TranslationServer.set_locale(lang)


func _build() -> void:
	_ko = Translation.new()
	_ko.locale = "ko"
	for key in T:
		_ko.add_message(key, T[key])
	TranslationServer.add_translation(_ko)


## Adds Korean names for data-driven ids (ports, factions) at load time.
func add_ko(key: String, msg: String) -> void:
	_ko.add_message(key, msg)


func set_lang(code: String) -> void:
	lang = code
	TranslationServer.set_locale(code)
	var cfg := ConfigFile.new()
	cfg.load(CFG_PATH)   # keep the other options (volumes)
	cfg.set_value("options", "lang", code)
	cfg.save(CFG_PATH)


func _load_lang() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) == OK:
		var c := str(cfg.get_value("options", "lang", ""))
		for l in LANGS:
			if l[0] == c:
				return c
	# First launch: Korean for Korean devices, English otherwise.
	return "ko" if OS.get_locale().begins_with("ko") else "en"
