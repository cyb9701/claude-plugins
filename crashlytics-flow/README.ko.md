# crashlytics-flow

🌐 [English](README.md) | **한국어**

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](../LICENSE)
[![Claude Code](https://img.shields.io/badge/Claude%20Code-Plugin-orange)](https://github.com/anthropics/claude-code)

> Firebase Crashlytics 크래시를 GitHub Issue로 옮기고, Issue마다 수정 PR을 만드는 Claude Code 플러그인입니다.
> **공식 Anthropic 제품이 아닌 개인 프로젝트입니다.**

## 스킬 목록

| 스킬                       | 호출 형식                                                  | 용도                                                                                                            |
| -------------------------- | ---------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| `crashlytics-to-issue`     | `/crashlytics-flow:crashlytics-to-issue`                   | Firebase Crashlytics의 미해결 크래시·ANR을 GitHub Issue로 동기화하고 회귀를 자동 감지합니다.                    |
| `crashlytics-issue-to-fix` | `/crashlytics-flow:crashlytics-issue-to-fix [<issue#>...]` | Crashlytics 연동 GitHub Issue를 워크트리 격리 환경에서 분석하고, 이슈마다 PR 1개를 생성해 일괄 검토·머지합니다. |

## 설치

### 마켓플레이스를 통한 설치 (권장)

Claude Code를 열고 세션 안에서 아래 명령을 실행합니다:

```shell
/plugin marketplace add cyb9701/claude-plugins
/plugin install crashlytics-flow@choiyubin
/reload-plugins
```

### 로컬 개발

```bash
git clone https://github.com/cyb9701/claude-plugins.git
claude --plugin-dir ./claude-plugins/crashlytics-flow
```

재시작 없이 변경 사항을 적용하려면:

```shell
/reload-plugins
```

## 권한 설정

두 스킬은 Claude Code 의 표준 권한 흐름을 따릅니다. 프로젝트 첫 호출 시 `Yes, and don't ask again` 을 선택하면 이후 호출에서는 묻지 않습니다.

## 사전 요구사항

- Claude Code 최신 버전 (플러그인 시스템 지원)
- Firebase MCP 도구군 (`mcp__firebase__*`) 활성화
- GitHub CLI (`gh`) 인증 완료 (`gh auth status`로 확인)
- `git` 2.5+ (`crashlytics-issue-to-fix`의 워크트리 기반 동작에 필수)
- 첫 실행 시 자동 셋업 대화에서 프로젝트·앱·레포·라벨 선택

상세 환경 셋업은 각 스킬의 `references/installation.md`를 참고하세요.

## 사용 예시

### Crashlytics 크래시를 GitHub Issue로 동기화

```shell
/crashlytics-flow:crashlytics-to-issue
```

### Crashlytics Issue 자동 수정

```shell
# 라벨로 조회된 모든 이슈 처리
/crashlytics-flow:crashlytics-issue-to-fix

# 특정 이슈만 지정
/crashlytics-flow:crashlytics-issue-to-fix 150 151 152
```

## 설정 저장소

`user` 범위로 한 번만 설치해도, 두 스킬은 사용자별 + **프로젝트별** 셋업 결과(Firebase project ID, GitHub repo, 라벨 선택 등)를 번들 기본값과 분리된 위치에 영구 저장합니다. 플러그인 업데이트는 번들 기본값을 교체하지만 사용자 데이터는 덮어쓰지 않으며, 각 프로젝트는 자기만의 격리된 서브디렉토리를 갖기 때문에 같은 머신에서 여러 프로젝트가 서로의 설정을 덮어쓰는 일이 없습니다 — 이것이 `user` 범위 설치를 기본 권장으로 삼는 이유입니다.

| 경로                                                                    | 역할                                                | 업데이트 후 보존 여부        |
| ----------------------------------------------------------------------- | --------------------------------------------------- | ---------------------------- |
| `${CLAUDE_SKILL_DIR}/config.json`                                       | 번들 기본값 템플릿 (severity 임계치, retry 정책 등) | 업데이트 시 새 버전으로 교체 |
| `${CLAUDE_PLUGIN_DATA}/<skill-name>/projects/<PROJECT_KEY>/config.json` | 사용자별 + 프로젝트별 셋업 결과                     | 업데이트 후에도 보존         |

`${CLAUDE_PLUGIN_DATA}`는 실제로 `~/.claude/plugins/data/crashlytics-flow*/` 경로로 해석됩니다(마켓플레이스 ID에 따라 suffix가 붙음).

> **`easy-claude-code`에서 옮겨 온 경우**: 플러그인 이름이 바뀌면 데이터 폴더도 바뀝니다. 기존 셋업을 이어 쓰려면 `~/.claude/plugins/data/easy-claude-code*/` 아래의 `crashlytics-to-issue/`, `crashlytics-issue-to-fix/` 를 새 `crashlytics-flow*/` 폴더로 복사하세요. 복사하지 않으면 첫 실행 때 셋업을 다시 묻습니다.

`<PROJECT_KEY>`는 호출 시점에 다음 우선순위로 자동 추출됩니다:

1. `git remote get-url origin` 성공 시 `<owner>-<repo>` 형태 (예: `cyb9701-my-app`)
2. 실패 시 `git rev-parse --show-toplevel`의 basename
3. 둘 다 실패 시 `pwd`의 basename

이 키 분리 덕분에 동일 사용자가 여러 프로젝트(회사 repo / 개인 repo / 오픈소스 fork 등)를 오갈 때 각 프로젝트의 Crashlytics 셋업이 서로 충돌하지 않고 독립 보존됩니다. 첫 실행 시 해당 프로젝트의 사용자 영구 저장소가 비어 있으면 스킬이 번들 기본값을 복사한 뒤 대화형 셋업을 자동으로 시작합니다.

설정을 다시 받으려면:

```shell
/crashlytics-flow:crashlytics-to-issue --reconfigure
/crashlytics-flow:crashlytics-issue-to-fix --reconfigure
```

## 디렉토리 구조

```
crashlytics-flow/
├── .claude-plugin/
│   └── plugin.json
├── README.md
├── README.ko.md
└── skills/
    ├── crashlytics-issue-to-fix/
    │   ├── SKILL.md
    │   ├── config.json
    │   └── references/
    └── crashlytics-to-issue/
        ├── SKILL.md
        ├── config.json
        └── references/
```

런타임 사용자 데이터(`~/.claude/plugins/data/crashlytics-flow*/`)는 플러그인에 포함되지 않으며, 첫 셋업 시 자동으로 생성됩니다.

## 라이선스

MIT
