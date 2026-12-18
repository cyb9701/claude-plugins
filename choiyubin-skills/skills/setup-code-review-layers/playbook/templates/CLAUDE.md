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

코드를 바꾼 push마다, push하기 전에 `before-push` skill을 Skill 도구로 호출하고 그 절차를 1번부터 끝까지 한다. 첫 push와, 이미 push한 브랜치에 하는 다음 push가 모두 해당한다. 리뷰 지적을 고친 작은 수정도 같다. 수정 commit에도 버그가 들어가기 때문이다. 사용자가 "PR 준비해"나 "push해"처럼 말하면 먼저 호출한다. 문서와 주석만 바꾼 변경에는 호출하지 않는다.

## PR 작성

아래 일을 시작하기 전에 `pr-work` skill을 Skill 도구로 호출하고 그 절차를 따른다.

- PR을 만든다.
- 리뷰 지적을 처리하거나 리뷰 스레드를 닫는다.
- 사용자가 스레드를 닫았다고 알리거나 merge를 요청했다.

항상 지킨다.

- PR을 merge하지 않는다. `scripts/merge-pr.sh`, `gh pr merge`, `gh api`의 merge 호출을 실행하지 않는다. 사용자가 merge를 요청해도 실행하지 않는다. `pr-work` skill의 "merge 요청을 받았을 때"의 순서대로 확인한 뒤에, 터미널에서 `scripts/merge-pr.sh <번호>`를 실행하라고 안내한다. merge는 사용자의 승인이다. 에이전트의 승인은 사람의 승인을 대신하지 않는다.
- `risk:*`와 `merge:*` 라벨을 붙이거나 떼지 않는다. `scripts/merge-gate.sh <번호> --label`도 실행하지 않는다. `--label`은 라벨을 직접 바꾼다.
- merge할 수 있는지는 `scripts/merge-gate.sh <번호>`로 확인한다. PR의 base가 default branch가 아니면 `pr-work` skill의 방법으로 default branch의 파일을 실행하고 `--cherry-pick`을 붙인다. 출력이 `result: ready`가 아니면 merge할 수 있다고 보고하지 않는다. 막은 이유를 그대로 보고한다.
- 고치지 않는 리뷰 지적의 스레드는 사용자가 승인한 뒤에만 닫는다.

## 리뷰 규칙

- 코드가 따를 규칙은 이 파일에 쓴다. 리뷰에만 쓰는 규칙은 `REVIEW.md`에 쓴다.
- `REVIEW.md`는 사용자가 승인한 뒤에만 고친다. 리뷰를 받는 쪽이 리뷰 규칙을 정하지 않게 하기 위해서다.
- `REVIEW.md`의 변경은 default branch에 merge된 뒤에 리뷰에 적용된다.
