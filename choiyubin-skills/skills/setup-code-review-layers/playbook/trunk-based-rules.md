# Trunk-Based Development 전환 규칙

Git Flow에서 Trunk-Based Development(TBD)로 옮길 때 쓰는 규칙의 템플릿입니다.

- 모든 규칙에는 출처를 붙였습니다. 출처가 없는 값은 "사용자 결정"으로 표시했습니다. 정하지 않은 값은 `<…>`로 남겼습니다. 결정의 목록은 14절에 있습니다.
- TBD에는 표준 기관의 문서가 없습니다. 이 문서는 [DORA](https://dora.dev/capabilities/trunk-based-development/)와 [trunkbaseddevelopment.com](https://trunkbaseddevelopment.com/)(이하 "TBD 사이트")을 TBD의 근거로 씁니다.
- 코드 리뷰 계층 플레이북은 PR을 merge하기 전까지를 다룹니다(플레이북 6.6). PR 템플릿(플레이북 2.3), `scripts/merge-pr.sh`(플레이북 5.3), commit 규칙(플레이북 1.6)은 플레이북을 따릅니다.
- "N절"은 이 문서의 절입니다. 플레이북의 절은 "플레이북 N.N"으로 씁니다.

---

## 전체 흐름

14절의 결정을 넣은 예입니다. 출시 방법은 프로젝트가 정합니다(3절). 이 그림은 Branch for release를 고른 경우이고, 출시 브랜치는 `release/x.y` 형식입니다. 그림의 원본은 [assets/trunk-release-flow.svg](assets/trunk-release-flow.svg)입니다.

![Trunk 기반 앱 출시 흐름. 작업은 PR로 main에 merge하고 merge마다 내부 빌드를 배포합니다. 출시 며칠 전 작업 D 커밋에서 release/1.5를 자르고 v1.5.0-rc.1로 베타 빌드를 만듭니다. QA 버그는 main에서 고치고 release로 cherry-pick PR을 넣은 뒤 rc.2로 다시 빌드합니다. QA를 통과한 빌드를 심사에 제출하고, 승인되면 같은 커밋에 v1.5.0 태그를 붙입니다. 출시 후 버그는 main에서 고치고 cherry-pick PR로 넣은 뒤 v1.5.1-rc.1로 바로 심사에 제출하고, 승인되면 v1.5.1 태그를 붙입니다. release 브랜치는 main으로 merge하지 않습니다.](assets/trunk-release-flow.svg)

---

## 1. TBD의 규칙

1. 저장소의 활성 브랜치는 3개 이하로 둡니다. 이 문서는 trunk와 작업 브랜치만 셉니다. 출시 브랜치(4절)는 직접 commit하지 않고 cherry-pick PR만 받아서 세지 않습니다. DORA는 출시 브랜치를 셀지 정하지 않습니다. 이 구분은 가정입니다.
2. 하루에 한 번 이상 trunk(`main`)에 merge합니다.
3. code freeze와 통합 기간을 두지 않습니다.
4. 작업은 작은 단위로 나눕니다.
5. 작업 브랜치는 개발자 한 명(또는 한 쌍)이 하나만 엽니다. 2번대로 하루 안에 merge하는 것이 목표입니다. 늦어도 2일 안에 merge하고 삭제합니다.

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

이 문서는 기본값을 두지 않습니다. 프로젝트를 설정할 때 사용자가 둘 중 하나를 고릅니다(사용자 결정, 2026-12-19). `setup-code-review-layers` 스킬이 계층 5를 설정할 때 묻습니다.

**Release from trunk**

1. PR을 trunk에 merge합니다.
2. trunk의 커밋을 빌드해서 출시합니다. merge마다 자동으로 출시하거나, 사람이 확인한 뒤에 출시합니다.
3. 버그는 trunk에서 고치고 다시 출시합니다.

- 사람이 확인하는 방식의 예는 Vercel입니다. `Auto-assign Custom Production Domains`를 끄면 production 빌드가 만들어지고, 사람이 Promote할 때까지 도메인에 연결되지 않습니다. 이 빌드는 production 환경 변수를 씁니다. 그래서 확인하는 동안 운영 데이터에 닿을 수 있습니다. ([Vercel: Environments](https://vercel.com/docs/deployments/environments), 문서만 읽었고 실행하지 않았습니다)
- 확인하는 동안 trunk에 들어온 커밋은 다음 빌드에 들어갑니다. 확인한 빌드를 그대로 출시하면 섞이지 않습니다.
- 4절의 출시 브랜치, 6절의 `cp:` 라벨, 9절, 13절의 1, 2, 4, 5번을 쓰지 않습니다. `scripts/cherry-pick.sh`와 그 테스트(`release-branch` 묶음)도 넣지 않고, pre-push hook의 `RELEASE_BRANCHES`는 빈 값으로 둡니다.

**Branch for release**

1. PR을 trunk에 merge합니다.
2. 출시하기 며칠 전에 trunk에서 출시 브랜치를 자릅니다(4절). 확인은 이 브랜치에서 합니다.
3. 버그는 trunk에서 고치고, 그 커밋을 출시 브랜치로 cherry-pick하는 PR을 엽니다(9절).
4. 출시 브랜치에서 출시하고 태그를 붙입니다.

- 확인하는 동안 trunk에 들어온 다른 변경이 출시에 섞이지 않습니다. 대신 수정마다 PR이 하나 더 생깁니다.
- 출시 브랜치 보호와 cherry-pick PR은 13절의 1, 2번을 따릅니다.

고를 때 볼 것: 출시 빈도(위의 표), 확인에 걸리는 시간, 확인하는 동안 다른 사람이 trunk에 merge하는지, 출시한 것을 바로 되돌리거나 고쳐서 다시 낼 수 있는지(스토어 앱은 심사를 거칩니다).

고른 방법은 프로젝트의 `CLAUDE.md`에 아래 절로 남깁니다. 다음 세션이 다시 묻지 않게 하기 위해서입니다.

```markdown
## 출시

- 출시 방법: <Release from trunk / Branch for release (`release/x.y`) / Branch for release (`release/x.y.z`)>
```

다른 방법:

- trunk의 태그에서 출시하고, 출시 뒤에 버그가 생겼을 때만 그 태그에서 출시 브랜치를 자르는 방법도 있습니다(TBD 사이트: Tag instead of branch). 그때는 9절의 hotfix만 씁니다.
- TBD 사이트는 Release from trunk 팀이 버전 번호 대신 커밋 번호나 날짜와 시간을 쓸 가능성이 높다고 씁니다.

근거:
- [TBD 사이트: Release from trunk](https://trunkbaseddevelopment.com/release-from-trunk/): "Teams with a very high release cadence do not need (and cannot use) release branches at all." / "Teams with one release a day (or less) might still make a branch, to cherry-pick the bug-fix to and release from" / "roll forward and fix the bug on the trunk"
- [TBD 사이트: Branch for release](https://trunkbaseddevelopment.com/branch-for-release/)
- 회사의 예: [Meta](https://engineering.fb.com/2017/08/31/web/rapid-release-at-massive-scale/)(2017)는 웹을 출시 브랜치에서 master 직접 배포로 바꿨습니다. [Shopify](https://shopify.engineering/software-release-culture-shopify)(2020)는 master에 merge한 것을 자동으로 배포합니다. 두 회사는 일부 트래픽에 먼저 배포하고 기능 플래그를 씁니다. [Google SRE 책](https://sre.google/sre-book/release-engineering/)은 "most major projects don't release directly from the mainline"이라고 쓰고, 테스트를 통과한 빌드를 모두 배포하는 팀도 있다고 씁니다.

## 4. 브랜치

**작업 브랜치**
- 이름은 짧고 무엇을 하는지 알 수 있게 씁니다. 예: `increase-test-timeout`
- merge한 뒤 삭제합니다. `scripts/merge-pr.sh`는 인자가 없으면 `--delete-branch`로 merge합니다.

**출시 브랜치** (Branch for release)
- 이름: `release/x.y` 또는 `release/x.y.z` (사용자 결정). 다른 프로젝트의 예: `releases/M129`(Microsoft), `releases/19.1.x`(React), `release-1.38`(Kubernetes), `release-branch.go1.27`(Go)
- 출시하기 며칠 전에 자릅니다. trunk의 최신 커밋에 넣고 싶지 않은 작업이 있으면 그 전의 known-good 커밋에서 자릅니다.
- trunk에서 cherry-pick한 커밋만 넣습니다. 출시 브랜치는 trunk로 merge하지 않습니다.
- 같은 출시 브랜치에서 point release(예: `1.5.1`)를 낼 수 있습니다.
- 이름의 형식에 따라 hotfix를 넣는 브랜치가 다릅니다. 6절의 라벨과 9절의 명령은 두 형식을 모두 다룹니다.

  | 형식 | 정규 출시 | hotfix |
  |---|---|---|
  | `release/x.y` | `main`에서 `release/1.5`를 자릅니다. | 출시한 `release/1.5`에 넣고 `v1.5.1` 태그를 붙입니다. |
  | `release/x.y.z` | `main`에서 `release/1.5.0`을 자릅니다. | 출시 태그 `v1.5.0`에서 `release/1.5.1`을 자릅니다. |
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

출시 브랜치를 쓰면 `Default commit message`(squash)는 권장이 아니라 필수입니다. `Pull request title and commit details`에서는 squash 커밋의 본문에 커밋 메시지가 들어갑니다. 그래서 cherry-pick PR의 커밋이 가진 `(cherry picked from commit …)` 줄이 출시 브랜치에 남습니다. `scripts/cherry-pick.sh`는 이 줄로 이미 넣은 수정을 찾습니다(9절). 다른 값이면 이 줄이 사라져서, 넣은 수정을 넣지 않았다고 판정합니다(`scripts/cherry-pick-test.sh`로 확인). 같은 이유로 `scripts/merge-pr.sh`에 `--body`나 `--body-file`을 주지 않습니다. 스킬의 preflight는 출시 브랜치가 있으면 이 값을 출력합니다.

함께 하는 설정:

- `Automatically delete head branches`를 켭니다.
- ruleset을 쓸 수 있는 저장소만 `Require linear history`를 넣습니다. GitHub Free의 비공개 저장소는 ruleset을 쓸 수 없습니다(플레이북 2.2). 이 규칙은 squash나 rebase merge를 허용해야 쓸 수 있습니다. 플레이북의 ruleset JSON(`templates/reference/ruleset-*.json`)에는 이 규칙이 없습니다. 넣으려면 `rules`에 `{"type": "required_linear_history"}`를 더하세요.

근거:
- [GitHub: Configuring commit squashing](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/configuring-commit-squashing-for-pull-requests): "The default message uses the commit title and message if the pull request contains only 1 commit" / "You can also choose to use just the pull request title, the pull request title and commit details, or the pull request title and description."
- [GitHub REST: Update a repository](https://docs.github.com/en/rest/repos/repos#update-a-repository): `PR_TITLE` "default to the pull request's title", `COMMIT_MESSAGES` "default to the branch's commit messages"
- [GitHub: Configuring commit merging](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/configuring-commit-merging-for-pull-requests), [Configuring commit rebasing](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/configuring-commit-rebasing-for-pull-requests), [Automatic deletion of branches](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-the-automatic-deletion-of-branches), [Available rules for rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets)
- [gh pr merge](https://cli.github.com/manual/gh_pr_merge)

## 6. PR 제목

- 형식: `<형식>`. squash merge에서는 PR 제목이 `main`의 커밋 제목이 됩니다(5절의 설정).
- PR 제목에 버전을 쓰지 않습니다(사용자 결정).
- 출시 브랜치에 넣을 PR은 라벨로 표시합니다(사용자 결정). 라벨은 버전이 아니라 출시의 종류로 부르는 두 개로 고정합니다. 버전마다 라벨을 만들면 출시할 때마다 라벨이 늘어납니다.

| 라벨 | 뜻 | 넣을 브랜치 (4절의 형식) |
|---|---|---|
| `cp: rc` | 다음 정규 출시에 넣을 수정 | `main`에서 자른 출시 브랜치 가운데 정식 태그가 아직 없는 것 |
| `cp: live` | 이미 출시한 버전의 hotfix | `release/x.y`: 마지막으로 출시한 출시 브랜치. `release/x.y.z`: 마지막 출시 태그에서 자른 hotfix 브랜치 |

- 라벨은 브랜치의 지금 상태(QA 중, 심사 중)가 아니라 출시의 종류로 고릅니다. hotfix 브랜치는 심사 중이어도 `cp: live`입니다. 상태로 정의하면 심사 중인 hotfix가 두 라벨에 모두 맞습니다. 실제 프로젝트에서 hotfix에 넣을 PR에 `cp: rc`를 붙여서, hotfix의 목록에 그 PR이 나오지 않았습니다(2026-12-18).
- 라벨은 수정 PR(base가 `main`)을 만들 때 붙입니다. 그 PR을 만든 사람이 출시에 넣을지 가장 잘 압니다. cherry-pick PR(base가 출시 브랜치)에는 붙이지 않습니다. 두 출시에 모두 넣을 수정에는 두 라벨을 붙입니다.
- 라벨은 "출시에 넣을 후보"의 표시입니다. cherry-pick한 뒤에도 지우지 않습니다(사용자 결정, 2026-12-18). 이미 넣었는지는 `scripts/cherry-pick.sh pending`이 git으로 계산합니다(9절). 넣지 않기로 정한 PR만 라벨을 지웁니다.
  - 전에는 cherry-pick PR을 merge할 때 사람이 원래 PR의 라벨을 지워서, 라벨 목록을 할 일 목록으로 썼습니다. 두 프로젝트에 적용하자 두 가지 문제가 나왔습니다. 지우기를 잊으면 넣은 PR이 목록에 남습니다. 심사 중에 넣은 수정은 라벨이 지워졌는데 출시한 빌드에 없어서 어느 목록에도 나오지 않습니다(9절의 "심사에 제출한 뒤").
  - 그래서 GitHub 화면의 라벨 필터는 할 일 목록이 아닙니다. 지난 출시의 후보도 나옵니다. 할 일 목록은 `pending`의 출력입니다.
- 다음 정규 출시의 목록(`pending <브랜치> rc`)은 `cp: live`가 붙은 PR도 봅니다. 출시 브랜치를 자른 뒤에 merge한 hotfix는 그 출시 브랜치에도 없기 때문입니다. hotfix를 고친 사람이 QA 중인 브랜치를 기억하지 않아도 됩니다.
- 역할 라벨은 동시에 살아 있는 출시 브랜치가 두 개 이하일 때 맞습니다. 4절은 다음 출시가 끝난 뒤에 이전 출시 브랜치를 지웁니다. QA 중인 출시 브랜치가 동시에 둘이면 이 방식을 쓸 수 없습니다.
- 다른 프로젝트의 예: Flutter는 역할 라벨 `cp: beta`, `cp: stable`을 씁니다. CPython은 여러 버전을 오래 지원해서 버전 라벨 `needs backport to X.Y`를 씁니다. milestone은 PR 하나에 하나만 붙어서 두 브랜치에 넣을 수정을 표시하지 못합니다.
- 라벨은 저장소에 한 번 만듭니다. 이름을 바꾸면 `scripts/cherry-pick.sh`의 `LABEL_RC`, `LABEL_LIVE`도 바꿉니다.

```bash
gh label create "cp: rc"   --description "다음 정규 출시에 넣을 후보 (cherry-pick 뒤에도 지우지 않음)"
gh label create "cp: live" --description "출시한 버전의 hotfix에 넣을 후보 (cherry-pick 뒤에도 지우지 않음)"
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

수정은 trunk에서 먼저 하고, 출시 브랜치로 cherry-pick합니다.

**cherry-pick과 cherry-pick PR**

`git cherry-pick`은 git의 동작입니다. 다른 브랜치의 커밋 하나를 지금 브랜치 위에 새 커밋으로 다시 만듭니다. 그 커밋을 출시 브랜치에 넣는 방법은 따로 고릅니다.

| 방법 | 순서 |
|---|---|
| 직접 push | 출시 브랜치 위에서 cherry-pick하고 `git push origin release/1.5`를 실행합니다. |
| cherry-pick PR (이 문서) | 출시 브랜치에서 자른 브랜치 위에서 cherry-pick합니다. 출시 브랜치를 base로 PR을 열고 `scripts/merge-pr.sh`로 merge합니다. |

cherry-pick은 PR로 넣습니다(사용자 결정). 이유는 아래와 같습니다.

- 플레이북의 CI와 AI 리뷰는 PR에서만 실행됩니다(플레이북 6.2의 표). 같은 변경도 더 오래된 base 위에서는 빌드나 테스트가 깨질 수 있습니다. 직접 push하면 출시 브랜치의 결과를 검사하는 곳이 없습니다.
- commit gate는 cherry-pick 중에 막지 않습니다. 충돌을 손으로 푼 코드는 PR의 리뷰가 본다는 전제입니다(플레이북 1.6).
- 직접 push가 정상 경로이면, trunk에 없는 커밋이 출시 브랜치에 들어가도 정상 cherry-pick과 구별되지 않습니다. 실제 프로젝트에서 PR 없이 출시 브랜치에 push한 커밋이 trunk에 없었습니다. 그대로 두면 다음 출시 브랜치에서 빠집니다(2026-12-18).
- Microsoft, Kubernetes, Rust, Flutter는 출시 브랜치로 PR을 엽니다. Go는 Gerrit CL로 받습니다.

변경 그대로 옮긴 cherry-pick PR은 원래 PR에서 리뷰를 받은 변경입니다. 그래서 `scripts/merge-pr.sh`는 이 PR에서 AI 리뷰를 다시 요구하지 않고 CI만 요구합니다(13절 5번).

**넣을 PR 찾기**

squash merge에서는 PR 하나가 `main`의 커밋 하나입니다(5절). 그래서 라벨이 붙은 PR을 찾으면 cherry-pick할 커밋이 정해집니다. 그 커밋에는 같은 기간에 merge된 다른 기능의 변경이 들어 있지 않습니다. 수정 PR에 기능 변경을 섞으면 이 성질이 깨집니다.

```bash
scripts/cherry-pick.sh pending origin/release/1.5 rc      # 다음 정규 출시 (cp: rc 와 cp: live)
scripts/cherry-pick.sh pending origin/release/1.5 live    # release/x.y 형식의 hotfix
scripts/cherry-pick.sh pending origin/release/1.5.1 live  # release/x.y.z 형식의 hotfix
```

- 한 줄의 형식은 `<main의 squash 커밋> #<번호> <제목>`이고, merge한 순서입니다. 이 순서대로 cherry-pick합니다.
- 스크립트는 라벨이 붙은 PR 가운데 대상에 이미 들어간 PR을 거릅니다. 출시 브랜치를 자르기 전에 merge한 PR은 `git merge-base --is-ancestor`로 찾습니다. cherry-pick한 PR은 `(cherry picked from commit <SHA>)` 줄로 찾습니다. cherry-pick한 커밋은 SHA가 새로 생겨서 `merge-base`로는 찾지 못합니다.
- 검색은 출시 브랜치를 자른 날부터 merge한 PR로 좁힙니다. 라벨을 지우지 않아서, 좁히지 않으면 지난 출시의 후보가 계속 쌓입니다. PR이 1000개 이상이면 오래된 PR이 빠질 수 있어서 스크립트가 멈춥니다(exit 2).
- "판정하지 못함"이 나오면 `git fetch origin`을 실행하고 다시 실행합니다.

라벨을 붙이지 않은 수정이 있는지는 출시 브랜치를 자른 뒤의 `main` 커밋으로 확인합니다. Conventional Commits를 쓰면 아래 명령이 `fix`만 보여 줍니다. 여기에는 출시 브랜치에 없는 새 기능의 수정도 나옵니다. 그래서 이 목록은 라벨을 대신하지 않습니다.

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
```

- 원래 PR의 라벨은 지우지 않습니다(6절). merge한 뒤에 `pending`을 다시 실행하면 그 PR이 목록에서 빠집니다.
- `scripts/merge-pr.sh`에 `--body`나 `--body-file`을 주지 않습니다. squash 커밋의 본문에서 `(cherry picked from commit …)` 줄이 사라집니다(5절).
- 기록은 두 곳에 남습니다. 출시 브랜치의 커밋에 `(cherry picked from commit …)` 줄이 있고, cherry-pick PR도 남습니다.

**심사에 제출한 뒤**

정식 태그는 심사에 제출한 RC의 커밋에 붙습니다(8절). 그래서 제출한 뒤에 출시 브랜치에 넣은 커밋은 승인된 빌드에 없습니다.

- 제출한 뒤에는 cherry-pick PR을 merge하지 않습니다. 이번 출시에 꼭 넣을 수정이면 merge한 뒤에 rc 번호를 올려 다시 제출합니다.
- 거절되면 수정을 넣고 rc 번호를 올려 다시 제출합니다.

**출시가 승인될 때**

1. 승인된 RC와 같은 커밋에 정식 태그(`v1.5.0`)를 붙입니다.
2. 출시 브랜치에 태그 뒤의 커밋이 있는지 봅니다. 출력이 있으면 그 커밋은 이번 출시에 없습니다.

   ```bash
   git log --oneline v1.5.0..origin/release/1.5
   ```

3. 출시한 빌드에 들어가지 않은 후보를 봅니다. 대상으로 브랜치가 아니라 태그를 줍니다.

   ```bash
   scripts/cherry-pick.sh pending v1.5.0 rc
   ```

   - hotfix로 넣을 PR에는 `cp: live`를 더합니다.
   - 다음 정규 출시로 넘길 PR은 그대로 둡니다. `main`에 있으므로 다음 출시 브랜치를 자르면 들어갑니다.

라벨을 정리하는 단계는 없습니다. 출시가 승인되면 `cp: rc`의 대상이 다음 출시 브랜치로 바뀝니다. `pending`은 그 브랜치를 자른 날부터 찾고, 그 브랜치에 이미 있는 커밋을 거릅니다.

**어느 출시에 들어갔는지 찾기**

cherry-pick한 커밋은 새 SHA를 가집니다. 어느 출시에 들어갔는지는 아래 순서로 찾습니다.

```bash
git log --oneline --grep="cherry picked from commit <main의 SHA>" origin/release/1.5   # 새 SHA
git tag --contains <새 SHA>                                                          # 들어간 출시 태그
```

**출시** (그림의 ①–④)
1. 작업 브랜치를 PR로 `main`에 merge합니다.
2. 출시 며칠 전에 known-good 커밋에서 출시 브랜치(`release/1.5` 또는 `release/1.5.0`)를 자르고 `v1.5.0-rc.1` 태그를 붙입니다.
3. QA 버그는 `main`에서 고칩니다. 수정 PR에 `cp: rc` 라벨을 붙이고 merge합니다. `pending`으로 찾아서 cherry-pick PR로 넣습니다. rc 번호를 올린 태그를 붙입니다.
4. QA를 통과한 RC 빌드를 심사에 제출합니다. 위의 "심사에 제출한 뒤"를 따릅니다. 거절되면 3번을 반복합니다.
5. 승인되면 위의 "출시가 승인될 때"를 합니다.

**hotfix** (그림의 ⑤)
1. `main`에서 고칩니다. 수정 PR에 `cp: live` 라벨을 붙이고 merge합니다.
2. hotfix를 넣을 브랜치를 정합니다(4절의 표). `release/x.y` 형식이면 출시한 `release/1.5`입니다. `release/x.y.z` 형식이면 이전 출시 태그에서 `release/1.5.1`을 자릅니다.
3. `pending <그 브랜치> live`로 찾아서 cherry-pick PR로 넣습니다.
4. `v1.5.1-rc.1` 태그를 붙이고 바로 심사에 제출합니다. 위의 "심사에 제출한 뒤"를 따릅니다.
5. 승인되면 같은 커밋에 `v1.5.1` 태그를 붙입니다. `pending v1.5.1 live`로 빠진 hotfix가 있는지 봅니다.

다음 정규 출시 브랜치가 QA 중이면 hotfix도 그 브랜치에 넣습니다. 그 브랜치의 `pending ... rc` 목록에 `cp: live` PR이 나옵니다(6절).

**예외:** trunk에서 버그를 재현할 수 없으면 반대로 합니다. 출시 브랜치에서 먼저 고칩니다. Microsoft는 변경이 master에 맞지 않을 때(예: 리팩터링으로 그 버그가 master에 없을 때)를 유일한 예외로 둡니다.
- 이때도 출시 브랜치를 base로 한 PR로 넣습니다. 그 커밋에는 `(cherry picked from commit …)` 줄이 없습니다. 그래서 `scripts/merge-pr.sh`는 일반 PR과 같은 조건(AI 리뷰 포함)으로 판정합니다.
- `main`에도 맞는 수정이면 같은 수정을 `main`에도 PR로 넣습니다. 넣지 않으면 다음 출시 브랜치에서 빠집니다. 출시 전에 `git cherry -v origin/main origin/release/1.5`의 `+` 줄로 `main`에 없는 커밋을 확인할 수 있습니다. 충돌을 푼 cherry-pick도 `+`로 나옵니다.

근거:
- TBD 사이트 Branch for release: "reproduce the bug on the trunk, fix it there with a test … then cherry-pick that to the release branch" / "sometimes you absolutely cannot reproduce the bug on trunk. In that case you have to do it the other way round"
- Microsoft Release Flow: "we first make the change against the master branch" / "The only exception … is when the change doesn't make sense to bring into master"
- [Microsoft Learn: How Microsoft develops with DevOps](https://learn.microsoft.com/en-us/devops/develop/how-microsoft-develops-devops): "This process creates a new pull request that targets the release branch" / "the team code review it again"
- [Rust Forge: Backporting](https://forge.rust-lang.org/release/backporting.html): "Open a PR against the beta branch" / "verify that the backport looks correct" / "has not made significant changes while backporting, they can also self-approve the PR"
- [Kubernetes: Cherry picks](https://github.com/kubernetes/community/blob/main/contributors/devel/sig-release/cherry-picks.md): `hack/cherry_pick_pull.sh`로 PR을 엶 / "As with any other PR, code OWNERS review" / "compare PRs `.patch` files"
- [Flutter: Cherrypick Process](https://github.com/flutter/flutter/blob/master/docs/releases/Flutter-Cherrypick-Process.md): "Create a cherry-pick pull request to the intended branch"
- [Go Wiki: MinorReleases](https://go.dev/wiki/MinorReleases): Gerrit CL로만 받음 / "The code review process is otherwise the same as regular CLs"
- [git merge-tree](https://git-scm.com/docs/git-merge-tree): `--write-tree --merge-base=<커밋>`은 작업 트리를 바꾸지 않고 3-way merge의 tree를 만듭니다(git 2.40부터). `scripts/cherry-pick.sh verify`가 원본을 다시 적용한 tree와 PR 커밋의 tree를 비교합니다.
- [git cherry-pick](https://git-scm.com/docs/git-cherry-pick): `-x`는 "(cherry picked from commit …)" 줄을 붙임. 문서는 "This is done only for cherry picks without conflicts."라고 씁니다. git 2.54에서는 충돌을 풀고 `--continue`한 커밋에도 이 줄이 붙었습니다(2026-12-09, 로컬 실행). 그래서 줄을 직접 쓰기 전에 메시지를 확인합니다. 직접 쓰면 줄이 두 번 들어갈 수 있습니다.
- push는 대상 브랜치를 이름으로 씁니다. `git push -u origin HEAD`를 `main`에서 실행하면 `main`에 push합니다. 플레이북의 deny 규칙은 이 형식을 막지 못합니다(플레이북 5절의 D5-12). 플레이북 5.6의 장치(pre-push hook이나 최소 ruleset, D5-13)가 막습니다.
- [git log](https://git-scm.com/docs/git-log), [git tag](https://git-scm.com/docs/git-tag): `--contains` "Only list tags which contain <commit>"

## 10. `main`이 깨졌을 때

이 절은 `main`이 깨진 것을 알아챈 뒤의 절차입니다. 플레이북의 `trunk-ci.yml`이 merge마다 `main`을 검사하고, 실패하면 "trunk CI 실패: main" issue를 엽니다(13절 3번). 그 issue가 열리면 아래를 합니다. 고친 commit이 merge되어 다음 실행이 통과하면 issue가 닫힙니다.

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

코드 리뷰 계층 플레이북은 trunk로 가는 PR을 merge하기 전까지를 다룹니다(플레이북 머리말, 6.6). 예외는 3번의 merge 뒤 trunk CI이고, 플레이북의 템플릿이 넣습니다(플레이북 2.5). 아래는 출시 방식에 따라 달라지는 설정입니다. Branch for release를 고르면 `setup-code-review-layers` 스킬이 1번의 `RELEASE_BRANCHES`와 2번의 절을 넣습니다. 나머지는 프로젝트가 정해서 넣습니다. 템플릿에는 출시 브랜치가 있을 때만 쓰는 장치가 셋 있습니다. `scripts/cherry-pick.sh`(9절, `release-branch` 묶음), `scripts/merge-gate.sh --cherry-pick`의 cherry-pick 판정(5번), pre-push hook의 `RELEASE_BRANCHES`(1번)입니다. 3절에서 Release from trunk를 고르면 1, 2, 4, 5번은 필요 없습니다.

**1. 출시 브랜치와 태그 보호**
- 정한 것(사용자 결정, 2026-12-19): 출시 브랜치는 pre-push hook의 `RELEASE_BRANCHES`로 보호합니다. ruleset을 쓸 수 있는 저장소는 ruleset도 함께 씁니다. 아래의 deny 규칙과 태그 보호는 프로젝트가 필요할 때 더합니다.
- 플레이북의 deny 규칙은 Claude가 default branch로 push하는 것만 막습니다(플레이북 5절의 D5-12). 플레이북 5.6의 장치(D5-13)도 default branch만 막습니다. Claude의 push를 명령 단계에서 한 번 더 막으려면 프로젝트의 `.claude/settings.json`의 `permissions.deny`에 규칙을 더합니다(선택). 아래는 `release/x.y` 형식의 예입니다. Claude Code 2.1.340에서 이 규칙이 `git push --tags`, `--follow-tags`, `origin release/1.5`, `origin +release/1.5`, `HEAD:release/1.5`를 막고 작업 브랜치의 push를 막지 않는 것을 확인했습니다(2026-12-10, 로컬 실행).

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
- pre-push hook(`.githooks/pre-push`)의 `RELEASE_BRANCHES`에 패턴을 넣습니다. 예: `RELEASE_BRANCHES='release/*'`. 사람과 Claude의 push를 모두 봅니다. 이미 있는 출시 브랜치에 커밋을 더하거나 바꾸는 push를 막습니다. 브랜치를 새로 자르는 push와 지우는 push는 막지 않습니다(4절). 그래서 지운 뒤 같은 이름으로 다시 만드는 두 번의 push는 막지 못합니다. 이 hook은 실수를 막는 장치입니다. `scripts/push-guard-test.sh`가 이 경우를 확인합니다. `git push --no-verify`와 `core.hooksPath`를 설정하지 않은 clone은 막지 못합니다(플레이북 5.6). 스킬의 preflight는 출시 브랜치가 있는데 이 값이 비어 있으면 알립니다.
- 다른 도구의 push와 `--no-verify`는 deny 규칙과 hook이 막지 못합니다. ruleset을 쓸 수 있는 저장소는 `refs/heads/release/*`에 ruleset을 둡니다. 플레이북의 ruleset JSON(`templates/reference/`)은 default branch만 대상입니다. 출시 브랜치용은 `include`를 `refs/heads/release/*`로 바꾸고 `deletion` 규칙을 뺍니다. 출시가 끝난 브랜치를 지우기 때문입니다(4절). 이 ruleset은 실행하지 않았습니다. 새 출시 브랜치를 자르는 push가 막히지 않는지 먼저 확인하세요. GitHub Free의 비공개 저장소는 ruleset을 쓸 수 없습니다(플레이북 2.2).

**2. cherry-pick PR을 만드는 쪽**

정한 것(사용자 결정, 2026-12-19): 세 단계를 나눕니다.

1. 사람이 출시에 넣을 수정을 고릅니다. 고른 PR에 `cp:` 라벨을 붙입니다(6절). Claude에게 붙이라고 시켜도 됩니다.
2. Claude가 `scripts/cherry-pick.sh pending`의 목록으로 cherry-pick PR을 만듭니다(9절).
3. 사람이 `scripts/merge-pr.sh <번호>`로 merge합니다.

`pr-work` skill(`templates/skills/pr-work.md`)은 `gh pr create --base <base 브랜치>`로 PR을 엽니다. 출시 브랜치로 가는 PR은 프로젝트 `CLAUDE.md`의 "cherry-pick PR" 절을 따릅니다. 그 절이 없으면 "push 전 절차"가 cherry-pick 브랜치에서 그대로 실행됩니다. `/simplify`와 4번의 수정이 출시 브랜치에만 있는 코드를 만듭니다(4절: trunk에서 cherry-pick한 커밋만). 리뷰와 PR 본문도 default branch와 비교해서, 출시 브랜치를 자른 뒤의 다른 cherry-pick까지 봅니다. 그래서 Branch for release를 고른 프로젝트는 `CLAUDE.md`에 아래 절을 넣습니다. 사람도 9절의 명령으로 만들 수 있습니다.

두 프로젝트가 라벨 규칙을 각자 `pr-work` skill에 썼고, 두 곳 모두 조건이 느슨하다는 리뷰를 받았습니다(2026-12-18). 아래 절의 라벨 줄을 그대로 씁니다. 이 절을 넣은 프로젝트에서 리뷰가 두 가지를 더 지적했습니다. 이 절이 `CLAUDE.md`의 다른 규칙(브랜치를 default branch에서 만든다, push마다 push 전 절차를 한다)과 충돌한다는 것과, 출시 브랜치에서 자른 브랜치에는 `scripts/cherry-pick.sh`가 없거나 옛 파일이라는 것입니다. 아래 절의 첫 줄과 verify 줄이 그 지적을 반영합니다. 그 뒤에 리뷰가 pending 줄에서 두 가지를 더 지적했습니다(2026-12-20). pending 줄도 작업 폴더의 파일을 실행했다는 것과, 목록을 전부 넣으라는 뜻으로 읽힌다는 것입니다. 예를 들어 `pending origin/release/2.12.1 rc`에는 다음 출시(2.13.0)의 수정과 버전 올림도 나옵니다. 아래 절의 pending 줄과 그다음 줄이 그 지적을 반영합니다.

```markdown
## cherry-pick PR

- 이 절은 출시 브랜치로 가는 브랜치에서 이 파일의 다른 규칙보다 먼저 적용한다. 브랜치를 만드는 규칙과 "push 전 절차"가 해당한다.
- 출시 브랜치로 가는 브랜치(`fix/<x.y>-…`)는 `origin/release/<x.y>`에서 만들고, `gh pr create --base release/<x.y>`로 연다. `pr-work` skill의 `<base 브랜치>`는 `release/<x.y>`다.
- push 전에 `<default branch>`의 `scripts/cherry-pick.sh`로 verify한다. 출시 브랜치에는 그 파일이 없거나 옛 파일일 수 있기 때문이다. 먼저 `git fetch -q origin`으로 출시 브랜치를 새로 받는다. 그다음 아래 명령을 한 번에 실행한다. `refs/heads/`를 붙이는 이유는 원격에 이름이 같은 태그가 있으면 짧은 이름이 태그를 가져오기 때문이다. `FETCH_HEAD`를 바로 commit으로 바꿔 쓰는 이유는 편집기나 다른 도구가 그 사이에 fetch하면 `FETCH_HEAD`가 바뀌기 때문이다. `${def}`처럼 중괄호를 쓰는 이유는 zsh가 `"$def:scripts"`의 `:s`를 치환 수정자로 읽어서 경로가 깨지기 때문이다.
  `git fetch -q origin refs/heads/<default branch> && def=$(git rev-parse FETCH_HEAD) && git show "${def}:scripts/cherry-pick.sh" > <임시 폴더>/cherry-pick.sh && sh <임시 폴더>/cherry-pick.sh verify origin/release/<x.y> HEAD "$def"`
  통과하면 push 전 절차를 실행하지 않는다. 원래 PR에서 리뷰한 변경과 같기 때문이다.
- 통과하지 않으면(충돌을 풀었으면) push 전 절차를 실행하되 `/simplify`는 실행하지 않는다. 리뷰는 `/code-review medium origin/release/<x.y>..HEAD`로 실행하고, `/security-review` 프롬프트에 "비교 기준은 origin/release/<x.y> 다"를 더한다. 리뷰의 발견 사항은 고치지 않고 보고한다. 고칠 것은 trunk에서 고치고 다시 cherry-pick한다.
- merge 확인은 `pr-work` skill대로 `<default branch>`의 `scripts/merge-gate.sh`에 `--cherry-pick`을 붙여 실행한다. 스크립트가 verify를 직접 실행한다.
- 원격에 출시 브랜치(`release/*`)가 생긴 뒤부터 `cp: rc`와 `cp: live` 라벨을 쓴다. 그 전에는 붙이지 않고 묻지 않는다.
- 라벨은 base가 `<default branch>`인 수정 PR에만 붙인다. `cp: rc`는 다음 정규 출시에, `cp: live`는 출시한 버전의 hotfix에 넣을 수정이다. cherry-pick PR에는 붙이지 않는다. 라벨을 지우지 않는다. 출시에 넣을지와 어느 라벨인지는 사용자가 정한다. 사용자가 말하지 않았으면 묻는다.
- 사용자가 cherry-pick PR을 요청하면 `<default branch>`의 `scripts/cherry-pick.sh`로 후보 목록을 구한다. verify 줄과 같은 이유로, 같은 방법으로 꺼낸 파일을 실행한다.
  `git fetch -q origin refs/heads/<default branch> && def=$(git rev-parse FETCH_HEAD) && git show "${def}:scripts/cherry-pick.sh" > <임시 폴더>/cherry-pick.sh && sh <임시 폴더>/cherry-pick.sh pending origin/release/<x.y> <rc 또는 live>`
- 목록은 후보다. 라벨에는 출시 버전이 없어서, 출시 브랜치가 둘 이상이면 다른 출시에 넣을 수정과 버전 올림도 나온다. 넣을 PR은 사용자가 고른다. 사용자가 고르지 않았으면 목록을 보여 주고 묻는다. 목록에 없는 PR은 넣지 않는다. 고른 PR은 출력 순서대로 넣는다.
- 출시 브랜치와 태그에 push하지 않는다.
```

**3. merge 뒤 trunk의 CI**
- 플레이북의 `ci.yml`은 `pull_request`에서만 실행합니다(플레이북 2.1). 각각 통과한 PR 두 개가 합쳐져서 trunk가 깨질 수 있습니다. 예: PR A가 함수 이름을 바꾸고, A보다 먼저 열린 PR B가 옛 이름을 부릅니다. 두 PR의 CI는 모두 통과하고, 둘 다 merge하면 빌드가 깨집니다.
- 플레이북의 템플릿 `trunk-ci.yml`이 이것을 맡습니다(플레이북 2.5, 사용자 결정 2026-12-19). default branch와 `release/*`에 push될 때마다 `scripts/check.sh`의 네 검사를 전체로 실행합니다. 실패하면 브랜치마다 issue 하나를 열고, 다음 실행이 통과하면 닫습니다. merge를 막지 않습니다.
- 템플릿 `ci.yml`에 `push` 트리거를 더하지 않습니다. 그 파일은 PR 번호(`concurrency`)와 `github.base_ref`(`--since`)를 씁니다. `push`에서는 둘 다 비어 있습니다.
- 설정 전에 자른 출시 브랜치에는 `trunk-ci.yml`이 없어서 실행되지 않습니다. 4번의 "`ci.yml`이 없는 출시 브랜치"와 같은 방법으로 넣습니다.

**4. 출시 브랜치로 가는 PR에서 막힐 수 있는 것**
- **리뷰 workflow가 default branch와 다름 (추정, 실행하지 않음):** PR의 workflow는 PR의 merge commit에 든 파일로 실행됩니다. 출시 브랜치로 가는 PR의 merge commit에는 출시 브랜치의 workflow가 들어갑니다. 출시 브랜치를 자른 뒤 trunk에서 리뷰 workflow를 고치면 두 파일이 달라집니다. 출시 브랜치는 trunk로 merge하지 않아서 다시 같아지지 않습니다. Action은 workflow 파일이 default branch의 것과 같아야 토큰을 받습니다(플레이북 3.1의 예외 "default branch의 workflow를 고친 직후의 열린 PR"). 그러면 리뷰가 실패하고 merge gate가 막습니다. 방법은 두 가지입니다. workflow를 고친 trunk의 커밋을 출시 브랜치에도 cherry-pick합니다. 또는 그 PR을 `scripts/merge-pr.sh <번호> --reviewed-by-me "<이유>"`로 merge합니다(플레이북 5.3).
- **`ci.yml`이 없는 출시 브랜치:** 플레이북을 설정하기 전에 자른 출시 브랜치에는 `ci.yml`도 `scripts/merge-pr.sh`도 없습니다. `.githooks/`도 없어서 그 브랜치의 checkout에서는 pre-push hook과 commit gate가 실행되지 않습니다(로컬 실행으로 확인, git 2.54, 2026-12-10). 필수 CI가 실행되지 않아서 merge gate가 막습니다. `--reviewed-by-me`도 필수 CI를 요구합니다(`scripts/merge-pr.sh`가 `merge-gate.sh --no-ai-review`를 부름). 설정 커밋을 출시 브랜치에 cherry-pick하는 PR을 먼저 넣습니다. 그 PR의 merge commit에는 `ci.yml`이 있어서 CI가 실행될 것으로 봅니다(추정, 실행하지 않음).

**5. cherry-pick PR의 merge**
- `scripts/merge-gate.sh <번호> --cherry-pick`은 base가 default branch가 아니면 default branch의 `scripts/cherry-pick.sh verify`로 PR의 커밋을 봅니다. 모든 커밋이 아래를 채우면 cherry-pick PR로 판정합니다. `scripts/merge-pr.sh`는 base가 default branch가 아니면 이 옵션을 줍니다. Claude도 `pr-work` skill에 따라 같은 옵션으로 확인합니다.
  - `(cherry picked from commit <SHA>)` 줄이 있습니다.
  - 그 SHA가 default branch에 있습니다.
  - 원본이 출시 브랜치에 아직 없습니다. 이미 있으면 넣은 뒤 되돌린 변경을 다시 넣는 경우입니다.
  - default branch에서 원본을 되돌리지 않았습니다(`This reverts commit <SHA>`).
  - 원본의 변경을 그 커밋의 부모 위에 다시 적용한 tree가 그 커밋의 tree와 정확히 같습니다(`git merge-tree`). 공백, 파일 mode, binary도 비교합니다. 충돌을 풀었거나 손으로 고친 커밋은 다릅니다. git 2.40 미만에서는 이 확인이 실패해서 일반 PR로 판정합니다.
  - 1.7.0은 `git patch-id --stable`로 비교했습니다. patch-id는 줄 안의 공백을 지우고 해시합니다. 그래서 문자열 안의 공백이나 YAML 들여쓰기만 바꾼 커밋을 원본과 같다고 봤습니다. 리뷰를 받지 않은 변경이 이 경로로 들어갈 수 있었습니다. 두 프로젝트의 보안 리뷰가 찾았습니다(2026-12-18). `scripts/cherry-pick-test.sh`에 이 경우를 넣었습니다.
  - merge 커밋이 아닙니다.
- cherry-pick PR이면 AI 리뷰의 check, 위험 등급, 봇이 연 리뷰 스레드를 보지 않습니다. 위험 등급 자리에 `risk: cherry-pick`을 출력합니다. CI와 사람이 연 스레드는 봅니다. 확인 질문은 "이 수정을 이번 출시에 넣는 것이 맞는가"입니다. 조건을 채우지 못하면 일반 PR과 같은 조건으로 판정합니다.
- 이유: 실제 프로젝트에서 변경이 같은 cherry-pick PR에 AI 리뷰가 스레드 5개를 열었습니다. 4개는 원래 PR에서 이미 답한 지적이었습니다. 열린 스레드 때문에 merge gate가 막았습니다(2026-12-18). Rust는 backport에서 크게 바꾸지 않았으면 작성자가 스스로 승인하게 합니다. Kubernetes는 원래 PR과 `.patch`를 비교해서 리뷰하라고 권합니다(9절의 근거).
- `cherry-pick.sh`와 `merge-gate.sh`는 default branch의 파일을 씁니다. PR이 자기를 판정하는 기준을 고치지 못하게 하기 위해서입니다. default branch에 `cherry-pick.sh`가 없으면 이 판정을 하지 않습니다.
- 하지 않은 것: AI 리뷰 workflow는 cherry-pick PR에서도 실행되고 스레드를 엽니다. 실행을 막지 않았습니다. 출시 브랜치로 가는 PR은 출시 브랜치의 workflow 파일로 실행되어서(4번), 고쳐도 이미 자른 브랜치에는 적용되지 않습니다. Merge Gate workflow는 `--cherry-pick` 없이 판정해서 `merge:blocked`를 붙입니다. `scripts/merge-pr.sh`가 다시 판정하고 라벨을 맞춥니다.
- `--reviewed-by-me`를 주면 이 판정을 하지 않습니다.
- 판정은 base에 따라 다릅니다. `--match-head-commit`은 merge하는 순간의 head만 확인합니다. 그래서 `scripts/merge-pr.sh`는 판정 결과를 처음 읽은 값과 비교합니다(1.7.6, 1.7.7, 1.7.9, 1.7.10, 실제 프로젝트의 리뷰가 찾음).
  - `merge-gate.sh`가 출력한 `head:`와 `base:`가 처음 읽은 값과 같아야 합니다. 기다리는 동안 force-push나 base 변경으로 바꿨다가 되돌린 경우를 찾습니다.
  - `merge-gate.sh`는 판정을 마친 뒤 head와 base를 다시 읽습니다. 판정하는 동안 바뀌었으면 `result: pending`을 출력합니다. check와 스레드는 PR 번호로 읽어서, 판정 중에 head가 바뀌면 다른 commit의 결과를 섞어 읽을 수 있기 때문입니다.
  - 확인을 받은 뒤 `gh pr merge` 직전에 base를 다시 읽습니다.
  - `--reviewed-by-me`의 댓글은 이 base 확인보다 앞에 답니다. 그래서 merge가 멈춰도 댓글은 남습니다. 댓글은 "merge를 시도합니다"라고 씁니다.
  - 이 확인은 틈을 줄이지만 없애지 못합니다. 다시 읽은 뒤 merge까지의 사이에 base를 바꾸면 막지 못합니다. `gh pr merge`에는 base를 고정하는 옵션이 없습니다.
  - base를 바꾼 뒤 다시 실행해도 CI와 리뷰 workflow는 다시 실행되지 않습니다. base를 바꾸면 GitHub는 `pull_request`의 `edited` 이벤트를 보내는데, 템플릿의 workflow는 이 이벤트에서 실행하지 않습니다. 그래서 옛 base에서 받은 결과로 판정합니다. base를 바꿨으면 PR을 닫았다가 다시 엽니다. `reopened` 이벤트로 CI와 리뷰 workflow가 다시 실행됩니다. 다시 연 직후에는 새 실행이 아직 시작되지 않아서 옛 base에서 받은 통과 결과가 보입니다. 그때 `merge-gate.sh`는 `ready`를 출력할 수 있습니다. 그래서 `gh pr checks <번호>`에 새 실행이 보일 때까지 기다리고, `gh pr checks <번호> --watch`로 끝나기를 기다린 뒤에 `scripts/merge-pr.sh`를 실행합니다(1.7.10, 실제 프로젝트의 리뷰가 찾음). 빈 commit을 push하지 않습니다. 빈 commit에는 `(cherry picked from commit <SHA>)` 줄이 없어서 cherry-pick PR이 일반 PR로 판정됩니다(1.7.7의 안내가 틀렸습니다. 실제 프로젝트의 리뷰가 찾음).
- 알려진 한계(실제 프로젝트의 리뷰가 찾았고, 고치지 않았습니다. 2026-12-18):
  - verify는 원본이 default branch에 있는지만 봅니다. rebase나 merge commit으로 merge한 PR의 중간 커밋도 원본이 됩니다. 5절은 squash merge만 쓰라고 합니다.
  - `pending`은 default branch에서 되돌린 PR도 출력합니다. 그 PR을 cherry-pick하면 verify가 막습니다.
  - `pending`과 `filter`는 출시 브랜치에 `(cherry picked from commit <SHA>)` 줄이 있으면 들어간 것으로 봅니다. 같은 PR 안에서 cherry-pick한 뒤 되돌린 경우는 들어간 것으로 잘못 봅니다.
- 1.7.3까지는 `scripts/merge-pr.sh`가 verify하고, `merge-gate.sh --cherry-pick`은 옵션을 확인 없이 믿었습니다. 그래서 Claude가 이 옵션으로 확인하면 cherry-pick이 아닌 PR도 `ready`가 될 수 있었고, `pr-work`는 이 옵션을 쓰지 않아서 cherry-pick PR을 항상 `blocked`로 보고했습니다. 실제 프로젝트의 리뷰가 찾았습니다(2026-12-18). 1.7.4부터 `merge-gate.sh`가 직접 verify합니다. `merge-pr.sh`는 default branch의 `merge-gate.sh`가 직접 verify하는 파일일 때만 이 옵션을 줍니다.

## 14. 결정

| 항목 | 값 | 정한 쪽 |
|---|---|---|
| trunk에 넣는 방법 (2절) | 짧은 feature 브랜치 + PR | 플레이북 (계층 2–5가 PR에서 실행) |
| 출시 방법 (3절) | `<Release from trunk / Branch for release>`. 기본값 없음 | 프로젝트를 설정할 때 사용자가 정함 (사용자 결정, 2026-12-19) |
| 출시 브랜치 이름 (4절) | `release/x.y`(hotfix는 같은 브랜치) 또는 `release/x.y.z`(hotfix는 출시 태그에서 자름). 두 형식을 모두 다룸 | 사용자 결정 |
| merge 방식 (5절) | squash | 사용자 결정 |
| GitHub 저장소의 PR 설정 (5절) | squash merge만 허용, 기본 메시지는 `Pull request title and commit details`. 출시 브랜치를 쓰면 필수 | 사용자 결정 |
| PR 제목 형식 (6절) | `<형식>` | 미정 |
| PR 제목의 버전 (6절) | 쓰지 않음 | 사용자 결정 |
| 넣을 출시의 표시 (6절) | 출시 종류 라벨 두 개(`cp: rc` 다음 정규 출시, `cp: live` hotfix). 후보 표시만 하고 지우지 않음. 넣었는지는 `scripts/cherry-pick.sh`가 계산 | 사용자 결정 (2026-12-18) |
| feature flag (7절) | 쓰지 않음 | 사용자 결정 |
| flag 삭제 기한 (7절, flag를 쓸 때) | `<기간>` | 미정 |
| 채널과 태그, 빌드 번호 (8절) | 내부·베타·스토어, RC 태그, 승인 후 정식 태그, CI 전역 빌드 번호 | 사용자 결정 (그림) |
| `main` 내부 빌드의 버전 (8절) | `<규칙>` | 미정 |
| hotfix의 베타·QA (8절) | 생략 | 사용자 결정 |
| cherry-pick을 넣는 방법 (9절) | 출시 브랜치를 대상으로 한 PR. 변경이 같으면 AI 리뷰를 다시 요구하지 않음(13절 5번) | 사용자 결정 (2026-12-18) |
| `main`이 깨졌을 때의 revert PR (10절) | AI 리뷰를 기다린다 | 사용자 결정 |
| 출시 브랜치 보호 (13절, Branch for release일 때) | pre-push hook의 `RELEASE_BRANCHES`. ruleset을 쓸 수 있으면 ruleset도 함께 | 사용자 결정 (2026-12-19) |
| cherry-pick PR을 만드는 쪽 (13절, Branch for release일 때) | 사람이 라벨로 고르고, Claude가 PR을 만들고, 사람이 merge | 사용자 결정 (2026-12-19) |
| merge 뒤 trunk의 CI (13절) | 쓴다. 템플릿 `trunk-ci.yml`. 실패하면 issue를 열고 통과하면 닫음 | 사용자 결정 (2026-12-19) |

## 15. 확인하지 못한 것

- 두 프로젝트가 6절의 라벨을 적용했습니다(2026-12-18). 9절의 출시 흐름 전체는 실제 출시에서 실행하지 않았습니다.
- `scripts/cherry-pick.sh`의 `filter`와 `verify`는 `scripts/cherry-pick-test.sh`가 임시 저장소에서 확인합니다. GitHub의 squash merge는 `git merge --squash`로 흉내 냈습니다. `pending`과 `verify`는 실제 저장소 하나에서 읽기만 해서 확인했습니다(2026-12-18). `pending`은 아직 넣지 않은 PR 하나를 찾았고, `verify`는 그 PR의 cherry-pick PR을 통과시켰습니다.
- cherry-pick 판정으로 GitHub에서 merge한 적은 없습니다. 1.7.4의 `merge-gate.sh --cherry-pick`은 실제 프로젝트의 cherry-pick PR에서 `risk: cherry-pick`, `result: ready`를 출력했습니다(2026-12-18, `--label` 없이 실행). 봇이 연 스레드의 `author.__typename`이 `Bot`인 것은 GitHub GraphQL로 확인했습니다.
- cherry-pick PR을 GitHub에서 squash merge한 커밋에 `(cherry picked from commit …)` 줄이 남는지는 확인하지 않았습니다. `main`으로 가는 PR에서, 기본 메시지가 `Pull request title and commit details`이면 squash 커밋의 본문에 커밋 메시지가 들어가는 것은 확인했습니다.
- `scripts/merge-pr.sh`는 `gh pr merge`로 merge합니다. gh는 `--subject`가 없으면 제목을 보내지 않습니다. 그때 API merge는 저장소의 기본 메시지 설정(5절)을 따릅니다([GitHub changelog](https://github.blog/changelog/2022-08-23-new-options-for-controlling-the-default-commit-message-when-merging-a-pull-request/)). 실행하지 않았습니다. 처음 merge한 뒤 `git log -1 origin/main`으로 확인하세요. 다르면 `scripts/merge-pr.sh <번호> --squash --delete-branch --subject "<PR 제목> (#<번호>)"`를 씁니다.
- 출시 브랜치를 대상으로 한 PR은 GitHub에서 실행하지 않았습니다. base가 default branch가 아닌 다른 PR에서는 CI와 리뷰가 실행됐습니다(플레이북 2.1). workflow 파일과 스크립트를 읽어서 확인했습니다. PR에서 실행되는 네 workflow에는 브랜치 필터가 없어서 이 PR에서도 실행됩니다. `ci`, `risk` job, 보안 리뷰는 base 브랜치(`github.base_ref`)와 비교합니다. `.github/risk-paths`도 base 브랜치의 것을 읽습니다. `review` job은 default branch의 `REVIEW.md`를 읽습니다. `merge-gate.yml`은 default branch의 스크립트로 판정합니다. 13절의 4번은 추정입니다.
- `flutter build`의 옵션은 문서로만 확인했습니다.
