---
name: pr-work
description: PR을 만들고, 리뷰 지적과 스레드를 처리하고, merge 요청에 답하는 절차. "PR 만들어", "리뷰 지적을 처리해", "스레드 전부 닫았어", "머지하자"에 쓴다.
---

# PR 작성

PR은 `gh pr create`로 연다. 저장소의 PR 템플릿을 채우기 위해서다. 사용자가 "PR 만들어"처럼 말하면 아래 순서대로 실행한다.

1. `before-push` skill의 절차를 끝내지 않았으면 먼저 한다. 문서와 주석만 바꾼 변경은 하지 않는다.
2. `.github/pull_request_template.md`를 읽고, 본문을 저장소 밖의 임시 파일에 쓴다. 템플릿의 제목은 그대로 둔다.
   - Summary: 무엇을 왜 바꿨는지 쓴다.
   - Testing: 이 세션에서 실행한 명령과 결과를 쓴다. 실행하지 않은 검사는 "실행하지 않음"이라고 쓴다. `verify` skill로 확인한 화면이나 출력을 쓴다.
   - Risk: 무엇이 잘못될 수 있는지, 영향을 받는 범위, 확인하지 못한 것을 쓴다. 등급은 쓰지 않는다. 등급은 PR의 workflow가 정해서 "위험도" 댓글과 `risk:*` 라벨로 남긴다.
   - How to revert: 되돌리는 명령이나 절차를 쓴다. revert로 되돌릴 수 없는 것이 있으면 쓴다.
3. 브랜치를 push하고 `gh pr create --title "<제목>" --body-file <파일>`로 PR을 연다.
4. PR의 URL을 보고한다. 사용자에게 본문을 읽고 확인하라고 알린다.

- 리뷰 스레드는 고친 뒤에 닫는다. push 뒤에도 열려 있는 이전 지적은 고쳤는지 코드로 확인한다. 고쳤으면 고친 commit을 답글로 쓰고 닫는다. 고치지 않는 지적은 사용자에게 이유를 보고하고, 사용자가 승인한 뒤에 이유를 답글로 쓰고 닫는다.
- 열린 지적이 `Nit`뿐이면 고치지 않고 닫자고 먼저 제안한다. 지적마다 내용과 닫는 이유를 한 번에 보여 주고 승인받는다. 고쳐서 push하면 새 리뷰가 고친 줄에 새 `Nit`을 단다. 그러면 commit과 리뷰가 하나씩 늘어난다. 사용자가 고르는 `Nit`만 고친다.
- 리뷰 스레드를 닫아도 `merge:*` 라벨은 바뀌지 않는다. GitHub Actions에는 스레드를 닫을 때 시작하는 이벤트가 없다. 그래서 스레드를 닫은 뒤에는 Merge Gate workflow를 실행해서 라벨을 맞춘다. 사용자가 merge 명령을 받기 전에 라벨이 `merge:ready`여야 한다.
  - 라벨 맞추기: `gh workflow run merge-gate.yml -f pr=<번호>`를 실행한다. 출력은 실행의 URL이다. URL의 마지막 숫자가 실행 번호다. `gh run watch <실행 번호> --exit-status`로 실행이 끝나기를 기다린다. 그다음 `gh pr view <번호> --json labels --jq '[.labels[].name] | join(",")'`의 출력에 `merge:ready`가 있는지 확인한다.
  - 열린 스레드 가운데 마지막 것을 직접 닫았으면 바로 "라벨 맞추기"를 한다. 라벨과 `scripts/merge-gate.sh <번호>`의 결과를 보고한다.
  - merge 요청을 받았을 때: 사용자가 스레드를 직접 닫고 "전부 닫았어"나 "머지하자"처럼 말하면 아래 순서대로 한다.
    1. `scripts/merge-gate.sh <번호>`를 실행한다.
    2. 출력이 `result: ready`가 아니면 merge 명령을 알려 주지 않는다. 막은 이유를 그대로 보고하고 멈춘다.
    3. `result: ready`이면 "라벨 맞추기"를 한다.
    4. 터미널에서 `scripts/merge-pr.sh <번호>`를 실행하라고 알린다.
  - workflow 실행이 성공으로 끝난 것을 확인하지 못했거나(예: 취소, 실패, URL 없음) 라벨이 `merge:ready`로 바뀌지 않았을 때: `scripts/merge-gate.sh <번호>`를 다시 실행한다. 기다리는 동안 새 commit이 왔을 수 있기 때문이다. 라벨을 직접 바꾸지 않는다.
    - `result: ready`이면 라벨이 아직 `merge:blocked`일 수 있다는 것과, `scripts/merge-pr.sh`가 조건을 다시 판정한다는 것을 알린다. merge 요청을 받았으면 4번을 그대로 한다.
    - `result: ready`가 아니면 merge 명령을 알려 주지 않는다. 막은 이유를 그대로 보고한다.
  - 사용자는 묻지 않고 `scripts/merge-pr.sh <번호>`를 바로 실행해도 된다. 그 스크립트가 조건을 다시 판정하고 라벨도 맞춘다.
