#!/usr/bin/env python3
"""git-tidy scan — 정리 후보를 찾아 표로 보여 주고 plan 파일을 남긴다. 아무것도 지우지 않는다.

사용:
  scan.py                 현재 폴더가 속한 저장소
  scan.py <path>          지정 저장소
  scan.py --all           탐색 폴더(tidylib.scan_roots) 아래 모든 저장소. GIT_TIDY_ROOT=a:b 로 바꾼다
  --no-fetch              git fetch --prune 을 건너뛴다(빠르지만 원격 판정이 오래된 정보로 된다)
  --json                  표 대신 JSON 을 출력한다

plan 파일에는 항목 id 와 fingerprint 가 들어간다. apply.py 는 이 파일을 받아, 삭제 직전에
상태를 다시 계산해 fingerprint 가 같을 때만 지운다.
"""

import argparse
import json
import os
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tidylib as T  # noqa: E402

LABEL = {"safe": "지워도 됨", "review": "확인 필요", "keep": "건드리지 않음"}
OWNER = {"paseo": "paseo", "orca": "orca", "claude": "Claude", "manual": "수동"}


def assign_ids(results):
    w = b = 0
    for r in results:
        for it in r["worktrees"]:
            if it["class"] != "keep":
                w += 1
                it["id"] = "W%d" % w
        for it in r["branches"]:
            if it["class"] != "keep":
                b += 1
                it["id"] = "B%d" % b


SECTION_ORDER = ("safe", "review", "keep")
NEXT_STEP = ("NEXT: 사용자는 이 도구 출력을 볼 수 없습니다. 첫 줄('git-tidy ·')부터 PLAN 줄 앞까지를 "
             "본문에 코드 블록 하나로 그대로 쓰세요. 질문하는 때는 SKILL.md 1장 '표는 항상 먼저 보여 준다'를 따르세요.")
RULE_WIDTH = 44


def section_rule(title):
    head = "━━ %s " % title
    return head + "━" * max(4, RULE_WIDTH - len(head))


def scope_text(br):
    """브랜치를 고르면 무엇이 지워지는지. 질문의 '로컬만 지우기' 와 헷갈리지 않게 '로컬만' 이라는 말은 쓰지 않는다."""
    rm = br.get("remote") or {}
    if rm.get("action") == "delete":
        return "로컬+원격(%s)" % rm.get("ref")
    if rm.get("action") == "keep":
        return "로컬 · 원격 남김: %s" % rm.get("reason")
    return "로컬 · 원격 없음"


def repo_names(results):
    """all 에서는 저장소 이름(폴더 이름)만 보여 준다. 이름이 겹치면 홈 기준 경로로 보여 준다."""
    base = {}
    for r in results:
        base.setdefault(os.path.basename(r["repo"]), []).append(r["repo"])
    return {r["repo"]: (os.path.basename(r["repo"]) if len(base[os.path.basename(r["repo"])]) == 1
                        else T.short_home(r["repo"])) for r in results}


def repo_notes(r):
    notes = []
    if r["fetched"] is False:
        notes.append("fetch 실패: 원격은 지우지 않음")
    elif r["fetched"] is None:
        notes.append("fetch 생략: 원격 판정이 오래된 정보일 수 있음")
    if r["pr_system"] and not r["gh_ok"]:
        notes.append("gh 조회 실패: squash merge·열린 PR 판정 불가")
    return notes


def current_mark(br):
    cur = br.get("current") or {}
    if cur.get("where") == "main":
        return "⚑ 현재 브랜치 — 지우면 main checkout 이 같은 커밋의 detached HEAD 가 됩니다"
    return "⚑ 현재 브랜치 — 지우면 이 세션의 워크트리가 detached HEAD 가 됩니다(폴더는 남음)"


def branch_lines(br, indent, wt_ids, nested):
    """선택할 수 있는 브랜치 한 개. 이름 줄, 무엇을 지우는지, 이유 순서다."""
    pad = " " * indent
    out = ["%s%-4s %s" % (pad, br["id"], br["name"])]
    reasons = list(br["reasons"])
    body = pad + "     "
    if br.get("current"):
        # 첫 이유는 mark_current 가 붙인 설명이다. 같은 내용을 표시 줄로 짧게 보여 준다.
        reasons = reasons[1:]
        out.append(body + current_mark(br))
    wp = br.get("worktree_path")
    if nested:
        reasons = [x for x in reasons if "함께 골라야" not in x]
    if br["class"] == "safe" and len(reasons) <= 1:
        out.append(body + " · ".join([scope_text(br)] + reasons))
        return out
    out.append(body + scope_text(br))
    for x in reasons:
        out.append(body + "· " + x)
    if wp and wp != "main" and not br.get("current"):
        out.append(body + "· %s 도 골라야 지워집니다" % wt_ids.get(wp, T.short_home(wp)))
    return out


def worktree_lines(wt, indent):
    pad = " " * indent
    owner = OWNER[wt["owner"]]
    label = wt["details"].get("paseo_name")
    tag = "[%s: %s]" % (owner, label) if label else "[%s]" % owner
    out = ["%s%-4s %s %s" % (pad, wt["id"], os.path.basename(wt["path"]), tag)]
    body = pad + "     "
    out.append(body + "폴더 " + T.short_home(wt["path"]))
    for x in wt["reasons"]:
        out.append(body + "· " + x)
    return out


def keep_lines(r):
    """'건드리지 않음'은 고를 수 없으니 한 줄에 이름과 첫 이유만 쓴다. 왜 목록에서 빠졌는지만 알면 된다."""
    out = []
    keep_wt = [w for w in r["worktrees"] if w["class"] == "keep"]
    keep_br = [b for b in r["branches"] if b["class"] == "keep"]
    by_wt = {}
    for b in keep_br:
        if b.get("worktree_path") in {w["path"] for w in keep_wt}:
            by_wt[b["worktree_path"]] = b
    for w in keep_wt:
        b = by_wt.get(w["path"])
        name = "워크트리 %s [%s]" % (os.path.basename(w["path"]), OWNER[w["owner"]])
        if b:
            name += " + 브랜치 " + b["name"]
        out.append("  %s — %s" % (name, first_reason(w)))
    for b in keep_br:
        if b.get("worktree_path") not in by_wt:
            out.append("  브랜치 %s — %s" % (b["name"], first_reason(b)))
    return out


def first_reason(it):
    rs = it["reasons"] or ["이유 없음"]
    return rs[0] + (" (외 %d개)" % (len(rs) - 1) if len(rs) > 1 else "")


def render(results, elapsed, scanned=None, roots=()):
    """사람이 읽는 표. 분류(지워도 됨 → 확인 필요 → 건드리지 않음)를 큰 제목으로, 그 아래 저장소별 항목을 둔다.

    질문도 같은 순서로 묻기 때문에 표와 질문의 순서를 맞췄다(2026-12-10 사용자 요청: 예전 표는 저장소 >
    종류 > 분류 > 항목 > 이유 5단 들여쓰기라 읽기 어려웠다). 워크트리가 체크아웃한 브랜치는 워크트리 바로
    아래에 붙여 보여 준다. 선택은 여전히 W·B id 로 따로 한다.
    """
    names = repo_names(results)
    totals = {c: 0 for c in SECTION_ORDER}
    wt_ids = {}
    for r in results:
        for it in r["worktrees"] + r["branches"]:
            totals[it["class"]] += 1
            if it["kind"] == "worktree" and it.get("id"):
                wt_ids[it["path"]] = it["id"]

    count = scanned if scanned is not None else len(results)
    # all 은 정리할 것이 없는 저장소를 표에서 뺀다. 검사한 수와 표에 나온 수가 다르면 둘 다 쓴다.
    repos = "저장소 %d개" % count if count == len(results) else "저장소 %d개 검사(후보 있는 저장소 %d개)" % (
        count, len(results))
    out = ["git-tidy · %s · 지워도 됨 %d · 확인 필요 %d · 건드리지 않음 %d  (%.1f초)" % (
        repos, totals["safe"], totals["review"], totals["keep"], elapsed)]
    if roots:
        out.append("탐색 폴더: " + ", ".join(T.short_home(x) for x in roots))
    elif len(results) == 1:
        out.append("저장소: " + T.short_home(results[0]["repo"]))

    if not any(totals.values()):
        out.append("")
        out.append("정리할 워크트리와 브랜치가 없습니다.")

    for cls in SECTION_ORDER:
        if not totals[cls]:
            continue
        out.append("")
        out.append(section_rule("%s (%d)" % (LABEL[cls], totals[cls])))
        for r in results:
            if cls == "keep":
                lines = keep_lines(r)
            else:
                lines = []
                wts = [w for w in r["worktrees"] if w["class"] == cls]
                nested = set()
                for w in wts:
                    lines += worktree_lines(w, 2)
                    for b in r["branches"]:
                        if b["class"] == cls and b.get("worktree_path") == w["path"] and not b.get("current"):
                            nested.add(b["name"])
                            sub = branch_lines(b, 7, wt_ids, True)
                            sub[0] = " " * 5 + "└ " + sub[0][7:]
                            lines += sub
                for b in r["branches"]:
                    if b["class"] == cls and b["name"] not in nested:
                        lines += branch_lines(b, 2, wt_ids, False)
            if lines:
                out.append(names[r["repo"]] if len(results) > 1 else "")
                if out[-1] == "":
                    out.pop()
                out += lines

    # 같은 알림이 여러 저장소에 붙으면 한 줄로 모은다(no-fetch 면 모든 저장소에 'fetch 생략'이 붙는다).
    alerts = {}
    for r in results:
        for n in repo_notes(r) + r["errors"]:
            alerts.setdefault(n, []).append(names[r["repo"]])
    if alerts:
        out.append("")
        out.append(section_rule("알림"))
        for n, where in alerts.items():
            out.append("  ! " + n + ("" if len(results) == 1 or len(where) == len(results)
                                     else " (%s)" % ", ".join(where)))
    return "\n".join(out), totals


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("path", nargs="?")
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--no-fetch", action="store_true")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()

    t0 = time.time()
    roots = []
    if a.all:
        roots = T.scan_roots()
        if not roots:
            print("탐색할 폴더가 없습니다. GIT_TIDY_ROOT 에 폴더를 ':' 로 나눠 지정하세요.", file=sys.stderr)
            return 2
        repos = T.discover_repos(roots)
    else:
        start = os.path.realpath(os.path.expanduser(a.path or os.getcwd()))
        main_wt = T.find_main_worktree(start)
        if not main_wt:
            print("git 저장소가 아닙니다: %s" % start, file=sys.stderr)
            return 2
        repos = [main_wt]

    env = T.Env().collect()
    with ThreadPoolExecutor(max_workers=min(8, max(1, len(repos)))) as ex:
        results = list(ex.map(lambda r: T.inspect_repo(r, env, fetch=not a.no_fetch), repos))
    results = [r for r in results if r["worktrees"] or r["branches"] or r["errors"]] if a.all else results
    assign_ids(results)
    elapsed = time.time() - t0

    plan = {"version": 1, "created": time.time(), "fetch": not a.no_fetch, "env": {
        "paseo_root": T.PASEO_ROOT, "orca_root": T.ORCA_ROOT, "recent_hours": T.recent_hours(),
        "roots": roots},
        "repos": results}
    plan_dir = os.path.join(tempfile.gettempdir(), "git-tidy")
    os.makedirs(plan_dir, exist_ok=True)
    plan_path = os.path.join(plan_dir, "plan-%d-%d.json" % (int(t0), os.getpid()))
    with open(plan_path, "w") as fh:
        json.dump(plan, fh, ensure_ascii=False, indent=1)

    if a.json:
        print(json.dumps(plan, ensure_ascii=False, indent=1))
    else:
        text, _ = render(results, elapsed, scanned=len(repos), roots=roots)
        print(text)
    print("PLAN: %s" % plan_path)
    if not a.json:
        # 사용자는 도구 출력을 볼 수 없다(Claude Code 는 Bash·REPL 출력을 접어 둔다). SKILL.md 에 같은 규칙이
        # 있어도 표 없이 바로 질문을 띄운 세션이 있었다(2026-12-10, REPL 모드). 모델은 다음 행동을 정하기 직전에
        # 이 출력을 읽으므로, 여기서 한 번 더 알린다.
        print(NEXT_STEP)
    return 0


if __name__ == "__main__":
    sys.exit(main())
