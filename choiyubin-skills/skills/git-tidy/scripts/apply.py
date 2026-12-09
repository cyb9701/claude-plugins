#!/usr/bin/env python3
"""git-tidy apply — 사용자가 고른 항목만 지운다.

사용:
  apply.py --plan <plan.json> --select W1,B2,B3 [--local-only B3] [--current B3] [--dry-run]

안전 규칙(왜 이렇게 하나):
- 스캔과 적용 사이에 다른 세션이 커밋하거나 파일을 만들 수 있다. 그래서 항목마다 상태를 다시
  계산해 fingerprint 가 스캔 때와 다르면 건너뛴다.
- '건드리지 않음' 항목은 id 가 없고, 다시 계산해서 keep 이 되면 건너뛴다.
- 브랜치는 지우기 전에 tip 을 refs/git-tidy/trash/<날짜>/<브랜치> 에 남긴다. 30일이 지난
  trash ref 는 다음 apply 때 정리한다.
- 원격은 스캔 때 본 tip 을 --force-with-lease 로 걸어서 지운다. 그 사이 누가 push 했으면 거부된다.
- paseo/orca 가 만든 워크트리는 각 도구 명령으로 지운다. git 으로 직접 지우면 도구 상태가 꼬인다.
- 현재 브랜치(main checkout 이나 이 세션의 워크트리에서 체크아웃 중)는 --select 와 --current 에 모두
  있을 때만 지운다. 다른 브랜치로 바꾸지 않고 그 자리에서 HEAD 만 detach 한 뒤 지운다(파일은 그대로).
  trash ref 는 detach 전에 만든다.
"""

import argparse
import json
import os
import re
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tidylib as T  # noqa: E402

TRASH_DAYS = 30


def parse_ids(s):
    return [x.strip().upper() for x in re.split(r"[,\s]+", s or "") if x.strip()]


def fresh_items(repo, env, cache):
    if repo not in cache:
        r = T.inspect_repo(repo, env, fetch=False)
        cache[repo] = ({w["path"]: w for w in r["worktrees"]}, {b["name"]: b for b in r["branches"]})
    return cache[repo]


def sh(args, dry, log, cwd=None):
    log.append("$ " + " ".join(args))
    if dry:
        return 0, "", ""
    return T.run(args, cwd=cwd, timeout=120)


def prune_trash(repo, dry, log):
    rc, out, _ = T.git(repo, "for-each-ref", "--format=%(refname)", "refs/git-tidy/trash/")
    cutoff = time.strftime("%Y%m%d", time.localtime(time.time() - TRASH_DAYS * 86400))
    for ref in out.splitlines():
        m = re.match(r"refs/git-tidy/trash/(\d{8})/", ref)
        if m and m.group(1) < cutoff:
            sh(["git", "-C", repo, "update-ref", "-d", ref], dry, log)


def id_order(i):
    return (0 if i.startswith("W") else 1, int(re.sub(r"\D", "", i) or 0))


def describe(it):
    repo = os.path.basename(it["repo"])
    if it["kind"] == "worktree":
        return "워크트리 %s (%s)" % (T.short_home(it["path"]), repo)
    return "브랜치 %s (%s)" % (it["name"], repo)


def print_kept(kept):
    print("남김")
    for iid, d in kept or [("-", "없음")]:
        print("  %-4s %s" % (iid, d))


# scan.py 의 NEXT 줄과 같은 이유다. 결과도 본문에 옮기지 않으면 사용자가 보지 못한다.
NEXT_STEP = ("NEXT: 사용자는 이 도구 출력을 볼 수 없습니다. 이 NEXT 줄을 뺀 위 출력을 본문에 코드 블록 하나로 "
             "그대로 쓰세요.")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--plan", required=True)
    ap.add_argument("--select", default="")
    ap.add_argument("--local-only", default="")
    # 현재 브랜치는 지우기 전에 항상 따로 묻는다(2026-12-07 사용자 요청). '모두 지우기' 같은 묶음 선택에
    # 섞여 들어가지 않게, 사용자가 그 브랜치를 콕 집어 승인한 경우에만 여기에 id 를 넣는다.
    ap.add_argument("--current", default="")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()

    with open(a.plan) as fh:
        plan = json.load(fh)
    want = parse_ids(a.select)
    local_only = set(parse_ids(a.local_only))
    current_ok = set(parse_ids(a.current))
    by_id = {}
    for r in plan["repos"]:
        for it in r["worktrees"] + r["branches"]:
            if it.get("id"):
                by_id[it["id"]] = it
    unknown = [i for i in want if i not in by_id]
    # 고르지 않은 항목도 결과에 적는다. 사용자가 '무엇이 남았는지'를 표를 다시 보지 않고 알게 하기 위해서다.
    # 아무것도 고르지 않았을 때도 이 목록을 보여 주므로, SKILL.md 는 질문 뒤에 항상 apply 를 실행한다.
    kept = [(iid, describe(by_id[iid])) for iid in sorted(by_id, key=id_order) if iid not in want]
    if not want:
        if a.json:
            print(json.dumps({"dry_run": a.dry_run, "done": [], "skipped": [], "unknown": [], "kept": kept,
                              "restore": [], "commands": []}, ensure_ascii=False, indent=1))
            return 0
        print("지운 항목이 없습니다.")
        print_kept(kept)
        print(NEXT_STEP)
        return 0

    env = T.Env().collect()
    cache, log = {}, []
    done, skipped, restore = [], [], []
    removed_wt = set()
    today = time.strftime("%Y%m%d")

    # 워크트리를 먼저 지운다. 브랜치는 워크트리가 체크아웃하고 있으면 지울 수 없기 때문이다.
    order = sorted(want, key=id_order)
    for iid in order:
        it = by_id.get(iid)
        if not it:
            continue
        repo = it["repo"]
        wts, brs = fresh_items(repo, env, cache)

        if it["kind"] == "worktree":
            now = wts.get(it["path"])
            if not now or now["class"] == "keep":
                skipped.append((iid, "지금은 건드리면 안 되는 상태: " + "; ".join((now or {}).get("reasons", ["항목 없음"]))))
                continue
            if now.get("fingerprint") != it.get("fingerprint"):
                skipped.append((iid, "스캔 뒤 상태가 바뀜 — 다시 /choiyubin-skills:git-tidy 를 실행하세요"))
                continue
            dirty = bool(now["details"].get("changed") or now["details"].get("untracked"))
            method = (now.get("delete") or {}).get("method")
            if method == "paseo":
                rc, out, err = sh(["paseo", "workspace", "archive", now["delete"]["workspace"], "--json"], a.dry_run, log)
            elif method == "orca":
                args = ["orca", "worktree", "rm", "--worktree", "path:" + it["path"], "--json"]
                rc, out, err = sh(args + (["--force"] if dirty else []), a.dry_run, log)
            else:
                # --force 는 사용자가 '확인 필요' 항목을 직접 골라 변경 파일 삭제에 동의한 경우에만 붙는다.
                args = ["git", "-C", repo, "worktree", "remove"] + (["--force"] if dirty else []) + [it["path"]]
                rc, out, err = sh(args, a.dry_run, log)
            if rc != 0:
                skipped.append((iid, "삭제 실패: " + (err or out).strip()[:160]))
                continue
            if not a.dry_run and os.path.isdir(it["path"]):
                skipped.append((iid, "명령은 성공했지만 디렉터리가 남아 있음: " + T.short_home(it["path"])))
                continue
            removed_wt.add(it["path"])
            done.append((iid, "워크트리 %s (%s)" % (T.short_home(it["path"]), method)))
            cache.pop(repo, None)  # 워크트리를 지웠으니 브랜치 판정을 다시 해야 한다
            continue

        name = it["name"]
        now = brs.get(name)
        if not now:
            skipped.append((iid, "브랜치가 이미 없음"))
            continue
        cur = now.get("current")
        if (cur or it.get("current")) and iid not in current_ok:
            skipped.append((iid, "현재 브랜치 — 사용자가 따로 승인해 --current 로 지정한 경우에만 지웁니다"))
            continue
        wp = now.get("worktree_path")
        if wp and not cur and not (a.dry_run and wp in removed_wt):
            skipped.append((iid, "워크트리 %s 가 아직 체크아웃 중" % T.short_home(wp if wp != "main" else repo)))
            continue
        if now["class"] == "keep":
            skipped.append((iid, "지금은 건드리면 안 되는 상태: " + "; ".join(now["reasons"])))
            continue
        if now.get("fingerprint") != it.get("fingerprint"):
            skipped.append((iid, "스캔 뒤 브랜치나 원격이 바뀜 — 다시 /choiyubin-skills:git-tidy 를 실행하세요"))
            continue
        # 사용자는 스캔 때 본 '커밋 안 한 변경 수'를 보고 현재 브랜치 삭제를 승인했다. 그 수가 바뀌었으면
        # 승인한 상황과 다르므로 건너뛴다.
        if cur and cur.get("changed") != (it.get("current") or {}).get("changed"):
            skipped.append((iid, "스캔 뒤 커밋 안 한 변경이 바뀜 — 다시 /choiyubin-skills:git-tidy 를 실행하세요"))
            continue
        # 같은 폴더를 쓰는 다른 프로세스도 사용자가 질문에서 보고 승인했다. 그때 없던 종류의 프로세스
        # (예: 새로 연 다른 세션)가 생겼으면 승인한 상황과 다르므로 건너뛴다. 사라진 프로세스는 문제없다.
        if cur:
            new = sorted(set(cur.get("others") or []) - set((it.get("current") or {}).get("others") or []))
            if new:
                skipped.append((iid, "스캔 뒤 이 폴더를 쓰는 프로세스가 새로 생김(%s) — 다시 /choiyubin-skills:git-tidy 를 실행하세요" % ", ".join(new)))
                continue
        tip = now["tip"]
        trash = "refs/git-tidy/trash/%s/%s" % (today, name)
        rc, _, err = sh(["git", "-C", repo, "update-ref", trash, tip], a.dry_run, log)
        if rc != 0:
            skipped.append((iid, "trash ref 를 만들지 못해 지우지 않음: " + err.strip()[:120]))
            continue
        moved = ""
        if cur:
            # 체크아웃 중인 브랜치는 git 이 지우지 않는다. 다른 브랜치로 바꾸면 파일이 바뀌어서, 사용자는
            # 브랜치 이동 없이 지우기를 원했다(2026-12-07). 그래서 그 자리에서 HEAD 만 detach 한다.
            # 파일, 커밋 안 한 변경, 현재 커밋은 그대로다. 세션 워크트리는 폴더도 남긴다(지우면 셸이 깨진다).
            # update-ref -d 로 ref 만 지우면 HEAD 가 없는 브랜치를 가리켜 다음 커밋이 부모 없는 이력이 되므로 쓰지 않는다.
            rc, _, err = sh(["git", "-C", cur["path"], "switch", "--quiet", "--detach"], a.dry_run, log)
            if rc != 0:
                skipped.append((iid, "HEAD 를 detach 하지 못해 지우지 않음: " + err.strip()[:120]))
                continue
            where = "main checkout 은" if cur.get("where") == "main" else "워크트리 %s 는" % T.short_home(cur["path"])
            moved = "%s 같은 커밋의 detached HEAD 로 남김" % where
            cache.pop(repo, None)
        if a.dry_run:
            # dry-run 에서는 -d 가 거부될지 알 수 없으므로, 실제 실행 때 -D 로 넘어갈 수 있음을 그대로 보여 준다.
            log.append("$ git -C %s branch -d %s   (거부되면 -D)" % (repo, name))
            rc, err, how = 0, "", "-d/-D"
        else:
            rc, _, err = sh(["git", "-C", repo, "branch", "-d", name], a.dry_run, log)
            how = "-d"
        if rc != 0:
            # -d 는 upstream/HEAD 기준이라 squash merge 나 사용자가 확인한 항목을 거부한다.
            # tip 이 스캔 때와 같고 trash ref 를 남겼으므로 -D 로 지운다.
            rc, _, err = sh(["git", "-C", repo, "branch", "-D", name], a.dry_run, log)
            how = "-D"
        if rc != 0:
            skipped.append((iid, "로컬 브랜치 삭제 실패: " + err.strip()[:160] + ("; " + moved if moved else "")))
            continue
        desc = "브랜치 %s (%s로컬 %s" % (name, moved + ", " if moved else "", how)
        restore.append("git -C %s branch %s %s" % (T.short_home(repo), name, trash))
        rm = now["remote"]
        if rm.get("action") == "delete" and iid not in local_only:
            rc, _, err = sh(["git", "-C", repo, "push", "--force-with-lease=refs/heads/%s:%s" % (rm["branch"], rm["tip"]),
                             rm["remote"], "--delete", rm["branch"]], a.dry_run, log)
            if rc == 0:
                desc += " + 원격 %s" % rm["ref"]
                restore.append("git -C %s push %s %s:refs/heads/%s" % (T.short_home(repo), rm["remote"], trash, rm["branch"]))
            else:
                desc += ", 원격 삭제 실패: " + err.strip().splitlines()[-1][:120] if err.strip() else ", 원격 삭제 실패"
        elif rm.get("action") == "delete":
            desc += ", 원격은 요청대로 남김"
        elif rm.get("action") == "keep":
            desc += ", 원격 남김: " + rm.get("reason", "")
        desc += ")"
        done.append((iid, desc))

    for repo in set(it["repo"] for it in by_id.values() if it["id"] in want):
        prune_trash(repo, a.dry_run, log)

    if a.json:
        print(json.dumps({"dry_run": a.dry_run, "done": done, "skipped": skipped, "unknown": unknown,
                          "kept": kept, "restore": restore, "commands": log}, ensure_ascii=False, indent=1))
        return 0
    title = "실행 예정 (dry-run)" if a.dry_run else "지움"
    print(title)
    for iid, d in done or [("-", "없음")]:
        print("  %-4s %s" % (iid, d))
    print("건너뜀")
    for iid, d in skipped or [("-", "없음")]:
        print("  %-4s %s" % (iid, d))
    if unknown:
        print("알 수 없는 id: " + ", ".join(unknown))
    print_kept(kept)
    if restore and not a.dry_run:
        print("복구 (30일 동안)")
        for c in restore:
            print("  " + c)
    if a.dry_run:
        print("명령")
        for c in log:
            print("  " + c)
    print(NEXT_STEP)
    return 0


if __name__ == "__main__":
    sys.exit(main())
