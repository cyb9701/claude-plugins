# git-tidy 판정 규칙

구현: `scripts/tidylib.py`. 위에서부터 검사하고 처음 맞는 줄에서 멈춘다. 명령이 하나라도 실패하면 `건드리지 않음`.

## 워크트리 (`judge_worktree`)

| 순서 | 상태 | 분류 | 왜 |
|---|---|---|---|
| 1 | main 워크트리, bare | 대상 아님 | 저장소 자체 |
| 2 | 이 스킬을 부른 세션(자기 프로세스와 조상·자손, 현재 폴더)이 그 안에 있음 | 건드리지 않음 | 자기가 서 있는 폴더를 지우면 세션이 깨진다. 브랜치는 '현재 브랜치'로 따로 지울 수 있다 |
| 3 | `git worktree lock` | 건드리지 않음 | 사용자가 의도적으로 잠갔다 |
| 4 | 디렉터리 없음(prunable) | 건드리지 않음 | 지울 것이 없다. `git worktree prune` 만 안내 |
| 5 | 다른 프로세스의 cwd 가 그 안(lsof) | 건드리지 않음 | 다른 터미널, 에이전트, 개발 서버가 쓰는 중 |
| 6 | lsof 실패 | 건드리지 않음 | 사용 중인지 모르면 지우지 않는다 |
| 7 | 활성 paseo 워크스페이스가 그 경로를 씀 + 일하는 에이전트 있음 | 건드리지 않음 | 작업 중 |
| 8 | paseo 워크스페이스가 paseo 밖 경로(예: orca 경로)를 씀 | 건드리지 않음 | 두 도구가 얽혀 있어 한쪽만 지우면 꼬인다 |
| 9 | paseo 경로인데 paseo 가 응답하지 않음 (Orca 목록에 있어도) | 건드리지 않음 | 워크스페이스가 있는지 모른다 |
| 10 | Orca 소유(Orca 목록에 있거나 orca 경로)인데 Orca 가 응답하지 않음 | 건드리지 않음 | `orca worktree rm` 을 쓸 수 없다 |
| 11 | orca 경로에 있고 Orca 목록에 없는데, 목록이 잘림 | 건드리지 않음 | 정말 목록에 없는지 모른다 |
| 12 | orca 경로에 있지만 Orca 목록에 없음 | 확인 필요 (git 으로 삭제) | Orca 가 잊은 worktree. orca 명령으로는 지울 수 없다 |
| 13 | `<repo>/.claude/worktrees/` | 확인 필요 (git 으로 삭제) | 데스크톱 앱과 `claude -w` 가 만든다. 세션이 남아 있을 수 있지만, `claude -w` 로 남긴 것은 아무도 정리하지 않는다 |
| 14 | 진행 중인 rebase/merge/cherry-pick/bisect | 확인 필요 | 중간 상태가 사라진다 |
| 15 | 변경 파일, untracked 파일 | 확인 필요 | 커밋 안 한 작업이 사라진다 |
| 16 | 재생성할 수 없는 gitignored 파일(`.env`, 키, 로컬 DB 등) | 확인 필요 | `git worktree remove` 는 `--force` 없이도 ignored 파일을 경고 없이 지운다 |
| 17 | 최근 `GIT_TIDY_RECENT_HOURS`(24시간) 안에 사용 | 확인 필요 | 방금 만들고 잠시 나간 워크트리일 수 있다 |
| 18 | HEAD 가 보호 브랜치에 포함되지 않고, 같은 sha 로 merge 된 PR 도 없음 | 확인 필요 | 진행 중인 작업일 수 있다 |
| 19 | 나머지 | 지워도 됨 | 깨끗하고 끝난 작업 |

12·13번은 다른 이유가 없어도 '확인 필요'다. 여러 이유가 겹치면 모두 표에 적는다.

도구 소유는 경로가 아니라 도구의 답으로 먼저 정한다. Orca 가 `orca worktree list` 에 돌려준 경로는 어디에 있든 Orca 것이다. 예전에는 'Orca 가 응답하는가'만 봐서, Orca 앱을 켰는지에 따라 Orca 가 모르는 worktree 까지 `orca worktree rm` 대상이 됐다(2026-12-02).

Orca 는 Paseo 가 만든 worktree 도 목록에 올린다(2026-12-02 실측: `~/.paseo/worktrees/...` 가 Orca 목록에 있었다). 그러면 소유가 orca 가 되므로, 8·9번은 소유와 상관없이 Paseo 쪽 상태를 먼저 본다. 9번이 없으면 paseo 가 꺼진 세션에서 Paseo 워크스페이스가 쓰는 worktree 가 `orca worktree rm` 대상이 된다.

재생성 가능해서 16번에서 무시하는 경로: `node_modules`, `.next`, `dist`, `build`, `.dart_tool`, `Pods`, `.venv`, `__pycache__`, `coverage`, `target`, `DerivedData` 등(`REGENERABLE`).

삭제 방법: paseo 워크스페이스 → `paseo workspace archive <id>`, Orca 목록에 있는 worktree → `orca worktree rm --worktree path:<p>`, 그 밖(도구가 잊은 worktree 포함) → `git worktree remove <p>`. 변경 파일이 있는 '확인 필요' 항목을 사용자가 고른 경우에만 `--force` 를 붙인다.

## 호출 위치와 상관없이 같은 판정을 내기 위한 장치

스킬은 터미널 CLI, Claude 데스크톱, Paseo, Orca 에서 불린다. 호출 위치마다 PATH 와 켜져 있는 도구가 다르다.

| 차이 | 생기는 일 | 장치 |
|---|---|---|
| GUI 앱이 띄운 세션은 PATH 가 짧다 | lsof(/usr/sbin) 를 못 찾으면 모든 worktree 가 '건드리지 않음'이 된다(PATH=/usr/bin:/bin 에서 실측, 2026-12-02). paseo·gh·orca 를 못 찾으면 '확인 불가'가 된다 | `run()` 이 `EXTRA_PATH`(시스템 sbin, ~/.local/bin, /opt/homebrew/bin, /usr/local/bin 등)를 PATH 뒤에 붙인다 |
| Orca 앱·paseo daemon 이 켜져 있기도 꺼져 있기도 하다 | 꺼져 있으면 그 도구의 worktree 를 판정할 수 없다 | '건드리지 않음'으로 둔다. 켜진 상태에서는 목록에 있는지로 판정한다 |
| 에이전트가 기능 worktree 안에서 돈다 | 자기가 서 있는 worktree 를 지우면 세션이 깨진다 | 2번 규칙. 폴더는 main checkout 이나 다른 세션에서 지우라고 안내하고, 브랜치는 제자리 detach 한 뒤 지운다(현재 브랜치) |
| 스캔이 띄운 프로세스와 파이프라인 형제가 세션의 cwd 를 물려받는다 | `Paseo Helper`·`Orca Agents`·lsof, `scan.py \| grep` 의 zsh·claude 가 '다른 프로세스'로 잡혀 세션 폴더가 사용 중이 됐다(2026-12-07 실측) | lsof 의 부모 pid 로 자기 자손과, 셸의 자손 중 cwd 가 같은 것을 세션으로 센다 |

테스트는 `tests/stubs/` 의 가짜 `orca`·`paseo` 로 각 상태를 흉내 낸다. 실제 명령을 쓰면 앱 상태에 따라 결과가 바뀐다.

## 브랜치 — 로컬 (`judge_branch`)

| 순서 | 상태 | 분류 |
|---|---|---|
| 1 | 기본 브랜치, `main` `master` `dev` `develop` `staging` `qa` `gh-pages` `release/*` `hotfix/*` | 대상 아님 |
| 2 | main checkout 에서 체크아웃 중 | 현재 브랜치 규칙(아래)으로 |
| 2a | 이 세션이 서 있는 워크트리에서 체크아웃 중(다른 프로세스가 함께 써도) | 현재 브랜치 규칙(아래)으로 |
| 3 | 체크아웃한 워크트리가 '건드리지 않음' | 건드리지 않음 |
| 3a | 체크아웃한 워크트리가 '확인 필요' (브랜치 자체는 끝남) | 확인 필요 — 워크트리와 함께 골라야 지워진다 |
| 4 | 보호 브랜치에 포함되거나, 같은 sha 로 merge 된 PR 이 있음(squash·rebase merge 대응) | 지워도 됨 |
| 5 | 다른 곳에 없는 커밋 0 + 최근 24시간 안에 안 씀 | 지워도 됨 |
| 6 | 다른 곳에 없는 커밋 0 + 최근에 만듦 | 확인 필요 |
| 7 | 다른 곳에 없는 커밋 있음 | 확인 필요 |

"다른 곳에 없는 커밋"은 안전한 사본 — 보호 브랜치(로컬·원격)와 자기 upstream 을 뺀 원격 브랜치 — 어디에도 없는 커밋이다.
- 다른 로컬 기능 브랜치는 사본으로 치지 않는다. 같은 커밋을 가리키는 로컬 브랜치 두 개가 서로를 사본으로 삼아 둘 다 '지워도 됨'이 되면, 한 번에 둘 다 지울 때 커밋이 사라진다.
- 자기 upstream 도 뺀다. 원격 브랜치도 같은 실행에서 지워질 수 있기 때문이다.
- "최근"은 브랜치 reflog 의 마지막 항목 시각으로 본다(커밋 시각이 아니다).

## 현재 브랜치 (`mark_current`)

체크아웃 중이라 git 이 그냥은 지우지 않는 브랜치다. 사용자가 이것도 지우되, 지우기 전에 항상 묻기를 원했다(2026-12-07).

| 순서 | 상태 | 분류 |
|---|---|---|
| 1 | 브랜치 자체 판정이 '건드리지 않음'(커밋 비교 실패) | 건드리지 않음 |
| 2 | main checkout: lsof 실패, 진행 중인 rebase·merge | 건드리지 않음 |
| 3 | 세션 워크트리: lock, 진행 중인 rebase·merge | 건드리지 않음 |
| 4 | 나머지 | 확인 필요 + `current` 표시. 커밋 안 한 변경 수와 같은 폴더를 쓰는 다른 프로세스 목록(main checkout 은 안쪽 linked worktree 의 프로세스를 뺌)을 이유에 붙인다. 브랜치 판정 이유(예: main 에 포함됨)도 그대로 붙인다 |

끝난 브랜치여도 '지워도 됨'으로 두지 않는다. '모두 지우기'에 섞여 사용자가 서 있는 checkout 의 브랜치가 사라지면 안 되기 때문이다.

다른 브랜치로 바꾸지 않는다(2026-12-07 사용자 요청: 브랜치 이동 없이 바로 지우기). 예전에는 main checkout 을 기본 브랜치로 바꾸고 pull 했다. 지금은 main checkout 과 세션 워크트리 모두 그 자리에서 HEAD 만 detach 한다. 그래서 기본 브랜치를 몰라도 지울 수 있다.

커밋 안 한 변경은 막지 않고 질문에서 사용자가 정한다(2026-12-07 사용자 요청). 제자리 detach 는 파일을 바꾸지 않아 변경이 그대로 남는다. 다만 아직 작업 중일 수 있으므로 변경 수를 질문에 쓴다. 스캔 뒤 변경 수가 바뀌면 apply 가 건너뛴다. untracked 파일은 detach 와 상관없어 세지 않는다.

같은 폴더를 쓰는 다른 프로세스도 막지 않고 질문에서 사용자가 정한다(2026-12-08 사용자 요청). 예전에는 막았다. 그런데 작업을 끝낸 세션에서 부르면 `flutter run` 이 띄운 adb 서버가 폴더를 cwd 로 잡고 있었다. adb 는 부모가 launchd(pid 1)라 세션 자손으로 잡히지 않는다. 그래서 PR 이 merge 된 브랜치도 '건드리지 않음'이 됐다. 제자리 detach 는 파일을 바꾸지 않아 adb·node 같은 프로세스는 깨지지 않는다. 위험은 그 폴더에서 커밋하는 프로세스(다른 세션, 에디터)뿐이다. 그 프로세스의 다음 커밋은 브랜치 없이 쌓인다. claude 가 `node` 로 보이기도 해서 이름으로 가려낼 수 없다. 그래서 목록과 위험을 질문에 쓴다. 스캔 뒤 새 종류의 프로세스(명령 이름 기준)가 생기면 apply 가 건너뛴다. pid 로 비교하지 않는 이유는, 잠깐 뜨는 node·git 이 매번 다른 pid 로 잡혀 이미 본 종류인데도 건너뛰게 되기 때문이다.

`git update-ref -d refs/heads/<b>` 로 ref 만 지우는 방법은 쓰지 않는다. HEAD 가 없는 브랜치를 가리키게 되어 `No commits yet` 상태가 되고, 그 상태의 커밋은 부모가 없는 새 이력이 된다(2026-12-07 실측).

삭제 순서(`apply.py`, `--current` 에 id 가 있을 때만):
1. trash ref 를 만든다
2. `git switch --detach`(시작점 없음)로 그 자리에서 HEAD 를 detach 한다. 파일·index·커밋 안 한 변경은 그대로다. 세션 워크트리의 폴더는 남긴다
3. 보통 브랜치처럼 `branch -d`(거부되면 `-D`)와 원격 삭제를 한다

## 브랜치 — 원격 (`judge_remote`)

브랜치 항목을 지울 때 함께 판정한다. 원격만 따로 지우는 경로는 없다.

| 순서 | 상태 | 원격 처리 |
|---|---|---|
| 1 | upstream 없음 / 원격에 이미 없음 | 해당 없음 |
| 2 | fetch 실패 | 남김 |
| 3 | 원격 브랜치 이름이 보호 브랜치 | 남김 |
| 4 | GitHub 저장소인데 gh 조회 실패 | 남김 |
| 5 | 열린 PR 의 head 이거나 base | 남김 |
| 6 | 원격 추적 ref reflog 에 `update by push` 없음 | 남김 (다른 사람 브랜치일 수 있음) |
| 7 | 원격 tip 이 보호 브랜치에 포함되지 않고, 같은 sha 로 merge 된 PR 도 없음 | 남김 |
| 8 | 나머지 | 함께 지움 (`git push --force-with-lease=refs/heads/<b>:<스캔 때 tip> <remote> --delete <b>`) |

GitHub 이 아닌 원격(사내 git 서버, 로컬 bare 저장소)은 PR 시스템이 없으므로 4·5번을 건너뛰고 7번의 "보호 브랜치 포함" 증거만 쓴다.

## 복구

지운 브랜치는 `refs/git-tidy/trash/<YYYYMMDD>/<브랜치>` 에 30일 남는다.

```
git branch <브랜치> refs/git-tidy/trash/<날짜>/<브랜치>       # 로컬 복구
git push origin refs/git-tidy/trash/<날짜>/<브랜치>:refs/heads/<브랜치>   # 원격 복구
git for-each-ref refs/git-tidy/trash/                        # 보관 목록
```

워크트리 디렉터리 자체(커밋 안 한 파일, ignored 파일)는 복구할 수 없다. 그래서 그런 것이 있으면 '확인 필요'로 올린다.
