# 에셋 기록

art-direction.md §7.2 규칙 6에 따라 만든 이미지 에셋을 모두 기록합니다. 상태: 초안 / 승인 / 폐기.

- 도구: Codex CLI `codex exec` + `imagegen` 스킬 **내장 `image_gen` 도구** (유료 CLI 대체 경로 사용 안 함)
- 후처리: `tools/clean_alpha.py` (알파 48 미만 제거, 떨어진 잡티 제거, 게임 크기로 축소)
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

## 게임용 파일 (승인분)

| 원본 | 게임용 | 크기 |
|---|---|---|
| `art_src/ui/btn_menu-v1.png` | `assets/art/ui/btn_menu.png` | 256 |
| `art_src/ui/icon_ship-v1.png` | `assets/art/ui/icon_ship.png` | 256 |
| `art_src/map/anchor-v1.png` | `assets/art/map/anchor.png` | 128 |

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
