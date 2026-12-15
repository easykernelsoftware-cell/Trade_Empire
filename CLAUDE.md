# Trade Empire — 작업 안내

Godot 4.7.2 / GDScript / GL Compatibility, 안드로이드 가로 1920×1080 무역 시뮬레이션.
설계는 `docs/design.md`, 아트·UI는 `docs/art-direction.md`, 에셋 기록은 `docs/asset-log.md`,
출시 절차는 `docs/android-release.md`. 설계와 다르게 만들면 그 문서와 변경 내역(design.md §13)을 같이 고친다.

## 명령 (Git Bash 기준)

```bash
G=$(find "$LOCALAPPDATA/Microsoft/WinGet/Packages" -name 'Godot_v*_win64_console.exe' | head -1)
"$G" --headless --path . --import                           # 임포트 (출력에 ERROR가 없어야 함)
"$G" --headless --path . res://tools/BuildCheck.tscn        # 헤드리스 검사, 종료 코드 0 = 전부 통과
"$G" --path . --resolution 1920x1080 res://tools/Snap.tscn -- out=<png> view=lat,lon,dist [faction=joseon] [panel=1]
python -I tools/bake_land_sdf.py tools/data_src/natural_earth data/baked   # SDF 굽기 (약 25초)
python -I tools/clean_alpha.py <원본.png> <게임용.png> --size 256           # 생성 이미지 잡티 제거
```

- `.bat`은 PowerShell에서 실행한다: `cmd /c "\"D:\MyProject\Trade Empire\build_apk.bat\" nopause"`. Git Bash에서는 실패한다.
- `Build.bat` = 임포트 + BuildCheck. `build_apk.bat` = 프리셋 "Android APK"로 디버그 APK → `dist/TradeEmpire.apk` (수 분, 백그라운드로).
- 스토어용은 프리셋 "Android"(AAB). 두 프리셋은 내보내기 형식·경로만 달라야 하고 BuildCheck가 검사한다.

## 함정

- `build_apk.bat`은 창 모드 exe(`Godot_v*_win64.exe`)를 쓴다. 콘솔용 exe는 Gradle 데몬이 출력 파이프를 잡고 있어서 끝나지 않는다.
- `--install-android-build-template`은 끝나지 않고 멈춘다. 템플릿은 내보내기 템플릿 zip에서 직접 푼다.
- 데이터 텍스처(SDF)에는 셰이더 `source_color`를 쓰지 않는다 (sRGB 변환으로 값이 바뀜).
- 전체 화면 Control은 `set_anchors_and_offsets_preset` (`set_anchors_preset`은 오프셋을 그대로 둠).
- 검사·도구는 `SaveData.use_test_profile()`로 실제 저장 파일(`user://save.json`)을 건드리지 않는다. 파일 테스트는 `user://_check_*` 경로를 쓰고 지운다.
- 줄바꿈: 기본 LF, `.bat`만 CRLF (`.gitattributes`). 스크립트로 파일을 쓸 때 맞춘다.
- 내려받은 파일은 새 빈 폴더에 두고, Python은 `-I`로 실행한다.

## 작업 방식

- 단계마다: 구현 → `tools/checks/`에 검사 추가 → 임포트 + BuildCheck 통과 → 그 단계 변경만 Codex 검토 → 수정 → 커밋.
- 저장·클라우드·결제·입력 코드는 Codex 검토 대상으로 꼭 지정한다.
- APK 빌드는 내보내기 설정·플러그인이 바뀐 단계에서만. 셰이더·UI 배치를 바꾸면 Snap으로 전후 비교.
- SDF를 다시 구우면 기존 PNG와 픽셀 비교로 바뀐 범위를 확인한다.
- 이미지 에셋은 Codex `imagegen`의 내장 이미지 도구로만 만든다 (art-direction.md §7). 새 분류는 기준 세트 2~3장을 먼저 승인받고, 승인된 이미지를 참고 이미지로 넣는다. 유료 CLI 대체 경로는 사용자 승인 없이 쓰지 않는다.
- 승인: 단계별 로컬 커밋과 공식 출처 데이터 다운로드(이름·크기 보고)는 계획 승인에 포함. push, 유료 도구, 아트 기준 세트, 설계 방향 변경은 매번 확인.
- Infinity Balls 폴더(`D:\MyProject\Infinity Balls`)는 읽기만 한다.
- 실기기 확인은 사용자가 한다. 마일스톤마다 `docs/device-test-m<N>.md` 체크리스트를 만든다.
