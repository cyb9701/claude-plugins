# Trunk-Based Development 전환 규칙

Git Flow에서 Trunk-Based Development(TBD)로 옮길 때 팀이 정할 규칙의 템플릿입니다. `<...>`는 프로젝트에 맞게 채우세요.

- 코드 리뷰 계층 플레이북은 PR을 merge하기 전까지를 다룹니다(플레이북 6.6). 이 문서는 브랜치, 배포, 출시, hotfix를 다룹니다.
- PR 템플릿(플레이북 2.3), merge 명령 `scripts/merge-pr.sh`(플레이북 5.3), commit 규칙(플레이북 1.6, `templates/CLAUDE.md`의 "commit" 절)은 플레이북의 것을 씁니다. 이 문서는 다시 적지 않습니다.
- 이 문서의 "N절"은 이 문서의 절입니다. 플레이북의 절은 "플레이북 N.N"으로 씁니다.

---

## 전체 흐름

모바일 앱에서 `release/x.y` 형식을 쓰는 예입니다. 각 단계의 규칙은 2절(브랜치), 6절(배포), 7절(출시와 hotfix)에 있습니다. 그림의 원본은 [assets/trunk-release-flow.svg](assets/trunk-release-flow.svg)입니다. 프로젝트에 맞게 고치세요.

![Trunk 기반 앱 출시 흐름. 작업은 PR로 main에 merge하고 merge마다 내부 빌드를 배포합니다. 출시 며칠 전 작업 D 커밋에서 release/1.5를 자르고 v1.5.0-rc.1로 베타 빌드를 만듭니다. QA 버그는 main에서 고치고 release로 cherry-pick PR을 넣은 뒤 rc.2로 다시 빌드합니다. QA를 통과한 빌드를 심사에 제출하고, 승인되면 같은 커밋에 v1.5.0 태그를 붙입니다. 출시 후 버그는 main에서 고치고 cherry-pick PR로 넣은 뒤 v1.5.1-rc.1로 바로 심사에 제출하고, 승인되면 v1.5.1 태그를 붙입니다. release 브랜치는 main으로 merge하지 않습니다.](assets/trunk-release-flow.svg)

---

## 1. 기본 원칙

1. `main`은 항상 배포할 수 있는 상태로 둡니다.
2. 작업 브랜치는 `main`에서 자릅니다. 보통 하루 안에 merge하고, 길어도 2일을 넘기지 않습니다.
3. 저장소의 활성 브랜치는 `main`과 출시 브랜치를 포함해 3개 이하로 둡니다.
4. `develop` 브랜치와 code freeze는 없습니다.
5. PR은 작게 유지합니다. 기준은 `<400>`줄 이내입니다. 이 값은 팀 관례이고 출처는 없습니다.

근거:
- [DORA: Trunk-based development](https://dora.dev/capabilities/trunk-based-development/) — 활성 브랜치 3개 이하, 하루 한 번 이상 trunk에 merge, code freeze 없음
- [trunkbaseddevelopment.com](https://trunkbaseddevelopment.com/) — 코드는 언제든 출시할 수 있는 상태
- [trunkbaseddevelopment.com: Short-lived feature branches](https://trunkbaseddevelopment.com/short-lived-feature-branches/) — 브랜치는 2일 정도까지

## 2. 브랜치

| 종류 | 이름 | 기준 |
|---|---|---|
| 작업 | `feat/<설명>`, `fix/<설명>`, `chore/<설명>` | `main` |
| 출시 | `release/<major>.<minor>` 또는 `release/<major>.<minor>.<patch>` | `main` 또는 이전 출시 태그 |

- 출시 브랜치에는 `main`에서 cherry-pick한 커밋만 PR로 넣습니다(예외: 7절). 버전 올림 커밋도 넣지 않습니다. 버전은 태그로 정합니다(6절).
- 출시 브랜치는 `main`으로 merge하지 않습니다.
- 출시 브랜치는 출시하기 며칠 전에 자릅니다. `main`의 최신 커밋에 넣고 싶지 않은 작업이 있으면 그 전의 green 커밋에서 자릅니다.
- 출시 브랜치 이름은 두 형식 중 하나를 고르세요.
  - `release/1.5`: 한 브랜치에서 `v1.5.0`, `v1.5.1`을 차례로 출시합니다.
  - `release/1.5.1`: 출시마다 브랜치를 새로 만듭니다. `release/1.5.1`은 `v1.5.0` 태그에서 자릅니다.
- 다음 출시 뒤에 출시 브랜치를 삭제합니다. 삭제하기 전에 출시한 커밋에 태그가 있는지 확인합니다.

근거:
- [trunkbaseddevelopment.com: Branch for release](https://trunkbaseddevelopment.com/branch-for-release/) — "Cherry-picks from the trunk to branch ONLY", "Release branches are not merged back into trunk", 출시 며칠 전에 자름, known-good 커밋에서 자를 수 있음, 같은 브랜치에서 point release 가능, 삭제 전에 태그를 만듦
- [Microsoft: Release Flow](https://devblogs.microsoft.com/devops/release-flow-how-we-do-branching-on-the-vsts-team/) — 출시 브랜치 이름의 예: `releases/M129`

## 3. Merge 방식

PR은 squash merge로만 넣습니다. PR 하나가 커밋 하나가 됩니다. 그래서 cherry-pick과 revert를 커밋 하나로 할 수 있습니다.

- merge는 `scripts/merge-pr.sh <번호>`로 합니다. 인자가 없으면 `--squash --delete-branch`로 merge합니다. 플레이북 2.2는 `--merge`도 허용하지만, 이 규칙에서는 10절의 전환 merge에만 씁니다.
- 저장소 설정 (10절을 끝낸 뒤에 하세요):
  - `Allow squash merging`을 켭니다. 기본 커밋 메시지는 PR 제목과 커밋 내용으로 정합니다. 커밋이 하나인 PR도 제목이 PR 제목이 되고, 본문에 커밋 메시지(`Verification:`, `(cherry picked from commit …)` 줄)가 남습니다.
  - `Allow merge commits`와 `Allow rebase merging`을 끕니다.
  - `Automatically delete head branches`를 켭니다.
  - ruleset을 쓸 수 있는 저장소(공개 저장소, 또는 유료 요금제의 비공개 저장소)만 `main`의 ruleset에 `Require linear history`를 넣습니다. GitHub Free의 비공개 저장소는 ruleset을 쓸 수 없습니다(플레이북 2.2).

```bash
# squash 기본 메시지를 "PR 제목 + 커밋 내용"으로 정합니다.
gh api -X PATCH repos/<owner>/<repo> \
  -f squash_merge_commit_title=PR_TITLE \
  -f squash_merge_commit_message=COMMIT_MESSAGES
```

근거:
- [GitHub: Configuring commit squashing](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/configuring-commit-squashing-for-pull-requests) — 기본값은 커밋이 1개면 그 커밋의 제목과 메시지
- [GitHub REST: Update a repository](https://docs.github.com/en/rest/repos/repos#update-a-repository) — `squash_merge_commit_title`, `squash_merge_commit_message`
- [GitHub: Configuring commit merging](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/configuring-commit-merging-for-pull-requests), [Configuring commit rebasing](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/configuring-commit-rebasing-for-pull-requests)
- [GitHub: Automatic deletion of branches](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-the-automatic-deletion-of-branches)
- [GitHub: Available rules for rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets) — linear history는 squash나 rebase merge를 허용해야 쓸 수 있음
- [gh pr merge](https://cli.github.com/manual/gh_pr_merge)

## 4. PR 제목

Conventional Commits 형식을 씁니다. squash 커밋의 제목이 됩니다(3절의 설정).

```text
<type>(<scope>): <요약>
```

| type | 쓰는 경우 | SemVer |
|---|---|---|
| `feat` | 기능 추가 | MINOR |
| `fix` | 버그 수정 | PATCH |
| `perf`, `refactor`, `test`, `docs`, `chore`, `ci`, `build` | 그 밖의 변경 | 없음 |
| `revert` | 되돌리기 | 명세가 정하지 않음 |

- 호환성을 깨는 변경은 `feat!:`처럼 `!`를 붙이거나 footer에 `BREAKING CHANGE:`를 씁니다. MAJOR를 올립니다.
- 예: `fix(auth): 토큰이 만료되면 로그인 화면으로 이동`
- PR 제목에 버전을 쓰지 않습니다. PR을 만들 때는 어느 출시에 들어갈지 아직 모르기 때문입니다. 넣을 출시는 GitHub milestone으로 표시합니다. 예: hotfix PR에 milestone `v1.5.1`
- Claude가 PR을 열 때 이 형식을 쓰게 하려면 프로젝트 `CLAUDE.md`의 "PR 작성" 절에 아래 줄을 넣으세요.

```markdown
- PR 제목은 `<type>(<scope>): <요약>` 형식으로 쓴다. type은 feat, fix, perf, refactor, test, docs, chore, ci, build, revert 중 하나다. 버전은 쓰지 않는다.
```

근거:
- [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/)
- [GitHub: About milestones](https://docs.github.com/en/issues/using-labels-and-milestones-to-track-work/about-milestones)

## 5. 미완성 기능 (선택: feature flag)

TBD는 미완성 기능도 `main`에 넣습니다. 그래서 사용자에게 숨기는 방법이 필요합니다. feature flag는 그 방법 중 하나이고, 필수가 아닙니다.

flag를 쓰지 않을 때:
- 작업을 나눠서 PR 하나하나가 그 자체로 완성되게 합니다. 예: API 클라이언트 → 화면 → 진입 버튼 순서로 넣습니다. 진입 버튼을 넣기 전까지 사용자는 기능을 볼 수 없습니다.
- 기존 코드를 바꿀 때는 branch by abstraction을 씁니다. 새 구현을 추상 계층 뒤에 만들고, 마지막 PR에서 연결을 바꾼 뒤 이전 구현과 추상 계층을 삭제합니다.

flag를 쓸 때:
- 기본값은 off로 merge합니다.
- 기능을 모두에게 공개하면 `<2>`주 안에 flag와 이전 코드를 삭제합니다.

근거:
- [trunkbaseddevelopment.com](https://trunkbaseddevelopment.com/) — feature flag와 branch by abstraction을 함께 쓸 기법으로 소개
- [trunkbaseddevelopment.com: Branch by abstraction](https://trunkbaseddevelopment.com/branch-by-abstraction/)
- [Martin Fowler: Feature Toggles (Pete Hodgson)](https://martinfowler.com/articles/feature-toggles.html) — release toggle은 보통 1–2주를 넘기지 않음

## 6. 배포

해당하는 쪽 하나를 남기고, 채널과 도구는 프로젝트에 맞게 고치세요.

**웹·서버**

| 채널 | 언제 | 방식 |
|---|---|---|
| staging | `main`에 merge할 때마다 | 자동 배포 |
| production | `main`에 `vX.Y.Z` 태그를 붙일 때 | 태그로 배포 |

웹·서버는 출시 브랜치 없이 운영할 수 있습니다. 문제가 생기면 revert하고 다시 배포합니다.

**모바일 앱**

| 채널 | 언제 | 예 |
|---|---|---|
| 내부 | `main`에 merge할 때마다 | TestFlight 내부 테스터, Google Play 내부 테스트 |
| 베타 | 출시 브랜치에 RC 태그(`v*-rc.*`)를 붙일 때 | TestFlight 외부 테스터, Google Play 비공개·공개 테스트 |
| 스토어 | QA를 통과한 RC 빌드를 심사에 제출하고 승인될 때 | App Store, Google Play. 업데이트는 단계적 출시. 첫 출시에는 단계적 출시를 쓸 수 없습니다. |

- hotfix는 베타와 QA를 생략하고 RC 빌드를 바로 심사에 제출할 수 있습니다(7절).
- **버전:** 출시 빌드는 태그에서 `v`와 `-rc.N`을 뗀 값을 씁니다. `main`의 내부 빌드는 다음 출시 버전을 씁니다. 예: `release/1.5`를 자른 뒤의 `main` 빌드는 `1.6.0`
- **빌드 번호:** CI의 전역 카운터 하나에서 받습니다. 채널과 브랜치가 달라도 번호가 겹치지 않고 계속 커집니다.
- **정식 태그:** `v1.5.0`은 승인된 RC와 같은 커밋에 붙이는 표시입니다. 이 태그로 다시 빌드하지 않습니다.

```bash
# 예: 태그 v1.5.0-rc.2, CI 빌드 번호 408
TAG=v1.5.0-rc.2
NAME=${TAG#v}; NAME=${NAME%%-*}          # 1.5.0
flutter build ipa       --build-name="$NAME" --build-number=408
flutter build appbundle --build-name="$NAME" --build-number=408
```

근거:
- [TestFlight](https://developer.apple.com/testflight/) — 내부 테스터와 외부 테스터. 외부 그룹에 넣은 빌드는 TestFlight App Review로 자동 제출됨
- [Google Play: 테스트 트랙](https://support.google.com/googleplay/android-developer/answer/9845334) — 내부, 비공개, 공개 테스트
- [App Store Connect: 단계적 출시](https://developer.apple.com/help/app-store-connect/update-your-app/release-a-version-update-in-phases) — 업데이트를 7일에 걸쳐 출시
- [Google Play: 단계적 출시](https://support.google.com/googleplay/android-developer/answer/6346149) — 사용자 비율을 정해서 올림. 첫 출시에는 쓸 수 없음
- [Android: 앱 버전 관리](https://developer.android.com/studio/publish/versioning) — `versionCode`는 출시마다 더 커야 하고, 쓴 값은 다시 쓸 수 없음
- [Apple TN2420: Version Numbers and Build Numbers](https://developer.apple.com/library/archive/technotes/tn2420/_index.html) — 빌드 번호는 버전 안에서 고유하고 오름차순
- [Flutter: Android 배포](https://docs.flutter.dev/deployment/android), [Flutter: iOS 배포](https://docs.flutter.dev/deployment/ios) — `--build-name`, `--build-number`

## 7. 출시와 hotfix

버전은 SemVer(`MAJOR.MINOR.PATCH`)를 씁니다. 베타 빌드에는 `v1.5.0-rc.1`처럼 pre-release 태그를 붙입니다. 단계 번호는 맨 위 그림의 ①–⑤와 같습니다.

**cherry-pick PR** (출시와 hotfix에서 함께 씁니다)

```bash
git fetch origin
git switch -c fix/1.5-<설명> origin/release/1.5
git cherry-pick -x <main의 squash 커밋>     # 충돌을 풀었으면 "(cherry picked from commit …)" 줄을 직접 씁니다.
git push -u origin HEAD
gh pr create --base release/1.5 --title "<원래 PR 제목>" --body-file <파일>
scripts/merge-pr.sh <번호>
```

옮긴 커밋은 새 SHA를 가집니다. 어느 출시에 들어갔는지는 아래 순서로 확인합니다.

```bash
git log --oneline --grep="cherry picked from commit <main의 SHA>" origin/release/1.5   # 새 SHA
git tag --contains <새 SHA>                                                          # 들어간 출시 태그
```

**출시** (①–④)
1. 작업 브랜치를 PR로 `main`에 merge합니다. merge마다 내부 빌드가 나갑니다.
2. 출시 며칠 전에 green 커밋에서 `release/1.5`를 자릅니다.
3. 그 커밋에 `v1.5.0-rc.1` 태그를 붙이고 베타 채널에 배포합니다.
4. QA 버그는 `main`에서 먼저 고치고, cherry-pick PR로 출시 브랜치에 넣습니다.
5. rc 번호를 올린 태그(`v1.5.0-rc.2`)를 붙이고 다시 QA합니다.
6. QA를 통과한 RC 빌드를 심사에 제출합니다. 거절되면 4번부터 반복합니다.
7. 승인되면 그 RC와 같은 커밋에 `v1.5.0` 태그를 붙이고 출시합니다.

**hotfix** (⑤)
1. `main`에서 먼저 고치고 merge합니다. PR에 milestone `v1.5.1`을 붙입니다.
2. cherry-pick PR로 출시 브랜치에 넣습니다. `release/1.5.1` 형식이면 `v1.5.0` 태그에서 `release/1.5.1`을 먼저 자릅니다.
3. `v1.5.1-rc.1` 태그를 붙이고 빌드해서 바로 심사에 제출합니다. 베타와 QA는 생략합니다.
4. 승인되면 같은 커밋에 `v1.5.1` 태그를 붙이고 출시합니다.

**예외:** `main`에서 버그를 재현할 수 없을 때만 출시 브랜치를 대상으로 바로 고치는 PR을 엽니다. 예: 리팩터링으로 그 코드가 `main`에서 없어졌을 때

근거:
- [Semantic Versioning 2.0.0](https://semver.org/) — pre-release는 `-` 뒤에 붙임(예: `1.0.0-rc.1`)
- [trunkbaseddevelopment.com: Branch for release](https://trunkbaseddevelopment.com/branch-for-release/) — trunk에서 먼저 고치고 cherry-pick. trunk에서 재현할 수 없을 때만 반대로 함
- [Microsoft: Release Flow](https://devblogs.microsoft.com/devops/release-flow-how-we-do-branching-on-the-vsts-team/) — master에 먼저 넣고 출시 브랜치로 cherry-pick. master에 맞지 않는 변경만 예외
- [git cherry-pick](https://git-scm.com/docs/git-cherry-pick) — `-x`는 충돌 없이 cherry-pick했을 때만 줄을 붙임
- [git log](https://git-scm.com/docs/git-log), [git tag](https://git-scm.com/docs/git-tag)

## 8. `main`이 깨졌을 때

1. 원인 커밋을 먼저 revert합니다. 고치는 작업은 그 뒤에 합니다.
2. revert는 발견한 사람이 바로 합니다. 이 항목은 팀 규칙입니다.
3. revert PR의 제목은 `revert: <원래 PR 제목>`으로 씁니다. footer에 `Refs: <되돌린 SHA>`를 씁니다.

근거:
- [trunkbaseddevelopment.com: Fast green builds](https://trunkbaseddevelopment.com/fast-green-builds/) — trunk를 깨는 커밋은 빨리 revert함
- [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/) — `revert` type과 `Refs:` footer의 예

## 9. DB·API 변경

이전 버전과 새 버전이 같은 DB와 API를 함께 씁니다. 모바일 앱은 구버전이 오래 남습니다. 그래서 호환성을 깨는 변경은 세 단계로 나눕니다. 단계마다 PR을 하나 이상 만듭니다.

1. **expand**: 새 필드를 추가합니다. 이전 필드는 그대로 둡니다.
2. **migrate**: 코드와 데이터를 새 필드로 옮깁니다.
3. **contract**: 이전 필드를 쓰는 곳이 없어지면 삭제합니다.

근거:
- [Martin Fowler: Parallel Change](https://martinfowler.com/bliki/ParallelChange.html)

## 10. Git Flow에서 옮기는 순서

3절의 저장소 설정보다 먼저 하세요. 설정을 먼저 하면 `develop`을 merge commit으로 merge할 수 없습니다. 그러면 4번의 확인이 항상 실패합니다.

1. 끝난 feature 브랜치만 `develop`에 merge합니다. 진행 중인 브랜치는 전환 뒤에 `main` 기준으로 rebase합니다.
2. 진행 중인 `release/*`, `hotfix/*`는 기존 방식으로 끝냅니다.
3. `develop` → `main` PR을 열고 merge commit으로 merge합니다: `scripts/merge-pr.sh <번호> --merge`
4. `git fetch origin && git log origin/main..origin/develop`의 출력이 비어 있는지 확인합니다. 비어 있지 않으면 `develop`을 삭제하지 마세요. `develop`에만 있는 커밋을 잃습니다.
5. `develop`의 보호 규칙을 지우고 `develop`을 삭제합니다.
6. 3절의 저장소 설정을 합니다.

근거:
- [git log](https://git-scm.com/docs/git-log) — `A..B`는 B에는 있고 A에는 없는 커밋

## 11. 팀이 정할 값

| 항목 | 선택지 | 제안 |
|---|---|---|
| 출시 브랜치 이름 (2절) | `release/x.y` / `release/x.y.z` | `release/x.y` |
| 배포 (6절) | 웹·서버 / 모바일 앱 | 프로젝트에 맞게 |
| PR 크기 (1절) | 200–500줄 | 400줄 |
| feature flag (5절) | 쓰지 않음 / 씀 | 쓰지 않음 |

## 12. 확인하지 못한 것

- 이 규칙을 실제 프로젝트에 적용해서 실행하지 않았습니다.
- `scripts/merge-pr.sh`는 `gh pr merge`로 merge합니다. gh는 `--subject`가 없으면 제목을 보내지 않고 GitHub의 기본값을 씁니다. API로 merge할 때 3절의 squash 기본 메시지 설정을 따르는지는 문서에서 찾지 못했습니다. 처음 merge한 뒤 `git log -1 origin/main`으로 제목이 PR 제목인지 확인하세요. 다르면 `scripts/merge-pr.sh <번호> --squash --delete-branch --subject "<PR 제목> (#<번호>)"`로 제목을 넘기세요.
- release 브랜치를 대상으로 한 PR에서 플레이북의 CI와 리뷰 workflow가 실행되는지는 workflow 파일을 읽어서 판단했습니다. 네 workflow 모두 `pull_request`에서 PR의 base를 기준으로 실행합니다. 실제로 실행하지는 않았습니다.
- `flutter build`의 `--build-name`, `--build-number`는 문서로만 확인했습니다. 실행하지 않았습니다.
