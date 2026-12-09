# 모바일 앱 검증 (iOS 시뮬레이터 · Android 에뮬레이터)

모바일 앱을 시뮬레이터나 에뮬레이터에서 띄우고, 화면을 보고 조작해 확인하는 절차다. Flutter, React Native, Expo, 네이티브 앱에 모두 쓴다. Flutter 는 Dart MCP 로 더 깊이 본다.

검사는 Orca, Paseo, Claude desktop, 터미널 등 어디서든 돈다. 그래서 호스트 이름으로 도구를 고르지 않는다. 이 컴퓨터와 이 세션에 **실제로 있는** 기기와 도구를 찾고, 그 목록에서 사용자가 고르게 한다. 같은 컴퓨터라도 세션마다 쓸 수 있는 도구가 다르다(예: Claude desktop 의 시뮬레이터 도구는 desktop 앱 세션에만, Orca emulator 는 Orca 터미널에만 있다).

이 문서의 `launch.sh …`, `check-env.sh …` 는 `IMPL_CHECK_PROCS="<기록 디렉터리>/procs" "<skill-dir>/scripts/launch.sh" …`, `"<skill-dir>/scripts/check-env.sh" …` 를 줄여 쓴 것이다(pipeline.md 「안전 규칙」 스크립트 실행). 명령의 `adb` 는 `check-env.sh mobile` 출력의 `adb=` 경로다. Android Studio 기본 설치는 adb 를 PATH 에 넣지 않는다.

## 1. 쓸 수 있는 기기와 도구 찾기

0단계(`references/stage4.md` 「0단계에서 할 일」)에서 한 번, 4단계 시작에 한 번 한다. 한 메시지에서 함께 부른다.

- Bash: `check-env.sh mobile`. 출력 전체를 읽는다.
- ToolSearch: `iOS Simulator` (키워드 검색)
- ToolSearch(Flutter 앱일 때): `dart widget runtime errors` (키워드 검색)

도구는 이미 도구 목록에 있거나 ToolSearch 로 로드되면 있다. ToolSearch 는 지연 로드된 도구만 찾으므로, 처음부터 로드된 도구는 결과에 없을 수 있다. 이름 앞에 호스트 접두사가 붙을 수 있다(예: `mcp__remote-devices__…`, MCP 서버 이름이 `dart` 가 아닌 저장소). 그래서 정확한 이름이 아니라 끝부분(`…iOS_Simulator__control`, `…dtd`, `…widget_inspector`)으로 알아본다. 결과로 아래 표를 채운다.

| 도구 | 플랫폼 | 할 수 있는 일 | 있다고 보는 조건 |
|---|---|---|---|
| `xcrun simctl` | iOS | 기기 켜기, 스크린샷, 딥링크, 앱 로그. **탭은 못 한다** | `ios=ok` |
| `adb` | Android | 스크린샷, 탭·스와이프·텍스트·키, 화면 트리(uiautomator), 딥링크, logcat | `android=ok` |
| Claude desktop iOS 시뮬레이터 도구 | iOS | 스크린샷, 탭·스와이프·텍스트·버튼, 딥링크. 사용자가 앱 패널에서 본다 | `…Claude_Code_iOS_Simulator__control` 도구가 있음 |
| Orca emulator | iOS·Android | 탭·제스처·텍스트·접근성 트리. 사용자가 Orca 패널에서 본다 | `orca=terminal` |
| Dart MCP | Flutter | 위젯 트리, 런타임 오류, hot restart. 앱에 드라이버 확장이 있으면 flutter_driver 로 탭·입력 | `…dart__dtd` 등 Dart MCP 도구가 있음 |

### 후보 만들기

후보는 "기기 + 탭 도구" 한 쌍이다. 탭 도구가 없으면 "관찰만"이다.

- **기기**: 켜진 시뮬레이터·에뮬레이터(`ios_device=booted`, `android_device=online … kind=emulator … boot=1`), 켤 수 있는 것(`ios_pick`, 실행 중이 아닌 `android_avd`), Android 실제 휴대폰(`kind=physical`) 순이다.
  - `boot=0` 인 에뮬레이터는 부팅 중이거나 멈춘 것이다. 켜진 후보로 추천하지 않고 설명에 그렇게 쓴다.
  - 기기 ID 는 iOS UDID, Android serial 이다. 꺼진 AVD 를 고르면 기기 ID 는 AVD 이름이고, 켜지면 `check-env.sh mobile --device <AVD 이름>` 이 그 에뮬레이터(`avd=`)를 찾는다.
  - 실제 휴대폰은 사용자의 개인 기기일 수 있어 추천하지 않고, 사용자가 Other 로 고를 때만 쓴다. iOS 실기기는 `check-env.sh` 가 보지 못해 지원하지 않는다.
- **플랫폼**: 변경이 한 플랫폼에만 닿으면(`ios/`, `android/`, `Platform.isIOS` 분기, 플랫폼별 설정) 그 플랫폼이다. 아니면 켜진 기기가 있는 플랫폼, 그것도 없으면 탭 도구가 있는 플랫폼을 앞에 둔다.
- **탭 도구 순서**: 앱 코드를 바꾸지 않고 사용자가 지켜볼 수 있는 기기 수준 도구를 앞에 둔다.
  - iOS: Claude desktop 시뮬레이터 도구 → Orca emulator → flutter_driver → 관찰만
  - Android: adb → Orca emulator → flutter_driver → 관찰만
  - flutter_driver 는 앱에 드라이버 확장이 있어야 탭한다. 그 여부는 앱에 연결해야 알 수 있으므로 후보 설명에 "드라이버 확장이 있을 때만 탭"이라고 쓴다.

사용자에게 고르게 하는 질문은 `references/stage4.md` 「0단계에서 할 일」 6 에 있다. 기기 후보(`ios_device`, `ios_pick`, `android_device`, `android_avd`)가 하나도 없으면 묻지 않고 5절로 간다. `ios_list=error`·`android_list=error` 이면 그 플랫폼은 목록을 읽지 못한 것이다(샌드박스, 권한). 그 reason 을 시작 보고에 쓴다.

## 2. 앱 띄우기와 연결

기기 켜기와 앱 실행은 묻지 않고 하지 않는다. 사용자가 띄운 것을 쓰고, 사용자가 `러너가 띄워라` 를 고른 경우에만 러너가 `references/launch-request.md` 5-2 로 띄운다. 러너가 켠 기기만 4단계 끝에 끈다.

### 실행 명령

- 실행 명령은 프로젝트 문서(`CLAUDE.md`, `AGENTS.md`, `README`)의 것을 쓴다. flavor, 진입점(`-t`), scheme 이 정해진 앱이 많아서, 빼면 빌드가 실패해 요청 한 번을 잃는다. 저장소에 fvm 설정(`.fvmrc`, `.fvm/`)이 있으면 `fvm flutter` 다.
- 기기는 이름이 아니라 ID 로 지정한다(iOS UDID, Android serial). 같은 이름이 여러 런타임에 있고, 지정하지 않으면 `flutter run` 이 기기를 고르라고 물으며 멈춘다.
- production flavor·release 빌드는 요청하지 않는다. 운영 백엔드에 붙는다.
- 예:
  ```bash
  # iOS 시뮬레이터
  xcrun simctl boot <UDID>
  open -a Simulator                                   # 창을 연다. 사용자만 실행한다
  <프로젝트의 flutter run 명령> -d <UDID> --print-dtd
  # Android 에뮬레이터
  "<android_emulator 경로>" -avd <AVD 이름>             # 끝나지 않는 명령. 별도 터미널
  <프로젝트의 flutter run 명령> -d <serial> --print-dtd   # serial 은 켜진 뒤 check-env.sh mobile 의 emulator-NNNN
  # React Native·Expo·네이티브: 프로젝트 문서의 명령에 기기 ID 를 붙인다(예: npx expo run:ios --device <UDID>)
  ```
- `--print-dtd` 는 Flutter 가 Dart Tooling Daemon 주소를 출력하게 한다. 이미 떠 있는 앱이 이 옵션 없이 실행됐으면 다시 실행해 달라고 하지 않는다. 항상 나오는 VM Service 주소로 연결한다.

### Flutter: Dart MCP 연결

1. `mcp__dart__dtd` 를 `command: "listDtdUris"` 로 호출하고, 작업 디렉터리가 이 앱 저장소인 URI 를 고른다.
2. 목록에 없으면 `flutter run` 출력에서 `The Dart Tooling Daemon is available at:` 줄(없으면 `A Dart VM Service on <기기> is available at:` 줄)의 주소를 쓴다. 러너가 띄운 앱이면 `launch.sh log app 2000` 에 있다. 사용자가 띄운 앱이면 러너가 그 터미널을 읽을 수 없으므로 질문 요청으로 그 줄을 Other 에 붙여 달라고 한다. 선택지는 `붙였다(Other)`, `Dart MCP 연결 없이 진행`(답 없음 시 기본)이다.
3. DTD 주소는 `mcp__dart__dtd`(`command: "connect"`, `uri`), VM Service 주소는 `mcp__dart__vm_service`(`command: "connect"`, `appUri`)로 연결한다. VM Service 주소에는 인증 토큰이 있어 기록과 보고서에 쓰지 않는다.
4. `command: "listConnectedApps"` 로 앱을 확인한다. 둘 이상이면 이후 모든 호출에 `appUri` 를 넣는다.
5. 조작 전에 `mcp__dart__hot_restart` 를 한 번 부른다. 앱은 띄운 시점의 코드로 돌고 있어서 1~3단계의 수정이 아직 올라가지 않았을 수 있다. `pubspec.yaml`, 네이티브 코드(`ios/`, `android/`), 에셋, env 가 바뀌었으면 hot restart 로는 부족하다. 사용자가 띄운 앱이면 다시 실행해 달라고 요청하고(`launch-request.md` 2절), 러너가 띄운 앱이면 `launch.sh stop app` 뒤 다시 띄운다.

**Dart MCP 가 없을 때**: Dart MCP 는 저장소의 `.mcp.json` 이 띄우고, 러너는 실행기 세션의 MCP 를 물려받는다. 여러 저장소를 담은 루트에서 연 세션에는 없고, 실행 중에 생기지도 않는다. 이대로 진행하면 위젯 트리·런타임 오류·flutter_driver 가 필요한 행은 미확인으로 두고 신뢰도 평가에 "Dart MCP 없음"을 쓴다. 앱이 최종 코드로 돌게 하려면 사용자가 띄운 앱은 `flutter run` 터미널에서 `R` 을 눌러 달라고 요청한다(선택지 `눌렀다`, `옛 코드일 수 있는 채로 진행`(답 없음 시 기본). 뒤의 것이면 1~3단계가 바꾼 Dart 파일이 닿는 행을 "미확인(옛 코드 가능)"으로 둔다). 러너가 띄운 앱의 런타임 오류는 `launch.sh log app 2000` 의 `EXCEPTION CAUGHT BY` 블록에서 읽는다.

### 운영 연결 확인

서버에 쓰는 행 전에 앱이 어느 백엔드에 붙었는지 본다(`references/runtime-verify.md` 「운영 연결 확인」). 앱을 띄운 명령의 flavor 로 본다. 명령을 모르면 번들 ID·패키지 이름으로 본다: iOS `xcrun simctl spawn <UDID> launchctl list | grep UIKitApplication`, Android `adb -s <serial> shell dumpsys activity activities | grep -m1 mResumedActivity`.

## 3. 관찰

탭 도구가 없어도 항상 할 수 있다.

| 무엇 | iOS | Android |
|---|---|---|
| 스크린샷 | `xcrun simctl io <UDID> screenshot "<evidence>/rowNN-….png"` | `adb -s <serial> exec-out screencap -p > "<evidence>/rowNN-….png"` |
| 화면 이동(딥링크) | `xcrun simctl openurl <UDID> "<scheme>://<path>"` | `adb -s <serial> shell am start -W -a android.intent.action.VIEW -d "<url>" [<패키지>]`. 패키지를 붙이면 그 앱으로 열린다(설치되지 않았으면 `unable to resolve Intent`) |
| 화면 트리 | Orca `ax`, Flutter 위젯 트리 | 아래 uiautomator 덤프, Flutter 위젯 트리 |
| 오류·로그 | Flutter `get_runtime_errors`. 그 밖은 `xcrun simctl spawn <UDID> log show --last 2m --style compact --predicate 'process == "<실행 파일 이름>" AND messageType == error'` | Flutter `get_runtime_errors`. 그 밖은 `adb -s <serial> logcat -d -t 500 --pid=<pid>`(`<pid>` 는 `adb -s <serial> shell pidof <패키지>`. 비었으면 앱이 떠 있지 않다) |

- iOS 로그의 `<실행 파일 이름>` 은 번들 ID 가 아니라 `CFBundleExecutable` 이다(예: Safari 는 `MobileSafari`). 앱의 `Info.plist` 나 빌드 설정에서 읽는다. 조건 없이 2분을 읽으면 수천 줄이 나오므로 `messageType == error` 로 줄인다.
- uiautomator 덤프는 실패해도(`null root node returned`) 종료 코드가 0 이다. 그래서 앞 파일을 지우고, 출력에 `UI hierchary dumped to` 가 있을 때만 읽는다. 없으면 한 번 더 시도한다.
  ```bash
  adb -s <serial> shell 'rm -f /sdcard/impl-check-ui.xml; uiautomator dump /sdcard/impl-check-ui.xml' && adb -s <serial> exec-out cat /sdcard/impl-check-ui.xml
  ```
- 딥링크와 화면 전환 직후의 스크린샷은 전환 애니메이션 중일 수 있다. 기대한 화면이 아니면 한 번 더 찍는다. `openurl` 은 사용자가 쓰던 앱을 뒤로 보낸다. 데이터는 바뀌지 않는다.

- 스크린샷은 Read 로 **직접 열어 본다**. 스크린샷 Read 는 비싸서(호출마다 맥락을 다시 읽는다) 행의 끝 상태에서 1장만 찍고, 중간 확인은 화면 트리나 위젯 트리로 한다.
- 딥링크 지원 여부는 라우터 설정, `Info.plist` 의 URL scheme, `AndroidManifest.xml` 의 intent-filter 로 확인한다. 탭 도구가 없을 때 딥링크로 닿는 화면이 곧 검증할 수 있는 화면이다.
- Flutter 위젯 트리: `mcp__dart__widget_inspector`(`command: "get_widget_tree"`, `summaryOnly: true`). 런타임 오류: 조작 전에 `mcp__dart__get_runtime_errors`(`clearRuntimeErrors: true`)로 비우고 조작 뒤 다시 읽는다. 화면이 정상이어도 오류가 쌓였으면 발견 사항이다.
- Flutter 는 접근성 서비스가 요청할 때만 semantics 트리를 만든다. 그래서 uiautomator·`ax` 결과에 앱 위젯이 없을 수 있다. 그때는 스크린샷 좌표를 쓴다.
- 처음부터 다시 볼 때: Flutter 는 hot restart. 그 밖은 앱만 다시 띄운다(iOS `xcrun simctl terminate`·`launch <UDID> <번들 ID>`, Android `adb shell am force-stop <패키지>` 뒤 실행). 데이터를 지우는 `simctl erase`·`delete`·`uninstall`, `adb shell pm clear`, `adb uninstall`, `emulator -wipe-data` 는 쓰지 않는다. 사용자의 기기 데이터와 앱이 지워진다.

## 4. 조작

사용자가 고른 탭 도구로 조작한다. 고른 도구가 실패하면(권한 거부, 도구 오류) 1절 순서의 다음 도구로 바꾸고, 바꾼 사실과 원인을 기록한다.

**공통 규칙**

- 좌표로 탭했으면 화면 트리나 스크린샷으로 의도한 반응이 일어났는지 확인한다. 같은 요소를 3번 탭해도 반응이 없으면, Flutter 이고 드라이버 확장이 있으면 그 단계만 flutter_driver 로 보조한다. 아니면 그 행을 미확인으로 둔다.
- 한글 같은 비 ASCII 입력은 도구마다 다르다. adb `input text` 는 ASCII 만 보내고, Orca `type` 도 스트림 없는 Android 에서는 ASCII 만 보낸다. 입력 뒤 화면에서 실제로 들어갔는지 확인하고, 안 들어갔으면 flutter_driver `enter_text` 로 보조하거나 그 단계를 미확인으로 둔다.
- 보조로 바꾼 단계는 보고서에 "flutter_driver 로 보조"라고 적는다.

### Claude desktop iOS 시뮬레이터 도구

`mcp__Claude_Code_iOS_Simulator__control` 의 `action` 으로 조작한다. `device` 에는 고른 UDID 를 넣는다.

- 서브에이전트(러너)에서도 도구는 로드된다. `check-env.sh mobile --device <UDID>` 가 `READY=yes` 이면 `attach` 를 한 번 불러 사용자가 앱의 시뮬레이터 패널에서 진행을 보게 한다. `attach` 는 꺼진 기기를 켜므로, 기기가 꺼져 있으면 부르지 않는다(켜기는 2절의 규칙을 따른다).
- 기기마다 사용자의 접근 승인이 필요하다. 승인 요청에 답이 없었으면 desktop 앱은 한동안 다시 묻지 않고 `has not granted Claude access … Desktop did not ask them this time` 로 바로 실패한다. 이 오류는 거부와 같다. 질문 요청으로 한 번 묻는다: "Claude 앱의 시뮬레이터 패널에서 <기기> 접근을 허용해 주세요." 선택지는 `허용했다 — 다시 시도`, `다음 도구로`(답 없음 시 기본). 그래도 실패하면 1절 순서의 다음 도구로 바꾼다.
- `tap`(`x`, `y`), `swipe`(`x`,`y`,`x2`,`y2`), `text`, `button`, `press_key`, `open_url`, `screenshot`. 좌표는 **device point** 다(왼쪽 위 원점). simctl 스크린샷의 픽셀을 쓰면 화면 배율(대개 3)로 나눈다.
- 화면 가장자리 4pt 안에서 시작하는 스와이프는 OS 제스처(뒤로, 홈, 알림)가 된다. 스크롤은 가장자리에서 떨어진 곳에서 시작한다.

### adb (Android)

```bash
adb -s <serial> shell input tap <x> <y>                   # 픽셀. screencap 의 픽셀과 같은 좌표계
adb -s <serial> shell input swipe <x1> <y1> <x2> <y2> 300  # 스크롤
adb -s <serial> shell input text 'user@example.com'        # ASCII 만. 공백은 %s. 비 ASCII 는 NullPointerException(종료 코드 255)으로 실패한다
adb -s <serial> shell input keyevent KEYCODE_BACK          # 키보드가 떠 있으면 첫 BACK 은 키보드만 닫는다
```

- 입력 전에 덤프에서 입력란이 `focused="true"` 인지 보고, 입력 뒤 그 `text` 값을 확인한다. 화면 전환 직후에 입력하면 앞 글자가 빠질 수 있다.
- 에뮬레이터는 `boot=1` 뒤에도 몇 분 동안 부하가 높다. 그동안 입력이 빠지고, 덤프가 실패하고, 키 입력이 느리다. 러너가 막 켠 에뮬레이터에서는 조작마다 결과를 확인하고, 이상하면 한 번 다시 한다.

탭 좌표는 uiautomator 덤프의 `bounds="[x1,y1][x2,y2]"` 중심, 없으면 스크린샷 픽셀이다. `adb` 는 `check-env.sh mobile` 의 `adb=` 경로로 부른다.

### Orca emulator (Orca 터미널일 때)

아래에서 `ORCA` 는 `ORCA_CLI_COMMAND` 가 있으면 그 값, 없으면 `orca` 다.

```bash
ORCA emulator attach <기기 ID> --json            # 헬퍼를 띄우고 이 worktree 의 활성 기기로 만든다
ORCA emulator ax --device <기기 ID> --json       # 접근성 트리. 좌표는 0..1 정규화, 왼쪽 위 원점
ORCA emulator tap <x> <y> --device <기기 ID> --json
ORCA emulator type "user@example.com" --device <기기 ID> --json
ORCA emulator gesture '[{"type":"begin","x":0.5,"y":0.8},{"type":"move","x":0.5,"y":0.5},{"type":"end","x":0.5,"y":0.2}]' --device <기기 ID> --json
ORCA emulator button home --device <기기 ID> --json
```

- 좌표는 항상 0..1 정규화 값이다. `ax` 요소는 프레임 중심(`x + width / 2`, `y + height / 2`)을 탭한다.
- 한 번 탭은 `tap` 으로 한다. `gesture` 의 시작과 끝이 따로 전송되면 길게 누르기가 될 수 있다.
- `--worktree all` 은 목록 조회에만 쓴다. 조작에 쓰면 다른 worktree 의 기기를 건드린다. `exec` 는 값을 검증 없이 넘기므로 위 명령으로 안 될 때만 쓴다.

### flutter_driver (Flutter, 드라이버 확장이 있을 때)

1. `mcp__dart__flutter_driver_command` 를 `command: "get_health"` 로 불러 드라이버 확장을 확인한다. 실패하면 기존 진입점을 찾는다: `grep -rl "enableFlutterDriverExtension" lib test_driver integration_test 2>/dev/null`. 있으면 그 파일을 `-t` 로 지정해 다시 실행해 달라고 요청한다(`launch-request.md` 2절. 러너가 띄운 앱이면 러너가 다시 띄운다). 없으면 앱 코드나 `pubspec.yaml` 을 바꿔 확장을 넣지 않는다.
2. 선택자는 추측하지 않는다. `get_widget_tree` 에서 본 텍스트, key, tooltip, 타입만 쓴다.
   - 탭: `{"command": "tap", "finderType": "ByText", "text": "저장"}`
   - 대기: `{"command": "waitFor", "finderType": "ByValueKey", "keyValueString": "result", "keyValueType": "String"}`
   - 입력: 필드를 탭한 뒤 `{"command": "enter_text", "text": "입력값"}`. 비 ASCII 도 된다.
   - 스크롤: `scroll`·`scrollIntoView`. 인자는 도구 스키마를 보고 넣는다.
3. 중간 단계는 `waitFor` 결과로 확인하고, 행이 끝나면 스크린샷 1장과 런타임 오류를 본다.
4. 드라이버 진입점으로 다시 실행해 달라고 했다면 사용자의 앱이 아직 그 진입점으로 떠 있다. 보고서에 원래 명령으로 다시 실행하라고 적는다.

## 5. 기기를 쓸 수 없거나 조작할 수 없을 때

검증할 수 있는 만큼 검증하고, 못 한 행은 사용자가 몇 분 안에 직접 확인할 수 있게 넘긴다. 환경이 없어서 못 본 것을 변경의 결함으로 판정하지 않는다.

| 상황 | 할 일 | 못 본 행의 결과 |
|---|---|---|
| 탭 도구가 없다(관찰만) | 첫 화면, 딥링크로 닿는 화면, 스크린샷, 화면·위젯 트리, 로그와 런타임 오류로 볼 수 있는 행을 검증한다 | ⚠️ 미확인(탭 도구 없음) |
| 기기를 켤 수 없다(`ios=no-xcode`·`android=no-adb`, 부팅 실패, 원격·샌드박스 호스트) | 화면 없는 행(API, CLI, 빌드 산출물)만 검증한다 | ⚠️ 미확인(기기 없음: <원인>) |
| 사용자가 `화면 검증 없이 진행` 을 골랐다 | 같다 | ⚠️ 미확인(사용자 선택) |
| 앱 빌드·실행이 실패한다 | 오류를 그대로 인용한다. 원인이 이번 diff 이면 FAIL 행이다. 서명, SDK·런타임 버전, 의존성 설치처럼 환경이면 환경 원인으로 본다 | ⚠️ 미확인(빌드 실패: <원인>) |

- 하지 않는 것: Xcode·Android SDK·시스템 이미지 설치, AVD 만들기, 기기 초기화, 드라이버 확장을 넣으려고 앱 코드 바꾸기. 모두 사용자의 환경을 바꾸고 검증 중에 끝나지 않는다.
- 판정은 `references/runtime-verify.md` 6절을 따른다. 실패가 없고 요구사항이 직접 요구한 행이 미확인으로 남으면 BLOCKED 이고, 원인을 붙인다(예: `BLOCKED (확인 4, 미확인 3: 탭 도구 없음 3)`). FAIL 로 판정하지 않는다.
- **수동 확인 체크리스트**: 미확인 화면 행마다 사용자가 기기에서 그대로 따라 할 절차를 쓴다. 최종 보고에 싣는다(`references/report.md`). 코드에서 읽은 실제 문구, 경로, 딥링크를 쓴다. "화면을 확인한다" 같은 말은 쓰지 않는다.

  ```
  | # | 시작 (딥링크 또는 화면 경로) | 조작 | 기대 결과 | 함께 볼 것 |
  |---|---|---|---|---|
  | 3 | myapp://orders/123 | "취소" → 확인창 "예" | 상태 칩이 "취소됨", 목록으로 돌아감 | 오류 토스트, flutter run 터미널의 EXCEPTION |
  ```
- 다음 검사에서 자동으로 볼 수 있게 하는 방법을 최종 보고의 남은 항목에 한 줄 제안한다. 예: 드라이버 확장 진입점(`test_driver/app.dart`) 추가, Android AVD 준비, 딥링크 추가. 제안만 하고 만들지 않는다.

## 6. 정리

1. Orca emulator 를 썼으면 `ORCA emulator kill --device <기기 ID> --json` 으로 헬퍼를 멈춘다. 남으면 Orca 를 끌 때까지 기기를 붙잡는다. `orca emulator shutdown` 은 기기 전원까지 끄므로 쓰지 않는다.
2. Dart MCP 를 썼으면 `mcp__dart__dtd` 를 `command: "disconnect"` 로 부른다.
3. Android 화면 트리를 뽑았으면 `adb -s <serial> shell rm -f /sdcard/impl-check-ui.xml`.
4. 사용자가 띄운 기기와 앱은 끄지 않는다. 러너가 띄운 앱과 켠 기기는 `references/stage4.md` 「4단계」 9 에서 끈다.
