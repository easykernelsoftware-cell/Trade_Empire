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
	"The fleet is not in port": "함대가 항구에 없습니다",
	"Transport contracts only here (coming soon)": "이곳은 운송 의뢰만 가능합니다 (곧 열립니다)",
	"Not traded here": "취급 안 함",
	"Not enough hold space": "화물칸이 부족합니다",
	"Port size %d": "항구 규모 %d",
	"Your ship is in %s": "내 배의 위치 · %s",
	"Buy one": "사기",
	"Sell one": "팔기",
	"Your ship is docked here": "내 배가 정박 중",
	"Cheap": "싸요",
	"Expensive": "비싸요",
	"Held %d": "보유 %d",
	"Buy max": "최대 구매",
	"Sell max": "최대 판매",
	"Sail here · %d s": "여기로 출항 · %d초",
	"Port locked": "잠긴 항구",
	"Unlock %s": "해금 %s",
	"%s short": "%s 부족",
	"Spend %s to unlock this port?": "%s를 내고 이 항구를 해금할까요?",
	"%d units: total %s": "%d개 · 합계 %s",
	"Not enough gold": "금이 부족합니다",
	"Not enough stock": "재고가 부족합니다",
	"Not in the hold": "화물칸에 없습니다",
	"This port refuses your ships": "이 항구는 우리 배를 받지 않습니다",
	"Needs a trade licence (coming soon)": "교역 허가가 필요합니다 (곧 열립니다)",
	"Your ship draws too much water": "배의 흘수가 너무 깊습니다",
	"Closed to shipping": "입항할 수 없는 항구",
	"No sea route": "바닷길이 없습니다",
	"Already here": "이미 이 항구에 있습니다",
	"Port closed": "항구 폐쇄",
	"Choose a quantity": "수량을 고르세요",
	"The market cannot take more": "시장이 더 받을 수 없습니다",
	"1602: %s": "1602년: %s",
	"1602 port of call: %s (now %s)": "1602년 기항지: %s (현 %s)",
	"This sea opens later": "아직 열리지 않은 해역입니다",
	"At sea to %s, %d s left": "%s(으)로 항해 중, %d초 남음",
	"Waiting outside: the port is closed": "항구 폐쇄로 바다에서 대기 중",
	"Hold %d / %d   Gold %s": "화물 %d / %d   금 %s",
	"Buy": "구매",
	"Sell": "판매",
	"Stock": "재고",
	"Held": "보유",
	"Choose a good": "상품을 고르세요",
	"Confirm": "확인",
	"Max": "최대",
	"Prices changed: check the new total": "가격이 바뀌었습니다. 새 합계를 확인해 주세요",
	"%d units: total %s, average %s, next unit %s": "%d단위: 합계 %s, 평균 %s, 다음 단위 %s",
	"Profit %s": "순이익 %s",
	"From %s": "출발: %s",
	"%d nm, %d s (%.1f days), cost %s": "%d해리, %d초 (%.1f일), 항해비 %s",
	"Set sail": "출항",
	"Auto routes": "자동 항로",
	"Stop the automatic route to control this fleet": "함대를 직접 조작하려면 자동 항로를 멈추세요",
	"Choose 2–5 ports": "항구를 2~5곳 고르세요",
	"Choose different ports": "서로 다른 항구를 고르세요",
	"Check the quantities and goods": "상품과 수량을 확인하세요",
	"Check the route conditions": "항로 조건을 확인하세요",
	"Choose at least one good to buy": "구매할 상품을 한 가지 이상 고르세요",
	"Every purchase needs a sale port": "구매 상품마다 다른 항구에 판매처를 지정하세요",
	"Every sale needs a purchase port": "판매 상품마다 구매처를 지정하세요",
	"Complete the first round trip": "첫 왕복을 마치면 자동 항로가 열립니다",
	"Dock at the first port to start": "첫 기항지에 정박한 뒤 시작하세요",
	"Below the minimum margin": "최소 마진 미달",
	"Above the maximum purchase price": "최대 구매가 초과",
	"Not enough working capital": "운영자금 부족",
	"Off course. Stop the route and sail to the first port.": "항로 이탈. 노선을 멈추고 첫 기항지로 가세요.",
	"Copy route from…": "다른 함대의 항로 복사",
	"Save route": "항로 저장",
	"Start route": "항로 시작",
	"Stop route": "항로 중지",
	"Add port": "기항지 추가",
	"Remove port": "기항지 삭제",
	"Add good": "상품 추가",
	"Quantity 0 = all": "수량 0 = 전부",
	"Max price 0 = no limit": "최대 구매가 0 = 제한 없음",
	"Margin %": "마진 %",
	"Cash floor G": "자금 하한 G",
	"Route stopped": "항로 중지됨",
	"Next stop: %s": "다음 기항지 %s",
	"Fleet %d at sea": "함대 %d 해전",
	"Tap the water to steer": "바다를 눌러 진행 방향을 정하세요",
	"Choose how to respond": "조우 대응을 고르세요",
	"Choose how to respond at sea": "조우 시 대응 선택",
	"Lower voyage costs in the Indian Ocean": "인도양 항해비 15% 절감",
	"Cotton and indigo cost less; starts with a cartaz": "면직물·인디고 매입할증 할인, 카르타즈 보유",
	"Level %d · XP %.0f / %.0f": "레벨 %d · 경험치 %.0f / %.0f",
	"Cartaz: %d days left": "카르타즈 잔여 %d일",
	"Buy cartaz %s": "카르타즈 구매 %s",
	"No cartaz: Portuguese patrol risk": "카르타즈 없음 · 포르투갈 순찰 위험",
	"Portuguese patrol": "포르투갈 순찰선",
	"Beat off the Portuguese patrol": "포르투갈 순찰선을 물리침",
	"Lost to the Portuguese patrol": "포르투갈 순찰선과의 전투에서 패배",
	"Outran the Portuguese patrol": "포르투갈 순찰선 추격에서 벗어남",
	"Paid the Portuguese patrol": "포르투갈 순찰선에 통행료 지급",
	" (cargo −%d, bounty %s)": " (화물 −%d, 포상 %s)",
	"Focused volley": "집중 포격",
	"Smoke screen": "연막",
	"Board": "접현 돌격",
	"Wind": "바람",
	"Close in and weaken the enemy hull to board": "적 선체를 약화하고 더 가까이 접근하세요",
	"This skill is already active or used": "이미 사용한 기술입니다",
	"Captured ship: %s": "나포 선박 %s",
	"Register %s": "등록 %s",
	"Sell ship %s": "매각 %s",
	"Repair hull %s": "선체 수리 %s",
	"This ship is still locked": "아직 해금되지 않은 배입니다",
	"This ship has already been handled": "이미 처분한 배입니다",
	"The fleet was lost in battle": "전투에서 함대를 잃었습니다",
	"Last lap %s · %s/min": "최근 순회 %s · 분당 %s",
	"While you were away": "그동안 있었던 일",
	"OK": "확인",
	"... and %d earlier": "... 그 전 %d건",
	"Arrived off %s: the port is closed, waiting at sea": "%s 앞바다 도착: 항구 폐쇄로 바다에서 대기",
	"Driven off course: put in at %s": "항로를 벗어나 %s에 입항",
	"Arrived at %s": "%s 도착",
	"%s reopened: docked": "%s 폐쇄 해제: 입항",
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
	"Shipyard": "조선소",
	"Fleet %d": "함대 %d",
	"Fleet %d: %s": "함대 %d: %s",
	"Gold %s   Fleet %d: %s": "금 %s   함대 %d: %s",
	"new fleet": "새 함대",
	"joins fleet %d": "함대 %d에 합류",
	"hold %d, %.1f kn, hull %d, cannons %d, crew %d": "적재 %d, %.1f노트, 내구 %d, 대포 %d, 선원 %d",
	"Not sold here": "여기서 팔지 않음",
	"Your fleet must be in this port": "내 함대가 이 항구에 있어야 합니다",
	"Every fleet is full": "모든 함대가 가득 찼습니다",
	"Upgrade": "개량",
	"Hull": "선체",
	"Sails": "돛",
	"Hold": "화물칸",
	"Cannons": "대포",
	"Gold %s": "금 %s",
	"hold %d": "적재 %d",
	"Fully upgraded": "최대 단계",
	"Beat off pirates: +%s": "해적을 물리쳤습니다: +%s",
	"Lost a fight with pirates: %d units of cargo taken": "해적에게 졌습니다: 화물 %d개를 빼앗김",
	"Outran pirates": "해적을 따돌렸습니다",
	"%d nm, arrives in %d s (day %d), voyage cost %s": "%d해리, %d초 뒤 도착 (%d일째), 항해비 %s",
	"Empty hold: net %s": "빈 화물칸: 순이익 %s",
	"Expected net %s to %s (cargo %d, bought for %s)": "예상 순이익 %s ~ %s (화물 %d개, 매입가 %s)",
	"%d units cannot be sold there": "화물 %d개는 그곳에서 팔 수 없습니다",
	"Pirates: %d%% chance": "해적 조우 %d%%",
	"then %d%% of the cargo as toll": "만나면 화물 %d%%를 통행료로",
	"then %d%% to lose %d%% of the cargo": "만나면 %d%% 확률로 화물 %d%% 상실",
	"Fight": "싸움",
	"Contracts": "의뢰",
	"Next": "다음",
	"Skip": "건너뛰기",
	"Drag to turn the globe, pinch or use + / - to zoom.": "끌어서 지구본을 돌리고, 두 손가락이나 + / -로 확대해 보세요.",
	"Tap %s, your home port.": "시작 항구 %s을(를) 누르세요.",
	"Contracts tab: accept the contract to %s.": "의뢰 탭에서 %s행 의뢰를 수락하세요.",
	"Buy %s here.": "여기서 %s을(를) 사세요.",
	"Tap %s and set sail.": "%s을(를) 누르고 출항하세요.",
	"Sailing to %s: the contract pays on arrival.": "%s(으)로 가는 중: 도착하면 운임을 받습니다.",
	"At %s, sell what you brought.": "%s에서 싣고 온 화물을 파세요.",
	"Accept the contract back to %s and set sail.": "%s(으)로 돌아가는 의뢰를 수락하고 출항하세요.",
	"Buy %s and sail back to %s.": "%s을(를) 사서 %s(으)로 돌아가세요.",
	"Sailing home: the contract pays on arrival.": "귀항 중: 도착하면 운임을 받습니다.",
	"At %s, sell the return cargo.": "%s에서 돌아오는 화물을 파세요.",
	"Back home: that is the first round trip. Next: upgrade your ship or save for a caravel.": "귀항했습니다. 첫 왕복을 마쳤어요. 다음 목표: 배를 개량하거나 캐러벨을 살 돈을 모으세요.",
	"Carry the client's goods; the client pays the voyage. Fee on delivery.": "의뢰인의 화물을 나릅니다. 항해비는 의뢰인이 내고, 운임은 넘길 때 받습니다.",
	"Accept": "수락",
	"Accepted:": "수락한 의뢰:",
	"%s to %s: %s x%d, fee %s": "%s → %s: %s %d개, 운임 %s",
	"Contract delivery here: fee %s, the client pays the voyage": "이곳에 의뢰 화물 인도: 운임 %s, 항해비는 의뢰인 부담",
	"No longer offered": "더 이상 없는 의뢰",
	"This fleet already carries a contract": "이 함대는 이미 의뢰를 맡고 있습니다",
	"Contract delivered: +%s": "의뢰 인도: +%s",
	"Port closed on arrival: waits at sea until day %d": "도착 때 항구 폐쇄: %d일째까지 바다에서 대기",
	"At today's stock there; the market recovers on the way": "오늘 그 항구 재고 기준이며, 가는 동안 시장이 회복됩니다",
	"Flee": "도주",
	"Pay toll": "통행료",
	"Paid pirates a toll: %d units of cargo": "해적에게 통행료를 냈습니다: 화물 %d개",
	"The hold is overfull: sell some cargo first": "화물칸이 넘칩니다. 먼저 화물을 파세요",
	"No such ship": "없는 배",
	"No such upgrade": "없는 개량",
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
