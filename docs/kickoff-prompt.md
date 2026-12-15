# 새 세션 시작 프롬프트 (M1 구현)

새 Claude Code 세션을 **작업 폴더 `D:\MyProject\Trade Empire`**에서 열고, 아래 "프롬프트" 블록 전체를 붙여 넣습니다.

---

## 프롬프트

```
Trade Empire 프로젝트의 M1(지구본 프로토타입) 구현을 시작해줘.

## 먼저 읽을 문서 (이 순서로, 전부 읽고 시작)
1. docs/design.md — 게임 설계안 v0.6. 특히 §0 확정 사항, §2 지구본, §8.0 시작 흐름, §11 출시 범위·M1 범위, §12 기술 구조
2. docs/art-direction.md — 아트·UI 디렉션. 팔레트, 그림체 규칙, 가로 화면 배치, Codex imagegen 제작 절차
3. docs/reference/style_reference.webp — 컨셉 기준 이미지 (직접 열어서 볼 것)

## 확정된 조건
- 엔진: Godot 4.7, 언어 GDScript, 렌더러 GL Compatibility (PC·모바일 모두)
- 안드로이드 앱, 화면은 가로 1920×1080 고정 (sensor_landscape), stretch canvas_items / aspect expand
- 메인 화면(타이틀) 없이 앱을 켜면 바로 지구본 게임 화면. 첫 실행은 지구본 위 세력 선택 패널
- 게임 컨셉·느낌은 기준 이미지와 같게. 모든 이미지 에셋은 Codex imagegen 스킬로 만들고 art-direction.md 규칙으로 통일
- 이 프로젝트는 지금 docs/ 폴더만 있음. Godot 프로젝트는 새로 만들어야 함

## 재사용할 것 (D:\MyProject\Infinity Balls, 같은 Godot 4.7 / GL Compatibility 프로젝트)
- addons/ : AdmobPlugin, GMPShared, GodotGooglePlayBilling, GodotPlayGameServices
- scripts/autoload/ : Settings, Loc, SaveData, CloudSave, AdService, ShopService, Music, Sfx (+ 의존하는 백엔드 스크립트)
- export_presets.cfg, build_apk.bat, Build.bat 의 구조 (Godot 실행 파일은 %LOCALAPPDATA%\Microsoft\WinGet\Packages 에서 찾음)
- 복사할 때 Infinity Balls 고유 값(패키지명, 앱 이름, 광고 ID, 결제 상품 ID, 세로 화면 설정)은 그대로 쓰지 말고 Trade Empire용 자리표시값으로 바꾸고 목록으로 알려줘
- Infinity Balls 폴더의 파일은 읽기만 하고 수정하지 마

## M1 작업 범위 (design.md §11.2)
1. Godot 프로젝트 생성, 폴더 구조는 design.md §12.3, 자동 로드·애드온 이식
2. 지구본: Natural Earth 1:50m 데이터로 표시용 육지 SDF 텍스처를 굽는 도구(tools/bake_land_sdf)와 globe.gdshader (팔레트는 art-direction.md §2.1)
   - Natural Earth 데이터는 공식 사이트(naturalearthdata.com)에서 받되, 받기 전에 파일 이름·출처·크기를 나에게 알려주고 승인받아
3. 터치 조작: 손가락 ID 상태 관리, 아크볼 회전 + 관성, 핀치 확대/축소, 더블탭 확대, 카메라 최단 거리 d ≥ 1.18R (design.md §2.2~2.3). PC에서는 마우스 드래그·휠로 같은 동작
4. 항구 마커: 버티컬 슬라이스 동아시아 항구 12~16개를 data/ports.json에 (design.md §6.2 필드 형식), 화면 투영·가시성(n·c > R/d)·탭 판정·겹친 항구 선택 목록
5. 가로 화면 UI 뼈대: art-direction.md §5 배치대로 금 표시 바, 설정, 왼쪽 메뉴 4개, 오른쪽 확대·축소·내 위치, 아래 상품 바. 기능은 자리만 잡고 비워 둬도 됨
6. 첫 실행 세력 선택 패널(명·조선·일본) → 선택하면 시작 항구로 확대. 저장 후 다음 실행부터는 바로 이어 하기
7. 이미지 에셋: art-direction.md §6의 M1 분류(UI 버튼·패널, UI 아이콘, 지도 마커)를 Codex imagegen으로 제작
   - 먼저 기준 세트 2~3장만 만들어서 나에게 보여주고 승인받은 뒤 나머지를 만들어
   - codex exec가 이미지 도구 없이 실행되거나 거부되면 멈추고 나에게 물어봐. 유료 CLI 대체 경로는 내 승인 없이 쓰지 마
   - 만든 에셋은 docs/asset-log.md에 기록
8. 안드로이드: Trade Empire 패키지명으로 내보내기 설정. 서명 키와 Play Console 업로드는 내가 직접 할 테니, 필요한 준비물과 절차를 정리해줘

## 작업 방식
- 작업 전에 M1을 단계별 계획으로 보여주고, 설계안과 다르게 해야 할 부분이나 애매한 부분은 가정을 밝히고 확인받아
- 설계 문서를 바꿔야 하면 design.md / art-direction.md를 고치고 변경 내역(§13)에 기록
- 단계마다 Godot 헤드리스 임포트로 스크립트 오류가 없는지 확인하고, 실행 결과를 근거로 보고해
- git 저장소를 만들고 단계별로 커밋해 (커밋 전에 나에게 확인)
```

---

## 참고
- 이 프롬프트는 M1만 다룹니다. M2(항로·거래·경제 시뮬레이터) 이후는 M1이 끝난 뒤 design.md §11.4의 "M2 진입 전에 확정할 것"을 먼저 확인하고 시작합니다.
- 프롬프트의 문서 버전(v0.6)이 바뀌면 이 파일도 함께 고칩니다.
