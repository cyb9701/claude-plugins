# Trunk-Based Development 전환 규칙

Git Flow에서 Trunk-Based Development(TBD)로 옮길 때 쓰는 규칙의 템플릿입니다.

- 모든 규칙에는 출처를 붙였습니다. 출처가 없는 값은 "사용자 결정"으로 표시했습니다. 정하지 않은 값은 `<…>`로 남겼습니다. 결정의 목록은 14절에 있습니다.
- TBD에는 표준 기관의 문서가 없습니다. 이 문서는 [DORA](https://dora.dev/capabilities/trunk-based-development/)와 [trunkbaseddevelopment.com](https://trunkbaseddevelopment.com/)(이하 "TBD 사이트")을 TBD의 근거로 씁니다.
- 코드 리뷰 계층 플레이북은 PR을 merge하기 전까지를 다룹니다(플레이북 6.6). PR 템플릿(플레이북 2.3), `scripts/merge-pr.sh`(플레이북 5.3), commit 규칙(플레이북 1.6)은 플레이북을 따릅니다.
- "N절"은 이 문서의 절입니다. 플레이북의 절은 "플레이북 N.N"으로 씁니다.

---

## 전체 흐름

14절의 결정을 넣은 예입니다. 출시 방법은 Branch for release(3절), 출시 브랜치는 `release/x.y` 형식입니다. 그림의 원본은 [assets/trunk-release-flow.svg](assets/trunk-release-flow.svg)입니다.

![Trunk 기반 앱 출시 흐름. 작업은 PR로 main에 merge하고 merge마다 내부 빌드를 배포합니다. 출시 며칠 전 작업 D 커밋에서 release/1.5를 자르고 v1.5.0-rc.1로 베타 빌드를 만듭니다. QA 버그는 main에서 고치고 release로 cherry-pick PR을 넣은 뒤 rc.2로 다시 빌드합니다. QA를 통과한 빌드를 심사에 제출하고, 승인되면 같은 커밋에 v1.5.0 태그를 붙입니다. 출시 후 버그는 main에서 고치고 cherry-pick PR로 넣은 뒤 v1.5.1-rc.1로 바로 심사에 제출하고, 승인되면 v1.5.1 태그를 붙입니다. release 브랜치는 main으로 merge하지 않습니다.](assets/trunk-release-flow.svg)

---

## 1. TBD의 규칙

1. 저장소의 활성 브랜치는 3개 이하로 둡니다.
2. 하루에 한 번 이상 trunk(`main`)에 merge합니다.
3. code freeze와 통합 기간을 두지 않습니다.
4. 작업은 작은 단위로 나눕니다.
5. 작업 브랜치는 개발자 한 명(또는 한 쌍)이 하나만 열고, 2일 안에 merge하고 삭제합니다.

근거:
- DORA: "Have three or fewer active branches in the application's code repository. Merge branches to trunk at least once a day. Don't have code freezes and don't have integration phases." / "each developer divides their own work into small batches" / "branches in trunk-based development typically last no more than a few hours"
- TBD 사이트 홈: "all team members commit to trunk at least once every 24 hours. This ensures the codebase is always releasable on demand"
- [TBD 사이트: Short-lived feature branches](https://trunkbaseddevelopment.com/short-lived-feature-branches/): "the branch should only last a couple of days. Any longer than two days, and there is a risk of the branch becoming a long-lived feature branch" / "a developer (or pair) should have only one short-lived feature branch in flight"

## 2. trunk에 넣는 방법

### trunk의 뜻

TBD 사이트는 trunk를 개발자 모두가 함께 작업하는 **하나의 브랜치**로 정의합니다. Git에서는 2020년부터 이 브랜치를 `main`이라고 부릅니다. 그 전에는 `master`라고 불렀습니다. DORA도 trunk를 main 또는 mainline과 같은 것으로 적습니다.

> "A source-control branching model, where developers collaborate on code in a single branch called 'trunk'* and resist any pressure to create other long-lived development branches by employing documented techniques."
>
> "\* main for the Git community since 2020 (master with unsavory connotations before)"
> — TBD 사이트

> "trunk (also known as main or mainline)"
> — DORA

이 문서에서 trunk는 `main`입니다.

### 방법

TBD 사이트는 세 가지 방법을 적습니다.

| 방법 | TBD 사이트의 규모 |
|---|---|
| trunk에 직접 커밋 | 활성 커미터 1–100명 |
| 짧은 feature 브랜치 + PR | 2–1000명 |
| 커밋 전 patch 리뷰 | 2–40,000명 |

이 문서는 **짧은 feature 브랜치 + PR**을 씁니다. 플레이북의 계층 2–5(CI, AI 리뷰, 보안 리뷰, merge gate)는 PR에서 실행됩니다.

근거:
- [TBD 사이트: Introduction](https://trunkbaseddevelopment.com/) — trunk의 정의
- [DORA: Trunk-based development](https://dora.dev/capabilities/trunk-based-development/) — "trunk (also known as main or mainline)"
- [TBD 사이트: Styles and trade-offs](https://trunkbaseddevelopment.com/styles/)
- [GitHub: GitHub flow](https://docs.github.com/en/get-started/using-github/github-flow) — 브랜치 생성 → 변경 → PR → 리뷰 → merge → 브랜치 삭제

## 3. 출시 방법

TBD 사이트는 출시 빈도로 두 방법을 나눕니다.

| 방법 | 쓰는 팀 | 출시 브랜치 | 버그 수정 |
|---|---|---|---|
| Release from trunk | 아주 자주 출시하는 팀 | 없음 | trunk에서 고치고 다시 출시(roll forward) |
| Branch for release | 하루 한 번 이하로 출시하는 팀 | 있음 | trunk에서 고치고 출시 브랜치로 cherry-pick |

- 이 프로젝트의 방법: `<Release from trunk / Branch for release>`
- Release from trunk를 고르면 4절의 출시 브랜치와 9절을 쓰지 않습니다.
- trunk의 태그에서 출시하고, 출시 뒤에 버그가 생겼을 때만 그 태그에서 출시 브랜치를 자르는 방법도 있습니다(TBD 사이트: Tag instead of branch). 그때는 9절의 hotfix만 씁니다.
- TBD 사이트는 Release from trunk 팀이 버전 번호 대신 커밋 번호나 날짜와 시간을 쓸 가능성이 높다고 씁니다.

근거:
- [TBD 사이트: Release from trunk](https://trunkbaseddevelopment.com/release-from-trunk/): "Teams with a very high release cadence do not need (and cannot use) release branches at all." / "Teams with one release a day (or less) might still make a branch, to cherry-pick the bug-fix to and release from" / "roll forward and fix the bug on the trunk"
- [TBD 사이트: Branch for release](https://trunkbaseddevelopment.com/branch-for-release/)

## 4. 브랜치

**작업 브랜치**
- 이름은 짧고 무엇을 하는지 알 수 있게 씁니다. 예: `increase-test-timeout`
- merge한 뒤 삭제합니다. `scripts/merge-pr.sh`는 인자가 없으면 `--delete-branch`로 merge합니다.

**출시 브랜치** (Branch for release)
- 이름: `release/x.y` 또는 `release/x.y.z` (사용자 결정). 다른 프로젝트의 예: `releases/M129`(Microsoft), `releases/19.1.x`(React), `release-1.38`(Kubernetes), `release-branch.go1.27`(Go)
- 출시하기 며칠 전에 자릅니다. trunk의 최신 커밋에 넣고 싶지 않은 작업이 있으면 그 전의 known-good 커밋에서 자릅니다.
- trunk에서 cherry-pick한 커밋만 넣습니다. 출시 브랜치는 trunk로 merge하지 않습니다.
- 같은 출시 브랜치에서 point release(예: `1.5.1`)를 낼 수 있습니다.
- 다음 출시 브랜치의 출시가 끝난 뒤에 삭제합니다. 삭제하기 전에 출시한 커밋에 태그를 만듭니다.

근거:
- GitHub flow: "A short, descriptive branch name" / "After you merge your pull request, delete your branch"
- TBD 사이트 Branch for release: "Cherry-picks from the trunk to branch ONLY" / "Release branches are not merged back into trunk" / "a few days before the release" / "a known-good SHA" / "a point release from the same branch is fine" / "usually when releases from succeeding release branches have gone live" / "a tag needs to be created from the released commit before deleting the release branch"
- 브랜치 이름의 예: [Microsoft Release Flow](https://devblogs.microsoft.com/devops/release-flow-how-we-do-branching-on-the-vsts-team/), [React](https://github.com/facebook/react/blob/main/scripts/release/README.md), [Kubernetes](https://github.com/kubernetes/community/blob/main/contributors/devel/sig-release/cherry-picks.md), [Go](https://go.dev/wiki/MinorReleases)

## 5. Merge 방식

PR은 squash merge로 넣습니다. PR 하나가 커밋 하나가 됩니다(사용자 결정).

- merge는 `scripts/merge-pr.sh <번호>`로 합니다. 인자가 없으면 `--squash --delete-branch`를 씁니다. 플레이북 2.2는 `--merge` 같은 다른 방식도 인자로 받습니다.

### GitHub 저장소의 PR 설정 (권장)

Git Flow에서 옮기는 중이면 12절의 1–7번을 끝내기 전에 이 설정을 하지 마세요. `Allow merge commits`를 끄면 12절 2번의 merge를 할 수 없습니다.

저장소의 Settings → General → Pull Requests를 아래 값으로 맞추는 것을 권장합니다(사용자 결정).

| 설정 | 권장값 | 이유 |
|---|---|---|
| `Allow merge commits` | 끔 | PR 하나를 커밋 하나로 남깁니다. |
| `Allow squash merging` | 켬 | 이 문서의 merge 방식입니다. |
| `Default commit message` (squash) | `Pull request title and commit details` | PR 제목이 항상 `main`의 커밋 제목이 됩니다(6절). `Default message`는 커밋이 1개인 PR에서 PR 제목 대신 그 커밋의 제목을 씁니다. |
| `Allow rebase merging` | 끔 | 브랜치의 커밋이 `main`에 하나씩 들어가는 것을 막습니다. |

같은 값을 명령으로 넣을 수 있습니다. 저장소의 admin 권한이 필요합니다.

```bash
# PR_TITLE + COMMIT_MESSAGES 가 화면의 "Pull request title and commit details" 입니다.
gh api -X PATCH repos/<owner>/<repo> \
  -F allow_merge_commit=false \
  -F allow_squash_merge=true \
  -F allow_rebase_merge=false \
  -f squash_merge_commit_title=PR_TITLE \
  -f squash_merge_commit_message=COMMIT_MESSAGES
```

함께 하는 설정:

- `Automatically delete head branches`를 켭니다.
- ruleset을 쓸 수 있는 저장소만 `Require linear history`를 넣습니다. GitHub Free의 비공개 저장소는 ruleset을 쓸 수 없습니다(플레이북 2.2). 이 규칙은 squash나 rebase merge를 허용해야 쓸 수 있습니다.

근거:
- [GitHub: Configuring commit squashing](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/configuring-commit-squashing-for-pull-requests): "The default message uses the commit title and message if the pull request contains only 1 commit" / "You can also choose to use just the pull request title, the pull request title and commit details, or the pull request title and description."
- [GitHub REST: Update a repository](https://docs.github.com/en/rest/repos/repos#update-a-repository): `PR_TITLE` "default to the pull request's title", `COMMIT_MESSAGES` "default to the branch's commit messages"
- [GitHub: Configuring commit merging](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/configuring-commit-merging-for-pull-requests), [Configuring commit rebasing](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/configuring-commit-rebasing-for-pull-requests), [Automatic deletion of branches](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-the-automatic-deletion-of-branches), [Available rules for rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets)
- [gh pr merge](https://cli.github.com/manual/gh_pr_merge)

## 6. PR 제목

- 형식: `<형식>`. squash merge에서는 PR 제목이 `main`의 커밋 제목이 됩니다(5절의 설정).
- PR 제목에 버전을 쓰지 않습니다(사용자 결정).
- 출시 브랜치에 넣을 PR은 라벨로 표시합니다(사용자 결정). 라벨은 버전이 아니라 역할로 부르는 두 개로 고정합니다. 버전마다 라벨을 만들면 출시할 때마다 라벨이 늘어납니다.

| 라벨 | 대상 출시 브랜치 |
|---|---|
| `cp: rc` | QA나 심사 중인 출시 브랜치 |
| `cp: live` | 마지막으로 출시한 출시 브랜치 (hotfix) |

- 라벨은 수정 PR을 만들 때 붙입니다. 그 PR을 만든 사람이 출시에 넣을지 가장 잘 압니다. 두 브랜치에 모두 넣을 수정에는 두 라벨을 붙입니다.
- 라벨이 붙은 PR의 목록이 "아직 cherry-pick하지 않은 PR"의 목록이 되게 합니다. 그래서 cherry-pick PR을 merge하면 원래 PR의 라벨을 지웁니다(9절).
- 역할 라벨은 동시에 살아 있는 출시 브랜치가 두 개 이하일 때 맞습니다. 4절은 다음 출시가 끝난 뒤에 이전 출시 브랜치를 지웁니다. QA 중인 출시 브랜치가 동시에 둘이면 이 방식을 쓸 수 없습니다.
- 다른 프로젝트의 예: Flutter는 역할 라벨 `cp: beta`, `cp: stable`을 씁니다. CPython은 여러 버전을 오래 지원해서 버전 라벨 `needs backport to X.Y`를 씁니다. milestone은 PR 하나에 하나만 붙어서 두 브랜치에 넣을 수정을 표시하지 못합니다.
- 라벨은 저장소에 한 번 만듭니다.

```bash
gh label create "cp: rc"   --description "QA·심사 중인 출시 브랜치로 cherry-pick"
gh label create "cp: live" --description "출시한 출시 브랜치로 cherry-pick (hotfix)"
```

Conventional Commits를 쓸 때:

```text
<type>[optional scope]: <description>
```

| type | SemVer |
|---|---|
| `fix` | PATCH |
| `feat` | MINOR |
| `BREAKING CHANGE:` footer, 또는 type 뒤의 `!` | MAJOR |
| `build`, `chore`, `ci`, `docs`, `style`, `refactor`, `perf`, `test` 등 | 명세가 영향을 정하지 않음 |

Claude가 PR을 열 때 이 형식을 쓰게 하려면 프로젝트의 `pr-work` skill에 형식을 적습니다. 템플릿(`templates/skills/pr-work.md`)에는 제목 형식이 없습니다.

근거:
- [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/)
- [Semantic Versioning 2.0.0](https://semver.org/)
- [GitHub: About milestones](https://docs.github.com/en/issues/using-labels-and-milestones-to-track-work/about-milestones): "track progress on groups of issues or pull requests"
- [Flutter: Cherrypick Process](https://github.com/flutter/flutter/blob/master/docs/releases/Flutter-Cherrypick-Process.md), [CPython: Git bootcamp](https://devguide.python.org/getting-started/git-boot-camp/)

## 7. 미완성 기능

TBD는 미완성 기능도 trunk에 넣습니다. TBD 사이트는 두 기법을 적습니다. 이 프로젝트는 feature flag를 쓰지 않습니다(사용자 결정).

- **branch by abstraction:** 바꿀 코드 앞에 추상 계층을 두고, 새 구현을 그 뒤에 만듭니다. 새 구현으로 전환한 뒤 이전 구현과 추상 계층을 삭제합니다.
- **feature flag (쓸 때):** 출시한 뒤 `<기간>` 안에 flag와 그 코드를 삭제합니다. TBD 사이트는 출시 한 달 뒤를, Fowler 글은 release toggle이 1–2주를 넘기지 않는 것을 적습니다.

근거:
- TBD 사이트 홈: "Teams should become adept with the related branch by abstraction technique for longer to achieve changes, and use feature flags in day to day development"
- [TBD 사이트: Branch by abstraction](https://trunkbaseddevelopment.com/branch-by-abstraction/)
- [TBD 사이트: Feature flags](https://trunkbaseddevelopment.com/feature-flags/): "allow the remediation of flags (and the code they apply to) a month after the release"
- [Martin Fowler: Feature Toggles (Pete Hodgson)](https://martinfowler.com/articles/feature-toggles.html): release toggles "should generally not stick around much longer than a week or two"

## 8. 배포 채널과 버전

**채널** (모바일 앱의 예)

| 채널 | 언제 (사용자 결정, 그림) | 스토어의 기능 |
|---|---|---|
| 내부 | `main`에 merge할 때마다 | TestFlight 내부 테스터(최대 100명), Google Play 내부 테스트 |
| 베타 | 출시 브랜치에 RC 태그를 붙일 때 | TestFlight 외부 테스터(외부 그룹의 빌드는 TestFlight App Review로 자동 제출), Google Play 비공개·공개 테스트 |
| 스토어 | QA를 통과한 RC 빌드가 심사를 통과했을 때 | App Store 단계적 출시(7일), Google Play 단계적 출시(비율 지정). 둘 다 업데이트에만 씁니다. |

- hotfix는 베타와 QA를 생략하고 바로 심사에 제출합니다(사용자 결정).

**버전과 빌드 번호**
- 버전은 SemVer를 씁니다. RC는 pre-release로 표시합니다. 예: `v1.5.0-rc.1`
- 출시 브랜치에는 cherry-pick한 커밋만 넣습니다(4절). 그래서 버전은 빌드할 때 넘깁니다. Flutter는 `--build-name`과 `--build-number`로 `pubspec.yaml`의 값을 덮어씁니다.
- RC 태그에서 빌드합니다. 심사를 통과하면 같은 커밋에 정식 태그(`v1.5.0`)를 붙입니다(사용자 결정, 그림).
- 빌드 번호는 CI의 전역 카운터 하나에서 받습니다(사용자 결정, 그림). Google Play는 `versionCode`가 출시마다 더 커야 합니다. Apple은 빌드 번호가 버전 안에서 고유하고 오름차순이어야 합니다.
- `main`의 내부 빌드의 버전: `<규칙>`

```bash
# 예: 태그 v1.5.0-rc.2, CI 빌드 번호 408
TAG=v1.5.0-rc.2
NAME=${TAG#v}; NAME=${NAME%%-*}          # 1.5.0
flutter build ipa       --build-name="$NAME" --build-number=408
flutter build appbundle --build-name="$NAME" --build-number=408
```

근거:
- [TestFlight](https://developer.apple.com/testflight/), [Google Play: 테스트 트랙](https://support.google.com/googleplay/android-developer/answer/9845334)
- [App Store Connect: 단계적 출시](https://developer.apple.com/help/app-store-connect/update-your-app/release-a-version-update-in-phases), [Google Play: 단계적 출시](https://support.google.com/googleplay/android-developer/answer/6346149): "Staged rollouts can only be used for app updates"
- [Semantic Versioning 2.0.0](https://semver.org/): pre-release는 패치 버전 뒤에 하이픈으로 붙임(예: `1.0.0-rc.1`)
- [Android: 앱 버전 관리](https://developer.android.com/studio/publish/versioning): "each successive release of your app uses a greater value"
- [Apple TN2420](https://developer.apple.com/library/archive/technotes/tn2420/_index.html): "build numbers must be unique within each release train" / "in ascending sequential order"
- [Flutter: Android 배포](https://docs.flutter.dev/deployment/android), [Flutter: iOS 배포](https://docs.flutter.dev/deployment/ios)

## 9. 출시와 hotfix (Branch for release)

수정은 trunk에서 먼저 하고, 출시 브랜치로 cherry-pick합니다. cherry-pick은 출시 브랜치를 대상으로 한 PR로 넣습니다(사용자 결정). Rust, Kubernetes, Flutter도 출시 브랜치로 PR을 엽니다.

**cherry-pick할 커밋 찾기**

squash merge에서는 PR 하나가 `main`의 커밋 하나입니다(5절). 그래서 라벨이 붙은 PR을 찾으면 cherry-pick할 커밋이 정해집니다. 그 커밋에는 같은 기간에 merge된 다른 기능의 변경이 들어 있지 않습니다. 수정 PR에 기능 변경을 섞으면 이 성질이 깨집니다.

```bash
# 첫 열이 main의 squash 커밋입니다. 오래된 PR부터 cherry-pick합니다.
gh pr list --state merged --base main --label "cp: rc" --limit 100 \
  --json number,title,mergedAt,mergeCommit \
  --jq 'sort_by(.mergedAt) | .[] | "\(.mergeCommit.oid) #\(.number) \(.title)"'
```

`cp: live`도 같은 명령으로 찾습니다. 라벨을 붙이지 않은 수정이 있는지는 출시 브랜치를 자른 뒤의 `main` 커밋으로 확인합니다. Conventional Commits를 쓰면 아래 명령이 `fix`만 보여 줍니다. 여기에는 출시 브랜치에 없는 새 기능의 수정도 나옵니다. 그래서 이 목록은 라벨을 대신하지 않습니다.

```bash
git log --oneline --reverse origin/release/1.5..origin/main --grep='^fix'
```

**cherry-pick PR**

```bash
git fetch origin
git switch --no-track -c fix/1.5-<설명> origin/release/1.5
git cherry-pick -x <main의 squash 커밋>     # 충돌을 푼 뒤에는 git cherry-pick --continue
git log -1 --format=%B                       # "(cherry picked from commit …)" 줄이 있는지 확인합니다.
git push -u origin fix/1.5-<설명>
gh pr create --base release/1.5 --title "<원래 PR 제목>" --body-file <파일>
scripts/merge-pr.sh <번호>
gh pr edit <원래 PR 번호> --remove-label "cp: rc"   # cp: live면 그 라벨을 지웁니다.
```

라벨을 지워도 기록은 남습니다. 출시 브랜치의 커밋에 `(cherry picked from commit …)` 줄이 있고, cherry-pick PR도 남습니다.

**출시가 승인될 때 라벨 목록 비우기**

출시가 승인되면 두 라벨의 대상이 바뀝니다. `cp: live`는 방금 출시한 브랜치를 가리킵니다. `cp: rc`는 다음 출시 브랜치를 자를 때까지 대상이 없습니다. 그래서 승인할 때 두 목록에 남은 PR을 하나씩 정리합니다.

1. 남은 PR의 squash 커밋이 방금 출시한 브랜치에 이미 있는지 확인합니다. 라벨 목록에는 cherry-pick하지 않은 PR만 있으므로 이 명령으로 충분합니다.

   ```bash
   git merge-base --is-ancestor <main의 SHA> origin/release/1.5 && echo "들어 있음"
   ```

2. 들어 있으면 라벨을 지웁니다. 출시 브랜치를 자르기 전에 merge된 PR이 여기에 해당합니다.
3. 들어 있지 않고 hotfix로 넣을 PR이면 라벨을 `cp: live`로 둡니다. `cp: rc`였으면 `cp: live`로 바꿉니다.
4. 넣지 않을 PR이면 라벨을 지웁니다.

cherry-pick한 커밋은 새 SHA를 가집니다. 어느 출시에 들어갔는지는 아래 순서로 찾습니다.

```bash
git log --oneline --grep="cherry picked from commit <main의 SHA>" origin/release/1.5   # 새 SHA
git tag --contains <새 SHA>                                                          # 들어간 출시 태그
```

**출시** (그림의 ①–④)
1. 작업 브랜치를 PR로 `main`에 merge합니다.
2. 출시 며칠 전에 known-good 커밋에서 `release/1.5`를 자르고 `v1.5.0-rc.1` 태그를 붙입니다.
3. QA 버그는 `main`에서 고칩니다. 수정 PR에 `cp: rc` 라벨을 붙이고, merge한 뒤 cherry-pick PR로 넣습니다. rc 번호를 올린 태그를 붙입니다.
4. QA를 통과한 RC 빌드를 심사에 제출합니다. 거절되면 3번을 반복합니다.
5. 승인되면 그 RC와 같은 커밋에 `v1.5.0` 태그를 붙입니다. 위의 "출시가 승인될 때 라벨 목록 비우기"를 합니다.

**hotfix** (그림의 ⑤)
1. `main`에서 고칩니다. 수정 PR에 `cp: live` 라벨을 붙이고 merge합니다.
2. cherry-pick PR로 출시 브랜치에 넣습니다. `release/x.y.z` 형식이면 이전 출시 태그에서 `release/1.5.1`을 자릅니다.
3. `v1.5.1-rc.1` 태그를 붙이고 바로 심사에 제출합니다.
4. 승인되면 같은 커밋에 `v1.5.1` 태그를 붙입니다. hotfix의 승인에서는 라벨의 대상이 바뀌지 않습니다.

**예외:** trunk에서 버그를 재현할 수 없으면 반대로 합니다. 출시 브랜치에서 먼저 고칩니다. Microsoft는 변경이 master에 맞지 않을 때(예: 리팩터링으로 그 버그가 master에 없을 때)를 유일한 예외로 둡니다.

근거:
- TBD 사이트 Branch for release: "reproduce the bug on the trunk, fix it there with a test … then cherry-pick that to the release branch" / "sometimes you absolutely cannot reproduce the bug on trunk. In that case you have to do it the other way round"
- Microsoft Release Flow: "we first make the change against the master branch" / "The only exception … is when the change doesn't make sense to bring into master"
- [Rust Forge: Backporting](https://forge.rust-lang.org/release/backporting.html): "Open a PR against the beta branch" / [Kubernetes: Cherry picks](https://github.com/kubernetes/community/blob/main/contributors/devel/sig-release/cherry-picks.md) / [Flutter: Cherrypick Process](https://github.com/flutter/flutter/blob/master/docs/releases/Flutter-Cherrypick-Process.md)
- [git cherry-pick](https://git-scm.com/docs/git-cherry-pick): `-x`는 "(cherry picked from commit …)" 줄을 붙임. 문서는 "This is done only for cherry picks without conflicts."라고 씁니다. git 2.54에서는 충돌을 풀고 `--continue`한 커밋에도 이 줄이 붙었습니다(2026-12-09, 로컬 실행). 그래서 줄을 직접 쓰기 전에 메시지를 확인합니다. 직접 쓰면 줄이 두 번 들어갈 수 있습니다.
- push는 대상 브랜치를 이름으로 씁니다. `git push -u origin HEAD`를 `main`에서 실행하면 `main`에 push합니다. 플레이북의 deny 규칙은 이 형식을 막지 못합니다(플레이북 5절의 D5-12). 플레이북 5.6의 장치(pre-push hook이나 최소 ruleset, D5-13)가 막습니다.
- [git log](https://git-scm.com/docs/git-log), [git tag](https://git-scm.com/docs/git-tag): `--contains` "Only list tags which contain <commit>"

## 10. `main`이 깨졌을 때

1. 몇 분 안에 고칠 수 없으면 원인 커밋을 revert합니다. revert도 PR로 넣습니다. default branch로의 직접 push는 막혀 있습니다(플레이북 5.6). `gh pr revert <번호>`는 GitHub에서 revert PR을 엽니다. 로컬에서 push하지 않으므로 push 전 절차를 실행하지 않습니다. CI와 AI 리뷰는 실행됩니다. 이 명령은 실행하지 않았습니다.
   - revert PR도 AI 리뷰를 기다린 뒤에 merge합니다(14절). 플레이북의 테스트에서 push부터 모든 check가 끝나기까지 2분 19초–3분 6초였습니다(플레이북 6.7). AI 리뷰를 건너뛰어도 CI는 기다려야 해서 줄어드는 시간이 짧습니다. 되돌린 코드를 그 뒤의 커밋이 쓰고 있을 수 있습니다.
   - AI 리뷰가 실행되지 않으면(예: 구독 사용량 한도) 플레이북 5.3대로 `--reviewed-by-me`를 씁니다.
2. TBD 사이트는 revert를 build cop이나 bot에게 맡깁니다.
3. Conventional Commits를 쓰면 revert 커밋의 footer에 `Refs: <되돌린 SHA>`를 씁니다.

근거:
- DORA: "fix the problem immediately or to revert the change if it can't be fixed in a few minutes"
- [TBD 사이트: Fast green builds](https://trunkbaseddevelopment.com/fast-green-builds/): "revert it quickly, by a build cop or a bot, rather than fix forward while everyone waits"
- [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/): `revert` type과 `Refs:` footer의 예. 명세는 revert의 동작을 정하지 않습니다.

## 11. 호환성을 깨는 변경

호환성을 깨는 변경은 세 단계로 나눕니다.

1. **expand:** 새 인터페이스를 추가합니다. 이전 것도 그대로 지원합니다.
2. **migrate:** 사용하는 곳을 새 인터페이스로 옮깁니다. 나눠서 할 수 있습니다.
3. **contract:** 이전 것을 쓰는 곳이 없어지면 삭제합니다.

외부 클라이언트(예: 구버전 앱)가 있으면 migrate가 가장 오래 걸립니다.

근거:
- [Martin Fowler: Parallel Change](https://martinfowler.com/bliki/ParallelChange.html): "expand, migrate, and contract" / "This can be done incrementally" / "this will be the longest phase"

## 12. Git Flow에서 옮길 때

TBD 사이트는 Git Flow가 TBD와 맞지 않는다고 씁니다. 그래서 `develop`을 없앱니다.

1. `develop`의 미완성 기능을 끝내거나 `develop`에서 되돌립니다. 그대로 2번을 하면 `main`이 "always releasable"하지 않게 됩니다(1절). 진행 중인 Git Flow의 `release/*`, `hotfix/*` 브랜치도 먼저 끝냅니다.
2. `develop` → `main` PR을 merge commit으로 merge합니다: `scripts/merge-pr.sh <번호> --merge`. 코드 리뷰 계층을 아직 설정하지 않았으면 `gh pr merge <번호> --merge`를 씁니다. squash는 새 커밋을 만들어서 `develop`의 커밋이 `main`에 들어가지 않습니다. 이 PR이 충돌하면 GitHub가 `pull_request` workflow를 실행하지 않아서 merge gate가 막습니다. 먼저 `main`을 `develop`에 merge하는 PR을 merge commit으로 넣습니다.
3. `git fetch origin && git log origin/main..origin/develop`의 출력이 비어 있는지 확인합니다. 비어 있지 않으면 `develop`을 삭제하지 마세요. `develop`에만 있는 커밋을 잃습니다.
4. GitHub의 default branch가 `develop`이면 `main`으로 바꿉니다: `gh repo edit --default-branch main`. 그다음 clone마다 `git remote set-head origin -a`를 실행합니다. pre-push hook(플레이북 D5-13)은 `origin/HEAD`를 읽습니다. 실행하지 않은 clone에서는 hook이 `main` 대신 `develop`을 막습니다.
5. 코드 리뷰 계층을 `develop` 기준으로 설정했으면 `main` 기준으로 다시 맞춥니다. 장치가 default branch 하나를 기준으로 동작하기 때문입니다(플레이북 머리말의 "브랜치 방식"). `git switch --no-track -c chore/tbd-main origin/main`으로 브랜치를 만들어 고치고, PR로 `main`에 넣습니다.
   - `merge-settings.sh`를 다시 실행합니다. `main`을 막는 deny 규칙이 들어갑니다. `develop`을 막는 규칙 8개는 남습니다. 스크립트의 알림을 보고 지웁니다. 남겨 두면 Claude가 7번의 `develop` 삭제를 실행할 수 없습니다.
   - 프로젝트 `CLAUDE.md`의 `origin/develop`을 `origin/main`으로 바꿉니다("명령" 절의 `--since` 예).
   - ruleset의 대상 `~DEFAULT_BRANCH`는 default branch를 따라갑니다. 고치지 않습니다(플레이북 5.6).
6. `develop`을 base로 둔 열린 PR의 base를 바꿉니다: `gh pr edit <번호> --base main`.
7. 3번을 다시 실행해서 출력이 비어 있는지 확인합니다. 그사이에 `develop`으로 merge한 커밋이 있으면 2번부터 다시 합니다. 비어 있으면 `develop`을 삭제합니다: `git push origin --delete develop`, `git branch -d develop`. 로컬 `develop`이 남으면 스킬의 preflight가 계속 Git Flow로 봅니다.
8. 5절의 저장소 설정을 합니다. merge commit을 끄면 2번을 할 수 없습니다.

GitHub에서는 실행하지 않았습니다. 3–5번과 7번의 git 명령은 임시 로컬 저장소에서 실행했습니다(2026-12-10).

근거:
- [TBD 사이트: Alternative branching models](https://trunkbaseddevelopment.com/alternative-branching-models/): "Git Flow is incompatible with Trunk-Based Development"
- [git log](https://git-scm.com/docs/git-log): `A..B`는 B에서 닿을 수 있고 A에서는 닿을 수 없는 커밋
- [GitHub: About merge methods](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/about-merge-methods-on-github): squash는 커밋을 하나로 합침
- 플레이북 2.2: `scripts/merge-pr.sh 12 --merge`

## 13. 프로젝트가 정할 설정

코드 리뷰 계층 플레이북은 trunk로 가는 PR을 merge하기 전까지를 다룹니다(플레이북 머리말, 6.6). 아래는 출시 방식에 따라 달라지는 설정입니다. 플레이북의 템플릿과 `setup-code-review-layers` 스킬은 넣지 않습니다. 프로젝트가 정해서 넣습니다. 3절에서 Release from trunk를 고르면 1, 2, 4번은 필요 없습니다.

**1. 출시 브랜치와 태그 보호**
- 플레이북의 deny 규칙은 Claude가 default branch로 push하는 것만 막습니다(플레이북 5절의 D5-12). 플레이북 5.6의 장치(D5-13)도 default branch만 막습니다. 출시 브랜치에 PR로만 넣으려면(4절, 9절) 프로젝트의 `.claude/settings.json`의 `permissions.deny`에 규칙을 더합니다. 아래는 `release/x.y` 형식의 예입니다. Claude Code 2.1.340에서 이 규칙이 `git push --tags`, `--follow-tags`, `origin release/1.5`, `origin +release/1.5`, `HEAD:release/1.5`를 막고 작업 브랜치의 push를 막지 않는 것을 확인했습니다(2026-12-10, 로컬 실행).

  ```json
  "Bash(git push * release/*)",
  "Bash(git push * +release/*)",
  "Bash(git push *:release/*)",
  "Bash(git push *refs/heads/release/*)",
  "Bash(git push *--tags*)",
  "Bash(git push *--follow-tags*)",
  "Bash(git push *refs/tags/*)"
  ```

  태그 이름(예: `v1.5.0`)을 직접 쓰는 push는 형식이 프로젝트마다 다릅니다. 태그 형식에 맞는 규칙을 더합니다.
- 사람과 다른 도구의 push는 deny 규칙이 막지 못합니다. ruleset을 쓸 수 있는 저장소는 `refs/heads/release/*`와 태그에 ruleset을 둡니다. 플레이북의 ruleset JSON(`templates/reference/`)은 default branch만 대상입니다. GitHub Free의 비공개 저장소는 ruleset을 쓸 수 없습니다(플레이북 2.2).

**2. cherry-pick PR을 Claude가 만들 때**

`pr-work` skill(`templates/skills/pr-work.md`)의 `gh pr create`에는 `--base`가 없습니다. 그래서 PR이 default branch로 열립니다. "push 전 절차"도 cherry-pick 브랜치에서 그대로 실행됩니다. `/simplify`와 4번의 수정이 출시 브랜치에만 있는 코드를 만듭니다(4절: trunk에서 cherry-pick한 커밋만). Claude에게 맡기려면 프로젝트 `CLAUDE.md`에 아래 같은 절을 더합니다. 맡기지 않으면 사람이 9절의 명령으로 만듭니다.

```markdown
## cherry-pick PR

- 출시 브랜치로 가는 브랜치(`fix/<x.y>-…`)는 `gh pr create --base release/<x.y>`로 연다.
- 이 브랜치에서는 push 전 절차의 `/simplify`를 실행하지 않는다. 리뷰의 발견 사항은 고치지 않고 보고한다. 고칠 것은 trunk에서 고치고 다시 cherry-pick한다.
- 리뷰는 `/code-review medium origin/release/<x.y>..HEAD`로 실행한다. 대상을 쓰지 않으면 trunk와 비교해서 관계없는 변경까지 본다.
- 출시 브랜치와 태그에 push하지 않는다.
```

**3. merge 뒤 trunk의 CI**
- 플레이북의 `ci.yml`은 `pull_request`에서만 실행합니다(플레이북 2.1). 각각 통과한 PR 두 개가 합쳐져서 trunk가 깨질 수 있습니다. 10절은 깨진 것을 알아챈다고 전제합니다.
- 프로젝트가 따로 workflow를 둡니다. 예: `on: push: branches: [main, 'release/**']`에서 `scripts/check.sh all`을 실행합니다. 템플릿 `ci.yml`에 `push` 트리거를 더하지 않습니다. 그 파일은 PR 번호(`concurrency`)와 `github.base_ref`(`--since`)를 씁니다. `push`에서는 둘 다 비어 있습니다.

**4. 출시 브랜치로 가는 PR에서 막힐 수 있는 것**
- **리뷰 workflow가 default branch와 다름 (추정, 실행하지 않음):** PR의 workflow는 PR의 merge commit에 든 파일로 실행됩니다. 출시 브랜치로 가는 PR의 merge commit에는 출시 브랜치의 workflow가 들어갑니다. 출시 브랜치를 자른 뒤 trunk에서 리뷰 workflow를 고치면 두 파일이 달라집니다. 출시 브랜치는 trunk로 merge하지 않아서 다시 같아지지 않습니다. Action은 workflow 파일이 default branch의 것과 같아야 토큰을 받습니다(플레이북 3.1의 예외 "default branch의 workflow를 고친 직후의 열린 PR"). 그러면 리뷰가 실패하고 merge gate가 막습니다. 방법은 두 가지입니다. workflow를 고친 trunk의 커밋을 출시 브랜치에도 cherry-pick합니다. 또는 그 PR을 `scripts/merge-pr.sh <번호> --reviewed-by-me "<이유>"`로 merge합니다(플레이북 5.3).
- **`ci.yml`이 없는 출시 브랜치:** 플레이북을 설정하기 전에 자른 출시 브랜치에는 `ci.yml`도 `scripts/merge-pr.sh`도 없습니다. `.githooks/`도 없어서 그 브랜치의 checkout에서는 pre-push hook과 commit gate가 실행되지 않습니다(로컬 실행으로 확인, git 2.54, 2026-12-10). 필수 CI가 실행되지 않아서 merge gate가 막습니다. `--reviewed-by-me`도 필수 CI를 요구합니다(`scripts/merge-pr.sh`가 `merge-gate.sh --no-ai-review`를 부름). 설정 커밋을 출시 브랜치에 cherry-pick하는 PR을 먼저 넣습니다. 그 PR의 merge commit에는 `ci.yml`이 있어서 CI가 실행될 것으로 봅니다(추정, 실행하지 않음).

## 14. 결정

| 항목 | 값 | 정한 쪽 |
|---|---|---|
| trunk에 넣는 방법 (2절) | 짧은 feature 브랜치 + PR | 플레이북 (계층 2–5가 PR에서 실행) |
| 출시 방법 (3절) | `<Release from trunk / Branch for release>` | 미정 |
| 출시 브랜치 이름 (4절) | `release/x.y` 또는 `release/x.y.z` | 사용자 결정 |
| merge 방식 (5절) | squash | 사용자 결정 |
| GitHub 저장소의 PR 설정 (5절) | squash merge만 허용, 기본 메시지는 `Pull request title and commit details` | 사용자 결정 |
| PR 제목 형식 (6절) | `<형식>` | 미정 |
| PR 제목의 버전 (6절) | 쓰지 않음 | 사용자 결정 |
| 넣을 출시의 표시 (6절) | 역할 라벨 두 개(`cp: rc`, `cp: live`). cherry-pick PR을 merge하면 원래 PR의 라벨을 지움 | 사용자 결정 |
| feature flag (7절) | 쓰지 않음 | 사용자 결정 |
| flag 삭제 기한 (7절, flag를 쓸 때) | `<기간>` | 미정 |
| 채널과 태그, 빌드 번호 (8절) | 내부·베타·스토어, RC 태그, 승인 후 정식 태그, CI 전역 빌드 번호 | 사용자 결정 (그림) |
| `main` 내부 빌드의 버전 (8절) | `<규칙>` | 미정 |
| hotfix의 베타·QA (8절) | 생략 | 사용자 결정 |
| cherry-pick을 넣는 방법 (9절) | 출시 브랜치를 대상으로 한 PR | 사용자 결정 |
| `main`이 깨졌을 때의 revert PR (10절) | AI 리뷰를 기다린다 | 사용자 결정 |
| 출시 브랜치와 태그 보호 (13절) | `<deny 규칙 / ruleset / 둘 다 / 안 함>` | 미정 |
| cherry-pick PR을 만드는 쪽 (13절) | `<사람 / Claude>` | 미정 |
| merge 뒤 trunk의 CI (13절) | `<쓴다 / 쓰지 않는다>` | 미정 |

## 15. 확인하지 못한 것

- 이 규칙을 실제 프로젝트에 적용해서 실행하지 않았습니다.
- `scripts/merge-pr.sh`는 `gh pr merge`로 merge합니다. gh는 `--subject`가 없으면 제목을 보내지 않습니다. 그때 API merge는 저장소의 기본 메시지 설정(5절)을 따릅니다([GitHub changelog](https://github.blog/changelog/2022-08-23-new-options-for-controlling-the-default-commit-message-when-merging-a-pull-request/)). 실행하지 않았습니다. 처음 merge한 뒤 `git log -1 origin/main`으로 확인하세요. 다르면 `scripts/merge-pr.sh <번호> --squash --delete-branch --subject "<PR 제목> (#<번호>)"`를 씁니다.
- 출시 브랜치를 대상으로 한 PR은 GitHub에서 실행하지 않았습니다. base가 default branch가 아닌 다른 PR에서는 CI와 리뷰가 실행됐습니다(플레이북 2.1). workflow 파일과 스크립트를 읽어서 확인했습니다. 네 workflow에는 브랜치 필터가 없어서 이 PR에서도 실행됩니다. `ci`, `risk` job, 보안 리뷰는 base 브랜치(`github.base_ref`)와 비교합니다. `.github/risk-paths`도 base 브랜치의 것을 읽습니다. `review` job은 default branch의 `REVIEW.md`를 읽습니다. `merge-gate.yml`은 default branch의 스크립트로 판정합니다. 13절의 4번은 추정입니다.
- `flutter build`의 옵션은 문서로만 확인했습니다.
