#!/usr/bin/env python3
"""git-tidy 시나리오 테스트. 임시 저장소만 쓴다. 실제 저장소는 건드리지 않는다.

사용: run_tests.py [작업 디렉터리]   (기본: $TMPDIR/git-tidy-tests)
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPTS = os.path.join(os.path.dirname(HERE), "scripts")
STUBS = os.path.join(HERE, "stubs")
FAILS = []


def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond:
        FAILS.append(msg)


def run(args, cwd=None, env=None):
    p = subprocess.run(args, cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                       universal_newlines=True)
    return p.returncode, p.stdout, p.stderr


def git(repo, *a):
    return run(["git", "-C", repo] + list(a))[1].strip()


def fixture(work, name):
    F = os.path.join(work, name)
    rc, out, err = run([sys.executable, os.path.join(HERE, "make_fixture.py"), F])
    if rc != 0:
        raise SystemExit(err)
    exp = json.loads(out)
    env = dict(os.environ, **exp["env"])
    # 실제 orca·paseo 대신 가짜 명령을 쓴다. 실제 명령은 앱·daemon 이 켜져 있는지에 따라 답이 달라
    # 테스트 결과가 실행 환경을 따라 바뀌었다(2026-12-02, Orca 앱이 켜져 있을 때 2건 실패).
    env["PATH"] = STUBS + ":" + env.get("PATH", "")
    env["GIT_TIDY_STUB_ORCA"] = "down"
    env["GIT_TIDY_STUB_PASEO"] = "up"
    env["GIT_TIDY_STUB_LOG"] = os.path.join(F, "stub.log")
    return exp, env


def scan(exp, env, cwd=None, extra=()):
    t0 = time.time()
    rc, out, err = run([os.path.join(SCRIPTS, "scan.py"), "--json", exp["repo"]] + list(extra),
                       cwd=cwd or exp["fixture"], env=env)
    if rc != 0:
        raise SystemExit("scan 실패: " + err)
    body, _, plan_line = out.rpartition("PLAN: ")
    plan = json.loads(body)
    return plan, plan_line.strip(), time.time() - t0


def items(plan):
    r = plan["repos"][0]
    return {w["path"]: w for w in r["worktrees"]}, {b["name"]: b for b in r["branches"]}


def apply(env, plan_path, select, local_only="", dry=False, cwd=None):
    args = [os.path.join(SCRIPTS, "apply.py"), "--plan", plan_path, "--select", select, "--json"]
    if local_only:
        args += ["--local-only", local_only]
    if dry:
        args.append("--dry-run")
    rc, out, err = run(args, env=env, cwd=cwd)
    if rc != 0:
        raise SystemExit("apply 실패: " + err)
    return json.loads(out)


def test_classification(work):
    print("[1] 분류")
    exp, env = fixture(work, "f1")
    sleeper = subprocess.Popen(["sleep", "120"], cwd=exp["inuse_dir"])
    try:
        time.sleep(0.3)
        plan, _, secs = scan(exp, env, cwd=exp["session_dir"], extra=["--no-fetch"])
    finally:
        sleeper.kill()
    wts, brs = items(plan)
    for path, want in exp["worktrees"].items():
        got = wts.get(os.path.realpath(path), {}).get("class")
        check(got == want, "worktree %-40s 기대 %-6s 실제 %s %s" % (
            os.path.relpath(path, exp["fixture"]), want, got,
            "" if got == want else wts.get(os.path.realpath(path), {}).get("reasons")))
    for name, (want, rwant) in exp["branches"].items():
        b = brs.get(name, {})
        got, rgot = b.get("class"), (b.get("remote") or {}).get("action")
        ok = got == want and (want == "keep" or rgot == rwant)
        check(ok, "branch   %-40s 기대 %s/%s 실제 %s/%s %s" % (
            name, want, rwant, got, rgot, "" if ok else (b.get("reasons"), (b.get("remote") or {}).get("reason"))))
    cur = brs.get("wt/session", {}).get("current") or {}
    check(cur.get("action") == "detach", "세션 워크트리의 브랜치는 current(detach) 로 표시: %s" % cur)
    for name in exp["absent_branches"]:
        check(name not in brs, "보호 브랜치 %s 는 목록에 없음" % name)
    check(secs < 10, "스캔 시간 %.2f초 < 10초" % secs)
    keep_ids = [w for w in wts.values() if w["class"] == "keep" and w.get("id")]
    check(not keep_ids, "'건드리지 않음' 항목에는 id 가 없다")


def test_apply(work):
    print("[2] 적용")
    exp, env = fixture(work, "f2")
    repo, remote = exp["repo"], exp["remote"]
    plan, plan_path, _ = scan(exp, env, cwd=exp["fixture"])  # fetch 포함
    wts, brs = items(plan)
    clean = wts[os.path.realpath(os.path.join(exp["fixture"], "wts", "clean"))]
    untracked = wts[os.path.realpath(os.path.join(exp["fixture"], "wts", "untracked"))]
    nodemod = wts[os.path.realpath(os.path.join(exp["fixture"], "wts", "nodemod"))]
    b_clean, b_merged, b_local = brs["wt/clean"], brs["feat/merged"], brs["feat/merged-local"]
    b_wip = brs["feat/wip"]

    # dry-run 은 아무것도 바꾸지 않는다
    before = git(repo, "for-each-ref")
    res = apply(env, plan_path, ",".join([clean["id"], b_merged["id"]]), dry=True)
    check(git(repo, "for-each-ref") == before and os.path.isdir(clean["path"]), "dry-run 은 저장소를 바꾸지 않음")
    check(any("push" in c and "--delete" in c for c in res["commands"]), "dry-run 이 원격 삭제 명령을 보여 줌")

    # 스캔 뒤 상태가 바뀐 워크트리는 건너뛴다
    with open(os.path.join(nodemod["path"], "late.txt"), "w") as fh:
        fh.write("x")

    # 다른 사람이 원격 feat/wip... 대신 feat/merged 에 새 커밋을 push 하면 원격 삭제가 거부돼야 한다 → 별도 단계
    sel = [clean["id"], b_clean["id"], b_merged["id"], b_local["id"], untracked["id"], nodemod["id"], b_wip["id"]]
    res = apply(env, plan_path, ",".join(sel), local_only=b_wip["id"])
    done = dict((i, d) for i, d in res["done"])
    skipped = dict((i, d) for i, d in res["skipped"])
    check(clean["id"] in done and not os.path.exists(clean["path"]), "깨끗한 워크트리 삭제")
    check(b_clean["id"] in done and not git(repo, "rev-parse", "--verify", "-q", "refs/heads/wt/clean"),
          "워크트리를 지운 뒤 그 브랜치 삭제")
    check(b_merged["id"] in done and not git(remote, "rev-parse", "--verify", "-q", "refs/heads/feat/merged"),
          "merge 된 브랜치의 원격도 삭제")
    check(b_local["id"] in done, "원격 없는 브랜치 삭제")
    check(untracked["id"] in done and not os.path.exists(untracked["path"]), "사용자가 고른 '확인 필요' 워크트리는 --force 로 삭제")
    check(nodemod["id"] in skipped and os.path.isdir(nodemod["path"]), "스캔 뒤 바뀐 워크트리는 건너뜀")
    check(b_wip["id"] in done and git(remote, "rev-parse", "--verify", "-q", "refs/heads/feat/wip"),
          "확인 필요 브랜치: 로컬만 지우고 원격(merge 안 됨)은 남김")
    trash = git(repo, "for-each-ref", "--format=%(refname)", "refs/git-tidy/trash/")
    check("feat/merged" in trash and "feat/wip" in trash, "지운 브랜치가 trash ref 에 남음")
    # 복구 명령이 실제로 동작하는지
    restore = [c for c in res["restore"] if " branch feat/wip " in c]
    if restore:
        rc, _, err = run(restore[0].replace("~", os.path.expanduser("~"), 1).split())
        check(rc == 0 and git(repo, "rev-parse", "--verify", "-q", "refs/heads/feat/wip"), "복구 명령으로 브랜치 되살림")
    else:
        check(False, "복구 명령이 출력됨")


def test_lease(work):
    print("[3] 원격 경합")
    exp, env = fixture(work, "f3")
    repo, remote = exp["repo"], exp["remote"]
    other = os.path.join(exp["fixture"], "other")
    plan, plan_path, _ = scan(exp, env)
    _, brs = items(plan)
    b = brs["feat/merged"]
    check(b["remote"]["action"] == "delete", "feat/merged 원격은 삭제 후보")
    # 스캔 뒤 누군가 원격 feat/merged 에 push
    run(["git", "-C", other, "fetch", "-q"])
    run(["git", "-C", other, "checkout", "-q", "-b", "feat/merged", "origin/feat/merged"])
    with open(os.path.join(other, "late.txt"), "w") as fh:
        fh.write("late")
    env2 = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")
    run(["git", "-C", other, "add", "late.txt"], env=env2)
    run(["git", "-C", other, "commit", "-qm", "late"], env=env2)
    run(["git", "-C", other, "push", "-q", "origin", "feat/merged"], env=env2)
    res = apply(env, plan_path, b["id"])
    still = git(remote, "rev-parse", "--verify", "-q", "refs/heads/feat/merged")
    check(bool(still), "스캔 뒤 push 된 원격 브랜치는 --force-with-lease 로 보호됨")
    msg = dict(res["done"]).get(b["id"], "") + dict(res["skipped"]).get(b["id"], "")
    check("원격 삭제 실패" in msg, "결과에 원격 삭제 실패가 보고됨: " + msg[:80])


def test_no_selection(work):
    print("[4] 선택 없음 / 잘못된 id")
    exp, env = fixture(work, "f4")
    plan, plan_path, _ = scan(exp, env, extra=["--no-fetch"])
    before = git(exp["repo"], "for-each-ref")
    res = apply(env, plan_path, "W99,B99")
    check(res["unknown"] == ["W99", "B99"] and not res["done"], "없는 id 는 무시하고 아무것도 지우지 않음")
    check(git(exp["repo"], "for-each-ref") == before, "저장소 변화 없음")


def test_report(work):
    """사람이 읽는 표와 apply 결과 요약. SKILL.md 는 이 두 출력을 그대로 사용자에게 보여 준다."""
    print("[8] 표 형식 / 남김 목록")
    exp, env = fixture(work, "f8")
    rc, out, err = run([os.path.join(SCRIPTS, "scan.py"), "--no-fetch", exp["repo"]], cwd=exp["fixture"], env=env)
    lines = out.splitlines()
    check(rc == 0 and lines[0].startswith("git-tidy · 저장소 1개 · 지워도 됨 "), "첫 줄은 합계: " + (lines[0] if lines else err))
    pi = next((i for i, l in enumerate(lines) if l.startswith("PLAN: ")), -1)
    check(pi > 0 and lines[-1].startswith("NEXT: "), "표 뒤에 PLAN 줄, 마지막에 NEXT 안내 줄")
    check(not any("━━" in l for l in lines[pi:]), "PLAN 뒤에는 표가 다시 나오지 않음")
    heads = [l for l in lines if l.startswith("━━ ")]
    order = [h.split(" ")[1] for h in heads]
    check(order[:3] == ["지워도", "확인", "건드리지"], "분류 순서: 지워도 됨 → 확인 필요 → 건드리지 않음: %s" % order)
    nested = [i for i, l in enumerate(lines) if l.startswith("     └ B")]
    check(bool(nested) and lines[nested[0] - 1].startswith("       ") , "워크트리 아래에 그 브랜치를 └ 로 붙임")
    keep = lines[lines.index(heads[2]) + 1:]
    keep = keep[:next((i for i, l in enumerate(keep) if l == "" or l.startswith("━━")), len(keep))]
    check(keep and all(" — " in l and l.startswith("  ") and not l.startswith("   ") for l in keep),
          "건드리지 않음은 항목마다 한 줄: %s" % keep[:2])
    check("· " not in "\n".join(keep), "건드리지 않음에는 · 이유 줄이 없음")
    plan_path = lines[pi][len("PLAN: "):]
    rc, out, _ = run([os.path.join(SCRIPTS, "apply.py"), "--plan", plan_path, "--select", ""], env=env)
    check(rc == 0 and out.startswith("지운 항목이 없습니다.") and "\n남김\n" in "\n" + out and "  W1 " in out,
          "아무것도 고르지 않아도 남긴 항목 목록을 보여 줌")
    check(out.rstrip().splitlines()[-1].startswith("NEXT: "), "apply 출력 끝에 NEXT 안내 줄")

    # hook post: 스캔·apply 가 끝나면 Claude 에게 "본문에 코드 블록으로 쓰라"는 추가 맥락만 보낸다.
    # 표를 직접 띄우면 'PostToolUse:Bash says:' 로 나와 채팅 본문처럼 보이지 않았다(사용자 피드백).
    hook = os.path.join(SCRIPTS, "show_report.py")
    def run_hook(mode, payload):
        p = subprocess.run([hook, mode], input=payload, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           universal_newlines=True)
        return p.returncode, p.stdout
    def post(command, stdout):
        return run_hook("post", json.dumps({"tool_name": "Bash", "tool_input": {"command": command},
                                            "tool_response": {"stdout": stdout, "stderr": ""}}))
    scan_out = "\n".join(lines)
    rc, hout = post("/x/skills/git-tidy/scripts/scan.py --no-fetch", scan_out)
    msg = json.loads(hout) if hout.strip() else {}
    ctx = msg.get("hookSpecificOutput", {}).get("additionalContext", "")
    check(rc == 0 and "systemMessage" not in msg and "코드 블록" in ctx and "질문" in ctx,
          "post: 스캔 뒤 본문에 표를 쓰고 질문하라는 맥락만 보냄")
    rc, hout = post("/x/skills/git-tidy/scripts/apply.py --plan p --select ''", out)
    msg = json.loads(hout) if hout.strip() else {}
    check(rc == 0 and "systemMessage" not in msg and "apply" in msg.get("hookSpecificOutput", {}).get("additionalContext", ""),
          "post: apply 뒤에도 본문에 쓰라는 맥락만 보냄")
    for cmd in ("git status", "/x/skills/git-tidy/scripts/scan.py --json"):
        rc, hout = post(cmd, "anything")
        check(rc == 0 and not hout.strip(), "post: 관계없는 명령과 --json 에는 아무것도 내보내지 않음: " + cmd)
    for mode in ("post", "ask"):
        rc, hout = run_hook(mode, "not json")
        check(rc == 0 and not hout.strip(), "%s: 잘못된 입력에도 조용히 0 으로 끝남" % mode)

    # hook ask·stop: 기록 파일로 마지막 스캔 뒤 상황을 본다. 스캔은 PLAN 경로로 구분한다.
    # ask: 본문에 표가 없으면 질문을 막는다(스캔마다 두 번까지).
    # stop: 표를 쓰고 응답을 끝냈는데 아직 질문하지 않았으면 질문 단계로 이어 준다(스캔마다 한 번).
    tdir = tempfile.mkdtemp(prefix="git-tidy-ask-")
    transcript = os.path.join(tdir, "t.jsonl")
    session = "test-%d" % os.getpid()
    states = [os.path.join(tempfile.gettempdir(), "git-tidy", "%s-%s.json" % (n, session)) for n in ("ask", "stop")]
    def clear_states():
        for f in states:
            if os.path.exists(f):
                os.remove(f)
    clear_states()
    def write_transcript(*items):
        with open(transcript, "w") as fh:
            for it in items:
                fh.write(json.dumps(it, ensure_ascii=False) + "\n")
    def result(text):
        return {"type": "user", "message": {"content": [{"type": "tool_result", "content": text}]}}
    tool_result = result(scan_out)
    def said(text):
        return {"type": "assistant", "message": {"content": [{"type": "text", "text": text}]}}
    question = {"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "REPL",
                                                              "input": {"code": "await tools.AskUserQuestion({})"}}]}}
    table = said("```\n" + scan_out.split("PLAN:")[0] + "```")
    def hook_input():
        return json.dumps({"session_id": session, "transcript_path": transcript})
    def ask():
        rc, hout = run_hook("ask", hook_input())
        msg = json.loads(hout) if hout.strip() else {}
        return rc, msg.get("hookSpecificOutput", {}).get("permissionDecision")
    def stop():
        rc, hout = run_hook("stop", hook_input())
        msg = json.loads(hout) if hout.strip() else {}
        return rc, msg.get("decision")
    write_transcript(said("시작합니다"), tool_result, said("아직 아무것도 지우지 않았습니다."))
    check(ask() == (0, "deny"), "ask: 스캔 뒤 본문에 표가 없으면 질문을 막음")
    check(ask() == (0, "deny"), "ask: 같은 스캔에서 두 번째도 막음")
    check(ask() == (0, None), "ask: 같은 스캔에서 세 번째는 통과(무한 반복 방지)")
    check(stop() == (0, None), "stop: 표를 쓰지 않았으면 이어 주지 않음")
    rc, hout = run_hook("stop", json.dumps({"session_id": session, "transcript_path": transcript,
                                            "last_assistant_message": "```\n" + scan_out.split("PLAN:")[0] + "```"}))
    check(rc == 0 and json.loads(hout or "{}").get("decision") == "block",
          "stop: 기록 파일에 아직 없어도 last_assistant_message 에 표가 있으면 이어 줌")
    clear_states()
    write_transcript(said("시작합니다"), tool_result, table)
    check(ask() == (0, None), "ask: 본문에 표를 썼으면 통과")
    check(stop() == (0, "block"), "stop: 표를 쓰고 끝냈으면 질문 단계로 이어 줌")
    check(stop() == (0, None), "stop: 같은 스캔에서는 한 번만 이어 줌")
    clear_states()
    blob = {"type": "api-request-blob", "message": {"content": [{"type": "text", "text": scan_out}]}}
    meta = {"type": "user", "isMeta": True, "message": {"content": [{"type": "text", "text": scan_out}]}}
    write_transcript(said("시작합니다"), tool_result, table, blob, meta, tool_result)
    check(ask() == (0, None), "ask: 같은 PLAN 의 출력·요청 기록·SKILL.md 본문은 새 스캔으로 세지 않음")
    write_transcript(said("시작합니다"), tool_result, table, question)
    check(stop() == (0, None), "stop: 이미 질문했으면 이어 주지 않음")
    other = scan_out.replace(plan_path, plan_path + ".2.json")
    write_transcript(said("시작합니다"), tool_result, table, question, result(other))
    check(ask() == (0, "deny"), "ask: PLAN 이 다른 새 스캔 뒤에는 표를 다시 요구함")
    empty = "git-tidy · 저장소 1개 · 지워도 됨 0 · 확인 필요 0 · 건드리지 않음 0  (0.1초)\nPLAN: /t/plan-x.json\n"
    write_transcript(result(empty), said("```\n" + empty.split("PLAN:")[0] + "```"))
    check(stop() == (0, None), "stop: 고를 항목이 없으면 이어 주지 않음")
    write_transcript(said("시작합니다"))
    check(ask() == (0, None) and stop() == (0, None), "ask·stop: 스캔이 없는 대화에는 아무것도 하지 않음")
    shutil.rmtree(tdir, ignore_errors=True)
    clear_states()
    res = apply(env, plan_path, "B99")
    ids = [k[0] for k in res["kept"]]
    check("W1" in ids and "B99" not in ids and not res["done"], "고르지 않은 id 는 kept 에 들어감")


def test_current(work):
    """현재 브랜치(main checkout 이나 이 세션의 워크트리에서 체크아웃 중) 삭제.

    사용자가 '현재 브랜치도 지우되 지우기 전에 항상 묻기'를 원했다(2026-12-07). 그래서 확인한다:
    '확인 필요' + current 표시로만 나오고, --current 없이는 apply 가 지우지 않고, 지울 때는
    다른 브랜치로 바꾸지 않고 그 자리에서 HEAD 만 detach 한 뒤 지운다(브랜치 이동 없이 지우기).
    커밋 안 한 변경은 막지 않고 이유에 적어 사용자가 정하게 하며, 스캔 뒤 그 수가 바뀌면 건너뛴다.
    """
    print("[7] 현재 브랜치")
    F = os.path.join(work, "f7")
    if os.path.exists(F):
        subprocess.run(["rm", "-rf", F])
    os.makedirs(F)
    F = os.path.realpath(F)
    env = dict(os.environ, GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1",
               GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t",
               GIT_TIDY_RECENT_HOURS="0", GIT_TIDY_PASEO_ROOT=os.path.join(F, "paseo"),
               GIT_TIDY_ORCA_ROOT=os.path.join(F, "orca"), GIT_TIDY_STUB_ORCA="down", GIT_TIDY_STUB_PASEO="up",
               GIT_TIDY_STUB_LOG=os.path.join(F, "stub.log"))
    env["PATH"] = STUBS + ":" + env.get("PATH", "")

    def sh(cwd, *a):
        rc, out, err = run(list(a), cwd=cwd, env=env)
        if rc != 0:
            raise SystemExit("FAIL %s: %s" % (" ".join(a), err))
        return out.strip()

    def commit(repo, name):
        with open(os.path.join(repo, name), "w") as fh:
            fh.write(name + "\n")
        sh(repo, "git", "add", name)
        sh(repo, "git", "commit", "-qm", name)

    remote, repo, other = (os.path.join(F, n) for n in ("remote.git", "repo", "other"))
    sh(F, "git", "init", "-q", "--bare", "-b", "main", remote)
    sh(F, "git", "clone", "-q", remote, repo)
    sh(repo, "git", "checkout", "-q", "-b", "main")
    commit(repo, "a")
    sh(repo, "git", "push", "-q", "-u", "origin", "main")
    sh(repo, "git", "remote", "set-head", "origin", "main")
    # main checkout 에서 끝낸 브랜치: push 뒤 다른 clone 에서 main 에 merge 한다(GitHub 에서 merge 한 상황).
    # 그래서 로컬 main 은 원격보다 뒤다. 제자리 detach 는 main 으로 바꾸지도 pull 하지도 않으므로 그대로 뒤여야 한다.
    sh(repo, "git", "checkout", "-q", "-b", "feat/done")
    commit(repo, "b")
    sh(repo, "git", "push", "-q", "-u", "origin", "feat/done")
    # 이 세션이 서 있을 워크트리의 끝난 브랜치
    wt = os.path.join(F, "wt-self")
    sh(repo, "git", "worktree", "add", "-q", "-b", "feat/self", wt, "main")
    commit(wt, "c")
    sh(wt, "git", "push", "-q", "-u", "origin", "feat/self")
    sh(F, "git", "clone", "-q", remote, other)
    sh(other, "git", "merge", "-q", "--no-edit", "origin/feat/done", "origin/feat/self")
    sh(other, "git", "push", "-q", "origin", "main")

    def scan_at(cwd):
        rc, out, err = run([os.path.join(SCRIPTS, "scan.py"), "--json", repo], cwd=cwd, env=env)
        if rc != 0:
            raise SystemExit("scan 실패: " + err)
        body, _, plan_line = out.rpartition("PLAN: ")
        return json.loads(body), plan_line.strip()

    def apply_current(plan_path, bid, cwd):
        rc, out, err = run([os.path.join(SCRIPTS, "apply.py"), "--plan", plan_path, "--select", bid,
                            "--current", bid, "--json"], cwd=cwd, env=env)
        return json.loads(out) if rc == 0 else {"done": [], "skipped": [err]}

    def daemon(cwd, *cmd):
        """부모가 pid 1 인 프로세스를 cwd 에 띄운다. flutter run 이 남긴 adb 서버처럼 세션 자손으로 잡히지 않는다."""
        line = " ".join(cmd) + " >/dev/null 2>&1 & echo $!"
        return int(sh(cwd, "sh", "-c", line))

    def make_dirty():
        with open(os.path.join(repo, "a"), "a") as fh:
            fh.write("dirty\n")

    # 1) 진행 중인 rebase 가 있으면 detach 하면 꼬이므로 건드리지 않는다
    gitdir = git(repo, "rev-parse", "--absolute-git-dir")
    os.makedirs(os.path.join(gitdir, "rebase-merge"))
    plan, _ = scan_at(repo)
    b = items(plan)[1].get("feat/done", {})
    check(b.get("class") == "keep" and "진행 중인 작업" in " ".join(b.get("reasons", [])),
          "main checkout 에 rebase 진행 중이면 현재 브랜치는 건드리지 않음: %s %s" % (b.get("class"), b.get("reasons")))
    os.rmdir(os.path.join(gitdir, "rebase-merge"))

    # 2) 커밋 안 한 변경이 있어도 막지 않는다. '확인 필요' + current(detach) + 변경 수를 이유에 적는다
    make_dirty()
    plan, plan_path = scan_at(repo)
    b = items(plan)[1].get("feat/done", {})
    cur = b.get("current") or {}
    check(b.get("class") == "review" and cur.get("action") == "detach" and cur.get("where") == "main"
          and cur.get("changed") == 1 and "커밋 안 한 변경 1개" in " ".join(b.get("reasons", [])),
          "main checkout 의 끝난 브랜치는 확인 필요 + 제자리 detach + 변경 수 표시: %s %s %s" % (b.get("class"), cur, b.get("reasons")))
    bid = b.get("id")
    res = apply(env, plan_path, bid, cwd=repo)
    check(not res["done"] and git(repo, "branch", "--show-current") == "feat/done",
          "--current 없이 고르면 지우지 않고 HEAD 도 그대로")

    # 3) 스캔 뒤 커밋 안 한 변경 수가 바뀌면, 사용자가 승인한 상황과 달라 건너뛴다
    sh(repo, "git", "checkout", "-q", "--", "a")
    res = apply_current(plan_path, bid, repo)
    check(not res["done"] and "커밋 안 한 변경이 바뀜" in json.dumps(res["skipped"], ensure_ascii=False)
          and git(repo, "branch", "--show-current") == "feat/done",
          "스캔 뒤 변경 수가 바뀌면 건너뜀: %s" % res["skipped"])

    # 4) 커밋 안 한 변경이 있는 채로 승인하면, 브랜치 이동 없이 지우고 변경은 남긴다
    # main checkout 을 다른 프로세스가 함께 써도 막지 않고, 이유에 그 프로세스를 적는다(2026-12-08)
    make_dirty()
    tip = git(repo, "rev-parse", "HEAD")
    main_before = git(repo, "rev-parse", "main")
    dpid = daemon(repo, "sleep", "300")
    plan, plan_path = scan_at(repo)
    b = items(plan)[1].get("feat/done", {})
    check(b.get("class") == "review" and (b.get("current") or {}).get("others") == ["sleep"]
          and "다른 프로세스도 이 폴더를 사용 중: sleep(%d)" % dpid in " ".join(b.get("reasons", [])),
          "main checkout 을 다른 프로세스가 써도 확인 필요 + 프로세스 목록: %s %s" % (b.get("class"), b.get("reasons")))
    bid = b.get("id")
    res = apply_current(plan_path, bid, repo)
    os.kill(dpid, 15)
    check(len(res["done"]) == 1, "--current 로 승인하면 지움: %s" % (res["done"] or res["skipped"]))
    check(git(repo, "branch", "--show-current") == "" and git(repo, "rev-parse", "HEAD") == tip,
          "main checkout 은 같은 커밋의 detached HEAD")
    check(git(repo, "status", "--porcelain", "--untracked-files=no") == "M a", "커밋 안 한 변경이 그대로 남음")
    check(git(repo, "rev-parse", "main") == main_before, "main 으로 바꾸지도 pull 하지도 않음")
    cmds = res.get("commands", [])
    check(any("switch --quiet --detach" in c for c in cmds)
          and not any(" pull" in c or (" switch" in c and "--detach" not in c) for c in cmds),
          "apply 가 detach 만 하고 switch <브랜치>·pull 은 실행하지 않음: %s" % cmds)
    check(not git(repo, "branch", "--list", "feat/done"), "로컬 feat/done 삭제")
    check(not git(remote, "branch", "--list", "feat/done"), "원격 feat/done 삭제")
    check(bool(git(repo, "for-each-ref", "refs/git-tidy/trash/")), "trash ref 에 남김")

    # 5) 이 세션의 워크트리: '확인 필요' + current(detach). 폴더는 남는다.
    # 2026-12-08 회귀: 작업을 끝낸 세션의 워크트리를 adb 서버(부모 pid 1)가 cwd 로 잡고 있어, merge 된
    # 브랜치가 '건드리지 않음'이 됐다. 이제는 막지 않고 프로세스 목록을 이유에 적어 질문으로 넘긴다.
    dpid = daemon(wt, "sleep", "300")
    plan, plan_path = scan_at(wt)
    wts, brs = items(plan)
    b = brs.get("feat/self", {})
    cur = b.get("current") or {}
    check(b.get("class") == "review" and cur.get("action") == "detach",
          "세션 워크트리의 끝난 브랜치는 확인 필요 + detach: %s %s %s" % (b.get("class"), cur, b.get("reasons")))
    check(cur.get("others") == ["sleep"] and "다른 프로세스도 이 폴더를 사용 중: sleep(%d)" % dpid in " ".join(b.get("reasons", [])),
          "세션 워크트리를 다른 프로세스가 써도 막지 않고 목록을 이유에 적음: %s %s" % (cur, b.get("reasons")))
    check(wts.get(wt, {}).get("class") == "keep", "세션 워크트리 폴더 자체는 건드리지 않음")
    bid = b.get("id")

    def apply_wt():
        rc, out, err = run([os.path.join(SCRIPTS, "apply.py"), "--plan", plan_path, "--select", bid,
                            "--current", bid, "--json"], cwd=wt, env=env)
        return json.loads(out) if rc == 0 else {"done": [], "skipped": [err]}

    # 6) 스캔 때 없던 종류의 프로세스가 생기면, 사용자가 승인한 상황과 달라 건너뛴다
    tpid = daemon(wt, "tail", "-f", "/dev/null")
    res = apply_wt()
    os.kill(tpid, 15)
    time.sleep(0.3)
    check(not res["done"] and "프로세스가 새로 생김(tail)" in json.dumps(res["skipped"], ensure_ascii=False)
          and git(wt, "branch", "--show-current") == "feat/self",
          "스캔 뒤 새 종류의 프로세스가 생기면 건너뜀: %s" % res["skipped"])

    # 7) 스캔 때 본 프로세스만 남아 있으면 승인대로 지운다
    res = apply_wt()
    os.kill(dpid, 15)
    check(len(res["done"]) == 1, "세션 워크트리의 브랜치를 지움: %s" % (res["done"] or res["skipped"]))
    check(os.path.isdir(wt) and git(wt, "branch", "--show-current") == "", "워크트리 폴더는 남고 detached HEAD")
    check(not git(repo, "branch", "--list", "feat/self"), "로컬 feat/self 삭제")


def test_tool_state(work):
    """같은 저장소가 도구 상태와 상관없이 일관되게 판정되는지 본다.

    스킬은 CLI·Paseo·Orca·데스크톱 어디서든 불린다. 호출 위치에 따라 Orca 앱이나 paseo daemon 이
    켜져 있기도 꺼져 있기도 하다. 어느 상태에서도 '모르면 지우지 않는다'가 지켜져야 한다.
    """
    print("[5] 도구 상태별 판정 (Orca 켜짐·꺼짐·목록 잘림, paseo 꺼짐)")
    exp, env = fixture(work, "f5")
    for mode, want in exp["orca_modes"].items():
        e = dict(env, GIT_TIDY_STUB_ORCA=mode if mode == "down" else exp["orca_lists"][mode])
        plan, _, _ = scan(exp, e, extra=["--no-fetch"])
        wts, _ = items(plan)
        for path, (cls, method) in want.items():
            w = wts.get(os.path.realpath(path), {})
            got = (w.get("class"), (w.get("delete") or {}).get("method") if w.get("class") != "keep" else None)
            check(got == (cls, method), "Orca %-9s %-24s 기대 %s/%s 실제 %s/%s %s" % (
                mode, os.path.relpath(path, exp["fixture"]), cls, method, got[0], got[1],
                "" if got == (cls, method) else w.get("reasons")))

    e = dict(env, GIT_TIDY_STUB_PASEO="down")
    plan, _, _ = scan(exp, e, extra=["--no-fetch"])
    wts, _ = items(plan)
    otter = wts.get(os.path.realpath(exp["paths"]["paseo"]), {})
    check(otter.get("class") == "keep", "paseo 가 응답하지 않으면 paseo 경로 worktree 는 건드리지 않음")

    # 실제 환경에서 Orca 가 Paseo worktree 를 목록에 올린 것을 봤다(2026-12-02). Orca 목록에 있어
    # 소유가 orca 가 되더라도, paseo 가 꺼져 있으면 Paseo 워크스페이스가 있는지 모르므로 지우면 안 된다.
    both = os.path.join(exp["fixture"], "orca-list-with-paseo.json")
    with open(both, "w") as fh:
        json.dump({"worktrees": [{"path": exp["paths"]["paseo"], "branch": "wt/paseo"}], "truncated": False}, fh)
    for paseo_mode, want in (("down", ("keep", None)), ("up", ("safe", "orca"))):
        e = dict(env, GIT_TIDY_STUB_ORCA=both, GIT_TIDY_STUB_PASEO=paseo_mode)
        plan, _, _ = scan(exp, e, extra=["--no-fetch"])
        wts, _ = items(plan)
        w = wts.get(os.path.realpath(exp["paths"]["paseo"]), {})
        got = (w.get("class"), (w.get("delete") or {}).get("method") if w.get("class") != "keep" else None)
        check(got == want, "Orca 목록에 있는 Paseo 경로 worktree, paseo %-4s 기대 %s/%s 실제 %s/%s %s" % (
            paseo_mode, want[0], want[1], got[0], got[1], "" if got == want else w.get("reasons")))

    # Orca 가 켜진 상태에서 지우기: Orca 목록에 있는 것은 orca 로, 잊힌 것은 git 으로 지운다
    e = dict(env, GIT_TIDY_STUB_ORCA=exp["orca_lists"]["up"])
    plan, plan_path, _ = scan(exp, e, extra=["--no-fetch"])
    wts, _ = items(plan)
    fix = wts[os.path.realpath(exp["paths"]["orca"])]
    unlisted = wts[os.path.realpath(exp["paths"]["orca_unlisted"])]
    open(env["GIT_TIDY_STUB_LOG"], "w").close()
    res = apply(e, plan_path, ",".join([fix["id"], unlisted["id"]]))
    done = dict((i, d) for i, d in res["done"])
    log = open(env["GIT_TIDY_STUB_LOG"]).read()
    check(fix["id"] in done and not os.path.exists(fix["path"]) and "worktree rm --worktree path:" + fix["path"] in log,
          "Orca 목록에 있는 worktree 는 orca worktree rm 으로 지움")
    check(unlisted["id"] in done and not os.path.exists(unlisted["path"]) and unlisted["path"] not in log,
          "Orca 가 잊은 worktree 는 git 으로 지움(orca 명령을 부르지 않음)")


def test_discovery(work):
    """`all` 이 찾는 저장소와 GUI 앱 세션의 PATH 보강을 본다."""
    print("[6] 저장소 탐색 · PATH")
    sys.path.insert(0, SCRIPTS)
    import tidylib as T
    exp, env = fixture(work, "f6")
    F = exp["fixture"]
    elsewhere = os.path.join(F, "elsewhere")
    found = T.discover_repos([elsewhere])
    check(found == [os.path.realpath(exp["repo"])],
          "worktree 만 있는 폴더(예: ~/.paseo)에서 그 main 저장소를 찾음: %s" % found)
    found = T.discover_repos([F])
    check(os.path.realpath(exp["repo"]) in found and os.path.realpath(os.path.join(F, "other")) in found,
          "main 저장소를 찾고 같은 저장소를 한 번만 셈: %d개" % len(found))

    saved = dict(os.environ)
    try:
        os.environ["GIT_TIDY_ROOT"] = "%s:%s:%s:" % (F, elsewhere, os.path.join(F, "없는폴더"))
        roots = T.scan_roots()
        check(roots == [os.path.realpath(F)], "GIT_TIDY_ROOT: 없는 폴더와 다른 루트 안의 폴더는 뺌: %s" % roots)
        os.environ["PATH"] = "/usr/bin:/bin"
        sp = T.search_path().split(":")
        check(sp[:2] == ["/usr/bin", "/bin"] and "/opt/homebrew/bin" in sp and os.path.expanduser("~/.local/bin") in sp
              and "/usr/sbin" in sp, "PATH 가 짧은 세션에서도 lsof·paseo·gh·orca 설치 위치를 뒤에 붙임")
    finally:
        os.environ.clear()
        os.environ.update(saved)

    e = dict(env, GIT_TIDY_ROOT=elsewhere)
    rc, out, err = run([os.path.join(SCRIPTS, "scan.py"), "--all", "--no-fetch", "--json"], cwd=F, env=e)
    plan = json.loads(out.rpartition("PLAN: ")[0]) if rc == 0 else {"repos": []}
    check([r["repo"] for r in plan["repos"]] == [os.path.realpath(exp["repo"])],
          "scan --all 이 worktree 폴더를 따라 main 저장소를 스캔함 " + err.strip()[:80])


def main():
    work = sys.argv[1] if len(sys.argv) > 1 else os.path.join(tempfile.gettempdir(), "git-tidy-tests")
    os.makedirs(work, exist_ok=True)
    for t in (test_classification, test_apply, test_lease, test_no_selection, test_tool_state, test_discovery, test_current, test_report):
        t(work)
    print("\n%s: 실패 %d개" % ("FAILED" if FAILS else "PASSED", len(FAILS)))
    for f in FAILS:
        print("  - " + f)
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
