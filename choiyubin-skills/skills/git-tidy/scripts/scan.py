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


def remote_text(rm):
    a = rm.get("action")
    if a == "delete":
        return "원격 지움(%s)" % rm.get("ref")
    if a == "keep":
        return "원격 남김(%s)" % rm.get("reason")
    return "원격 없음"


def render(results, elapsed):
    out = []
    totals = {"safe": 0, "review": 0, "keep": 0}
    wt_ids = {}
    for r in results:
        for it in r["worktrees"]:
            if it.get("id"):
                wt_ids[it["path"]] = it["id"]
    for r in results:
        wts, brs = r["worktrees"], r["branches"]
        head = "%s — 워크트리 %d개, 브랜치 %d개" % (T.short_home(r["repo"]), len(wts), len(brs))
        notes = []
        if r["fetched"] is False:
            notes.append("fetch 실패: 원격은 지우지 않음")
        elif r["fetched"] is None:
            notes.append("fetch 생략")
        if r["pr_system"] and not r["gh_ok"]:
            notes.append("gh 조회 실패: squash merge·열린 PR 판정 불가")
        out.append(head + (" (" + "; ".join(notes) + ")" if notes else ""))
        if not wts and not brs:
            out.append("  정리할 것 없음")
            out.append("")
            continue
        for kind, items in (("워크트리", wts), ("브랜치 (로컬 + 원격)", brs)):
            if not items:
                continue
            out.append(" " + kind)
            for cls in ("safe", "review", "keep"):
                group = [i for i in items if i["class"] == cls]
                if not group:
                    continue
                totals[cls] += len(group)
                out.append("  " + LABEL[cls])
                for i in group:
                    iid = i.get("id", "--")
                    if i["kind"] == "worktree":
                        line = "   %-4s %s  [%s]" % (iid, T.short_home(i["path"]), OWNER[i["owner"]])
                        if i.get("branch"):
                            line += "  %s" % i["branch"]
                        out.append(line)
                    else:
                        line = "   %-4s %s  로컬 지움  %s" % (iid, i["name"], remote_text(i["remote"]))
                        wp = i.get("worktree_path")
                        cur = i.get("current")
                        if cur:
                            line += "  [현재 브랜치: %s detach 한 뒤]" % (
                                "main checkout 을" if cur.get("where") == "main" else "워크트리를")
                        elif wp and wp != "main" and cls != "keep":
                            line += "  ← %s 삭제 시" % wt_ids.get(wp, T.short_home(wp))
                        if cls == "keep":
                            line = "   %-4s %s" % (iid, i["name"])
                        out.append(line)
                    for reason in i["reasons"]:
                        out.append("          · " + reason)
        for e in r["errors"]:
            out.append("  ! " + e)
        out.append("")
    out.append("합계: 지워도 됨 %d · 확인 필요 %d · 건드리지 않음 %d  (%.1f초)" % (
        totals["safe"], totals["review"], totals["keep"], elapsed))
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
        text, _ = render(results, elapsed)
        if roots:
            print("탐색 폴더: " + ", ".join(T.short_home(r) for r in roots) + "\n")
        print(text)
    print("PLAN: %s" % plan_path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
