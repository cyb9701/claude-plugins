# choiyubin-skills

🌐 [English](README.md) | **한국어**

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](../LICENSE)
[![Claude Code](https://img.shields.io/badge/Claude%20Code-Plugin-orange)](https://github.com/anthropics/claude-code)

> 제가 Claude Code 작업에 쓰려고 직접 만든 스킬 모음입니다. 프롬프트 정제, spec 작성, 스킬 탐색, git 워크트리 정리, 구현 후 검사, 코드 리뷰 계층 설정과 유지보수를 담았습니다.
> **공식 Anthropic 제품이 아닌 개인 프로젝트입니다.**

## 스킬 목록

| 스킬            | 호출 형식                                                    | 용도                                                                                                                                                                            |
| --------------- | ------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `prompt-refine` | `/choiyubin-skills:prompt-refine <텍스트 또는 파일>`         | 초안 프롬프트를 메타 프롬프트로 정리하고 첨삭합니다. 문장을 역할·맥락·입력·과제·제약·완료 기준·출력 형식 XML 태그로 나누고, 에이전트가 한 가지 뜻으로 읽게 표현을 다듬습니다. 초안에 없는 내용은 더하지 않고, 바꾼 곳을 첨삭 노트로 알려 줍니다. |
| `spec-handoff`  | `/choiyubin-skills:spec-handoff <요구사항 또는 파일 경로>`           | 기획이나 요구사항을, 다른 세션의 구현 에이전트가 문서만 읽고 구현할 수 있는 spec 으로 만듭니다. 요청을 정리하고, 결정할 부분을 `grilling`·`domain-modeling` 으로 정한 뒤, 요구사항·결정·실행 가능한 성공 기준을 `specs/<날짜>-<이름>/spec.md` 에 씁니다. 새 서브에이전트가 검토하고, 특정 에이전트를 부르지 않는 인계 프롬프트를 출력해, 구현 에이전트가 구현 방식을 스스로 정하게 합니다. |
| `skill-tree`    | `/choiyubin-skills:skill-tree [<lang>] [<query>]`            | 활성 플러그인·user·project 영역의 모든 스킬을 마크다운 표로 출력합니다. 키워드 필터와 ISO 언어 코드 기반 description 번역을 지원합니다.                                         |
| `git-tidy`      | `/choiyubin-skills:git-tidy [all \| <저장소 경로>] [dry-run] [no-fetch]` | 끝난 작업의 git 워크트리와 브랜치(로컬·원격)를 찾아 표로 보여 주고, 사용자가 고른 것만 지웁니다. CLI, paseo, orca, Claude 데스크톱에서 만든 워크트리를 모두 다룹니다.            |
| `impl-check`    | `/choiyubin-skills:impl-check [문서 경로…] [범위] [요구사항]` | 구현을 마친 변경을 simplify → code-review(문서를 주면 요구사항 대조) → lint·typecheck·test → 실행 검증 순서로 검사하고 고칩니다. 검사는 별도 서브에이전트가 합니다.             |
| `setup-code-review-layers` | `/choiyubin-skills:setup-code-review-layers [범위나 요청]` | 코드 리뷰 계층 플레이북의 계층 1–5(PR 전 검증, 필수 CI·merge 뒤 trunk CI·PR 템플릿, PR마다 AI 리뷰, 보안 리뷰, 위험 등급·사람 승인)를 지금 프로젝트에 설정합니다. 이어서 설정하거나 상태만 점검할 수도 있습니다. |
| `maintain-code-review-layers` | `/choiyubin-skills:maintain-code-review-layers [대상이나 요청]` | 설정 뒤에 프로젝트가 바뀌어 낡은 계층 파일(`scripts/check.sh`, `verify` skill, `REVIEW.md`의 경로, `.github/risk-paths`, risk prompt의 등급 예시, setup action과 CI 러너)을 찾습니다. 프로젝트의 `review-rules` 절차로 리뷰 규칙 후보도 모읍니다. 사용자가 고른 항목만 고쳐서 PR로 넣습니다. 플러그인의 템플릿이 새 판이면, setup 스킬의 템플릿 갱신 절차로 템플릿 파일도 별도 PR로 바꿉니다. 점검만 할 수도 있습니다. |

일곱 스킬 모두 `disable-model-invocation: true` 라서 슬래시 명령으로만 부릅니다. 자연어 요청으로는 실행되지 않습니다.

## 설치

### 마켓플레이스를 통한 설치 (권장)

Claude Code를 열고 세션 안에서 아래 명령을 실행합니다:

```shell
/plugin marketplace add cyb9701/claude-plugins
/plugin install choiyubin-skills@choiyubin
/reload-plugins
```

### 로컬 개발

```bash
git clone https://github.com/cyb9701/claude-plugins.git
claude --plugin-dir ./claude-plugins/choiyubin-skills
```

재시작 없이 변경 사항을 적용하려면 `/reload-plugins` 를 실행합니다.

## 사전 요구사항

| 스킬            | 필요한 것                                                                                                                                                  |
| --------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `prompt-refine` | 없음. 초안만 다룹니다. 프로젝트를 읽거나 명령을 실행하거나 질문하지 않습니다. 파일 경로를 주면 그 파일만 읽습니다.                                                |
| `spec-handoff`  | `grilling`·`domain-modeling` 을 위한 `mattpocock-skills` 플러그인. 없으면 `grilling` 방식의 인터뷰를 스킬이 직접 합니다. 이미 있는 `GLOSSARY.md` 는 읽기만 하고, 용어집과 ADR 은 새로 만들지 않습니다. `specs/` 아래와, `domain-modeling` 을 부를 때 `GLOSSARY.md`·`docs/adr/` 에만 씁니다. 커밋하지 않습니다. |
| `skill-tree`    | `python3` (표준 라이브러리만 씀)                                                                                                                           |
| `git-tidy`      | `python3`, `git`. `gh`, `paseo`, `orca`, `lsof` 가 있으면 판정에 씁니다. 응답하지 않는 도구의 워크트리는 '건드리지 않음'으로 둡니다.                        |
| `impl-check`    | `git`. 실행 검증은 대상에 따라 웹이면 ego-browser, 모바일이면 `adb`·`xcrun simctl` 을 씁니다. 러너 에이전트 `choiyubin-skills:impl-check-runner` 가 함께 설치됩니다. |
| `setup-code-review-layers` | `git`, `jq`, `gh`(인증 완료), git 2.31 이상(commit gate). 계층 2–5 는 GitHub 원격 저장소가 필요합니다. 첫 단계의 `preflight.sh` 가 조건을 점검하고 아무것도 바꾸지 않습니다. |
| `maintain-code-review-layers` | `setup-code-review-layers` 로 설정한 프로젝트(같은 플러그인에 있는 그 스킬의 플레이북과 스크립트를 씁니다). `git`. PR 라벨, CI 시간, 리뷰 스레드를 읽을 때 `gh`(인증 완료). 진단 스크립트 `drift.sh` 는 읽기만 합니다. |

## 권한 설정

`skill-tree` 는 `` !`<command>` `` 사전 실행 syntax 를 씁니다. Python 스크립트가 Claude 가 스킬 본문을 읽기 _전에_ 실행되므로 권한 프롬프트가 뜨지 않습니다.

`git-tidy` 는 `allowed-tools` 로 자기 `scripts/scan.py`, `scripts/apply.py` 실행만 허용합니다. 삭제는 반드시 `apply.py` 를 거칩니다. `apply.py` 는 삭제 직전에 상태를 다시 계산하고, 지운 브랜치를 `refs/git-tidy/trash/` 에 30일 남깁니다. 스킬 전용 hook(`scripts/show_report.py`)은 표가 대화 본문에 나오게 돕습니다. 스캔 뒤 Claude 에게 표를 본문에 쓰라고 알리고, 표를 쓴 응답을 질문 단계로 이어 주며(`Stop`), 표 없이 부른 질문은 막습니다(`PreToolUse`). git 을 실행하거나 무언가를 지우지 않습니다.

나머지 스킬은 Claude Code 의 표준 권한 흐름을 따릅니다.

## 사용 예시

```shell
# 프롬프트 정제
/choiyubin-skills:prompt-refine 이 프롬프트 다듬어줘: "코드 리뷰 부탁해"

# 구현 에이전트에 넘길 spec 작성
/choiyubin-skills:spec-handoff docs/feature-request.md

# 활성 스킬 목록 (키워드 필터, 설명 번역)
/choiyubin-skills:skill-tree
/choiyubin-skills:skill-tree crashlytics
/choiyubin-skills:skill-tree ja prompt

# 현재 저장소의 끝난 워크트리·브랜치 정리
/choiyubin-skills:git-tidy
/choiyubin-skills:git-tidy all dry-run

# 미커밋 변경을 설계 문서와 대조해 검사
/choiyubin-skills:impl-check docs/plan.md 미커밋

# 코드 리뷰 계층 설정 (범위 지정, 이어서 설정, 점검만)
/choiyubin-skills:setup-code-review-layers
/choiyubin-skills:setup-code-review-layers 계층 1까지
/choiyubin-skills:setup-code-review-layers 점검만

# 설정 뒤 프로젝트가 바뀌었을 때 계층 다시 맞추기 (점검만, 대상 하나만)
/choiyubin-skills:maintain-code-review-layers
/choiyubin-skills:maintain-code-review-layers 점검만
/choiyubin-skills:maintain-code-review-layers verify만
```

`skill-tree` 는 다음 세 위치를 스캔해 하나의 표로 합칩니다. 언어 코드를 첫 인자로 주면 **Description 칸만** 번역하고, 플러그인·스킬 이름은 그대로 둡니다.

| 출처          | 경로                                                               |
| ------------- | ------------------------------------------------------------------ |
| 플러그인 스킬 | `~/.claude/plugins/cache/<marketplace>/<plugin>/<version>/skills/` |
| 유저 스킬     | `~/.claude/skills/`                                                |
| 프로젝트 스킬 | `.claude/skills/` (현재 작업 디렉토리)                             |

`impl-check` 는 검사 기록(`decisions.tsv`, 증거, `report.md`)을 검사한 저장소의 `.git/impl-check/` 아래에 남깁니다. git 이 추적하지 않는 위치라 다음 검사 범위에 섞이지 않습니다.

## 디렉토리 구조

```
choiyubin-skills/
├── .claude-plugin/
│   └── plugin.json
├── agents/
│   └── impl-check-runner.md   # impl-check 가 띄우는 검사 러너
├── README.md
├── README.ko.md
└── skills/
    ├── git-tidy/
    │   ├── SKILL.md
    │   ├── references/
    │   ├── scripts/           # scan.py, apply.py, tidylib.py
    │   └── tests/             # run_tests.py (임시 저장소 fixture 로 검사)
    ├── impl-check/
    │   ├── SKILL.md
    │   ├── references/        # pipeline.md 외 단계별 문서
    │   └── scripts/
    ├── maintain-code-review-layers/
    │   ├── SKILL.md
    │   ├── evals/
    │   └── scripts/           # drift.sh (읽기만 하는 진단)
    ├── prompt-refine/
    │   ├── SKILL.md
    │   └── evals/
    ├── setup-code-review-layers/
    │   ├── SKILL.md
    │   ├── evals/
    │   ├── playbook/          # 플레이북 원문, 테스트 기록, 프로젝트에 복사할 templates/
    │   └── scripts/           # section.sh, preflight.sh, install.sh 등
    ├── skill-tree/
    │   ├── SKILL.md
    │   └── list-skills.py
    └── spec-handoff/
        ├── SKILL.md
        ├── evals/
        └── references/        # spec-template.md
```

## 라이선스

MIT
