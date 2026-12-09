#!/usr/bin/env python3
"""git-tidy hook — 스캔 표와 삭제 결과가 Claude 의 채팅 본문에 나오게 한다.

사용:
  show_report.py post    PostToolUse(Bash). scan.py 가 끝나면 "표를 본문에 쓰고 응답을 끝내라"는 추가 맥락을,
                         apply.py 가 끝나면 "결과를 본문에 쓰라"는 추가 맥락을 보낸다.
  show_report.py stop    Stop. 표를 본문에 쓰고 응답을 끝냈는데 아직 질문하지 않았으면, 끝내지 말고 질문 단계로
                         넘어가라고 돌려보낸다. 스캔마다 한 번만 한다.
  show_report.py ask     PreToolUse(AskUserQuestion). 마지막 스캔 뒤 본문에 표가 없으면 질문을 막는다.

흐름: 스캔 → (post 맥락) Claude 가 표를 본문에 쓰고 응답을 끝냄 → (stop) 질문 단계로 이어 감 → 질문 창.

왜 이렇게 하나(2026-12-10 실측):
- Claude Code 는 Bash·REPL 출력을 접어 둔다. 사용자는 Claude 가 본문에 쓴 텍스트만 읽는다.
- Code Mode(REPL) 세션에서 Claude 는 도구를 부르기 직전에 쓴 말을 본문이 아닌 thinking 에 넣었다. 표를 썼다고
  믿었지만 기록에는 thinking 만 있었고, 화면에는 한 줄 요약만 나왔다. 같은 세션에서 도구 없이 응답을 끝낼 때는
  표가 본문 텍스트로 제대로 나왔다. 그래서 표를 쓰는 응답과 질문하는 응답을 Stop hook 으로 나눈다.
- 질문 창은 preview 를 거부했고, 질문 문장에 목록을 넣으면 읽기 어려웠다. hook 의 systemMessage 로 표를
  띄우면 'PostToolUse:Bash says:' 로 나와 채팅 본문처럼 보이지 않았다(사용자 피드백).

스캔은 PLAN 경로로 구분한다. 기록 파일은 늦게 써지는 줄이 있어 줄 번호로는 같은 스캔을 알아보지 못했다.
어떤 경우에도 0 으로 끝나고, 판단할 수 없으면 아무것도 내보내지 않는다(질문과 종료를 막지 않는다).
hook 이 실패하면 화면에 'hook failed' 가 남고, 정리 흐름과 상관없는 소음이 된다.
"""

import json
import os
import re
import sys
import tempfile

TABLE_HEAD = "git-tidy · 저장소"
PLAN_RE = re.compile(r"PLAN: (\S+\.json)")
ID_RE = re.compile(r"^\s+(?:└ )?[WB]\d+ ", re.M)
# 표 없이 부른 질문을 같은 스캔에서 이 횟수만큼 막은 뒤에는 통과시킨다. 끝내 표를 쓰지 못해도 정리가 멈추지 않게 한다.
MAX_DENIES = 2

SHOW_TABLE = ("스캔 출력의 첫 줄('git-tidy ·')부터 PLAN 줄 앞까지를 코드 블록 하나로 본문에 그대로 쓰고, "
              "그 아래에 '아직 아무것도 지우지 않았습니다.' 한 문장을 쓴 뒤 이 응답을 끝낸다. 이 응답에서는 질문 도구를 "
              "부르지 않는다. 도구를 부르기 직전에 쓴 말은 화면에 나오지 않는 경우가 있어서다. 응답이 끝나면 hook 이 "
              "질문 단계로 이어 준다.")
POST_CONTEXT = {
    "scan": "git-tidy: 사용자는 방금 스캔 출력을 볼 수 없다. " + SHOW_TABLE,
    "apply": ("git-tidy: 사용자는 방금 apply 출력을 볼 수 없다. NEXT 줄을 뺀 출력(지움·건너뜀·남김·복구)을 본문에 "
              "코드 블록 하나로 그대로 쓴다."),
}
# 이 문장은 사용자 화면에도 'Stop hook reported a problem' 아래에 나온다. 그래서 첫 문장은 사용자에게 하는 말로 쓴다.
STOP_REASON = ("git-tidy: 표를 보여 드렸으니 이어서 질문합니다. (Claude: 표를 다시 쓰지 말고 SKILL.md 2장의 질문을 "
               "지금 AskUserQuestion 으로 부른다. dry-run 이거나 비대화형 실행이면 질문하지 않고 그대로 끝낸다.)")
ASK_REASON = "git-tidy: 아직 사용자가 스캔 표를 보지 못했다. 질문을 부르지 말고 " + SHOW_TABLE


def script_of(command):
    if "git-tidy/scripts/scan.py" in command:
        return "scan"
    if "git-tidy/scripts/apply.py" in command:
        return "apply"
    return None


def post(data):
    if data.get("tool_name") != "Bash":
        return
    command = str((data.get("tool_input") or {}).get("command", ""))
    script = script_of(command)
    if not script or "--json" in command:
        return
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PostToolUse",
                                             "additionalContext": POST_CONTEXT[script]}}, ensure_ascii=False))


def entries(path):
    with open(path) as fh:
        for line in fh:
            try:
                yield json.loads(line)
            except ValueError:
                continue


def strings(x):
    if isinstance(x, str):
        yield x
    elif isinstance(x, list):
        for v in x:
            yield from strings(v)
    elif isinstance(x, dict):
        for v in x.values():
            yield from strings(v)


def scan_output(d):
    """도구 결과나 REPL 이벤트에 든 스캔 출력 문자열. 없으면 None.

    기록에는 같은 표가 다른 항목에도 들어간다. api-request-blob 은 요청 전체(이전 도구 결과 포함)를 담고,
    isMeta 사용자 항목은 SKILL.md 본문(예시 표와 PLAN 설명)을 담는다. 이들을 스캔으로 세면 엉뚱한 때에 질문을
    막는다. 그래서 도구 결과(user + tool_result)와 attachment(REPL poll_events)만 본다.
    """
    kind = d.get("type")
    if kind == "user" and not d.get("isMeta"):
        content = (d.get("message") or {}).get("content")
        if not isinstance(content, list):
            return None
        source = [b for b in content if isinstance(b, dict) and b.get("type") == "tool_result"]
    elif kind == "attachment":
        source = d.get("attachment")
    else:
        return None
    for s in strings(source):
        if TABLE_HEAD in s and PLAN_RE.search(s):
            return s
    return None


def assistant_blocks(d):
    if d.get("type") != "assistant":
        return []
    content = (d.get("message") or {}).get("content")
    return [b for b in content if isinstance(b, dict)] if isinstance(content, list) else []


def is_question(b):
    if b.get("type") != "tool_use":
        return False
    if b.get("name") == "AskUserQuestion":
        return True
    return "AskUserQuestion" in json.dumps(b.get("input") or {}, ensure_ascii=False)


def read_state(data):
    """마지막 스캔 뒤 상황. (plan, 고를 id 가 있는가, 표를 본문에 썼는가, 질문했는가). 스캔이 없으면 None."""
    path = data.get("transcript_path")
    if not path or not os.path.isfile(path):
        return None
    plan, has_ids, shown, asked = None, False, False, False
    for d in entries(path):
        out = scan_output(d)
        if out:
            p = PLAN_RE.search(out).group(1)
            if p != plan:
                plan, shown, asked = p, False, False
            has_ids = bool(ID_RE.search(out.split("PLAN: ")[0]))
            continue
        if plan is None:
            continue
        for b in assistant_blocks(d):
            if b.get("type") == "text" and TABLE_HEAD in b.get("text", ""):
                shown = True
            elif is_question(b):
                asked = True
    if plan is None:
        return None
    return plan, has_ids, shown, asked


def counter(data, name, plan):
    """스캔(plan)마다 따로 세는 횟수. 세션별 파일에 둔다."""
    path = os.path.join(tempfile.gettempdir(), "git-tidy", "%s-%s.json" % (name, data.get("session_id", "x")))
    try:
        with open(path) as fh:
            state = json.load(fh)
    except (OSError, ValueError):
        state = {}
    n = state.get("count", 0) if state.get("plan") == plan else 0

    def bump():
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as fh:
            json.dump({"plan": plan, "count": n + 1}, fh)
    return n, bump


def stop(data):
    st = read_state(data)
    if not st:
        return
    plan, has_ids, shown, asked = st
    # Stop 이 불릴 때 마지막 응답 텍스트는 아직 기록 파일에 없다(2026-12-10 실측). 입력의 last_assistant_message 로 본다.
    shown = shown or TABLE_HEAD in str(data.get("last_assistant_message") or "")
    if not (has_ids and shown and not asked):
        return
    n, bump = counter(data, "stop", plan)
    if n >= 1:
        return
    bump()
    print(json.dumps({"decision": "block", "reason": STOP_REASON}, ensure_ascii=False))


def ask(data):
    st = read_state(data)
    if not st or st[2]:
        return
    n, bump = counter(data, "ask", st[0])
    if n >= MAX_DENIES:
        return
    bump()
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                             "permissionDecisionReason": ASK_REASON}}, ensure_ascii=False))


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "post"
    data = json.load(sys.stdin)
    {"ask": ask, "stop": stop}.get(mode, post)(data)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)
