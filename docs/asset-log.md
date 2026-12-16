# 에셋 기록

art-direction.md §7.2 규칙 6에 따라 만든 이미지 에셋을 모두 기록합니다. 상태: 초안 / 승인 / 폐기.

- 도구: Codex CLI `codex exec` + `imagegen` 스킬 **내장 `image_gen` 도구** (유료 CLI 대체 경로 사용 안 함)
- 후처리: `tools/clean_alpha.py` (2026-12-16 개선: 알파 정규화, 잡티 제거, 부드러운 테두리 재구성, 색 번짐 제거, 프리멀티플라이 축소)
- 2026-12-16 묶음: 26장, `codex exec` 4개 병렬, 장당 63~102초. 검수 시트 `art_src/_review/m3_approved_categories.png`, `art_src/_review/m3_new_reference_sets.png`
- 공통 스타일 문구: art-direction.md §7.3 그대로

## 공통 스타일 문구 (모든 프롬프트 앞부분)

```
Casual mobile game asset in the exact style of the attached reference image:
bright, cozy, toy-like cartoon illustration, rounded chubby shapes,
soft glossy shading with a top-left light source and a small highlight,
clean saturated pastel colors (cream #FBF1DC, turquoise sea #1FA6CC,
mint #62D3DE, warm gold #F6B23C, deep teal #1E6E73),
no black outlines (use a slightly darker shade of the same color if needed),
no text, no letters, no numbers, no watermark,
centered subject with about 8% padding, transparent background,
no drop shadow on the background, no photorealism, no gritty texture.
```

## 목록

| 파일 | 분류 | 참고 이미지 | 날짜 | 상태 | 비고 |
|---|---|---|---|---|---|
| `art_src/ui/btn_menu-v1.png` | UI 버튼·패널 | `docs/reference/style_reference.webp` | 2026-12-15 | **승인** (기준 세트, 2026-12-15) | 1254×1254 RGBA. 게임용: clean_alpha.py 후처리 |
| `art_src/ui/icon_ship-v1.png` | UI 아이콘 | `docs/reference/style_reference.webp` | 2026-12-15 | **승인** (기준 세트, 2026-12-15) | 1254×1254 RGBA. 게임용: clean_alpha.py 후처리 |
| `art_src/map/anchor-v1.png` | 지도 마커 | `docs/reference/style_reference.webp` | 2026-12-15 | **승인** (기준 세트, 2026-12-15) | 1254×1254 RGBA. 게임용: clean_alpha.py 후처리 |

| `art_src/ui/btn_round-v1.png` | UI 버튼·패널 | `docs/reference/style_reference.webp`, `art_src/ui/btn_menu-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/btn_round-clean.png` |
| `art_src/ui/btn_menu_selected-v1.png` | UI 버튼·패널 | `docs/reference/style_reference.webp`, `art_src/ui/btn_menu-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/btn_menu_selected-clean.png` |
| `art_src/ui/panel_frame-v1.png` | UI 버튼·패널 | `docs/reference/style_reference.webp`, `art_src/ui/btn_menu-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/panel_frame-clean.png` |
| `art_src/ui/gold_bar-v1.png` | UI 버튼·패널 | `docs/reference/style_reference.webp`, `art_src/ui/btn_menu-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/gold_bar-clean.png` |
| `art_src/ui/icon_crate-v1.png` | UI 아이콘 | `docs/reference/style_reference.webp`, `art_src/ui/icon_ship-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/icon_crate-clean.png` |
| `art_src/ui/icon_scales-v1.png` | UI 아이콘 | `docs/reference/style_reference.webp`, `art_src/ui/icon_ship-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/icon_scales-clean.png` |
| `art_src/ui/icon_ledger-v1.png` | UI 아이콘 | `docs/reference/style_reference.webp`, `art_src/ui/icon_ship-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/icon_ledger-clean.png` |
| `art_src/ui/icon_coin-v1.png` | UI 아이콘 | `docs/reference/style_reference.webp`, `art_src/ui/icon_ship-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/icon_coin-clean.png` |
| `art_src/ui/icon_settings-v1.png` | UI 아이콘 | `docs/reference/style_reference.webp`, `art_src/ui/icon_ship-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/icon_settings-clean.png` |
| `art_src/ui/icon_zoom_in-v1.png` | UI 아이콘 | `docs/reference/style_reference.webp`, `art_src/ui/icon_ship-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/icon_zoom_in-clean.png` |
| `art_src/ui/icon_zoom_out-v1.png` | UI 아이콘 | `docs/reference/style_reference.webp`, `art_src/ui/icon_ship-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/icon_zoom_out-clean.png` |
| `art_src/ui/icon_locate-v1.png` | UI 아이콘 | `docs/reference/style_reference.webp`, `art_src/ui/icon_ship-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/icon_locate-clean.png` |
| `art_src/ui/icon_arrow-v1.png` | UI 아이콘 | `docs/reference/style_reference.webp`, `art_src/ui/icon_ship-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/icon_arrow-clean.png` |
| `art_src/map/port_dot-v1.png` | 지도 마커 | `docs/reference/style_reference.webp`, `art_src/map/anchor-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/port_dot-clean.png` |
| `art_src/map/pin-v1.png` | 지도 마커 | `docs/reference/style_reference.webp`, `art_src/map/anchor-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/pin-clean.png` |
| `art_src/map/trading_post-v1.png` | 지도 마커 | `docs/reference/style_reference.webp`, `art_src/map/anchor-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/trading_post-clean.png` |
| `art_src/goods/silk-v1.png` | 상품 아이콘 (새 분류, 기준 세트) | `docs/reference/style_reference.webp` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/goods_silk-clean.png` |
| `art_src/goods/ginseng-v1.png` | 상품 아이콘 (새 분류, 기준 세트) | `docs/reference/style_reference.webp` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/goods_ginseng-clean.png` |
| `art_src/goods/porcelain-v1.png` | 상품 아이콘 (새 분류, 기준 세트) | `docs/reference/style_reference.webp` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/goods_porcelain-clean.png` |
| `art_src/ships/sloop-v1.png` | 배 지도용 (새 분류, 기준 세트) | `docs/reference/style_reference.webp` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/ship_sloop-clean.png` |
| `art_src/ships/junk-v1.png` | 배 지도용 (새 분류, 기준 세트) | `docs/reference/style_reference.webp` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/ship_junk-clean.png` |
| `art_src/factions/joseon-v1.png` | 세력 엠블럼 (새 분류, 기준 세트) | `docs/reference/style_reference.webp` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/faction_joseon-clean.png` |
| `art_src/factions/ming-v1.png` | 세력 엠블럼 (새 분류, 기준 세트) | `docs/reference/style_reference.webp` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/faction_ming-clean.png` |
| `art_src/factions/japan-v1.png` | 세력 엠블럼 (새 분류, 기준 세트) | `docs/reference/style_reference.webp` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/faction_japan-clean.png` |
| `art_src/map/zone_pirate-v1.png` | 이벤트 구역 (새 분류, 기준 세트) | `docs/reference/style_reference.webp`, `art_src/map/anchor-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/zone_pirate-clean.png` |
| `art_src/map/zone_typhoon-v1.png` | 이벤트 구역 (새 분류, 기준 세트) | `docs/reference/style_reference.webp`, `art_src/map/anchor-v1.png` | 2026-12-16 | **승인** (2026-12-16) | 1254×1254 RGBA. 검수본 `art_src/_review/zone_typhoon-clean.png` |

| `art_src/goods/rice-v1.png` | 상품 아이콘 | `docs/reference/style_reference.webp`, `art_src/goods/silk-v1.png`, `art_src/goods/porcelain-v1.png` | 2026-12-16 | 초안 (승인된 분류, 사용자 검수 대기) | 1254×1254 RGBA. 검수 시트 `art_src/_review/m3_goods_ships_rest.png` |
| `art_src/goods/silver-v1.png` | 상품 아이콘 | `docs/reference/style_reference.webp`, `art_src/goods/silk-v1.png`, `art_src/goods/porcelain-v1.png` | 2026-12-16 | 초안 (승인된 분류, 사용자 검수 대기) | 1254×1254 RGBA. 검수 시트 `art_src/_review/m3_goods_ships_rest.png` |
| `art_src/goods/copper-v1.png` | 상품 아이콘 | `docs/reference/style_reference.webp`, `art_src/goods/silk-v1.png`, `art_src/goods/porcelain-v1.png` | 2026-12-16 | 초안 (승인된 분류, 사용자 검수 대기) | 1254×1254 RGBA. 검수 시트 `art_src/_review/m3_goods_ships_rest.png` |
| `art_src/goods/lacquerware-v1.png` | 상품 아이콘 | `docs/reference/style_reference.webp`, `art_src/goods/silk-v1.png`, `art_src/goods/porcelain-v1.png` | 2026-12-16 | 초안 (승인된 분류, 사용자 검수 대기) | 1254×1254 RGBA. 검수 시트 `art_src/_review/m3_goods_ships_rest.png` |
| `art_src/goods/raw_silk-v1.png` | 상품 아이콘 | `docs/reference/style_reference.webp`, `art_src/goods/silk-v1.png`, `art_src/goods/porcelain-v1.png` | 2026-12-16 | 초안 (승인된 분류, 사용자 검수 대기) | 1254×1254 RGBA. 검수 시트 `art_src/_review/m3_goods_ships_rest.png` |
| `art_src/goods/ginger-v1.png` | 상품 아이콘 | `docs/reference/style_reference.webp`, `art_src/goods/silk-v1.png`, `art_src/goods/porcelain-v1.png` | 2026-12-16 | 초안 (승인된 분류, 사용자 검수 대기) | 1254×1254 RGBA. 검수 시트 `art_src/_review/m3_goods_ships_rest.png` |
| `art_src/goods/tea-v1.png` | 상품 아이콘 | `docs/reference/style_reference.webp`, `art_src/goods/silk-v1.png`, `art_src/goods/porcelain-v1.png` | 2026-12-16 | 초안 (승인된 분류, 사용자 검수 대기) | 1254×1254 RGBA. 검수 시트 `art_src/_review/m3_goods_ships_rest.png` |
| `art_src/ships/caravel-v1.png` | 배 지도용 | `docs/reference/style_reference.webp`, `art_src/ships/sloop-v1.png`, `art_src/ships/junk-v1.png` | 2026-12-16 | 초안 (승인된 분류, 사용자 검수 대기) | 1254×1254 RGBA. 검수 시트 `art_src/_review/m3_goods_ships_rest.png` |

## 게임용 파일

2026-12-16에 새 `clean_alpha.py`로 전부 다시 만들었습니다(M1 승인 3장 포함).

| 원본 | 게임용 | 크기 |
|---|---|---|
| `art_src/factions/japan-v1.png` | `assets/art/factions/japan.png` | 256 |
| `art_src/factions/joseon-v1.png` | `assets/art/factions/joseon.png` | 256 |
| `art_src/factions/ming-v1.png` | `assets/art/factions/ming.png` | 256 |
| `art_src/goods/copper-v1.png` | `assets/art/goods/copper.png` | 256 |
| `art_src/goods/ginger-v1.png` | `assets/art/goods/ginger.png` | 256 |
| `art_src/goods/ginseng-v1.png` | `assets/art/goods/ginseng.png` | 256 |
| `art_src/goods/lacquerware-v1.png` | `assets/art/goods/lacquerware.png` | 256 |
| `art_src/goods/porcelain-v1.png` | `assets/art/goods/porcelain.png` | 256 |
| `art_src/goods/raw_silk-v1.png` | `assets/art/goods/raw_silk.png` | 256 |
| `art_src/goods/rice-v1.png` | `assets/art/goods/rice.png` | 256 |
| `art_src/goods/silk-v1.png` | `assets/art/goods/silk.png` | 256 |
| `art_src/goods/silver-v1.png` | `assets/art/goods/silver.png` | 256 |
| `art_src/goods/tea-v1.png` | `assets/art/goods/tea.png` | 256 |
| `art_src/map/anchor-v1.png` | `assets/art/map/anchor.png` | 128 |
| `art_src/map/pin-v1.png` | `assets/art/map/pin.png` | 256 |
| `art_src/map/port_dot-v1.png` | `assets/art/map/port_dot.png` | 128 |
| `art_src/map/trading_post-v1.png` | `assets/art/map/trading_post.png` | 256 |
| `art_src/map/zone_pirate-v1.png` | `assets/art/map/zone_pirate.png` | 256 |
| `art_src/map/zone_typhoon-v1.png` | `assets/art/map/zone_typhoon.png` | 256 |
| `art_src/ships/caravel-v1.png` | `assets/art/ships/caravel.png` | 384 |
| `art_src/ships/junk-v1.png` | `assets/art/ships/junk.png` | 384 |
| `art_src/ships/sloop-v1.png` | `assets/art/ships/sloop.png` | 384 |
| `art_src/ui/btn_menu-v1.png` | `assets/art/ui/btn_menu.png` | 256 |
| `art_src/ui/btn_menu_selected-v1.png` | `assets/art/ui/btn_menu_selected.png` | 256 |
| `art_src/ui/btn_round-v1.png` | `assets/art/ui/btn_round.png` | 256 |
| `art_src/ui/gold_bar-v1.png` | `assets/art/ui/gold_bar.png` | 256 |
| `art_src/ui/icon_arrow-v1.png` | `assets/art/ui/icon_arrow.png` | 256 |
| `art_src/ui/icon_coin-v1.png` | `assets/art/ui/icon_coin.png` | 256 |
| `art_src/ui/icon_crate-v1.png` | `assets/art/ui/icon_crate.png` | 256 |
| `art_src/ui/icon_ledger-v1.png` | `assets/art/ui/icon_ledger.png` | 256 |
| `art_src/ui/icon_locate-v1.png` | `assets/art/ui/icon_locate.png` | 256 |
| `art_src/ui/icon_scales-v1.png` | `assets/art/ui/icon_scales.png` | 256 |
| `art_src/ui/icon_settings-v1.png` | `assets/art/ui/icon_settings.png` | 256 |
| `art_src/ui/icon_ship-v1.png` | `assets/art/ui/icon_ship.png` | 256 |
| `art_src/ui/icon_zoom_in-v1.png` | `assets/art/ui/icon_zoom_in.png` | 256 |
| `art_src/ui/icon_zoom_out-v1.png` | `assets/art/ui/icon_zoom_out.png` | 256 |
| `art_src/ui/panel_frame-v1.png` | `assets/art/ui/panel_frame.png` | 256 |

승인된 3장은 이후 같은 분류 에셋을 만들 때 참고 이미지(`-i`)로 함께 넣습니다 (art-direction.md §7.2 규칙 2).

## 프롬프트 (Subject 부분)

### `art_src/ui/btn_menu-v1.png`

```
Subject: an EMPTY square menu button base with strongly rounded corners (like the left menu buttons in the reference),
cream #F7EEDD top face with a soft glossy highlight, a thicker warm taupe #CDBFA6 bottom edge that gives it a
pressable toy-like thickness, no icon on it, square 1:1 canvas, front view, readable at 120px.
```

### `art_src/ui/icon_ship-v1.png`

```
Subject: a UI button icon of a small 1602-era wooden sailing ship (a cute chubby carrack/junk-like merchant ship with two or three white sails and a warm wood hull), side 3/4 view facing right, simple and bold, readable at 48px, matching the ship menu button icon in the reference. The icon only, with no button plate behind it. Square 1:1 canvas.
```

### `art_src/map/anchor-v1.png`

```
Subject: a map marker of a white anchor symbol on a round deep teal #1E6E73 disc with a thin white rim, like the anchor markers on the route in the reference, simple and bold, readable at 48px, top-down flat-ish view with soft glossy shading. Square 1:1 canvas.
```

### `art_src/ui/btn_round-v1.png`

```
Subject: an EMPTY round (circular) button base, cream #F7EEDD top face with a soft glossy highlight and a thicker warm taupe #CDBFA6 bottom edge giving pressable toy-like thickness, exactly the same material as the attached square menu button, no icon on it, square 1:1 canvas, front view, readable at 96px.
```

### `art_src/ui/btn_menu_selected-v1.png`

```
Subject: the SAME empty square rounded menu button base as the attached menu button, but in the SELECTED state: warm orange-gold #F6B23C top face with a soft glossy highlight and a darker amber #D98B1F bottom edge, same shape, size, padding and thickness, no icon, square 1:1 canvas, front view.
```

### `art_src/ui/panel_frame-v1.png`

```
Subject: an EMPTY rounded-rectangle UI panel background for 9-slice scaling: flat cream #FBF1DC interior that is plain and uniform in the middle, strongly rounded corners, a soft taupe #CDBFA6 bottom thickness edge and a thin lighter rim, same material as the attached button, nothing inside, square 1:1 canvas, front view. Corners must be identical so the middle can be stretched.
```

### `art_src/ui/gold_bar-v1.png`

```
Subject: an EMPTY wide pill-shaped (capsule) currency bar base like the gold counter bar at the top of the reference, cream #F7EEDD face with glossy highlight and taupe #CDBFA6 bottom edge, plain empty middle for a number, wide 4:1 shape centered on a square 1:1 canvas, front view.
```

### `art_src/ui/icon_crate-v1.png`

```
Subject: a UI button icon of a chubby wooden cargo crate with metal-free rope bands, warm wood colors, 3/4 view, simple and bold, readable at 48px, matching the attached ship icon. The icon only, no button plate behind it. Square 1:1 canvas.
```

### `art_src/ui/icon_scales-v1.png`

```
Subject: a UI button icon of a cute golden balance scale (merchant's scales) with two round pans, warm gold #F6B23C, front view, simple and bold, readable at 48px, matching the attached ship icon. The icon only, no button plate. Square 1:1 canvas.
```

### `art_src/ui/icon_ledger-v1.png`

```
Subject: a UI button icon of a thick closed leather-bound merchant's ledger book with a deep teal #1E6E73 cover and cream page edges, a small ribbon bookmark, 3/4 view, no writing on it, simple and bold, readable at 48px, matching the attached ship icon. The icon only, no button plate. Square 1:1 canvas.
```

### `art_src/ui/icon_coin-v1.png`

```
Subject: a UI icon of a single shiny round gold coin with a simple embossed star-like rosette (no letters or numbers), warm gold #F6B23C with a bright highlight, slightly tilted front view, simple and bold, readable at 40px. The icon only. Square 1:1 canvas.
```

### `art_src/ui/icon_settings-v1.png`

```
Subject: a UI icon of a chubby rounded settings gear (cog wheel) with 8 soft teeth and a hole in the middle, deep teal #1E6E73 with a soft glossy highlight, front view, simple and bold, readable at 48px. The icon only, no button plate. Square 1:1 canvas.
```

### `art_src/ui/icon_zoom_in-v1.png`

```
Subject: a UI icon of a thick chubby PLUS sign with rounded ends, deep teal #1E6E73 with a soft glossy highlight, front view, simple and bold, readable at 40px. The symbol only, no button plate. Square 1:1 canvas.
```

### `art_src/ui/icon_zoom_out-v1.png`

```
Subject: a UI icon of a thick chubby MINUS sign (a single horizontal bar) with rounded ends, deep teal #1E6E73 with a soft glossy highlight, front view, simple and bold, readable at 40px. The symbol only, no button plate. Square 1:1 canvas.
```

### `art_src/ui/icon_locate-v1.png`

```
Subject: a UI icon meaning 'go to my fleet': a chubby target/locate symbol made of a thick ring with four short rounded ticks and a solid dot in the center, deep teal #1E6E73 with soft glossy highlight, front view, simple and bold, readable at 40px. The symbol only, no button plate. Square 1:1 canvas.
```

### `art_src/ui/icon_arrow-v1.png`

```
Subject: a UI icon of a chubby rounded chevron arrow pointing RIGHT, deep teal #1E6E73 with soft glossy highlight, front view, simple and bold, readable at 40px. The symbol only, no button plate. Square 1:1 canvas.
```

### `art_src/map/port_dot-v1.png`

```
Subject: a small map marker for a port: a round deep teal #1E6E73 dot with a thick white rim and a tiny highlight, like the small port dots in the reference, top-down view, simple, readable at 24px. Square 1:1 canvas.
```

### `art_src/map/pin-v1.png`

```
Subject: a map pin marker: white rounded teardrop speech-bubble pin pointing down, with a soft inner shadow and an EMPTY round center area meant for a product icon, like the product pins above ports in the reference, front view, readable at 64px. Square 1:1 canvas.
```

### `art_src/map/trading_post-v1.png`

```
Subject: a map icon of a small cute 1602-era East Asian harbor trading post / warehouse building with a curved tiled roof in deep teal #1E6E73, cream walls and a tiny wooden pier, 3/4 top view, toy-like, readable at 64px. Square 1:1 canvas.
```

### `art_src/goods/silk-v1.png`

```
Subject: a single game item icon of a neatly folded bolt of shiny silk cloth in soft rose and gold tones tied with a ribbon, front 3/4 view, readable at 64px. Square 1:1 canvas.
```

### `art_src/goods/ginseng-v1.png`

```
Subject: a single game item icon of two chubby ginseng roots with small green leaves and a red berry cluster, tied with a thin straw string, front 3/4 view, readable at 64px. Square 1:1 canvas.
```

### `art_src/goods/porcelain-v1.png`

```
Subject: a single game item icon of a chubby white porcelain vase with simple cobalt blue painted cloud and wave patterns, front 3/4 view, readable at 64px. Square 1:1 canvas.
```

### `art_src/ships/sloop-v1.png`

```
Subject: a small 1602-era single-mast sloop merchant sailing ship, side 3/4 view facing right, cute toy proportions, white sails, warm wood hull, small and light-looking. Square 1:1 canvas.
```

### `art_src/ships/junk-v1.png`

```
Subject: a 1602-era Chinese trading junk with three battened lug sails in warm ochre-red, high stern, warm wood hull, side 3/4 view facing right, cute toy proportions, bigger and sturdier than a sloop. Square 1:1 canvas.
```

### `art_src/factions/joseon-v1.png`

```
Subject: a small banner emblem for a fictionalized Joseon-era merchant faction: a rounded shield-shaped banner in deep teal #1E6E73 and cream with a simple stylized crane-and-wave symbol, not a real national flag, no taegeuk, front view. Square 1:1 canvas.
```

### `art_src/factions/ming-v1.png`

```
Subject: a small banner emblem for a fictionalized Ming-era merchant faction: a rounded shield-shaped banner in warm crimson and gold with a simple stylized cloud-and-sun symbol, not a real national flag, no dragon, front view. Square 1:1 canvas.
```

### `art_src/factions/japan-v1.png`

```
Subject: a small banner emblem for a fictionalized Sengoku/early-Edo-era Japanese merchant faction: a rounded shield-shaped banner in indigo and cream with a simple stylized wave-and-pine symbol, not a real national flag, no rising sun, no real clan crest, front view. Square 1:1 canvas.
```

### `art_src/map/zone_pirate-v1.png`

```
Subject: a map event zone icon for a pirate danger area: a round deep teal disc badge with a white rim showing a cute cartoon pirate flag with a friendly round skull (not scary, no bones or blood), toy-like, top-down flat-ish view, readable at 64px. Square 1:1 canvas.
```

### `art_src/map/zone_typhoon-v1.png`

```
Subject: a map event zone icon for a typhoon: a round badge with a white rim showing a chubby swirling storm spiral in soft grey-blue and white with a tiny lightning bolt, toy-like, top-down flat-ish view, readable at 64px. Square 1:1 canvas.
```

### `art_src/goods/rice-v1.png`

```
Subject: a single game item icon of a chubby woven straw rice sack tied at the top, with a small heap of white rice grains spilling in front, front 3/4 view, readable at 64px. Square 1:1 canvas.
```

### `art_src/goods/silver-v1.png`

```
Subject: a single game item icon of a small stack of three shiny boat-shaped silver ingots (sycee-like, no writing) with a bright cool highlight, front 3/4 view, readable at 64px. Square 1:1 canvas.
```

### `art_src/goods/copper-v1.png`

```
Subject: a single game item icon of a small stack of chubby rounded copper bars in warm reddish-orange copper color with soft glossy highlights, front 3/4 view, readable at 64px. Square 1:1 canvas.
```

### `art_src/goods/lacquerware-v1.png`

```
Subject: a single game item icon of a glossy East Asian lacquerware lidded box in deep red with black and gold simple flower inlay, front 3/4 view, readable at 64px. Square 1:1 canvas.
```

### `art_src/goods/raw_silk-v1.png`

```
Subject: a single game item icon of two fluffy skeins of raw unwoven silk thread in soft ivory-cream color, loosely twisted and tied with a small straw band, clearly different from a folded silk cloth, front 3/4 view, readable at 64px. Square 1:1 canvas.
```

### `art_src/goods/ginger-v1.png`

```
Subject: a single game item icon of a chubby knobby ginger root with a pale golden-tan skin and one cut end showing yellow flesh, front 3/4 view, readable at 64px. Square 1:1 canvas.
```

### `art_src/goods/tea-v1.png`

```
Subject: a single game item icon of a small round tea brick / tea cake wrapped half in paper with a few fresh green tea leaves beside it, front 3/4 view, no writing on the paper, readable at 64px. Square 1:1 canvas.
```

### `art_src/ships/caravel-v1.png`

```
Subject: a 1602-era Portuguese-style three-masted caravel with white triangular lateen sails and one square sail, warm wood hull, side 3/4 view facing right, cute toy proportions, medium size between a sloop and a junk, no cross symbols on sails. Square 1:1 canvas.
```

## 2026-12-16 · B-3 누락 상품 아이콘

내장 ImageGen으로 만든 아래 원본을 채택했다. 상품별 파일은 `assets/art/goods/<상품 ID>.png`에 256×256 투명 PNG로 저장했다. 시트는 셀별로 잘라 `tools/clean_alpha.py`에 넣었으며 두 번째 시트는 알파 문턱값 110을 사용했다. 기존 상품 아이콘 10종은 그대로 사용했다.

| 원본 | 게임에 적용한 상품 | 상태 |
|---|---|---|
| `art_src/goods/pepper-v1.png` | pepper | B-3 적용 |
| `art_src/goods/spices-cotton-atlas-v1.png` | clove, nutmeg, cinnamon, saffron, turmeric, cotton | B-3 적용 |
| `art_src/goods/trade-goods-atlas-v1.png` | carpet, chintz, coffee, tin, gems, pearls, indigo | B-3 적용 |

참고 이미지는 `docs/reference/style_reference.webp`, `assets/art/goods/ginger.png`, `assets/art/goods/tea.png`였다. 두 시트에는 새 후추 아이콘도 참고로 넣었다.

### 공통 프롬프트

```
Casual mobile game asset in the exact style of the attached reference image:
bright, cozy, toy-like cartoon illustration, rounded chubby shapes,
soft glossy shading with a top-left light source and a small highlight,
clean saturated pastel colors (cream #FBF1DC, turquoise sea #1FA6CC,
mint #62D3DE, warm gold #F6B23C, deep teal #1E6E73),
no black outlines (use a slightly darker shade of the same color if needed),
no text, no letters, no numbers, no watermark,
centered subject with about 8% padding, transparent background,
no drop shadow on the background, no photorealism, no gritty texture.
```

### 후추

```
Subject: a single game item icon of black peppercorns heaped in a small golden wooden scoop, front 3/4 view, readable at 64px. This icon depicts the Trade Empire commodity pepper. Reference images provide visual style.
```

### 상품 시트

```
Create ONE sprite atlas, [a landscape 3-column by 2-row / a square 3-column by 3-row] evenly spaced invisible grid, for the pictured existing Trade Empire commodity inventory art. Use only the separate pepper, ginger and tea commodity icons as composition references. The general UI reference supplies only the bright teal, gold and cream colors. No dark backgrounds or UI designs. A transparent atlas with isolated miniature toy-colored objects floating in empty transparent space. The transparent corridors must cleanly separate each cell, with every object wholly inside the middle 72% of its cell. Use bold compact shapes, flat cartoony glossy color, minimal detail. ABSOLUTELY NO gold borders, frames, walls, floors, cards, cell outlines, circles, labels or decoration. The entire canvas outside the individual objects is genuinely transparent, like a PNG sticker sheet. Exact subjects in exact grid positions, listed by rows:

3 × 2
row 1 column 1: three dried cloves with nail-shaped heads
row 1 column 2: one whole nutmeg and one cut nutmeg seed
row 1 column 3: tied cinnamon bark rolls
row 2 column 1: scarlet saffron threads in a little cream bowl
row 2 column 2: orange turmeric rhizomes with a vivid cut end
row 2 column 3: a branch with white fluffy cotton bolls

3 × 3
row 1 column 1: rolled red-and-gold Persian carpet
row 1 column 2: folded ivory, teal and coral floral chintz
row 1 column 3: scoop of coffee beans
row 2 column 1: two bluish-gray tin ingots
row 2 column 2: three faceted ruby, sapphire and emerald gemstones
row 2 column 3: open oyster with white pearls
row 3 column 1: indigo-blue dyestuff in a simple bowl
row 3 column 2: empty fully transparent cell
row 3 column 3: empty fully transparent cell
```
