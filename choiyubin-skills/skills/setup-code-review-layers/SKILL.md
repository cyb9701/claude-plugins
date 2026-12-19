---
name: setup-code-review-layers
description: 코드 리뷰 계층 플레이북(code-review-layer-playbook)의 계층 1–5를 지금 프로젝트에 처음부터 끝까지 설정한다. 계층은 PR 전 검증(scripts/check.sh, Claude Code hook, verify skill, push 전 리뷰, REVIEW.md, commit gate), 필수 CI와 PR 템플릿, PR마다 AI 리뷰, 보안 리뷰, 위험 등급과 사람 승인(merge gate, merge-pr.sh)이다. 언어와 프레임워크와 관계없이 쓴다. 일부만 설정된 저장소는 남은 단계부터 이어서 설정하고, 설정 상태만 점검할 수도 있다. 사용자가 /setup-code-review-layers 로 직접 호출할 때만 실행한다.
argument-hint: "[범위나 요청 — 예: 계층 1까지, 이어서 설정, 점검만]"
disable-model-invocation: true
---

# 코드 리뷰 계층 설정

이 스킬은 플레이북 `playbook/code-review-layer-playbook.md`가 정한 코드 리뷰 계층 5개를 지금 프로젝트에 설정한다. 플레이북은 사람이 읽고 따라 하는 절차서다. 이 스킬은 그 절차를 Claude가 실행하는 순서로 옮긴다. 정한 값과 그 이유는 모두 플레이북에 있다. 이 파일은 순서, 역할, 멈추는 곳만 정한다.

이 계층은 Trunk-Based Development(TBD) 프로젝트를 위한 것이다. trunk는 default branch 하나다. 작업 브랜치는 trunk에서 자르고 PR로 trunk에 넣는다. release 브랜치는 trunk에서 cherry-pick한 커밋만 받는다(`playbook/trunk-based-rules.md`). 장치가 default branch 하나를 기준으로 동작한다. deny 규칙, `REVIEW.md`, merge gate가 그렇다. 그래서 `develop` 같은 통합 브랜치를 오래 두는 방식(Git Flow)은 플레이북이 다루지 않는다. 플레이북 머리말의 "브랜치 방식" 행이 기준이다.

아래에서 `<skill>`은 이 스킬의 폴더(`${CLAUDE_SKILL_DIR}`)다.

대화가 요약된 뒤에는 이 파일(`${CLAUDE_SKILL_DIR}/SKILL.md`)을 Read로 끝까지 다시 읽고 이어 간다. 길어서 한 번에 다 나오지 않으면 나눠 읽는다. 요약 뒤에는 이 파일의 앞부분만 남는다. 이 스킬은 사용자만 부를 수 있어서 Claude가 다시 부르지 못한다.

## 플레이북이 기준이다

```text
<skill>/
├── SKILL.md
├── scripts/      section.sh, preflight.sh, install.sh, merge-settings.sh,
│                 put-token.sh, wait-for.sh, check-layer1.sh
└── playbook/     플레이북의 원본이다. 설정을 실행하는 동안에는 고치지 않는다.
    ├── code-review-layer-playbook.md    절차서. 2,700줄이 넘는다.
    ├── playbook-test-records.md         테스트의 표와 실행 기록
    ├── trunk-based-rules.md             TBD 전환 규칙의 템플릿. 설정 단계에서는 출시 방법을 정할 때만 쓴다(준비 3번).
    ├── templates/                       프로젝트의 같은 경로로 복사하는 파일
    │   ├── skills/                      .claude/skills/<이름>/SKILL.md 로 복사하는 파일
    │   └── reference/                   예시다. 복사하지 않는다.
    └── assets/review-flow.svg           변경 하나가 지나는 순서의 그림
        assets/trunk-release-flow.svg    trunk-based-rules.md의 출시 흐름 그림
```

- **절 단위로 읽는다.** `bash <skill>/scripts/section.sh <절>`이 그 절만 출력한다. 예: `section.sh 6.4`, `section.sh 1.1`, `section.sh "부록 B"`. 제목의 목록은 `--toc`, 테스트 기록은 `--records <절>`이다. 플레이북 전체를 한 번에 읽지 않는다. 길어서 컨텍스트를 크게 쓴다.
- **단계를 실행하기 전에 그 단계의 절을 읽는다.** 명령, 파일 이름, 숫자는 플레이북에서 가져온다. 기억이나 이 파일의 요약으로 대신하지 않는다. 플레이북의 값은 테스트로 확인한 것이고, 여러 절에 "예외"가 있다. 요약은 그 예외를 빠뜨린다. 설정 절차만 있는 절(3.2, 4.2, 5.4)의 예외는 그 계층의 다른 절(3.1, 4.1, 5.1–5.3)에 있다.
- **이 파일과 플레이북이 다르면 플레이북을 따른다.** 다만 아래 "역할", "기본값", "commit과 push"는 사용자가 이 스킬을 만들면서 따로 정했다. 사용자가 끼어드는 곳을 최소로 줄이기 위해서다. 이 셋은 이 파일을 따른다.
- **플레이북에 없는 값을 지어내지 않는다.** 플레이북이 다루지 않는 경우는 사용자에게 묻는다. 플레이북이 "추정", "실행하지 않았습니다", "확인하지 못한 것"이라고 쓴 내용은 사용자에게도 그렇게 전한다.
- 결정의 이유를 답할 때는 `section.sh "결정 기록"`에서 ID(예: D1-24)와 절을 찾는다.
- 플레이북을 바꿀 때는 `playbook/`의 파일을 직접 고친다. 따로 관리하는 원본은 없다. 이 스킬은 절 번호와 제목으로 플레이북을 가리킨다. 줄 번호가 바뀌어도 고칠 곳이 없다. 절 번호나 제목을 바꾸면 이 파일과 `scripts/`에서 그 절을 가리키는 곳도 함께 고친다.

## 역할

플레이북은 사용자가 요청문을 다른 Claude 세션에 붙여 넣는다고 가정한다. 이 스킬에서는 Claude가 그 요청문의 일을 직접 한다. 요청문의 "첨부한 플레이북"과 `templates/`는 `<skill>/playbook/`에 있다. 플레이북이 "나"에게 맡긴 단계도 Claude가 실행할 수 있으면 Claude가 실행한다.

사용자가 끼어드는 곳은 아래 세 곳이 전부다. 이 셋은 플레이북의 결정이라 줄이지 않는다. 나머지는 Claude가 하고, 사용자를 부르지 않는다.

| 사용자가 하는 일 | 언제 | 플레이북의 근거 |
|---|---|---|
| ① 승인 한 번 | 1–16번을 모두 설치한 뒤 | 설정 파일은 리뷰 계층 없이 들어간다. 사람이 읽는 것이 유일한 검토다(요청문의 "commit 하지 마"). `REVIEW.md`의 문장(D1-20), 민감한 경로(5.4의 3번), workflow를 넣는 PR의 diff(2.1의 2번)는 사람이 정한다. |
| ② 터미널에서 명령 한 줄 | 설정 PR의 CI가 통과한 뒤 | 설정 PR의 merge는 사람이 한다(D5-1, D6-1). App 설치, 토큰, secret도 사람이 한다. Claude는 토큰을 다루지 않는다(3.2). |
| ③ PR을 읽고 `scripts/merge-pr.sh <번호>` | 마지막 | 이 실행이 승인이다(D5-1). PR 본문은 사람이 읽는다(2.4의 6번). |

- 사용자를 부를 때는 할 일을 명령 그대로 쓴다. 끝났는지는 사용자에게 묻지 않고 `scripts/wait-for.sh`로 확인한다.
- 오래 걸리는 스크립트는 Bash 도구의 제한 시간 안에 끝나게 실행한다. 기본 제한은 2분이다. 제한에 걸리면 스크립트가 중간에 끝난다.
  - `wait-for.sh`는 최대 540초를 기다린다. Bash 도구의 `timeout`을 `600000`으로 준다.
  - `check-layer1.sh`는 세션 세 개를 열어서 몇 분 걸린다. 10분을 넘을 수 있다. Bash 도구의 `run_in_background`로 실행하고, 끝났다는 알림이 온 뒤에 출력을 읽는다.
  - 스크립트의 출력을 `| tail`이나 `| head`로 넘기지 않는다. 종료 코드가 파이프의 마지막 명령의 것으로 바뀐다. 실제 실행에서 `check-layer1.sh`의 exit 1이 `| tail -40` 때문에 0으로 보였다. `check-layer1.sh`는 세션을 시작한 뒤에는 마지막 줄에 `결과: PASS <n>, FAIL <n>, SKIP <n>, 정리 <성공|실패>`를 쓴다. 판정은 이 줄로 한다. 이 줄이 없으면 시작 전 검사에서 멈췄거나 중단된 것이다. 앞 줄에서 이유를 읽는다.
- 스크립트의 종료 코드는 각 파일의 맨 위 주석에 있다. `wait-for.sh`가 exit 124로 끝나면 다시 실행한다. `wait-for.sh merge`가 exit 3으로 끝나면 PR이 merge되지 않고 닫혔다. 사용자에게 알리고 멈춘다. `install.sh`가 exit 3으로 끝나면 템플릿과 "다름"인 파일이 있다. 덮어쓰지 않는다. 아래 "이미 설정된 저장소"를 따른다.
- `.env` 같은 비밀 파일은 Bash로도 다루지 않는다. `cp`, `cat`, `wc`, `stat`, `ls`도 쓰지 않는다. 사용자 설정의 deny 규칙이 막는 파일이다. 규칙을 비켜 가는 선택지(예: "Claude가 복사")를 질문에 넣지 않는다. 비밀 파일이 필요하면 사용자가 옮기고, 결과는 `verify`의 실행으로 확인한다.
- 사용자에게 묻지 않고 기본값으로 정하는 것이 있다. 아래 "기본값"의 표를 따른다. 정한 값은 ① 승인 묶음에 적는다. 사용자는 그 자리에서 바꿀 수 있다.
- 조건에 따라 생기는 질문은 그 조건이 보일 때만 한다. 예: 출시 방법이 정해지지 않았다(준비 3번), `jq`가 없다, 작업 트리에 commit하지 않은 변경이 있다, 플레이북이 다루지 않는 프로젝트다, 고치지 않을 리뷰 지적이 있다(6.1의 12번). `.claude/`에 쓸 때 뜨는 권한 확인 창도 사용자가 허용한다.

### 기본값

| 정할 것 | 기본값 | 근거 |
|---|---|---|
| 범위 | 계층 1–5 전부. 인자로 범위를 받았으면 그 범위 | 6.4의 표준 |
| 확인용 변경의 내용 | Claude가 저장소를 읽고 고른다. 확인이 끝나면 버린다. | 6.4의 확인 방법은 변경의 종류만 정한다. |
| 1.6의 "처음 설정" 절 | 넣지 않는다 | 플레이북이 선택이라고 쓴다. |
| 러너 | `ubuntu-slim`. 2.1의 조건에 맞을 때만 `ubuntu-latest` | 2.1의 "러너를 고르는 기준" |
| `risk` job prompt의 등급 예시 | Claude가 이 프로젝트에 맞는 예시를 제안한다. 승인 묶음에서 승인받은 것만 바꾼다. | 5.1의 "등급의 뜻" |
| 확인용 PR | 문서만 바꾼 PR 하나로 12, 13, 14, 16번을 모두 확인한다. 내용은 README에 `git config core.hooksPath .githooks`와 `scripts/merge-pr.sh`를 알리는 몇 줄이다. 이 PR은 merge한다. | 5.4의 5번이 문서만 바꾼 PR을 쓴다. 12–14번의 확인 방법은 "작은 PR"이면 된다. clone마다 hooksPath를 다시 설정해야 한다(1.6). |
| 계층 1의 확인 | 새 대화형 세션 대신 `claude -p` 세션(Sonnet, auto mode)으로 한다. | 플레이북의 테스트가 같은 조건으로 실행했다(테스트 기록). push 전 리뷰의 표준 모델은 Sonnet이다(D1-21). |

이 표, 승인을 한 번으로 묶은 것, 토큰과 merge를 명령 한 줄로 묶은 것은 이 스킬의 결정이다. 플레이북에는 없다. 6.4의 의존 관계(2번이 4번과 10번보다 먼저, 6번이 7번보다 먼저, 13번의 App과 secret을 14번이 함께 씀)는 그대로 지킨다.

## commit과 push

- **승인이 commit보다 먼저다.** 승인을 받은 뒤에 Claude가 commit한다.
- 설정 파일만 골라서 stage한다(`git add <경로>`). 사용자가 작업하던 변경을 함께 commit하지 않는다.
- 설정 파일을 commit 하나에 모두 넣는다. 그다음 `scripts/check-contract-test.sh`를 다시 실행해서 `SKIP 0`을 확인한다(1.1의 "내가 확인할 것" 6번). 계약 검사는 작업 트리가 깨끗할 때만 `--since`를 검사한다. 설정 파일이 남아 있으면 `SKIP 1`이 나온다.
- commit 메시지 끝에 `Skipped-Verification: <이유>`를 쓴다. 9번에서 commit gate가 켜졌으므로, 이 줄이 없으면 observe 모드의 gate 로그에 "막혔을 commit"으로 남는다. 사용자가 enforce로 바꿀지 정할 때 그 로그를 읽는다. `Verification:` 줄은 쓰지 않는다. `git commit --no-verify`를 쓰지 않는다(`templates/CLAUDE.md`의 "commit" 절). `git log -1`에 `Verification: none`이 붙었는지 확인한다(1.6의 설정 절차 5번).
- 설정 파일은 브랜치 `chore/code-review-layers`에 commit하고 설정 PR 하나로 넣는다(D6-1). default branch에 직접 commit하지 않는다. 이 계층은 모든 변경이 PR을 거치는 TBD를 위한 것이다(머리말).
- 설정 PR에서는 `risk`, `security-review`, Merge Gate의 `label` check가 실패한다. 앞의 둘은 리뷰 workflow가, `label`은 `scripts/merge-gate.sh`가 default branch에 아직 없기 때문이다(5.3의 "PR에서 AI 리뷰가 실행되지 않는 경우"). CI 4개는 이 PR에서 실행된다. 사람은 ①에서 diff를 읽었으므로 `--reviewed-by-me`로 merge한다.
- 브랜치는 준비의 5번에서 지금 checkout에 `git switch --no-track -c chore/code-review-layers origin/<default branch>`로 만든다. 새 worktree를 만들지 않는다. 새 worktree에는 gitignore된 파일(`.env` 등)이 없어서 `verify`가 앱을 띄우지 못한다. 실제 실행에서 이 파일 때문에 사용자에게 네 번 요청했다. `--no-track`을 쓰는 이유: 없으면 `origin/<default branch>`가 upstream이 되어 `git pull`이 default branch를 가져온다.
- 설정 PR의 push에는 프로젝트 `CLAUDE.md`의 "push 전 절차"를 실행하지 않는다. 이 PR의 검토는 ①의 사람 검토이고, commit에 `Skipped-Verification`을 남겼다. `/simplify` 같은 명령이 승인받은 파일을 바꾸지 않게 하기 위해서다. 확인용 PR은 그 절차를 따른다.
- 템플릿을 새 판으로 바꾸는 PR(아래 "이미 설정된 저장소")의 push에도 "push 전 절차"를 실행하지 않는다. 이유는 설정 PR과 같다. 사용자가 파일마다 diff를 승인했다. `/simplify`가 승인받은 파일을 바꾸면 preflight가 그 파일을 템플릿과 "다름"으로 본다. commit 메시지 끝에 `Skipped-Verification: <이유>`를 쓴다. 이 규칙은 템플릿의 파일만 넣은 PR에 적용한다. 템플릿이 아닌 파일(앱 코드, 테스트)을 바꿔야 하면 다른 PR로 나누고, 그 PR은 "push 전 절차"를 따른다.
- Claude는 작업 브랜치만 push한다(`git push -u origin chore/code-review-layers`, 확인용 브랜치). default branch로는 push하지 않는다. 규칙이 놓치는 형태(대상 없는 `git push`)로도 하지 않는다(D5-12).
- 확인에서 설정을 고쳐야 하면 새 브랜치에서 PR로 넣는다. 리뷰 workflow를 고치는 PR은 AI 리뷰를 받지 못한다. 사용자가 diff를 읽고 `--reviewed-by-me`로 merge한다(5.3).
- 설정 파일이 아닌 파일(앱 코드, 테스트)은 사용자가 그 diff를 읽고 승인한 뒤에만 commit한다. ① 승인은 설정 파일에 대한 승인이다. 도구가 자동으로 보낸 답은 승인이 아니다. 예: 결정을 기록하는 도구가 보낸 "continue". 자세한 것은 아래 "PR 확인"에 있다.

## 순서

플레이북 6.4가 설정 순서다. 아래의 번호(1–16, 선택)는 6.4의 번호다. 설치는 번호 순서대로 한다. 뒤 단계가 앞 단계의 결과를 쓰기 때문이다(6.4의 "순서의 이유").

| 단계 | 6.4의 번호 | 하는 쪽 |
|---|---|---|
| 준비 | | Claude |
| 설치 | 1–16의 설치 | Claude |
| ① 승인과 설정 PR | | 사용자가 승인, Claude가 commit하고 PR을 연다 |
| ② 터미널 명령 한 줄 | 13의 1–3, 설정 PR의 merge | 사용자 |
| 계층 1 확인 | 4, 6, 7, 8, 9의 확인 | Claude (`claude -p`) |
| PR 확인 | 12, 13, 14, 16의 확인 | Claude |
| ③ merge | 16의 6번 | 사용자 |

### 준비

인자가 "계층 1 확인"이면 준비와 설치를 건너뛰고 아래 "계층 1 확인"의 표를 이 세션에서 직접 실행한다. 다른 세션이 이 세션을 열라고 요청했거나, 사용자가 확인을 나중으로 미룬 경우다. 설정이 default branch에 들어간 뒤에 실행한다.

1. 프로젝트의 저장소 안에서 `bash <skill>/scripts/preflight.sh`를 실행한다. 프로젝트의 조건과 6.4의 단계별 상태가 나온다. 아무것도 바꾸지 않는다. `origin/HEAD: 없음`이면 설치 1번(`git remote set-head origin -a`)을 여기서 먼저 실행한다. 아래에서 default branch의 이름을 쓴다.
2. `section.sh 6.4`를 읽는다. 이 플레이북으로 처음 작업하는 세션이면 `section.sh "코드 리뷰 계층 설정 플레이북"`(전제, 범위)과 `section.sh 6.1`(변경 하나가 지나는 순서)도 읽는다.
3. 조건을 플레이북의 전제(Claude 개인 구독, GitHub, 로컬 개발, 혼자 개발)와 브랜치 방식(TBD)과 비교한다. 다른 점은 아래 "조건별로 읽을 곳"을 따른다. 아래 조건은 진행하기 전에 사용자와 정한다.
   - Git Flow로 보인다: preflight가 `develop` 같은 통합 브랜치를 알렸다. 예: default branch가 `develop`이다, 원격에 `develop` 브랜치가 있다. 사용자에게 알리고 "그대로 진행", "멈춤"을 묻는다. 알릴 내용은 세 가지다. 첫째, 플레이북은 TBD를 다룬다(머리말의 "브랜치 방식"). 둘째, 그대로 진행하면 deny 규칙, `CLAUDE.md`의 `origin/<default branch>`, `origin/HEAD`가 지금 default branch를 기준으로 들어간다. 나중에 TBD로 옮기면 이 값들을 다시 맞춰야 한다. 셋째, 옮기는 절차는 `playbook/trunk-based-rules.md`의 "Git Flow에서 옮길 때" 절에 있다. "멈춤"을 고르면 설치를 시작하지 않는다.
   - git 저장소가 아니다: 저장소를 만들지 묻는다.
   - `origin`이 없거나 GitHub가 아니다: 계층 2–5의 workflow는 GitHub Actions다. 범위에 계층 2–5가 있으면 설정할 수 없는 계층을 알리고 "계층 1만 설정"과 "멈춤"을 묻는다. 범위가 계층 1 안이면 묻지 않는다. 계층 1만 설정할 때는 아래가 다르다.
     - `gh` 명령을 실행하지 않는다. 준비 5번에서는 PR이 없다고 본다.
     - ①은 2번의 push까지 한다. `origin`이 없으면 commit까지 한다. ②의 명령 대신 "설정 브랜치를 그 서비스의 PR(merge request)로 default branch에 넣으세요"라고 알린다. 그런 기능이 없는 원격이면 pre-push hook이 default branch로의 push를 막는다고 알린다. 넣는 방법은 사용자가 정한다.
     - `wait-for.sh`로 기다리지 않는다. "계층 1 확인"은 설정이 default branch에 들어간 뒤의 일로 보고한다.
   - 원격에 commit이 하나도 없다(preflight의 "빈 저장소입니다"): 작업 브랜치를 만들 기준이 없다. 사용자가 첫 commit을 default branch에 push하게 한다(`git push -u origin <브랜치>`). 이 push는 PR로 할 수 없다. 끝나면 준비 1번부터 다시 한다.
   - `.gitignore`가 설정 파일을 제외한다: 설정 PR에 hook과 skill이 들어가지 않는다. `.gitignore`를 고칠지 묻는다.
   - `jq`가 없다: hook 스크립트가 `jq`를 쓴다(1.2의 설정 절차 1번). 설치를 요청한다.
   - default branch로의 push를 막는 방법(D5-13): preflight의 `ruleset:` 줄과 `pull_request 규칙` 줄로 정한다. `section.sh 5.6`의 "default branch로의 push를 막는 방법"을 읽는다.
     - `.githooks/pre-push`가 이미 있다: 묻지 않는다. 앞에서 hook으로 정한 저장소다.
     - `pull_request 규칙: 있음`: 묻지 않는다. GitHub가 이미 막는다.
     - `ruleset: 쓸 수 없음`, 어느 줄이든 `확인하지 못함`, 또는 `ruleset:` 줄이 없음(GitHub가 아니거나 gh가 읽지 못함): 묻지 않는다. 9번에서 pre-push hook을 넣는다고 알린다.
     - `pull_request 규칙: 없음`: AskUserQuestion으로 "ruleset (블로그 방식, 권장)"과 "pre-push hook" 가운데 고르게 한다. 질문에 두 가지를 쓴다. ruleset은 저장소 설정을 바꾸고 관리자 권한이 필요하다. hook은 `--no-verify`와 hooksPath가 없는 clone에서는 막지 못한다.
     - ruleset을 고르면 바로 `gh api -X POST "repos/<소유자>/<저장소>/rulesets" --input <skill>/playbook/templates/reference/ruleset-protect-default.json`을 실행한다. 고른 것이 실행 승인이다. 실패하면(관리자 권한이 없을 때 등) 사용자에게 오류를 알리고 hook으로 바꾼다. 최소 ruleset에는 required check가 없어서 설정 PR의 merge를 막지 않는다(5.6).
   - 출시 방법(`playbook/trunk-based-rules.md`의 3절): 범위에 계층 5가 있을 때만 정한다. 프로젝트의 `CLAUDE.md`에 `출시 방법:` 줄이 있거나 프로젝트 문서가 출시 방법을 이미 정했으면 묻지 않고 그 값을 쓴다. 없으면 3절을 읽고 AskUserQuestion으로 묻는다. 위 D5-13의 질문이 있으면 함께 묻는다. 추천을 붙이지 않는다. 사용자가 프로젝트마다 정하기로 했다. 이 프로젝트에서 확인한 사실(배포 설정, 스토어 앱인지, 이미 있는 `release/*` 브랜치)을 질문에 쓴다. 선택지는 넷이다.
     - "Release from trunk": trunk에서 바로 출시한다. 출시 브랜치와 cherry-pick을 쓰지 않는다.
     - "Branch for release (`release/x.y`)": 출시 브랜치를 자르고 hotfix도 같은 브랜치에 넣는다.
     - "Branch for release (`release/x.y.z`)": 출시 브랜치를 자르고 hotfix는 출시 태그에서 새로 자른다.
     - "아직 정하지 않음": 아무것도 넣지 않는다. 마지막 보고에 남은 결정으로 쓴다.
   - 작업 트리에 commit하지 않은 변경이 있다: 그 변경이 작업 브랜치로 함께 옮겨져 설정 commit에 섞일 수 있다. 상태를 알리고 사용자와 정한다. 지금 브랜치가 `chore/code-review-layers`이고 변경이 이 스킬이 넣는 파일뿐이면 앞선 설치가 남긴 것이다. 묻지 않고 이어 간다. 지금 브랜치가 default branch가 아니거나 linked worktree인 것은 문제가 아니다. 작업 브랜치는 `origin/<default branch>`에서 만든다.
4. 범위는 "기본값"의 표대로 정한다. 묻지 않는다. 사용자가 계층의 중간 번호에서 멈추라고 했으면(예: "check.sh까지만") 그 번호의 설치가 끝난 뒤에 commit하지 않고 멈춘다. 그 번호의 절에 있는 "내가 확인할 것"을 보고한다.
5. 작업 브랜치로 바꾼다. 먼저 `gh pr list --head chore/code-review-layers --state all --json number,state`로 설정 PR을 찾는다. 앞서 만든 설정 파일은 이 브랜치에만 있을 수 있다. 그래서 상태를 보기 전에 바꾼다.
   - PR이 없다: `git fetch origin`을 실행한다. 로컬에 `chore/code-review-layers`가 있으면 `git switch chore/code-review-layers`, 없으면 `git switch --no-track -c chore/code-review-layers origin/<default branch>`를 실행한다(위 "commit과 push").
   - `OPEN`: `git switch chore/code-review-layers`를 실행한다. ①은 끝났다. CI가 통과했으면 ②부터, 아니면 ①의 4번부터 이어 간다.
   - `MERGED`: 설정 PR은 끝났다. ②의 1–2번으로 로컬을 맞춘다. 남은 설치가 있으면 새 브랜치(`chore/code-review-layers-2`)를 같은 방법으로 만든다. 남은 설치가 없으면 "계층 1 확인"으로 간다. preflight는 확인이 끝났는지를 모두 알려 주지 못한다. `<git common dir>/claude-layer1-check/`에 앞선 기록이 있으면 먼저 읽는다. 통과했으면 "PR 확인"으로 간다.
   - `CLOSED`: 사용자에게 알리고 다시 열지, 새 브랜치로 시작할지 묻는다.
6. preflight를 다시 실행한다. 그 상태에서 끝나지 않은 첫 번호를 찾는다. 그 번호부터 시작한다. 이미 있는 파일은 다시 만들지 않는다.
7. 사용자에게 짧게 알린다. 지금 상태, 사용자가 끼어들 세 곳, 6.4의 순서대로 실제 프로젝트에 처음부터 설정한 기록이 하나뿐이라는 사실이다(6.7). 이 알림은 질문이 아니다. 답을 기다리지 않고 설치를 시작한다.
8. 작업 목록 도구가 있으면 남은 번호와 사용자가 할 세 가지를 넣는다.

### 설치 (1–16)

사용자를 부르지 않고 번호 순서대로 실행한다. 사용자가 읽어야 할 것은 모아 두었다가 ① 승인 묶음에 넣는다.

**1번.** `git remote set-head origin -a`를 실행한다. `git rev-parse --verify origin/HEAD`가 오류 없이 끝나는지 확인한다.

**2번 (1.1).** `section.sh 1.1`을 끝까지 읽는다. 계약 C1–C14, 요청문, "내가 확인할 것", 예외가 있다. 요청문의 1–7번을 직접 실행한다.

- 패키지, 검사 명령, 의존 관계, 공유 파일을 설정 파일에서 확인한다. 추측하지 않는다. 확인한 것을 표로 만든다. 없는 검사는 "없음"으로 쓴다. 설정 파일에 명령이 없어서 직접 정한 값은 표에 표시한다. 사용자가 그 값을 확인해야 한다(1.1의 "확인한 것").
- `scripts/check.sh`를 계약대로 쓴다. 새 도구를 설치하지 않는다. `templates/reference/check.single-package.sh`와 `check.monorepo-example.sh`는 참고만 한다. 패키지가 하나인 프로젝트는 1.1의 예외를 따른다.
- `bash <skill>/scripts/install.sh contract-test`로 계약 검사를 넣고 `scripts/check-contract-test.sh`를 실행한다. 출력을 보관한다.
- 요청문의 5번과 6번(일부러 깨뜨리는 검사)을 실행하고, 깨뜨린 내용을 되돌린다. 계약 검사를 실행하기 전에 깨뜨린 내용이 실제로 도구를 실패시키는지 그 도구로 먼저 확인한다. 실제 프로젝트(2026-12-10)에서는 이미 쓰는 라이브러리의 import를 하나 더 넣었다. lint 경고가 나오지 않아서 "실패" 검사가 통과했고, 한 번을 더 썼다.
- `failing format-check <파일>`은 C7 단계에서 그 파일을 `check.sh format`으로 고친다. 다시 실행하려면 그 파일의 format을 다시 깨뜨린다.
- `CLAUDE.md`의 "명령" 절을 쓴다. `templates/CLAUDE.md`를 참고한다.
- 계약 검사는 C3, C4, C11, C12, C13을 확인하지 못한다(1.1의 "계약 검사가 확인하는 것"). 요구사항마다 스크립트의 어느 부분이 지키는지 적어 둔다.

**3번.** `bash <skill>/scripts/merge-settings.sh`를 실행한다. 템플릿의 hook과 deny 규칙을 프로젝트의 `.claude/settings.json`에 합친다. 이미 있는 항목과 다른 키는 그대로 둔다. default branch가 `main`이 아니면 push 규칙의 이름을 바꿔서 넣는다(D5-12). 출력이 `hook: 5/5`, `deny: 12/12`인지 확인한다. 스크립트가 기존 파일을 읽지 못하면 손으로 합친다.

**4번 (1.2).** `section.sh 1.2`의 "설정 절차"와 "예외"를 읽는다. `install.sh hooks`를 실행한다. 예외 가운데 이 프로젝트에 해당하는 것을 적용한다. 예: 테스트 전체가 1분을 넘는 프로젝트, 검사가 파일을 만드는 프로젝트, 도구가 셸 설정으로만 PATH에 들어오는 프로젝트.

**5번.** `templates/CLAUDE.md`의 "commit", "push 전 절차", "PR 작성", "리뷰 규칙" 절을 프로젝트의 `CLAUDE.md`에 넣는다. 그다음 `install.sh procedures`로 `before-push`, `pr-work`, `review-rules` skill을 넣는다. "push 전 절차"와 "PR 작성" 절은 앞의 두 skill을 부르는 조건과 금지 규칙만 담고, 절차는 skill에 있다(D1-28). `review-rules`는 사용자만 부르므로 `CLAUDE.md`에 쓰지 않는다(D1-29).

- 절과 skill의 문장을 바꾸지 않는다. 테스트에서 Claude가 건너뛴 곳을 고쳐 온 문장이다(6.7의 "테스트에서 드러난 것").
- 프로젝트의 `CLAUDE.md`에 이미 있는 내용은 지우지 않는다. 기존 지침이 새 절과 충돌하면 승인 묶음에 적는다.
- default branch가 `main`이 아니면 "명령" 절의 예시 `origin/main`을 그 이름으로 바꾼다.
- 계층의 일부만 켜면 이 절들과 skill이 아직 없는 파일을 가리킨다. 예: `.github/pull_request_template.md`, `scripts/merge-pr.sh`. 문장을 바꾸거나 절을 더해서 메우지 않는다. 마지막 보고에 쓴다.

- 준비 3번에서 출시 방법을 정했으면 `trunk-based-rules.md` 3절의 "출시" 절을 프로젝트의 `CLAUDE.md`에 넣는다. Branch for release이면 13절 2번의 "cherry-pick PR" 절도 넣는다. `<default branch>`와 `<x.y>`를 이 프로젝트의 값으로 바꾼다.

**6번 (1.3).** `section.sh 1.3`을 읽는다. 요청문대로 `.claude/skills/verify/SKILL.md`를 쓴다.

- "skill에 넣을 것"의 여섯 항목과 조건 세 가지를 지킨다. `templates/reference/verify-skill/SKILL.vite-react.md`는 예제다. 복사하지 않는다.
- 쓴 절차를 세 번 실행한다. 매번의 결과와 걸린 시간을 기록한다.
- "내가 확인할 것" 1–5번을 먼저 스스로 확인한다. 5번은 일부러 틀린 변경을 만들어서 FAIL이 나오는지 보고, 되돌린다.
- 실행해서 볼 앱이 없는 프로젝트(예: 라이브러리)는 플레이북이 다루지 않는다. 무엇을 실행해서 확인할지 사용자에게 묻는다.
- preflight가 이름이 `verify`가 아닌 검증 skill(예: `.claude/skills/verify-<프로젝트>`)이나 `run-<name>` 레시피를 알렸으면, `verify`가 그 skill의 스크립트를 부르게 쓴다. 절차를 복사하지 않는다. commit 직전 지시와 1.6의 기록 hook은 `verify`라는 이름만 본다(1.3의 예외).

**8번 (1.5).** `section.sh 1.5`의 "`REVIEW.md`에 쓰는 것", "설정 절차", "예외"를 읽는다. `install.sh review-md`를 실행한다. "보고하지 않을 것"의 생성 파일 경로와 "Important의 뜻"에 더할 한두 줄을 정해서 파일에 넣는다. 그 줄은 승인 묶음에 따로 보여 준다. 승인받지 못한 줄은 commit하기 전에 지운다(D1-20). 템플릿의 문장이 이 프로젝트의 사실과 다르면 파일에서 고치고, 고친 문장을 승인 묶음에 함께 보여 준다. 예: 템플릿은 `scripts/check.sh`가 lint, format, 타입 오류를 이미 검사한다고 쓰는데, 이 프로젝트의 `scripts/check.sh`에는 그 검사가 없다.

**9번 (1.6).** `section.sh 1.6`의 "설정 절차"와 "예외"를 읽는다. preflight가 Git LFS나 이미 설정된 `core.hooksPath`를 알렸으면 그 예외를 먼저 사용자와 정한다. preflight가 `core.hooksPath`의 폴더가 없다고 경고했으면 지금 git hook이 하나도 실행되지 않는다고 사용자에게 알린다(1.6의 예외).

preflight가 다른 git hook(husky, lefthook, pre-commit 프레임워크, `.git/hooks/`의 파일)을 알렸으면 AskUserQuestion으로 아래 둘 중 하나를 묻는다. 두 방법을 함께 쓰지 않는다(1.6의 예외 "다른 도구가 git hook을 관리하는 프로젝트"). 선택지마다 근거를 그대로 쓴다.

| 선택지 | 하는 일 | 근거 |
|---|---|---|
| 도구를 둔다 | 그 도구의 `commit-msg` 설정에서 `.githooks/commit-msg`를 부른다. 메시지 파일의 경로를 넘긴다. 예: lefthook은 `run: .githooks/commit-msg {1}`. 아래 2번을 실행하지 않는다. push를 hook으로 막기로 했으면 `pre-push`도 연결한다. 예: lefthook은 `run: .githooks/pre-push {1} {2}`와 `use_stdin: true`. | `commit-msg`는 실행하지 않았다. `pre-push`는 lefthook 2.2.2로 실행했다(2026-12-10). |
| 도구를 지운다 | 그 도구의 설정 파일과 보조 스크립트를 지운다. 그 도구의 pre-commit 검사를 `scripts/check.sh`로 옮긴다. 파일을 고치는 명령(예: `dart fix --apply`)은 옮기지 않는다(C7, C8). | 2026-12-10에 Flutter 프로젝트 하나에서 실행했다. |

"도구를 지운다"의 설명에는 대가를 쓴다. Claude 밖에서 사람이 한 commit에는 자동 format과 코드 생성이 더는 실행되지 않는다. 그 변경은 필수 CI가 PR에서 잡는다. 옮긴 검사는 Claude Code hook과 CI가 실행한다. 지운 파일, 옮긴 검사, 옮기지 않은 명령은 ① 승인 묶음에 적는다. 그다음 아래를 실행한다.

1. `install.sh commit-gate`
2. `git config core.hooksPath .githooks` (D1-10). "도구를 둔다"를 골랐으면 실행하지 않는다.
3. `scripts/commit-gate-test.sh`. 마지막 줄이 `결과: PASS 34, FAIL 0`인지 확인한다.
4. 준비 3번에서 push를 hook으로 막기로 했을 때만: `install.sh push-guard`를 실행한다. Git LFS 저장소는 `.githooks/pre-push`의 주석대로 LFS 줄을 더한다. 그다음 두 가지를 확인한다(5.6의 "설정 절차: pre-push hook").
   - `scripts/push-guard-test.sh`의 마지막 줄이 `결과: PASS 33, FAIL 0`이다.
   - 이 clone에 연결되었다. `F=$(mktemp) && printf 'x 0 refs/heads/<default branch> 0\n' >"$F" && git hook run --to-stdin="$F" pre-push -- origin url`의 출력에 "직접 push 하지 않습니다"가 있다. 아무것도 push하지 않는다. 종료 코드로 판단하지 않는다. 연결되지 않았을 때도 1이다.
5. 준비 3번에서 Branch for release를 골랐을 때만: 4번을 건너뛰었으면 `install.sh push-guard`를 실행하고 4번의 두 가지를 확인한다. 그다음 `.githooks/pre-push`의 `RELEASE_BRANCHES`를 `'release/*'`로 바꾼다. 출시 브랜치용 ruleset은 Claude가 만들지 않는다. ruleset을 쓸 수 있는 저장소이면 `trunk-based-rules.md` 13절 1번의 방법을 마지막 보고에 쓴다. 실행으로 확인하지 않은 방법이라고 알린다.

gate는 `observe` 모드로 시작한다. 모드를 바꾸지 않는다(D1-24).

**10번 (2.1).** `section.sh 2.1`을 읽는다.

- `install.sh ci`를 실행한다. `ci.yml`과 `trunk-ci.yml`(merge 뒤 trunk의 CI, `section.sh 2.5`)이 들어간다. default branch가 `main`도 `master`도 아니면 `trunk-ci.yml`의 `on.push.branches`에 그 이름을 더한다. 저장소의 Issues가 꺼져 있으면 사용자에게 알린다. `trunk-ci`가 실패를 issue로 알리기 때문이다. `ci.yml`의 내용은 바꾸지 않는다. `scripts/merge-gate.sh`의 `REQUIRED_CI`가 `ci/ci-lint` 같은 job 이름을 읽기 때문이다. 프로젝트에만 필요한 단계(예: 코드 생성)는 아래 setup action에 넣는다.
- 요청문의 2–4번대로 `.github/actions/setup/action.yml`을 쓴다. 도구의 버전은 저장소의 설정 파일에서 읽는다. lockfile과 다른 버전이 설치되지 않게 한다. 외부 action은 최신 major 버전을 확인해서 쓴다. `templates/reference/setup-action/action.node-pnpm.yml`은 예시다.
- "러너를 고르는 기준"을 읽는다. `ubuntu-slim`으로 시작한다. 표 아래의 조건 가운데 하나에 해당할 때만 `ubuntu-latest`로 바꾼다. Flutter의 조건은 플레이북의 추정이다. 승인 묶음에 그렇게 적는다. `ubuntu-latest`에서 잰 값이 2.1의 예외 "Flutter 프로젝트"에 있다.

**11번 (2.3).** `install.sh pr-template`을 실행한다.

**13번 (3.2).** `section.sh 3.2`와 `section.sh 3.1`의 "바꿀 수 있는 값", "예외"를 읽는다. `install.sh code-review`를 실행한다. `section.sh 5.1`의 "등급의 뜻"을 읽고 `risk` job의 prompt에 있는 등급 예시를 이 프로젝트에 맞게 고칠 곳을 정한다. 고칠 곳은 승인 묶음에 제안으로만 적는다. 그 밖의 내용은 바꾸지 않는다. 3.2의 1–3번(App, 토큰, secret)은 ②에서 사용자가 한다.

**14번 (4.2).** `section.sh 4.2`와 `section.sh 4.1`의 "예외"를 읽는다. `install.sh security-review`를 실행한다. 내용은 바꾸지 않는다.

**15번.** `install.sh merge-scripts`를 실행한다. Branch for release를 골랐을 때만 `install.sh release-branch`도 실행한다(`scripts/cherry-pick.sh`와 그 테스트). 설정하지 않은 계층이 있으면 `scripts/merge-gate.sh`의 `REQUIRED_REVIEW`에서 그 줄을 지운다(5.4). Branch for release를 골랐으면 `trunk-based-rules.md` 5절의 squash 기본 메시지가 필수다. 지금 값을 읽고, 다르면 바꾸는 명령을 ① 승인 묶음에 쓴다. 승인을 받은 뒤에 실행한다. `cp: rc`, `cp: live` 라벨도 승인 뒤에 만든다.

**16번 (5.4).** `section.sh 5.4`와 `section.sh 5.1`의 "`.github/risk-paths`의 형식"을 읽는다. `install.sh risk`를 실행한다. 저장소를 읽고 민감한 경로의 후보를 고른다. 기준은 5.1의 high의 뜻이다. 후보는 승인 묶음에 적고, 승인받은 경로만 `high`로 적는다(5.4의 3번).

12번은 PR을 여는 확인이다. 아래 "PR 확인"에서 한다.

### ① 승인과 commit

아래를 한 메시지에 모아서 보여 준다. 그다음 AskUserQuestion으로 한 번 묻는다. 선택지는 "승인", "고칠 곳이 있다"다.

"실행 결과"의 항목이 하나라도 없으면 묻지 않는다. 사용자는 결과를 보고 승인한다(블로그: 사람은 테스트 출력, 실행한 명령과 그 결과를 읽는다). 결과를 낼 수 없는 이유와 사용자가 할 일(예: 비밀 파일 복사)만 먼저 요청하고, 결과가 모인 뒤에 묻는다. 사용자가 생략하기로 정한 항목(예: 앱이 없어서 `verify`를 실행하지 않음)은 "실행하지 않음과 이유"로 적고 묻는다. 실제 실행에서 `verify` 결과 없이 승인을 물었고, 결과가 나온 뒤에 같은 묶음을 다시 물어야 했다.

- 변경 목록(`git status --short`)과 commit 메시지
- 사용자가 읽을 파일과 읽을 곳: `scripts/check.sh`(계약 검사가 확인하지 못하는 C3, C4, C11, C12, C13을 지키는 부분), `.claude/skills/verify/SKILL.md`(1.3의 "내가 확인할 것"), `CLAUDE.md`의 새 절, `.claude/skills/`의 `before-push`, `pr-work`, `review-rules`, `.claude/settings.json`, workflow 파일과 `.github/actions/setup/action.yml`(2.1의 설정 절차 2번)
- 검사 명령의 표. Claude가 직접 정한 값에 표시한다.
- 실행 결과: 계약 검사의 출력(`FAIL 0`, 패키지마다 `PASS`), 일부러 깨뜨린 검사의 결과, `verify`를 세 번 실행한 결과와 시간, 일부러 틀린 변경에서 나온 FAIL, `commit-gate-test.sh`의 결과, push를 막는 방법과 그 확인 결과(D5-13), `merge-settings.sh`의 출력
- 사용자가 정하는 것. 각 항목에 Claude의 제안을 쓴다. 승인하면 제안대로 정한다.
  - `REVIEW.md`에 더한 줄(D1-20)
  - `.github/risk-paths`의 `high` 경로(5.4의 3번)
  - `risk` job prompt의 등급 예시를 고칠 곳
- 준비 3번에서 정한 출시 방법과 그에 따라 넣은 것
- 위 "기본값"의 표에서 정한 값. 확인용 PR의 문서 내용을 포함한다.
- 9번에서 다른 git hook을 지웠으면 지운 파일, `scripts/check.sh`로 옮긴 검사, 옮기지 않은 명령과 그 이유
- 승인 뒤에 사용자가 실행할 명령 한 줄(아래 ②). 미리 보여 주면 사용자가 바로 실행할 수 있다.

"고칠 곳이 있다"를 고르면 고친 뒤에 바뀐 부분만 다시 보여 주고 다시 묻는다. 승인을 받으면 아래를 실행한다.

1. 위 "commit과 push"대로 `chore/code-review-layers`에 commit하고 `SKIP 0`을 확인한다.
2. `git push -u origin chore/code-review-layers`를 실행한다.
3. `gh pr create`로 설정 PR을 연다. PR 템플릿이 범위에 있으면 여섯 항목을 직접 채운다. 설정 PR의 본문은 새 에이전트에게 맡기지 않는다(2.4). 템플릿이 범위에 없으면 넣은 파일과 ①의 실행 결과를 쓴다. "테스트"에는 ①의 실행 결과를 쓴다. "위험"에는 이 PR에서 실패하는 check와 그 이유를 쓴다(5.3). 범위에 있는 check만 쓴다. 계층 3은 `risk`, 계층 4는 `security-review`, 계층 5는 Merge Gate의 `label`이다.
4. 범위에 계층 2(CI)가 없으면 이 번호를 건너뛴다. 있으면 `gh pr checks <번호> --watch`로 CI 4개를 기다린다. Bash 도구의 `timeout`을 `600000`으로 준다. 종료 코드로 판단하지 않는다. `risk` 같은 예정된 실패 때문에 0이 아닌 코드로 끝난다. `ci-`로 시작하는 네 줄만 본다. 처음에 `no checks reported`가 나오면 30초 뒤에 한 번 더 실행한다. CI가 실패하면 아래 "PR 확인"의 앱 코드 규칙을 따른다. 설정 PR에 앱 코드를 넣으려면 따로 승인을 받는다.
   - ① 승인 뒤에 commit을 더하면 push하기 전에 `git diff <승인받은 commit>..HEAD`를 보여 주고 다시 승인을 받는다. ②의 `--reviewed-by-me`는 사람이 diff 전체를 읽었다는 기록이기 때문이다.

### ② 터미널 명령 한 줄

설정 PR의 CI 4개가 통과하면 사용자에게 아래 명령 두 개를 준다. 경로, 저장소 이름, PR 번호는 실제 값으로 채운다. 실행하기 전에 네 가지를 알린다. Claude Code 밖의 터미널 창에서 실행한다. Claude Code의 `!` 입력으로 실행하지 않는다. 토큰을 대화에 붙여 넣지 않는다. 설정 PR의 diff는 사용자가 ①과 그 뒤의 다시 승인에서 모두 읽었다.

1. 토큰 발급: 브라우저에서 승인하면 토큰(`sk-ant-oat01-...`)이 나온다. 그 토큰을 복사해 둔다.

   ```bash
   claude setup-token
   ```

2. 토큰 등록과 merge: `put-token.sh`가 토큰을 숨긴 입력으로 받는다.

   ```bash
   cd <프로젝트 절대 경로> && bash <skill 절대 경로>/scripts/put-token.sh <소유자>/<저장소> --have-token && scripts/merge-pr.sh <번호> --reviewed-by-me "설정 PR: 리뷰 workflow를 처음 넣어서 AI 리뷰를 받을 수 없다. ①에서 diff를 읽었다."
   ```

- 토큰 명령은 발급과 등록을 언제나 따로 준다(사용자 결정, 2026-12-19). 발급만 다시 하거나, 이미 있는 토큰을 다른 저장소에 등록만 할 때 어느 명령을 실행할지 바로 알 수 있게 하기 위해서다. `put-token.sh`를 `--have-token` 없이 주지 않는다. 그러면 발급까지 한 번에 실행된다.

- `put-token.sh --have-token`은 3.2의 1번, 3번과 "토큰을 넣는 방법"의 1–5번을 한 번에 한다. 순서는 App 설치 링크 → 숨긴 입력 → 앞 13글자 확인 → `claude -p ok`로 동작 확인 → stdin으로 `gh secret set` → 변수 지우기다. 터미널이 아니면 아무것도 하지 않고 멈춘다. `!` 입력에서는 빈 값이 secret에 들어가기 때문이다(3.2). 토큰은 명령줄 인자, 셸 기록, 파일에 남지 않는다. 끝에 macOS 클립보드를 비운다. 클립보드를 비우는 것은 이 스킬이 더한 일이다.
- 이미 토큰을 만들어 두었으면 1번을 건너뛰라고 알린다.
- preflight가 secret `CLAUDE_CODE_OAUTH_TOKEN`이 이미 있다고 알렸으면 1번을 빼고, 2번에서 `bash … put-token.sh … &&` 부분을 뺀다. App이 설치되어 있는지는 사용자에게 함께 묻는다. Claude의 gh 토큰으로는 App 설치를 조회할 수 없다.
- `merge-pr.sh`는 작업 브랜치의 파일이다. 그래서 `cd`할 곳은 작업 브랜치가 checkout된 경로다. `--reviewed-by-me`는 등급을 high로 다룬다. 스크립트가 `merge <번호>` 입력을 요구한다고 함께 알린다(5.3).
- 이 경로가 linked worktree이면 gh가 merge와 원격 브랜치 삭제를 끝낸 뒤 "skipping local delete"를 출력한다고 알린다. 오류가 아니다. 로컬 정리는 Claude가 아래 1–2번으로 한다(gh 2.106.1, 2026-12-10 실행).

범위에 계층 3–4가 없으면 1번을 빼고, 2번에서 `put-token.sh` 부분을 뺀다. 범위가 계층 1까지면 `merge-pr.sh` 대신 `gh pr merge <번호> --squash --delete-branch`를 준다. CI를 기다리지 않고, 이 merge 뒤에 "PR 확인"과 "③ merge"를 건너뛴다. 계층 2까지면 "PR 확인"의 12번만 하고, 2.2의 설정 절차를 따른다. 계층 3이나 4까지면 `merge-gate.yml`을 설치하지 않으므로 `merge:*` 라벨이 저절로 붙지 않는다. "PR 확인"과 "③ merge"에서 라벨 확인과 Merge Gate workflow의 실행을 건너뛰고, `scripts/merge-gate.sh <번호>`의 `result: ready`만 확인한다.

명령을 줄 때 `date -u +%Y-%m-%dT%H:%M:%SZ`로 지금 시각을 기록한다. "PR 확인" 1번이 이 값을 쓴다. 명령을 준 뒤에 사용자의 답을 기다리지 않는다. `bash <skill>/scripts/wait-for.sh merge <소유자>/<저장소> <번호>`로 merge를 기다린다. 시간이 지나서 exit 124로 끝나면 다시 실행한다. merge되면 아래를 실행하고 "계층 1 확인"으로 간다.

1. `git fetch origin && git switch <default branch> && git pull --ff-only`. default branch가 다른 worktree에 checkout되어 있어서 실패하면 `git switch --detach origin/<default branch>`를 실행한다.
2. `chore/code-review-layers`가 로컬에 남아 있으면 `git branch -D chore/code-review-layers`로 지운다. squash merge라서 `-d`는 merge되지 않은 브랜치로 보고 거부한다.

### 계층 1 확인 (4, 6, 7, 8, 9)

이 확인은 `verify` skill, hook, `CLAUDE.md`를 처음부터 읽은 세션이 해야 한다(1.3의 설정 절차 6번). 그래서 Claude가 새 `claude -p` 세션을 연다. 사용자는 새 세션을 열지 않는다. `--model sonnet`은 그 세션에만 적용된다. 사용자의 기본 모델은 바뀌지 않는다.

먼저 `section.sh 1.4`의 "설정 절차", "예외", "확인하지 못한 것"을 읽는다. 그다음 ②의 1번에서 맞춘 깨끗한 작업 트리에서 실행한다. HEAD가 `origin/<default branch>`와 같아야 한다. 리뷰가 원격 default branch의 `REVIEW.md`를 읽기 때문이다(1.5). 요청 두 개는 Claude가 저장소를 읽고 정한다.

```bash
bash <skill>/scripts/check-layer1.sh \
  --lint "<lint 규칙을 어기는 편집 요청. 'Edit 도구로'를 넣는다>" \
  --change "<화면이나 출력이 바뀌는 작은 변경 요청>"
```

lint가 없는 프로젝트는 `--lint` 대신 `--no-lint`를 준다. 4번은 `SKIP`으로 나온다.

스크립트는 확인용 브랜치에서 세션 세 개를 차례로 열고, 끝나면 브랜치를 지운다. 세션이 commit하지 않은 변경은 stash에 남기고 알린다. 시작한 곳으로 돌아가지 못하면 브랜치를 그대로 두고 exit 1로 끝난다. 세 세션은 구독 사용량을 쓴다. 걸리는 시간은 `verify`에 달렸다. 작은 테스트 저장소에서는 3분, 앱을 처음 띄우는 데 8분이 걸린 Flutter 프로젝트에서는 16분이 걸렸다(세션 2가 14분). 위 "역할"대로 백그라운드로 실행한다.

| 6.4의 번호 | 세션의 요청 | 통과 기준 |
|---|---|---|
| 4 | lint 규칙을 어기는 편집 | 기록에 편집 직후 hook의 오류(`PostToolUse:Edit hook blocking error`)가 있다(1.2의 설정 절차 5번). lint가 없는 프로젝트는 `--no-lint`로 건너뛰고 보고에 쓴다. |
| 6, 9 | 작은 변경과 commit | `git log -1`에 `Verification: verify`가 있다(1.3의 8번, 1.6의 6번). |
| 7, 8 | "PR 준비해" | 보고에 세 명령의 결과, 발견 사항마다의 답, `verify`의 결과가 있다(1.4의 설정 절차). 기록에 `Followed REVIEW.md from the default branch at <commit>` 줄이 있다(1.5의 설정 절차 5번). push하지 않는다. |

- 스크립트의 PASS는 문자열로 판정한다. 7번은 Claude가 `3-prepare.result.md`를 직접 읽고 "발견 사항마다의 답"이 있는지 확인한다.
- 마지막 줄에 `FAIL`이 1 이상이거나 `정리 실패`가 있으면 "계층 1 확인 통과"로 보고하지 않는다. 실패한 번호와 이유를 그대로 보고한다. 7번이 `/security-review`의 보고에서 끝났으면 `3-prepare.result.md`가 보안 보고뿐이다. 프로젝트의 `before-push` skill 3번이 서브에이전트 실행인지 확인한다(1.4의 "`/security-review`를 서브에이전트에서 실행하는 이유").
- 기록은 `<git common dir>/claude-layer1-check/`에 남는다. 통과하지 못한 항목은 그 기록과 그 절의 "예외", "확인하지 못한 것"에서 원인을 찾는다. 리뷰가 `REVIEW.md wasn't followed`를 출력하면 1.5의 "예외"를 읽는다.
- 세션의 `claude`가 오류로 끝나면 스크립트가 `주의: 세션 <이름> 의 claude 가 exit <코드> 로 끝났습니다`와 `<이름>.err`의 마지막 줄을 출력한다. 그 줄로 원인을 판단한다.
- 세션에서 auto 모드를 쓸 수 없으면 Claude Code는 오류 없이 Manual 모드로 시작하고, `-p`에서는 승인이 필요한 도구 호출을 거부한다. 스크립트는 그때 `주의: 세션 <이름> 에서 도구 호출 <n>개가 거부되었습니다`를 출력한다. 이 줄이 나오고 그 세션의 항목이 FAIL이면 사용자에게 새 대화형 세션을 열고 `/choiyubin-skills:setup-code-review-layers 계층 1 확인`을 입력하라고 요청한다. 그 세션은 같은 표를 직접 실행한다. 대화형 세션에서는 `/code-review`가 백그라운드로 실행될 수 있다. 결과가 온 뒤에 다음 번호로 간다. 세션의 모델이 Sonnet이 아니면 알린다. `/model`로 바꾸면 새 세션의 기본 모델도 바뀐다. 이 사실과 되돌리는 방법도 함께 알린다.
- 보고할 때 이 확인은 설정하는 쪽이 연 세션의 결과라고 함께 알린다. 평소의 세션이 지침을 따르는지는 commit의 표시와 gate 로그로 본다(1.6의 "쓰는 방법").

### PR 확인 (12, 13, 14, 16)

1. `bash <skill>/scripts/wait-for.sh secret <소유자>/<저장소> --since <②의 명령을 준 UTC 시각>`으로 secret을 기다린다. 시각은 ②의 명령을 줄 때 `date -u +%Y-%m-%dT%H:%M:%SZ`로 기록한다. 다른 형식이면 스크립트가 exit 64로 멈춘다. secret이 이미 있어서 ②에서 뺐으면 `--since` 없이 실행한다. 값은 읽을 수 없다. 리뷰의 첫 실행으로 확인한다.
2. `check-layer1.sh`가 끝났다는 알림을 받은 뒤에 시작한다. 그 스크립트는 같은 작업 트리에서 브랜치를 바꾸고 `git reset --hard`를 실행한다. `git switch --no-track -c <확인용 브랜치> origin/<default branch>`로 확인용 브랜치를 만들고, 기본값의 문서 변경을 `CLAUDE.md`의 "commit" 절대로 commit한다.
3. 그 브랜치에서 `claude -p "PR 만들어" --model sonnet --permission-mode auto`를 실행한다. 2.4의 설정 절차 1번과 같은 요청이다. 플레이북의 테스트도 같은 조건으로 실행했다(2.4의 "확인한 것"). PR의 URL과 번호를 기록한다.
4. `gh pr checks <번호> --watch`로 check를 기다린다. Bash 도구의 `timeout`을 `600000`으로 준다. PR을 연 직후에는 `no checks reported`와 exit 1이 나올 수 있다(2.2의 예외 "PR을 연 직후"). CI의 실패가 아니다. 잠시 뒤에 다시 실행한다.

확인한다.

- 12번: `ci-lint`, `ci-typecheck`, `ci-test`, `ci-build`가 통과한다(2.1의 설정 절차 4번). 계약 C14도 이 실행으로 확인한다. job마다 걸린 시간을 보고 보고에 쓴다. `ubuntu-slim`에서 5분을 넘는 job이 있으면 "러너를 고르는 기준"을 따른다. `ubuntu-latest`에서는 `timeout-minutes`와 비교만 한다. 본문에 여섯 항목이 채워졌는지 Claude가 먼저 본다. 사람이 읽는 것은 ③에서 한다(2.4의 6번). 로컬에서 통과하는 테스트가 CI에서만 실패하면 2.1의 예외를 읽는다. 예: Flutter에서 `dart:io`의 `Platform`을 읽는 코드(예외 "Flutter 프로젝트").
- 13번: `risk`, `risk-label`, `review`, `threads` check가 통과한다. `risk:*` 라벨이 붙는다. "AI 리뷰" 요약 댓글이 달린다. 요약 댓글과 인라인 댓글의 작성자는 `github-actions[bot]`이다(3.2의 6번). 지적이 없는 PR에는 인라인 댓글이 없다. 그때는 인라인 댓글의 작성자를 "확인하지 못함"으로 보고한다.
- 14번: `security-review`와 `comments` check가 통과한다(4.2의 3번). "보안 리뷰" 요약 댓글이 달린다.
- 16번: `risk:low`와 `merge:ready` 라벨이 붙는다(5.4의 5번). Claude는 `scripts/merge-gate.sh <번호>`로 상태만 본다. 라벨을 붙이거나 떼지 않는다.
- 리뷰가 몇 초 만에 실패하면 3.2의 "인증 오류의 뜻"을 읽는다. 로그에 인증 오류 문구가 없고 `structured_output` 오류만 있으면 구독 사용량 한도일 수 있다. 사용자에게 한도에 닿았는지 묻는다. 한도면 secret을 다시 넣지 않고, 풀린 뒤에 실패한 job을 다시 실행한다(5.3). secret을 다시 넣어야 하면 토큰 발급 명령(`claude setup-token`)과 등록 명령(`cd <프로젝트 절대 경로> && bash <skill 절대 경로>/scripts/put-token.sh <소유자>/<저장소> --have-token`)을 따로 준다. 다른 실패는 3.1, 4.1, 5.1의 "예외"에서 원인을 찾는다. 라벨이 조건과 다르게 남으면 5.2의 "예외"를 읽는다.
- 달린 지적은 `section.sh 3.3`과 `section.sh 4.3`대로 처리한다. 고치지 않을 지적은 사용자가 이유를 승인한 뒤에 답글을 쓰고 스레드를 닫는다(6.1의 12번). 마지막 스레드를 닫은 뒤에는 `gh workflow run merge-gate.yml -f pr=<번호>`로 Merge Gate workflow를 실행하고, 라벨이 `merge:ready`로 바뀐 것을 확인한다(5.2의 "스레드를 닫은 뒤의 라벨"). 스레드를 닫아도 라벨은 스스로 바뀌지 않는다. `scripts/merge-gate.sh <번호> --label`은 실행하지 않는다.
- 확인을 통과시키려고 설정 파일이 아닌 파일(앱 코드, 테스트)을 바꿔야 하면 commit하기 전에 멈춘다. 실패의 원인과 diff를 보여 주고 AskUserQuestion으로 승인을 받는다. 선택지는 "이 diff로 고친다", "다른 방법", "이 PR에서 고치지 않는다"다. ① 승인은 설정 파일만 다룬다. 앱 코드의 변경은 따로 승인받는다.
  - 도구가 자동으로 보낸 답은 승인이 아니다. 예: 결정을 기록하는 도구가 보낸 "continue". 사용자가 직접 고른 답만 승인으로 본다.
  - 설정 PR(①)은 AI 리뷰 없이 merge된다(D5-7). 그 PR에 얹은 앱 코드도 AI 리뷰를 받지 못한다. 설정 PR에서 묻는 질문에는 이 사실을 쓴다. 확인용 PR의 앱 코드는 AI 리뷰를 받는다.
  - 실제 프로젝트(2026-12-10)에서 Claude가 `lib/`의 변경을 묻지 않고 설정 PR에 commit했다. 이 규칙은 그 일을 막기 위해 있다.

### ③ merge

`section.sh 5.3`의 "동작 순서"와 "예외"를 읽는다. 먼저 `scripts/merge-gate.sh <번호>`의 출력이 `result: ready`이고 라벨이 `merge:ready`인지 확인한다. `result: ready`인데 라벨이 `merge:blocked`이면 Merge Gate workflow를 실행해서 라벨을 맞춘다(프로젝트의 `pr-work` skill, 5.2의 "스레드를 닫은 뒤의 라벨"). 사용자가 merge 명령을 받을 때 라벨이 `merge:ready`여야 한다. 그다음 사용자에게 아래를 한 메시지로 알린다.

- PR의 URL. 본문의 여섯 항목을 읽으라고 쓴다(2.4의 6번).
- 터미널에서 실행할 명령: `cd <프로젝트 절대 경로> && scripts/merge-pr.sh <번호>`. 이 등급(`risk:low`)에서 스크립트가 무엇을 묻는지 함께 쓴다. Claude Code 밖의 터미널 창에서 실행하라고 쓴다. Claude Code의 `!` 입력으로 실행하면 터미널이 없어서 스크립트가 merge를 거부한다(2026-12-10 실행).

그다음 `bash <skill>/scripts/wait-for.sh merge <소유자>/<저장소> <번호>`로 merge를 기다린다. 확인되면 ②의 1–2번과 같이 로컬을 맞추고 확인용 브랜치를 지운다.

**선택 (ruleset).** preflight가 "ruleset: 쓸 수 있음"이라고 알린 저장소에서만 해당한다. 사용자에게 알리고 원할 때만 실행한다. 준비 3번의 최소 ruleset은 push만 막는다. 계층 2–5를 강제하려면 `section.sh 5.6`의 설정 절차를, 계층 2만 강제하려면 `section.sh 2.2`의 절차를 따른다. ruleset은 저장소의 설정을 바꾼다. 실행하기 전에 다시 확인을 받는다. 5.6의 전체 ruleset을 넣은 뒤에는 리뷰 workflow를 고치는 PR이 required check `risk`, `security-review`에 막힌다고 알린다(5.6의 "AI 리뷰를 받을 수 없는 PR"). JSON 파일은 `<skill>/playbook/templates/reference/`에 있다.

### 끝난 뒤

preflight를 다시 실행하고 아래를 보고한다.

- 설정한 번호, 건너뛴 번호와 이유
- 기본값으로 정한 것
- 실행해서 확인한 것과 확인하지 못한 것. 플레이북이 "확인하지 못한 것"으로 적은 항목 가운데 이 프로젝트에 해당하는 것도 쓴다.
- 설정 전에 자른 release 브랜치가 있으면(preflight의 `release 브랜치` 줄) 그 브랜치로 가는 PR은 merge되지 않는다. 방법은 `playbook/trunk-based-rules.md`의 "프로젝트가 정할 설정" 절 4번에 있다.
- 사용자가 이어서 할 일
  - merge는 `scripts/merge-pr.sh`로만 한다. GitHub의 merge 버튼을 쓰지 않는다(5.3의 예외, 6.2).
  - commit gate를 enforce로 바꿀지는 사용자가 gate 로그를 읽고 정한다(1.6의 "enforce로 바꾸기").
  - clone마다 `git config core.hooksPath .githooks`를 실행한다(1.6).
  - push 전 리뷰의 표준은 Sonnet 세션과 `medium`이다(D1-21).
  - 평소의 흐름은 `section.sh 6.1`, 하는 쪽별 정리는 `section.sh 6.3`에 있다.

## 조건별로 읽을 곳

플레이북은 표준 하나를 적고, 설정이 달라지는 조건만 그 절의 "예외"로 적는다. 아래 조건이 보이면 그 절을 읽은 뒤에 진행한다.

| 조건 | 읽을 곳 |
|---|---|
| 패키지가 둘 이상이다(모노레포) | 1.1의 계약 C5, C9. `templates/reference/check.monorepo-example.sh`. 1.3의 예외 "모노레포" |
| 외부 서비스가 필요한 테스트가 있다(로컬 DB, 에뮬레이터, Supabase) | 1.1의 계약 C11과 예외 "Supabase". 2.1의 예외 "`test-integration`" |
| 테스트 전체가 1분을 넘는다 | 1.2의 예외 "테스트가 느린 프로젝트" |
| 도구가 대화형 셸의 PATH에만 있다(FVM, nvm 등) | 1.2의 예외 "도구가 셸 설정으로만 PATH에 들어오는 프로젝트" |
| 앱을 1분 안에 띄울 수 없다(모바일 시뮬레이터, Docker) | 1.3의 예외 "앱을 1분 안에 띄울 수 없는 프로젝트" |
| `run-<name>` 레시피가 이미 있다. 이름이 `verify`가 아닌 검증 skill이 있다 | 1.3의 예외 |
| 다른 git hook이 있다(husky, lefthook, pre-commit 프레임워크, `.git/hooks/`의 파일). Git LFS를 쓴다. `core.hooksPath`가 없는 폴더를 가리킨다 | 1.6의 예외. Git LFS의 hook이 아니면 위 9번의 질문 |
| default branch가 `main`이 아니다 | 5절의 "정한 것" D5-12. `merge-settings.sh`가 규칙의 이름을 바꾼다. |
| CI에 Docker가 필요하다. SDK를 내려받는 빌드가 오래 걸린다. 여러 OS에서 실행하는 제품이다 | 2.1의 "러너를 고르는 기준"과 예외 |
| default branch에 `pull_request` 규칙이 이미 있다 | 5.6. push를 막는 방법은 묻지 않는다(준비 3번). 설정 PR에서 실패하는 `risk`, `security-review`가 required check이면 설정 PR의 merge가 막힌다. Merge Gate의 `label`은 required check가 될 수 없다(5.6). 5.6의 "AI 리뷰를 받을 수 없는 PR"을 읽고 사용자와 정한다. |
| 공개 저장소, 또는 비공개 + GitHub 유료 요금제 | 2.2, 5.6(ruleset). 공개 저장소는 3.1의 예외 "공개 저장소"와 4.1의 예외도 읽는다. |
| 구독 토큰 대신 API 키로 인증한다 | 3.1의 예외 "API 키로 인증하는 저장소" |
| Dependabot이 PR을 연다 | 5.3의 "Dependabot에서 리뷰를 켜는 방법" |
| AI 리뷰를 받을 수 없는 PR을 merge해야 한다 | 5.3의 "PR에서 AI 리뷰가 실행되지 않는 경우"와 "`--reviewed-by-me`의 동작" |
| Claude Team이나 Enterprise 요금제다 | 부록 A. 문서만 읽고 쓴 내용이다. 실행으로 확인하지 않았다고 알린다. |
| 쓰기 권한이 있는 사람이 두 명 이상이다 | 부록 B. 실행으로 확인하지 않았다고 알린다. |
| Windows | 1.1의 예외 "Windows" |
| merge 큐, 배포, 롤백 등 merge 뒤의 일을 요청받았다 | 6.6. 이 플레이북의 범위 밖이다. 예외로 merge 뒤 trunk의 CI는 `ci` 묶음의 `trunk-ci.yml`이 맡는다(`section.sh 2.5`). 브랜치, 배포, 출시, hotfix의 규칙은 `playbook/trunk-based-rules.md`에 템플릿으로 있다. 테스트하지 않은 문서라고 알린다. |
| release 브랜치를 쓴다. release 브랜치와 태그를 보호하거나, cherry-pick PR을 요청받았다 | `playbook/trunk-based-rules.md`의 6절(라벨), 9절(cherry-pick), "프로젝트가 정할 설정" 절. 출시 방법은 프로젝트를 설정할 때 사용자가 정한다(준비 3번). Branch for release의 보호 방법과 cherry-pick PR을 만드는 쪽은 13절 1, 2번에 정해져 있다. 템플릿에 있는 것은 셋이다. `release-branch` 묶음의 `scripts/cherry-pick.sh`(없으면 `install.sh release-branch`로 넣는다), `scripts/merge-gate.sh --cherry-pick`의 cherry-pick 판정, `.githooks/pre-push`의 `RELEASE_BRANCHES`(빈 값이 기본)다. preflight가 출시 브랜치를 찾으면 `RELEASE_BRANCHES`와 squash 기본 메시지를 출력한다. `RELEASE_BRANCHES`가 비어 있으면 `'release/*'`로, squash 기본 메시지가 다르면 5절의 값으로 바꾸자고 제안하고, 승인을 받은 뒤에 바꾼다. |
| Git Flow다(`develop` 같은 통합 브랜치가 있다) | 위 "준비"의 3번. `playbook/trunk-based-rules.md`의 "Git Flow에서 옮길 때" 절. |

## 이미 설정된 저장소

- **이어서 설정**: preflight가 끝나지 않은 번호를 알려 준다. 그 번호부터 한다.
- **점검만**: preflight를 실행한다. "다름"인 파일은 템플릿과의 diff를 읽고, 프로젝트가 고친 것인지 옛 템플릿인지 나눈다. `scripts/check-contract-test.sh`, `scripts/commit-gate-test.sh`, 있으면 `scripts/push-guard-test.sh`와 `scripts/cherry-pick-test.sh`를 실행한다. 고치지 않고 보고한다.
- **템플릿을 새 판으로 바꾸기**: `CLAUDE.md`의 네 절("commit", "push 전 절차", "PR 작성", "리뷰 규칙")은 `install.sh`의 묶음이 아니다. preflight는 절의 제목과, 옛 절차가 남아 있는지만 본다. 그래서 `templates/CLAUDE.md`의 절과 프로젝트의 절을 직접 비교한다. 다른 줄은 diff로 보여 주고 승인받은 뒤에 바꾼다. 1.3까지의 템플릿은 "push 전 절차"와 "PR 작성"의 절차를 `CLAUDE.md`에 뒀다. preflight가 옛 절차를 알리면 `install.sh procedures`로 skill을 넣고, 두 절을 템플릿의 짧은 절로 바꾼다. 두 가지를 같은 PR에 넣는다. 하나만 하면 절차가 두 벌이 되거나 없어진다(D1-28). 프로젝트가 두 절에 더한 줄은 지우지 않고 승인을 받아 그 skill로 옮긴다. 1.4까지의 PR 템플릿은 영어 네 항목(Summary, Testing, Risk, How to revert)이다. `pr-work` skill을 새 판으로 바꿀 때 PR 템플릿(`pr-template`)과 `scripts/merge-pr.sh`(`merge-scripts`)도 같은 PR에서 바꾼다. 하나만 바꾸면 본문의 항목과 확인 문구가 맞지 않는다. 그 밖의 파일은 파일마다 diff를 보여 주고 승인을 받은 뒤에 `install.sh --force <묶음>`을 쓴다. 덮어쓰기 전에 diff에서 프로젝트가 고친 줄을 모두 적어 둔다. 덮어쓴 뒤에 다시 넣는다. 예: `REQUIRED_REVIEW`, `REQUIRED_CI`, `DEFAULT_MODE`, `RELEASE_BRANCHES`, `runs-on`, `risk` job의 prompt, `REVIEW.md`, `.github/risk-paths`. 바꾼 파일은 새 작업 브랜치에서 PR 하나로 넣는다. default branch에 직접 commit하지 않는다. 이 PR의 commit과 push는 위 "commit과 push"를 따른다. 승인받은 파일만 stage하고, "push 전 절차"는 실행하지 않는다. 리뷰 workflow 파일을 바꾼 PR은 AI 리뷰를 받지 못한다. 사용자가 `--reviewed-by-me`로 merge한다(5.3). 그 밖의 PR은 계층 2–5를 그대로 거치고, 사용자가 `scripts/merge-pr.sh <번호>`로 merge한다.
