# 안드로이드 출시 준비 (M1: 내부 테스트 트랙 업로드)

서명 키 만들기와 Play Console 작업은 사용자가 직접 합니다. 이 문서는 필요한 준비물과 순서를 정리합니다.

## 1. 지금 들어 있는 자리표시값 (Infinity Balls 값에서 교체됨)

| 항목 | 파일 | 지금 값 | 바꿀 때 |
|---|---|---|---|
| 패키지명 | `export_presets.cfg` `package/unique_name` | `com.easykernelsoftware.tradeempire` | **첫 업로드 전에 확정.** 업로드 후에는 바꿀 수 없음 |
| 앱 이름 | `export_presets.cfg` `package/name`, `project.godot` `config/name` | `Trade Empire` | 필요 시 |
| 버전 | `export_presets.cfg` `version/code`, `version/name` | `1`, `0.1.0` | 업로드마다 `version/code` +1 |
| 내보내기 파일 | `export_presets.cfg` `export_path` | `build/TradeEmpire.aab` | — |
| AdMob 앱 ID·전면 광고 ID | `addons/AdmobPlugin/android_export.cfg` | Debug·Release 모두 **Google 샘플 ID**, `is_real=false` | AdMob에서 앱을 만든 뒤 `[Release]`에 실제 ID, `is_real=true` |
| Play Games 게임 ID | `export_presets.cfg` `godot_play_game_services/game_id` | `000000000000` (가짜 숫자. 비워 두면 플러그인이 리소스를 만들지 않아 빌드 실패) | Play Console의 Play Games 서비스 설정에서 받은 숫자 ID |
| 결제 상품 | `config/game_settings.json` `shop.products` | `[]` (비어 있음) | Play Console에서 상품을 만든 뒤 같은 ID로 추가 |
| 런처 아이콘 | `export_presets.cfg` `launcher_icons/*` | `""` (기본 `icon.svg` 사용) | M6 앱 아이콘 제작 후 |
| 화면 방향 | `project.godot` `display/window/handheld/orientation` | `4` (sensor_landscape) | — (세로 설정은 가져오지 않음) |

Infinity Balls에서 가져오지 않은 것: 패키지명 `com.infinityballs.game`, 실제 AdMob ID, Play Games ID `379652353519`, 결제 상품 목록, 세로 화면 설정, 앱 아이콘, 개인정보처리방침 파일.

## 2. 서명 키 만들기 (업로드 키)

준비물: JDK의 `keytool` (Android Studio에 포함: `C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe`).

```powershell
keytool -genkeypair -v -keystore "D:\MyProject\Trade Empire\Private\tradeempire-upload.keystore" -alias tradeempire -keyalg RSA -keysize 2048 -validity 10000
```

- `Private/`는 `.gitignore`에 있어 커밋되지 않습니다. 키 파일과 비밀번호는 **따로 백업**하세요(잃으면 업로드 키 재설정 절차가 필요).
- Play 앱 서명(Play App Signing)을 쓰면 이 키는 "업로드 키"이고, 실제 배포 서명 키는 Google이 보관합니다.

## 3. Godot에 키 연결

Godot 에디터 → 프로젝트 → 내보내기 → Android 프리셋 → **Keystore** 칸:
- Release: 위 키 파일 경로, 사용자(alias) `tradeempire`, 비밀번호
- 이 값은 `.godot/export_credentials.cfg`에 저장되고 커밋되지 않습니다.

디버그 APK(`build_apk.bat`)는 에디터 설정의 디버그 키스토어를 씁니다(이미 설정됨).

## 4. AAB 만들기

```powershell
& "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64.exe" --headless --path "D:\MyProject\Trade Empire" --export-release Android build/TradeEmpire.aab
```

스토어용은 프리셋 "Android"(`export_format=1`, AAB)입니다. `build_apk.bat`은 테스트용 프리셋 "Android APK"(`export_format=0`)로 내보내며 `export_presets.cfg`를 고치지 않습니다. 두 프리셋은 내보내기 형식과 경로만 다르게 유지해야 하고, `Build.bat`(BuildCheck)이 이를 검사합니다. 에디터에서 "Android" 프리셋 설정을 바꾸면 "Android APK"도 똑같이 바꾸세요.

## 5. Play Console 순서

1. **앱 만들기**: 앱 이름 Trade Empire, 게임, 무료, 기본 언어 한국어
2. **앱 무결성 → Play 앱 서명** 사용 설정
3. **테스트 → 내부 테스트** 트랙 만들기, 테스터 이메일 목록 추가
4. **새 버전 만들기** → `build/TradeEmpire.aab` 업로드 → 출시
5. 필수 정보 입력: 개인정보처리방침 URL(광고 SDK 사용 시 필수), 앱 액세스, 광고 포함 **예**, 콘텐츠 등급 설문, 타겟 연령, 데이터 보안 양식(AdMob·Play Games가 수집하는 항목)
6. **Play Games 서비스**: 설정 → 새 게임 → OAuth 동의 화면과 사용자 인증 정보에 **업로드 키와 앱 서명 키의 SHA-1 둘 다** 등록 → 게임 ID를 `export_presets.cfg`에 넣기
7. **수익 창출 → 상품**: 인앱 상품 만들기(ID는 `config/game_settings.json`과 같게). 결제 상품은 AAB가 한 번 업로드된 뒤에 만들 수 있습니다
8. **AdMob**: 앱 추가(Play 스토어 앱으로 연결) → 전면 광고 단위 만들기 → ID를 `android_export.cfg` `[Release]`에 넣고 `is_real=true`
   - 실제 ID를 넣기 전까지는 샘플 광고만 나옵니다. 개발 중 실제 광고를 직접 누르지 마세요

## 6. M1 실기기 확인 항목 (design.md §11.2)

- [ ] 내부 테스트 트랙에서 설치되고 가로 화면으로 열림, 메인 화면 없이 지구본이 바로 나옴
- [ ] 광고: 샘플 전면 광고가 뜨고 닫힘 (M1에는 광고를 부르는 지점이 아직 없음 → M2에서 호출 지점 연결 후 확인)
- [ ] 결제: 테스트 계정으로 상품 구매·복원 (상품 등록 후)
- [ ] Play Games: 자동 로그인, 클라우드 저장 업로드·충돌 창
- [ ] Android 16KB 페이지 크기: Play Console의 앱 번들 탐색기 경고 확인(플러그인 AAR 포함)
- [ ] 성능: 저사양·중급 기기에서 30fps 프레임 시간, ETC2/비압축 × 2K/4K 비교 (설정 패널의 디버그 항목, 디버그 빌드만)
