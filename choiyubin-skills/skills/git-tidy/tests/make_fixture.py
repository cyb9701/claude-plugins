#!/usr/bin/env python3
"""테스트용 저장소를 만든다. 실제 저장소를 건드리지 않고 판정·삭제를 검증하기 위해서다.

사용: make_fixture.py <빈 디렉터리>
출력: 기대 분류를 담은 JSON (expected.json 으로도 저장)

원격은 로컬 bare 저장소라 PR 시스템이 없다. 그래서 squash merge 는 '확인 필요'가 정답이다.
"""

import json
import os
import shutil
import subprocess
import sys
import time

OLD = "2026-01-01T00:00:00 +0900"
DAY = 86400


def sh(cwd, *args, old=False, check=True):
    env = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t",
               GIT_COMMITTER_EMAIL="t@t", GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1")
    if old:
        env["GIT_COMMITTER_DATE"] = OLD
        env["GIT_AUTHOR_DATE"] = OLD
    p = subprocess.run(list(args), cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                       universal_newlines=True)
    if check and p.returncode != 0:
        raise SystemExit("FAIL %s: %s" % (" ".join(args), p.stderr))
    return p.stdout.strip()


def commit(repo, name, old=False):
    with open(os.path.join(repo, name), "w") as fh:
        fh.write(name + "\n")
    sh(repo, "git", "add", name, old=old)
    sh(repo, "git", "commit", "-qm", name, old=old)


def backdate_worktree(repo, wt_name):
    gd = os.path.join(repo, ".git", "worktrees", wt_name)
    t = time.time() - 3 * DAY
    for n in ("HEAD", "index", "logs/HEAD"):
        p = os.path.join(gd, n)
        if os.path.exists(p):
            os.utime(p, (t, t))


def add_wt(repo, path, branch, base="main", old=True, new=True):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if new:
        sh(repo, "git", "worktree", "add", "-q", "-b", branch, path, base, old=old)
    else:
        sh(repo, "git", "worktree", "add", "-q", path, branch, old=old)
    return os.path.basename(path)


def main():
    F = os.path.realpath(sys.argv[1])
    if os.path.exists(F):
        shutil.rmtree(F)
    os.makedirs(F)
    remote = os.path.join(F, "remote.git")
    repo = os.path.join(F, "repo")
    other = os.path.join(F, "other")
    sh(F, "git", "init", "-q", "--bare", "-b", "main", remote)
    sh(F, "git", "clone", "-q", remote, repo)
    sh(repo, "git", "checkout", "-q", "-b", "main", check=False)
    with open(os.path.join(repo, ".gitignore"), "w") as fh:
        fh.write(".env\nnode_modules/\n.claude/\n")
    sh(repo, "git", "add", ".gitignore", old=True)
    sh(repo, "git", "commit", "-qm", "init", old=True)
    sh(repo, "git", "push", "-q", "-u", "origin", "main", old=True)
    sh(repo, "git", "remote", "set-head", "origin", "main")
    sh(repo, "git", "branch", "-q", "dev", old=True)
    sh(repo, "git", "push", "-q", "-u", "origin", "dev", old=True)
    # 장기 브랜치: git-flow 의 release(슬래시 없음), git-flow 설정으로 정한 이름. 목록에 나오면 안 된다(회귀 테스트).
    sh(repo, "git", "branch", "-q", "release", old=True)
    sh(repo, "git", "push", "-q", "-u", "origin", "release", old=True)
    sh(repo, "git", "config", "gitflow.branch.develop", "integration")
    sh(repo, "git", "branch", "-q", "integration", old=True)

    def merged_branch(name, push=True):
        sh(repo, "git", "checkout", "-q", "-b", name, "main", old=True)
        commit(repo, name.replace("/", "_") + ".txt", old=True)
        if push:
            sh(repo, "git", "push", "-q", "-u", "origin", name, old=True)
        sh(repo, "git", "checkout", "-q", "main", old=True)
        sh(repo, "git", "merge", "-q", "--no-ff", "-m", "merge " + name, name, old=True)
        sh(repo, "git", "push", "-q", "origin", "main", old=True)

    # 브랜치 시나리오
    merged_branch("feat/merged")                         # 지워도 됨 + 원격 지움
    merged_branch("feat/merged-local", push=False)       # 지워도 됨, 원격 없음
    sh(repo, "git", "checkout", "-q", "-b", "feat/squash", "main", old=True)
    commit(repo, "squash.txt", old=True)
    sh(repo, "git", "push", "-q", "-u", "origin", "feat/squash", old=True)
    sh(repo, "git", "checkout", "-q", "main", old=True)
    sh(repo, "git", "merge", "-q", "--squash", "feat/squash", old=True)
    sh(repo, "git", "commit", "-qm", "squash feat/squash", old=True)
    sh(repo, "git", "push", "-q", "origin", "main", old=True)
    sh(repo, "git", "checkout", "-q", "-b", "feat/wip", "main", old=True)
    commit(repo, "wip.txt", old=True)
    sh(repo, "git", "push", "-q", "-u", "origin", "feat/wip", old=True)
    sh(repo, "git", "checkout", "-q", "main", old=True)
    sh(repo, "git", "branch", "-q", "chore/empty-old", "feat/wip", old=True)    # 자기 커밋 없음, 오래됨
    sh(repo, "git", "branch", "-q", "chore/empty-new", "feat/wip")              # 자기 커밋 없음, 방금 만듦
    # push 안 한 같은 커밋을 가리키는 브랜치 두 개: 서로를 사본으로 보면 둘 다 지워질 수 있다(회귀 테스트)
    sh(repo, "git", "checkout", "-q", "-b", "feat/alias-a", "main", old=True)
    commit(repo, "alias.txt", old=True)
    sh(repo, "git", "branch", "-q", "feat/alias-b", old=True)
    sh(repo, "git", "checkout", "-q", "main", old=True)

    # 다른 사람이 push 하고 merge 한 브랜치를 추적만 하는 경우: 로컬은 지워도 되지만 원격은 남김
    sh(F, "git", "clone", "-q", remote, other)
    sh(other, "git", "checkout", "-q", "-b", "feat/other", old=True)
    commit(other, "other.txt", old=True)
    sh(other, "git", "push", "-q", "-u", "origin", "feat/other", old=True)
    sh(other, "git", "checkout", "-q", "main", old=True)
    sh(other, "git", "pull", "-q", "--no-rebase", old=True)
    sh(other, "git", "merge", "-q", "--no-ff", "-m", "merge other", "feat/other", old=True)
    sh(other, "git", "push", "-q", "origin", "main", old=True)
    sh(repo, "git", "fetch", "-q", "origin", old=True)
    sh(repo, "git", "merge", "-q", "--ff-only", "origin/main", old=True)
    sh(repo, "git", "branch", "-q", "--track", "feat/other", "origin/feat/other", old=True)

    # 워크트리 시나리오
    W = os.path.join(F, "wts")
    wt = {}

    def merged_wt(key, path, branch, backdate=True):
        sh(repo, "git", "branch", "-q", branch, "main", old=True)
        n = add_wt(repo, path, branch, new=False)
        if backdate:
            backdate_worktree(repo, n)
        wt[key] = path

    merged_wt("clean", os.path.join(W, "clean"), "wt/clean")
    merged_wt("untracked", os.path.join(W, "untracked"), "wt/untracked")
    with open(os.path.join(W, "untracked", "notes.md"), "w") as fh:
        fh.write("x")
    merged_wt("envfile", os.path.join(W, "envfile"), "wt/envfile")
    with open(os.path.join(W, "envfile", ".env"), "w") as fh:
        fh.write("SECRET=1")
    merged_wt("nodemod", os.path.join(W, "nodemod"), "wt/nodemod")
    os.makedirs(os.path.join(W, "nodemod", "node_modules", "x"))
    merged_wt("recent", os.path.join(W, "recent"), "wt/recent", backdate=False)
    sh(repo, "git", "branch", "-q", "wt/unmerged", "main", old=True)
    n = add_wt(repo, os.path.join(W, "unmerged"), "wt/unmerged", new=False)
    commit(os.path.join(W, "unmerged"), "unmerged.txt", old=True)
    backdate_worktree(repo, n)
    wt["unmerged"] = os.path.join(W, "unmerged")
    merged_wt("inuse", os.path.join(W, "inuse"), "wt/inuse")
    merged_wt("locked", os.path.join(W, "locked"), "wt/locked")
    sh(repo, "git", "worktree", "lock", "--reason", "test", os.path.join(W, "locked"))
    merged_wt("prunable", os.path.join(W, "prunable"), "wt/prunable")
    shutil.rmtree(os.path.join(W, "prunable"))
    merged_wt("desktop", os.path.join(repo, ".claude", "worktrees", "dsk"), "claude/dsk")
    merged_wt("paseo", os.path.join(F, "paseo", "abc", "otter"), "wt/paseo")
    merged_wt("orca", os.path.join(F, "orca", "repo", "fix"), "orca/fix")
    # Orca 경로에 있지만 Orca 가 잊은 worktree, Orca 가 관리하지만 Orca 경로 밖에 있는 worktree
    merged_wt("orca_unlisted", os.path.join(F, "orca", "repo", "unlisted"), "orca/unlisted")
    merged_wt("orca_outside", os.path.join(F, "elsewhere", "listedout"), "orca/listedout")
    merged_wt("session", os.path.join(W, "session"), "wt/session")
    sh(repo, "git", "worktree", "add", "-q", "--detach", os.path.join(W, "detached"), "main", old=True)
    backdate_worktree(repo, "detached")
    wt["detached"] = os.path.join(W, "detached")

    # 가짜 orca(tests/stubs/orca) 가 돌려줄 목록. 앱이 켜진 상태와 목록이 잘린 상태를 흉내 낸다.
    listed = [{"path": wt["orca"], "branch": "orca/fix"}, {"path": wt["orca_outside"], "branch": "orca/listedout"}]
    orca_lists = {}
    for name, truncated in (("up", False), ("truncated", True)):
        p = os.path.join(F, "orca-list-%s.json" % name)
        with open(p, "w") as fh:
            json.dump({"worktrees": listed, "truncated": truncated, "totalCount": len(listed) + truncated}, fh)
        orca_lists[name] = p

    expected = {
        "fixture": F, "repo": repo, "remote": remote,
        "env": {"GIT_TIDY_PASEO_ROOT": os.path.join(F, "paseo"), "GIT_TIDY_ORCA_ROOT": os.path.join(F, "orca")},
        "inuse_dir": wt["inuse"], "session_dir": wt["session"],
        "orca_lists": orca_lists,
        # 기본 상태: Orca 꺼짐, paseo 는 응답하지만 워크스페이스 없음
        "worktrees": {
            wt["clean"]: "safe", wt["untracked"]: "review", wt["envfile"]: "review",
            wt["nodemod"]: "safe", wt["recent"]: "review", wt["unmerged"]: "review",
            wt["inuse"]: "keep", wt["locked"]: "keep", wt["prunable"]: "keep",
            wt["desktop"]: "review", wt["paseo"]: "safe", wt["orca"]: "keep",
            wt["orca_unlisted"]: "keep", wt["orca_outside"]: "safe",
            wt["session"]: "keep", wt["detached"]: "safe",
        },
        # Orca 상태별 기대값: 경로 → [분류, 삭제 방법]
        "orca_modes": {
            "down": {wt["orca"]: ["keep", None], wt["orca_unlisted"]: ["keep", None],
                     wt["orca_outside"]: ["safe", "git"]},
            "up": {wt["orca"]: ["safe", "orca"], wt["orca_unlisted"]: ["review", "git"],
                   wt["orca_outside"]: ["safe", "orca"]},
            "truncated": {wt["orca"]: ["safe", "orca"], wt["orca_unlisted"]: ["keep", None],
                          wt["orca_outside"]: ["safe", "orca"]},
        },
        "paths": wt,
        "absent_branches": ["main", "dev", "release", "integration"],
        "branches": {
            "feat/merged": ["safe", "delete"], "feat/merged-local": ["safe", "none"],
            "feat/squash": ["review", "keep"], "feat/wip": ["review", "keep"],
            "chore/empty-old": ["safe", "none"], "chore/empty-new": ["review", "none"],
            "feat/other": ["safe", "keep"],
            "feat/alias-a": ["review", "none"], "feat/alias-b": ["review", "none"],
            "wt/clean": ["safe", "none"], "wt/unmerged": ["review", "none"],
            # 브랜치 자체는 끝났지만 워크트리가 '확인 필요'라 같은 묶음으로 올라간다
            "wt/envfile": ["review", "none"], "wt/recent": ["review", "none"], "wt/untracked": ["review", "none"],
            "wt/inuse": ["keep", "none"], "wt/locked": ["keep", "none"],
            # .claude/worktrees 는 세션이 남아 있을 수 있어 깨끗해도 '확인 필요'다
            "claude/dsk": ["review", "none"], "orca/fix": ["keep", "none"],
            "orca/unlisted": ["keep", "none"], "orca/listedout": ["safe", "none"],
            # 이 세션이 서 있는 워크트리의 브랜치는 '현재 브랜치'로, 따로 물어 detach 한 뒤 지운다
            "wt/session": ["review", "none"],
        },
    }
    with open(os.path.join(F, "expected.json"), "w") as fh:
        json.dump(expected, fh, indent=1)
    print(json.dumps(expected, indent=1))


if __name__ == "__main__":
    main()
