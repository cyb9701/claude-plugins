# <프로젝트 이름>

## 명령

검사 명령은 모두 `scripts/check.sh`로 실행한다. 패키지별 실제 명령은 그 파일의 맨 위 주석에 있다.

- lint: `scripts/check.sh lint`
- format: `scripts/check.sh format`
- 타입 검사: `scripts/check.sh typecheck`
- 테스트 전체: `scripts/check.sh test`
- 테스트 파일 하나: `scripts/check.sh test <파일 경로>`
- 빌드: `scripts/check.sh build`
- 전부: `scripts/check.sh all`
- 바뀐 패키지와 그 패키지에 의존하는 패키지만: 위 명령에 `--since <git ref>`를 붙인다. 예: `scripts/check.sh all --since origin/main`

작업을 끝냈다고 말하기 전에 관련 검사를 실행하고, 실행한 명령과 출력을 보여 준다.

## commit

- 코드를 바꾼 commit 직전에 `verify` skill을 Skill 도구로 호출한다. Claude Code hook이 Skill 도구의 호출을 기록하고, git hook이 그 기록을 commit에 표시한다. 문서나 테스트만 바꾼 commit에는 호출하지 않는다.
- 검증하지 않고 commit하는 이유가 있으면 commit 메시지 끝에 `Skipped-Verification: <이유>`를 쓴다. 예: `Skipped-Verification: 문서만 바꿈`
- `Verification:` 줄은 쓰지 않는다. git hook이 붙인다.
- `git commit --no-verify`를 쓰지 않는다.

## push 전 절차

검사 명령은 코드가 규칙을 지키는지 본다. 버그, 보안 취약점, 앱의 실제 동작은 보지 않는다. 그래서 push하기 전에 리뷰하고 앱을 실행해서 확인한다.

코드를 바꾼 push마다 아래 순서를 1번부터 실행한다. PR을 만들기 전의 첫 push와, 이미 push한 브랜치에 하는 다음 push가 모두 해당한다. 리뷰 지적을 고친 작은 수정도 같다. 수정 commit에도 버그가 들어가기 때문이다. 사용자가 "PR 준비해"나 "push해"처럼 말하면 1번부터 시작한다.

1. `/simplify`를 실행한다.
2. `/code-review medium`을 실행한다. `--fix`는 붙이지 않는다.
   - 수준은 항상 쓴다. 수준을 쓰지 않으면 리뷰는 마지막으로 입력한 수준을 다시 쓴다. `low`는 가장 확신하는 발견 사항만 보고해서 이 파일의 규칙 위반을 놓친다.
   - 기본은 `medium`이다. 바꾼 파일이 `.github/risk-paths`의 패턴에 맞으면 `high`를 쓴다. 그 파일은 놓치면 비싼 경로의 목록이다.
   - 원격에 이 브랜치가 없으면 대상 없이 실행한다.
   - 원격에 이 브랜치가 있으면 `/code-review medium origin/<브랜치>..HEAD`를 실행한다. 이 명령은 push하지 않은 commit과 commit하지 않은 변경을 함께 리뷰한다. 변경을 commit하기 전에도 이 명령을 쓴다.
3. `/security-review`를 서브에이전트에서 실행한다. Agent 도구를 `run_in_background: false`로 부르고, 프롬프트에 아래 글을 그대로 쓴다. 보고를 받으면 4번으로 간다.

   ```text
   /security-review 를 실행해. 그 명령이 넣어 주는 diff 에는 commit 한 변경만 있다. 아래 둘은 빠져 있으니 직접 읽고 같은 기준으로 리뷰해.
   - commit 하지 않은 변경: git diff HEAD
   - git 이 추적하지 않는 새 파일: git status --porcelain --untracked-files=all 의 ?? 줄. 파일마다 Read 로 읽는다.
   보고의 첫 줄에 "리뷰한 파일: <경로 목록>"을 쓰고, 그 아래에 보고 전체를 써.
   세 곳에 변경이 하나도 없으면 "리뷰할 변경이 없음"이라고만 보고해.
   ```

   - 프롬프트를 줄이지 않는다. `/security-review`가 넣어 주는 diff는 `git diff origin/HEAD...`이고, commit한 변경만 담는다. 이 절차는 7번에서 commit한다. 그래서 3번을 실행할 때는 변경이 commit되지 않았을 수 있다. 첫 문장만 쓰면 서브에이전트가 빈 diff만 읽고 취약점이 없다고 보고할 수 있다.
   - 보고의 "리뷰한 파일"에 이번에 바꾼 파일이 모두 있는지 확인한다. 빠진 파일은 리뷰하지 못한 파일이다. 4번의 보고에 "보안 리뷰하지 못함"으로 쓴다.
   - 보고를 받기 전에는 4번으로 가지 않는다. 서브에이전트가 백그라운드로 실행되면 완료 알림을 기다린다.
   - 이 대화에서 직접 실행하지 않는다. `/security-review`의 지시문은 "보고만 쓰고 끝내라"로 끝난다. 이 대화에서 실행하면 보고를 쓴 뒤 4–7번을 하지 않고 턴이 끝난다.
4. 2번과 3번의 발견 사항에 모두 답한다.
   - 실제 버그나 취약점이라고 판단한 항목만 고친다.
   - 스타일 지적과 이번 변경 전부터 있던 문제는 고치지 않는다.
   - 발견 사항마다 "고침" 또는 "고치지 않음과 이유"를 보고한다.
   - 고친 뒤에 리뷰를 다시 실행하지 않는다. 리뷰는 push마다 한 번이다.
   - 규칙으로 막을 수 있는 지적이면 보고에 "규칙 제안"을 쓴다. 넣을 파일(`REVIEW.md`, `CLAUDE.md`, lint 설정)과 넣을 문장을 쓴다. 파일은 고치지 않는다.
5. `scripts/check.sh all`을 실행한다.
6. `verify` skill을 Skill 도구로 호출한다. 확인한 화면이나 출력을 보고한다. 이 세션에서 `verify`를 실행한 뒤에 코드가 바뀌지 않았으면 다시 실행하지 않는다.
7. 이 절차에서 생긴 수정을 commit한다.

- 문서와 주석만 바꾼 변경에는 이 절차를 실행하지 않는다.
- 이 절차를 끝낸 뒤에 코드가 바뀌지 않았으면 다시 실행하지 않는다.

## PR 작성

PR은 `gh pr create`로 연다. 저장소의 PR 템플릿을 채우기 위해서다. 사용자가 "PR 만들어"처럼 말하면 아래 순서대로 실행한다.

1. push 전 절차를 끝내지 않았으면 먼저 실행한다.
2. `.github/pull_request_template.md`를 읽고, 본문을 저장소 밖의 임시 파일에 쓴다. 템플릿의 제목은 그대로 둔다.
   - Summary: 무엇을 왜 바꿨는지 쓴다.
   - Testing: 이 세션에서 실행한 명령과 결과를 쓴다. 실행하지 않은 검사는 "실행하지 않음"이라고 쓴다. `verify` skill로 확인한 화면이나 출력을 쓴다.
   - Risk: 무엇이 잘못될 수 있는지, 영향을 받는 범위, 확인하지 못한 것을 쓴다. 등급은 쓰지 않는다. 등급은 PR의 workflow가 정해서 "위험도" 댓글과 `risk:*` 라벨로 남긴다.
   - How to revert: 되돌리는 명령이나 절차를 쓴다. revert로 되돌릴 수 없는 것이 있으면 쓴다.
3. 브랜치를 push하고 `gh pr create --title "<제목>" --body-file <파일>`로 PR을 연다.
4. PR의 URL을 보고한다. 사용자에게 본문을 읽고 확인하라고 알린다.

- PR을 merge하지 않는다. `scripts/merge-pr.sh`, `gh pr merge`, `gh api`의 merge 호출을 실행하지 않는다. 사용자가 merge를 요청해도 실행하지 않는다. 아래 "merge 요청을 받았을 때"의 순서대로 확인한 뒤에, 터미널에서 `scripts/merge-pr.sh <번호>`를 실행하라고 안내한다. merge는 사용자의 승인이다. 에이전트의 승인은 사람의 승인을 대신하지 않는다.
- `risk:*`와 `merge:*` 라벨을 붙이거나 떼지 않는다. `scripts/merge-gate.sh <번호> --label`도 실행하지 않는다. `--label`은 `merge:*` 라벨을 직접 바꾼다. `risk:*` 라벨은 workflow만 바꾼다. `merge:*` 라벨은 workflow와, 사용자가 실행하는 `scripts/merge-pr.sh`만 바꾼다.
- merge할 수 있는지는 `scripts/merge-gate.sh <번호>`로 확인한다. 출력이 `result: ready`가 아니면 merge할 수 있다고 보고하지 않는다. 막은 이유를 그대로 보고한다.
- 리뷰 스레드는 고친 뒤에 닫는다. push 뒤에도 열려 있는 이전 지적은 고쳤는지 코드로 확인한다. 고쳤으면 고친 commit을 답글로 쓰고 닫는다. 고치지 않는 지적은 사용자에게 이유를 보고하고, 사용자가 승인한 뒤에 이유를 답글로 쓰고 닫는다.
- 열린 지적이 `Nit`뿐이면 고치지 않고 닫자고 먼저 제안한다. 지적마다 내용과 닫는 이유를 한 번에 보여 주고 승인받는다. 고쳐서 push하면 새 리뷰가 고친 줄에 새 `Nit`을 단다. 그러면 commit과 리뷰가 하나씩 늘어난다. 사용자가 고르는 `Nit`만 고친다.
- 리뷰 스레드를 닫아도 `merge:*` 라벨은 바뀌지 않는다. GitHub Actions에는 스레드를 닫을 때 시작하는 이벤트가 없다. 그래서 스레드를 닫은 뒤에는 Merge Gate workflow를 실행해서 라벨을 맞춘다. 사용자가 merge 명령을 받기 전에 라벨이 `merge:ready`여야 한다.
  - 라벨 맞추기: `gh workflow run merge-gate.yml -f pr=<번호>`를 실행한다. 출력은 실행의 URL이다. URL의 마지막 숫자가 실행 번호다. `gh run watch <실행 번호> --exit-status`로 실행이 끝나기를 기다린다. 그다음 `gh pr view <번호> --json labels --jq '[.labels[].name] | join(",")'`의 출력에 `merge:ready`가 있는지 확인한다.
    - `gh run watch`가 실패하면 `gh run view <실행 번호> --json conclusion --jq .conclusion`을 실행한다. `gh run watch`의 종료 코드로는 취소와 실패를 구별할 수 없다.
    - 출력이 `cancelled`이면 `gh workflow run`부터 한 번만 다시 한다. 같은 PR의 다른 이벤트가 새 판정을 시작하면 앞의 실행이 취소된다.
    - 출력이 `cancelled`가 아니거나 두 번째 실행도 실패하면, 다시 실행하지 않고 라벨을 확인한다.
    - `gh workflow run`의 출력에 URL이 없으면 기다리지 않고 라벨을 확인한다.
    - 실행 번호를 `gh run list`로 찾지 않는다. 그 목록에는 다른 PR의 실행이 섞여 있고, PR 번호가 나오지 않는다.
  - 열린 스레드 가운데 마지막 것을 직접 닫았으면 바로 "라벨 맞추기"를 한다. 라벨과 `scripts/merge-gate.sh <번호>`의 결과를 보고한다.
  - merge 요청을 받았을 때: 사용자가 스레드를 직접 닫고 "전부 닫았어"나 "머지하자"처럼 말하면 아래 순서대로 한다.
    1. `scripts/merge-gate.sh <번호>`를 실행한다.
    2. 출력이 `result: ready`가 아니면 merge 명령을 알려 주지 않는다. 막은 이유를 그대로 보고하고 멈춘다.
    3. `result: ready`이면 "라벨 맞추기"를 한다.
    4. 터미널에서 `scripts/merge-pr.sh <번호>`를 실행하라고 알린다.
  - workflow를 실행하지 못했거나 라벨이 `merge:ready`로 바뀌지 않았을 때: `scripts/merge-gate.sh <번호>`를 다시 실행한다. 기다리는 동안 새 commit이 왔을 수 있기 때문이다. 라벨을 직접 바꾸지 않는다.
    - `result: ready`이면 라벨이 아직 `merge:blocked`라는 것과, `scripts/merge-pr.sh`가 조건을 다시 판정한다는 것을 알린다. merge 요청을 받았으면 4번을 그대로 한다.
    - `result: ready`가 아니면 merge 명령을 알려 주지 않는다. 막은 이유를 그대로 보고한다.
  - 사용자는 묻지 않고 `scripts/merge-pr.sh <번호>`를 바로 실행해도 된다. 그 스크립트가 조건을 다시 판정하고 라벨도 맞춘다.

## 리뷰 규칙

- 코드가 따를 규칙은 이 파일에 쓴다. 리뷰에만 쓰는 규칙은 `REVIEW.md`에 쓴다.
- `REVIEW.md`는 사용자가 승인한 뒤에만 고친다. 리뷰를 받는 쪽이 리뷰 규칙을 정하지 않게 하기 위해서다.
- `REVIEW.md`의 변경은 default branch에 merge된 뒤에 리뷰에 적용된다.
