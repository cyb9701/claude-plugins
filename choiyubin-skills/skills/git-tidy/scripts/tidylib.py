"""git-tidy 공통 판정 로직.

scan.py 와 apply.py 가 같은 판정을 쓰게 하려고 분리했다. apply 는 삭제 직전에 이 모듈로
상태를 다시 계산해 스캔 때의 fingerprint 와 비교한다. 판정이 두 곳에 따로 있으면 스캔과
적용 사이에 규칙이 어긋나 '보여 준 것과 다른 것을 지우는' 사고가 날 수 있기 때문이다.

여기 있는 함수는 저장소를 바꾸지 않는다. 예외는 inspect_repo(fetch=True) 의
`git fetch --prune` 하나뿐이고, 이는 원격 추적 ref 만 갱신한다.

python3.9(macOS /usr/bin/python3) 에서 돌아야 하므로 3.10+ 문법을 쓰지 않는다.
"""

import hashlib
import json
import os
import re
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor

HOME = os.path.expanduser("~")

# 지우면 안 되는 장기 브랜치 이름. 저장소마다 기본 브랜치, git-flow 설정, GitHub 보호 브랜치를 더한다.
# git-flow 를 쓰면 release·hotfix 가 슬래시 없이 장기 브랜치로 쓰인다(실제 저장소에서 확인).
PROTECTED_RE = re.compile(r"^(main|master|dev|develop|development|staging|stage|qa|test|production|prod|"
                          r"gh-pages|release|hotfix|release/.+|hotfix/.+)$")
EXTRA_PROTECT = os.environ.get("GIT_TIDY_PROTECT")  # 사용자 추가 정규식

# 다시 만들 수 있어서 워크트리 삭제 판단에서 무시하는 gitignored 경로.
# `git worktree remove` 는 --force 없이도 gitignored 파일을 경고 없이 지운다(실측).
# 그래서 이 목록 밖의 ignored 파일(.env, 인증서, 로컬 DB 등)이 있으면 '확인 필요'로 올린다.
REGENERABLE = {
    "node_modules", ".next", ".nuxt", "dist", "build", "out", ".dart_tool", "Pods",
    ".venv", "venv", "__pycache__", "coverage", ".turbo", ".cache", ".gradle",
    ".pytest_cache", ".mypy_cache", ".parcel-cache", "target", "DerivedData",
    ".expo", ".svelte-kit", ".DS_Store", ".idea", ".vscode",
}

# 진행 중인 git 작업이 있으면 워크트리를 지우면 안 된다.
IN_PROGRESS = ["rebase-merge", "rebase-apply", "MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "BISECT_LOG"]

# paseo 에이전트 상태 중 '일하는 중이 아님'으로 보는 값. 알려지지 않은 상태는 사용 중으로 본다.
PASEO_IDLE = {"idle", "closed", "archived", "error", "stopped", "completed", "done", "exited"}


def env_path(name, default):
    return os.path.realpath(os.path.expanduser(os.environ.get(name, default)))


def recent_hours():
    try:
        return float(os.environ.get("GIT_TIDY_RECENT_HOURS", "24"))
    except ValueError:
        return 24.0


PASEO_ROOT = env_path("GIT_TIDY_PASEO_ROOT", "~/.paseo/worktrees")
ORCA_ROOT = env_path("GIT_TIDY_ORCA_ROOT", "~/orca/workspaces")

# `all` 이 저장소를 찾는 폴더. 사람이 저장소를 두는 흔한 폴더와 worktree 도구 폴더를 함께 본다.
# 도구 폴더에는 linked worktree 만 있으므로, 거기서 찾은 worktree 의 main 저장소를 따라간다.
# 그래야 main 저장소가 아래 목록 밖에 있어도 도구가 만든 worktree 를 놓치지 않는다.
DEFAULT_ROOTS = ["~/projects", "~/dev", "~/code", "~/src", "~/workspace", "~/workspaces", "~/repos",
                 "~/Developer", "~/git", "~/.paseo", "~/.orca"]

# 스킬은 CLI 뿐 아니라 Claude 데스크톱, Paseo, Orca 가 띄운 세션에서도 불린다. GUI 앱이 띄운
# 세션은 로그인 셸의 PATH 를 물려받지 못할 수 있다. 그러면 paseo(~/.local/bin), gh(/opt/homebrew/bin),
# orca(/usr/local/bin) 를 못 찾아 '확인 불가'로 떨어지고, 같은 저장소가 호출 위치마다 다르게 판정된다.
# lsof 는 /usr/sbin 에 있다. PATH=/usr/bin:/bin 인 세션에서는 lsof 를 못 찾아 모든 worktree 가
# '건드리지 않음'이 되는 것을 실측했다(2026-12-02). 그래서 시스템 sbin 도 넣는다.
# 흔한 설치 위치를 PATH 뒤에 붙인다. 앞에 붙이지 않는 이유: 세션이 고른 도구를 덮어쓰지 않기 위해서다.
EXTRA_PATH = ["/usr/sbin", "/sbin", "~/.local/bin", "/opt/homebrew/bin", "/opt/homebrew/sbin",
              "/usr/local/bin", "~/bin"]

# orca worktree list 의 기본 행 수 상한을 넘지 않게 크게 잡는다. 그래도 잘리면 결과의 truncated 로 안다.
ORCA_LIST_LIMIT = 1000


def scan_roots():
    """`all` 이 볼 폴더 목록. GIT_TIDY_ROOT 가 있으면 ':' 로 나눈 그 경로만 본다."""
    raw = os.environ.get("GIT_TIDY_ROOT")
    cands = raw.split(":") if raw else DEFAULT_ROOTS + [PASEO_ROOT, ORCA_ROOT]
    paths = []
    for c in cands:
        c = c.strip()
        if not c:
            continue
        p = real(os.path.expanduser(c))
        if os.path.isdir(p) and p not in paths:
            paths.append(p)
    # 다른 루트 안에 든 루트는 뺀다(~/.paseo 와 ~/.paseo/worktrees). 같은 폴더를 두 번 걷지 않기 위해서다.
    paths.sort(key=len)
    roots = []
    for p in paths:
        if not any(inside(p, r) for r in roots):
            roots.append(p)
    return roots


def search_path():
    parts = [p for p in os.environ.get("PATH", "").split(":") if p]
    for extra in EXTRA_PATH:
        e = os.path.expanduser(extra)
        if e not in parts:
            parts.append(e)
    return ":".join(parts)


# ---------------------------------------------------------------- 실행 도우미

def run(args, cwd=None, timeout=60):
    """명령을 실행하고 (rc, stdout, stderr) 를 돌려준다. 실패를 예외로 던지지 않는다."""
    env = dict(os.environ)
    # 읽기 명령이 index.lock 을 만들거나 index 를 갱신하지 않게 한다. 다른 세션이 같은
    # 워크트리에서 git 을 쓰는 중일 수 있고, index mtime 은 '최근 사용' 판정에도 쓰인다.
    env["GIT_OPTIONAL_LOCKS"] = "0"
    env["GIT_TERMINAL_PROMPT"] = "0"
    env["GH_PROMPT_DISABLED"] = "1"
    env["LC_ALL"] = "C"
    env["PATH"] = search_path()
    try:
        p = subprocess.run(args, cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           timeout=timeout, universal_newlines=True)
        return p.returncode, p.stdout, p.stderr
    except FileNotFoundError:
        return 127, "", "command not found: %s" % args[0]
    except subprocess.TimeoutExpired:
        return 124, "", "timeout: %s" % " ".join(args)


def git(repo, *args, **kw):
    return run(["git", "-C", repo] + list(args), **kw)


def real(p):
    return os.path.realpath(p)


def inside(child, parent):
    child, parent = real(child), real(parent)
    return child == parent or child.startswith(parent.rstrip("/") + "/")


def short_home(p):
    return "~" + p[len(HOME):] if p.startswith(HOME + "/") else p


# ---------------------------------------------------------------- 프로세스·도구 상태 (스캔 1회에 한 번)

class Env:
    """스캔 전체에서 한 번만 모으는 바깥 상태. 저장소마다 lsof/paseo 를 다시 부르면 느려진다."""

    def __init__(self, cwd=None):
        self.cwd = real(cwd or os.getcwd())
        self.proc_cwds = []          # (pid, command, cwd)
        self.session_pids = set()    # 이 스킬을 부른 프로세스와 그 조상(claude, 셸, 터미널 앱)
        self.lsof_ok = False
        self.paseo_ok = False
        self.paseo_workspaces = []   # {workspaceId, cwd, isolation, ...}
        self.paseo_busy_ws = set()   # 일하는 에이전트가 있는 workspaceId
        self.orca_ok = False
        self.orca_error = ""
        self.orca_paths = set()      # Orca 가 관리한다고 답한 worktree 경로(realpath)
        self.orca_complete = False   # 목록이 잘리지 않았으면 True. 그때만 '목록에 없음'을 믿는다

    def collect(self):
        with ThreadPoolExecutor(max_workers=3) as ex:
            f1 = ex.submit(self._procs)
            f2 = ex.submit(self._paseo)
            f3 = ex.submit(self._orca)
            f1.result(); f2.result(); f3.result()
        return self

    def _procs(self):
        rc, out, _ = run(["ps", "-axo", "pid=,ppid="], timeout=15)
        parent = {}
        if rc == 0:
            for line in out.splitlines():
                parts = line.split()
                if len(parts) == 2:
                    parent[parts[0]] = parts[1]
        pid = str(os.getpid())
        seen = set()
        while pid and pid not in seen and pid != "0":
            seen.add(pid)
            pid = parent.get(pid)
        self.session_pids = seen
        # 이 스캔이 띄운 자손(paseo·orca CLI 가 띄우는 'Paseo Helper', 'Orca Agents', lsof 자신)과
        # 같은 셸의 파이프라인 형제(`scan.py | sed` 의 sed)는 이 세션의 cwd 를 물려받는다. 2026-12-07 실측:
        # 이들을 다른 프로세스로 세면 이 세션이 서 있는 폴더가 '다른 프로세스가 사용 중'이 됐다.
        # ps 를 찍은 뒤에 생긴 짧은 자식도 잡으려고 lsof 가 돌려준 부모 pid(R)로 판단한다.
        # 셸의 자손은 cwd 가 이 세션과 같을 때만 센다. 셸의 다른 자식(다른 워크트리에서 띄운 개발 서버,
        # 테스트의 sleep)까지 세션으로 세면 그 워크트리를 '이 세션의 워크트리'로 잘못 보고 detach 한다.
        ppid_of = {}
        # lsof 는 macOS 에서 권한 없는 프로세스를 건너뛰고 rc=1 을 낼 수 있다. 출력이 있으면 쓴다.
        rc, out, _ = run(["lsof", "-n", "-P", "-w", "-d", "cwd", "-F", "pcnR"], timeout=30)
        cur_pid, cur_cmd = None, ""
        for line in out.splitlines():
            if not line:
                continue
            tag, val = line[0], line[1:]
            if tag == "p":
                cur_pid, cur_cmd = val, ""
            elif tag == "R":
                ppid_of[cur_pid] = val
            elif tag == "c":
                cur_cmd = val
            elif tag == "n" and cur_pid:
                self.proc_cwds.append((cur_pid, cur_cmd, val))
        # 직계 자식만 보면 부족하다. paseo·orca CLI 는 프로세스를 다시 띄우고, zsh 는 파이프라인 단계마다
        # subshell 을 만든다(Claude Code 의 grep 은 셸 함수라 zsh → zsh → claude 로 뜬다. 2026-12-07 실측).
        me, shell = str(os.getpid()), str(os.getppid())
        for pid, _, cwd in self.proc_cwds:
            p, steps = ppid_of.get(pid) or parent.get(pid), 0
            while p and p not in ("0", "1") and steps < 20:
                if p == me or (p == shell and real(cwd) == self.cwd):
                    self.session_pids.add(pid)
                    break
                p, steps = ppid_of.get(p) or parent.get(p), steps + 1
        self.lsof_ok = bool(self.proc_cwds)

    def _paseo(self):
        rc, out, _ = run(["paseo", "workspace", "ls", "--json"], timeout=20)
        if rc != 0:
            return
        try:
            self.paseo_workspaces = json.loads(out) or []
        except ValueError:
            return
        rc, out, _ = run(["paseo", "ls", "-g", "--json"], timeout=20)
        if rc != 0:
            return
        try:
            agents = json.loads(out) or []
        except ValueError:
            return
        for a in agents:
            if str(a.get("status", "")).lower() not in PASEO_IDLE and a.get("workspaceId"):
                self.paseo_busy_ws.add(a["workspaceId"])
        self.paseo_ok = True

    def _orca(self):
        """Orca 가 관리하는 worktree 경로를 모은다.

        예전에는 'Orca 가 응답하는가'만 봤다. 그러면 Orca 앱이 켜져 있을 때 Orca 가 모르는
        worktree 까지 `orca worktree rm` 대상이 되고, 앱을 켰는지에 따라 판정이 바뀌었다(2026-12-02
        회귀 테스트가 앱 상태에 따라 실패). 그래서 경로 단위로 '이 worktree 를 Orca 가 아는가'를 본다.
        응답 형식은 Orca 1.4.281 CLI 코드에서 확인했다: {ok, result: {worktrees: [{path, ...}], truncated}}.
        """
        rc, out, err = run(["orca", "worktree", "list", "--json", "--limit", str(ORCA_LIST_LIMIT)], timeout=20)
        if rc == 127:
            self.orca_error = "orca CLI 없음"
            return
        try:
            data = json.loads(out)
        except ValueError:
            self.orca_error = (err or out).strip()[:120] or "orca 응답을 읽지 못함"
            return
        if isinstance(data, dict) and data.get("ok") is False:
            self.orca_error = (data.get("error") or {}).get("code", "orca 오류")
            return
        result = data.get("result") if isinstance(data, dict) else None
        rows = result.get("worktrees") if isinstance(result, dict) else None
        if not isinstance(rows, list):
            # 형식이 바뀌었으면 어느 worktree 가 Orca 것인지 모른다. 모르면 지우지 않는다.
            self.orca_error = "orca 목록 형식을 읽지 못함"
            return
        self.orca_paths = set(real(r["path"]) for r in rows if isinstance(r, dict) and r.get("path"))
        self.orca_complete = not result.get("truncated")
        self.orca_ok = True

    # -- 질의

    def users_of(self, path):
        """path 안을 cwd 로 쓰는 프로세스를 (세션 쪽, 다른 쪽) 으로 나눠 돌려준다."""
        mine, others = [], []
        for pid, cmd, cwd in self.proc_cwds:
            if inside(cwd, path):
                (mine if pid in self.session_pids else others).append("%s(%s)" % (cmd, pid))
        if inside(self.cwd, path):
            mine.append("현재 작업 폴더")
        return mine, others

    def paseo_ws_for(self, path):
        rp = real(path)
        return [w for w in self.paseo_workspaces if w.get("cwd") and real(os.path.expanduser(w["cwd"])) == rp]


# ---------------------------------------------------------------- 저장소 단위 수집

def find_main_worktree(path):
    rc, out, _ = git(path, "worktree", "list", "--porcelain", timeout=20)
    if rc != 0:
        return None
    for line in out.splitlines():
        if line.startswith("worktree "):
            return real(line[len("worktree "):])
    return None


def discover_repos(roots, max_depth=4):
    """roots 아래에서 main 저장소를 찾는다.

    .git 이 디렉터리면 main 저장소다. .git 이 파일이면 linked worktree(또는 submodule)이므로
    그 main 저장소를 따라간다. worktree 도구 폴더(~/.paseo 등)에는 linked worktree 만 있기 때문이다.
    submodule 은 worktree list 가 실패하거나 자기 자신을 돌려주므로 결과에 끼어도 판정에서 걸러진다.
    """
    if isinstance(roots, str):
        roots = [roots]
    found = set()
    skip = {"node_modules", ".git", "Pods", "build", "dist", ".dart_tool", ".venv", "venv", "DerivedData"}
    for root in roots:
        root = real(root)
        base_depth = root.rstrip("/").count("/")
        for dirpath, dirnames, filenames in os.walk(root):
            dotgit = os.path.join(dirpath, ".git")
            if os.path.isdir(dotgit):
                found.add(real(dirpath))
            elif os.path.isfile(dotgit):
                main = find_main_worktree(dirpath)
                if main and os.path.isdir(os.path.join(main, ".git")):
                    found.add(main)
                dirnames[:] = []  # worktree 안은 checkout 이라 더 내려갈 필요가 없다
                continue
            if dirpath.count("/") - base_depth >= max_depth:
                dirnames[:] = []
            else:
                dirnames[:] = [d for d in dirnames if d not in skip and not d.startswith(".")]
    return sorted(found)


def parse_worktrees(text):
    items, cur = [], {}
    for line in text.splitlines():
        if not line:
            if cur:
                items.append(cur)
                cur = {}
            continue
        key, _, val = line.partition(" ")
        if key == "worktree":
            cur = {"path": real(val)}
        elif key == "HEAD":
            cur["head"] = val
        elif key == "branch":
            cur["branch"] = val[len("refs/heads/"):] if val.startswith("refs/heads/") else val
        elif key in ("detached", "bare"):
            cur[key] = True
        elif key in ("locked", "prunable"):
            cur[key] = val or True
    if cur:
        items.append(cur)
    return items


def github_remote(repo, remote):
    rc, url, _ = git(repo, "remote", "get-url", remote, timeout=10)
    return rc == 0 and "github.com" in url


class RepoFacts:
    def __init__(self, repo):
        self.repo = repo
        self.errors = []
        self.fetched = None          # None=시도 안 함, True/False=결과
        self.default_branch = None
        self.refs = {}               # full refname -> sha
        self.upstream = {}           # branch -> (remote, remote_branch, tracking_ref)
        self.protected_names = set() # 보호 브랜치 이름(짧은 이름)
        self.protected_refs = set()  # 보호 브랜치의 full refname (로컬·원격)
        self.pr_bases = set()        # PR 의 base 로 쓰인 적 있는 브랜치 = 통합 브랜치일 가능성
        self.pr_system = False       # 원격이 GitHub 이면 True
        self.gh_ok = False
        self.prs = {}                # headRefName -> [pr dict]
        self.open_base = set()       # 열린 PR 의 baseRefName
        self.worktrees = []

    def contains_protected(self, sha):
        """sha 를 포함하는 보호 ref 이름(짧게) 하나를 돌려준다. 없으면 None."""
        if not sha or not self.protected_refs:
            return None
        rc, out, _ = git(self.repo, "for-each-ref", "--contains", sha, "--format=%(refname)",
                         "refs/heads", "refs/remotes", timeout=30)
        if rc != 0:
            return None
        for ref in out.splitlines():
            if ref in self.protected_refs:
                return ref.replace("refs/heads/", "").replace("refs/remotes/", "")
        return None

    def merged_pr(self, branch, sha):
        for pr in self.prs.get(branch, []):
            if pr.get("state") == "MERGED" and pr.get("headRefOid") == sha:
                return pr
        return None

    def open_pr(self, branch):
        for pr in self.prs.get(branch, []):
            if pr.get("state") == "OPEN":
                return pr
        return None


def collect_repo(repo, fetch=True):
    f = RepoFacts(repo)
    if fetch:
        rc, _, err = git(repo, "fetch", "--all", "--prune", "--quiet", timeout=90)
        f.fetched = rc == 0
        if rc != 0:
            f.errors.append("fetch 실패: " + err.strip().splitlines()[-1][:120] if err.strip() else "fetch 실패")

    rc, out, _ = git(repo, "for-each-ref",
                     "--format=%(refname)%09%(objectname)%09%(upstream)%09%(upstream:remotename)",
                     "refs/heads", "refs/remotes", timeout=30)
    for line in out.splitlines():
        parts = line.split("\t")
        if len(parts) < 4:
            continue
        ref, sha, up, upremote = parts
        f.refs[ref] = sha
        if ref.startswith("refs/heads/") and up.startswith("refs/remotes/") and upremote:
            br = ref[len("refs/heads/"):]
            remote_branch = up[len("refs/remotes/") + len(upremote) + 1:]
            f.upstream[br] = (upremote, remote_branch, up)

    rc, out, _ = git(repo, "symbolic-ref", "--quiet", "refs/remotes/origin/HEAD", timeout=10)
    if rc == 0 and out.strip():
        f.default_branch = out.strip().split("refs/remotes/origin/", 1)[-1]
    else:
        for cand in ("main", "master"):
            if "refs/remotes/origin/" + cand in f.refs or "refs/heads/" + cand in f.refs:
                f.default_branch = cand
                break

    # 워크트리 목록을 먼저 본다. 정리 후보가 없는 저장소는 gh 조회(저장소당 ~1초)를 건너뛰기 위해서다.
    rc, out, err = git(repo, "worktree", "list", "--porcelain", timeout=20)
    if rc != 0:
        f.errors.append("worktree list 실패: " + err.strip()[:120])
    f.worktrees = parse_worktrees(out)

    # git-flow 설정(gitflow.branch.master / develop)이 있으면 그 이름도 보호한다.
    rc, out, _ = git(repo, "config", "--get-regexp", r"^gitflow\.branch\.", timeout=10)
    for line in out.splitlines():
        parts = line.split()
        if len(parts) == 2:
            f.protected_names.add(parts[1])
    if f.default_branch:
        f.protected_names.add(f.default_branch)
    extra = re.compile(EXTRA_PROTECT) if EXTRA_PROTECT else None
    named = []
    for ref in f.refs:
        if ref.endswith("/HEAD"):
            continue
        if ref.startswith("refs/heads/"):
            named.append((ref, ref[len("refs/heads/"):]))
        elif ref.startswith("refs/remotes/"):
            named.append((ref, ref[len("refs/remotes/"):].split("/", 1)[-1]))
    for _, name in named:
        if PROTECTED_RE.match(name) or (extra and extra.match(name)):
            f.protected_names.add(name)

    candidates = [n for r, n in named if r.startswith("refs/heads/") and n not in f.protected_names]
    if candidates or len(f.worktrees) > 1:
        remotes = set(u[0] for u in f.upstream.values())
        rc, out, _ = git(repo, "remote", timeout=10)
        remotes |= set(out.split())
        f.pr_system = any(github_remote(repo, r) for r in remotes)
    if f.pr_system:
        # 두 gh 호출은 서로 독립이라 동시에 보낸다(네트워크 왕복 시간이 대부분).
        with ThreadPoolExecutor(max_workers=2) as ex:
            fp = ex.submit(run, ["gh", "pr", "list", "--state", "all", "--limit", "300", "--json",
                                 "number,state,headRefName,headRefOid,baseRefName,isCrossRepository"],
                           repo, 45)
            # GitHub 보호 브랜치. 무료 플랜 비공개 저장소는 보호 기능이 없어 빈 목록이 정상이다.
            fb = ex.submit(run, ["gh", "api", "repos/{owner}/{repo}/branches?protected=true&per_page=100",
                                 "--jq", ".[].name"], repo, 30)
            rc, out, err = fp.result()
            brc, bout, _ = fb.result()
        if rc == 0:
            try:
                for pr in json.loads(out):
                    f.pr_bases.add(pr.get("baseRefName"))
                    if pr.get("isCrossRepository"):
                        continue
                    f.prs.setdefault(pr["headRefName"], []).append(pr)
                    if pr.get("state") == "OPEN":
                        f.open_base.add(pr.get("baseRefName"))
                f.gh_ok = True
            except ValueError:
                f.errors.append("gh 응답을 읽지 못함")
        else:
            f.errors.append("gh 조회 실패: " + (err.strip().splitlines() or ["?"])[-1][:120])
        if brc == 0:
            f.protected_names |= set(bout.split())
    # 이름을 다 모은 뒤 ref 를 고른다. 한 번에 하면 로컬 이름으로 보호가 정해지기 전에 지나간 원격 ref 가 빠진다.
    f.protected_refs = set(ref for ref, name in named if name in f.protected_names)
    return f


# ---------------------------------------------------------------- 판정

def mtime(path):
    try:
        return os.path.getmtime(path)
    except OSError:
        return 0


def age_hours(ts):
    return (time.time() - ts) / 3600.0 if ts else None


def fmt_age(h):
    if h is None:
        return "?"
    if h < 1:
        return "%d분 전" % max(1, int(h * 60))
    if h < 48:
        return "%d시간 전" % int(h)
    return "%d일 전" % int(h / 24)


def unique_commits(f, sha, own_upstream=None):
    """sha 에서 닿는 커밋 중 '안전한 사본'에 없는 것의 수.

    안전한 사본 = 보호 브랜치(로컬·원격) + 자기 upstream 을 뺀 원격 브랜치.
    다른 로컬 기능 브랜치는 사본으로 치지 않는다. 같은 커밋을 가리키는 로컬 브랜치 두 개가
    서로를 사본으로 삼아 둘 다 '지워도 됨'이 되고, 한 번에 둘 다 지우면 커밋이 사라지기 때문이다(실측).
    자기 upstream 도 빼는 이유: 원격 브랜치도 같은 실행에서 지워질 수 있다.

    --exclude 는 바로 다음 --remotes 에만 적용된다. 패턴에는 refs/remotes/ 를 붙이지 않은
    짧은 이름(origin/x)을 써야 매칭된다(refs/heads/ 를 붙이면 항상 0 이 나오는 것을 실측).
    """
    args = ["rev-list", "--count", sha, "--not"] + sorted(f.protected_refs)
    if own_upstream:
        args += ["--exclude=" + own_upstream]
    args += ["--remotes"]
    rc, out, _ = git(f.repo, *args, timeout=30)
    if rc != 0:
        return None
    try:
        return int(out.strip())
    except ValueError:
        return None


def finished_reason(f, branch, sha):
    """작업이 끝났다는 증거. 보호 브랜치에 포함됐거나, 같은 sha 로 merge 된 PR 이 있으면 끝난 것이다."""
    into = f.contains_protected(sha)
    if into:
        return "%s 에 포함됨" % into
    pr = f.merged_pr(branch, sha) if branch else None
    if pr:
        return "PR #%s MERGED" % pr["number"]
    return None


def precious_ignored(wt):
    rc, out, _ = git(wt, "ls-files", "-o", "-i", "--exclude-standard", "--directory", timeout=60)
    if rc != 0:
        return None
    keep = []
    for p in out.splitlines():
        parts = [x for x in p.split("/") if x]
        if not parts or any(x in REGENERABLE for x in parts):
            continue
        keep.append(p)
    return keep


def fingerprint(*parts):
    h = hashlib.sha1()
    for p in parts:
        h.update(json.dumps(p, sort_keys=True, ensure_ascii=False).encode("utf-8"))
        h.update(b"\0")
    return h.hexdigest()[:16]


def owner_of(path, env=None):
    """worktree 를 만든 도구. Orca 목록에 있으면 위치와 상관없이 Orca 것이다."""
    if env is not None and real(path) in env.orca_paths:
        return "orca"
    if inside(path, PASEO_ROOT):
        return "paseo"
    if inside(path, ORCA_ROOT):
        return "orca"
    if "/.claude/worktrees/" in path + "/":
        return "claude"
    return "manual"


def judge_worktree(f, env, wt, main_path):
    path = wt["path"]
    item = {"kind": "worktree", "repo": f.repo, "path": path, "branch": wt.get("branch"),
            "head": wt.get("head"), "owner": owner_of(path, env), "class": None, "reasons": [],
            "delete": None, "details": {}}
    R = item["reasons"]

    def done(cls, *reasons):
        item["class"] = cls
        R.extend(reasons)
        return item

    if path == main_path or wt.get("bare"):
        return None

    mine, others = env.users_of(path)
    if mine:
        # 폴더는 지우지 않지만, 그 브랜치는 HEAD 를 detach 한 뒤 지울 수 있다(inspect_repo 의 현재 브랜치 처리).
        # 그 판단에 쓰려고 다른 사용자와 lock 상태를 남긴다.
        item["details"].update({"self": True, "others": others, "locked": bool(wt.get("locked"))})
        return done("keep", "이 세션이 이 워크트리 안에서 실행 중 — 폴더는 main checkout 이나 다른 세션에서 지우세요")
    if wt.get("locked"):
        return done("keep", "git worktree lock 걸림" + ("" if wt["locked"] is True else " (%s)" % wt["locked"]))
    if wt.get("prunable") or not os.path.isdir(path):
        return done("keep", "디렉터리 없음 — `git worktree prune` 으로 등록만 정리하면 됩니다")
    if others:
        return done("keep", "다른 프로세스가 사용 중: " + ", ".join(others[:3]))
    if not env.lsof_ok:
        return done("keep", "사용 중인지 확인 불가(lsof 실패)")

    owner = item["owner"]
    ws = env.paseo_ws_for(path)
    # 깨끗하고 merge 됐어도 사용자가 직접 골라야 지우는 이유. '확인 필요'로 올린다.
    must_review = []
    # Orca 는 Paseo 가 만든 worktree 도 목록에 올린다(2026-12-02 실측). 그러면 소유가 orca 가 되어
    # 아래 paseo 분기를 타지 않는다. paseo 가 꺼져 있으면 Paseo 워크스페이스가 그 경로를 쓰는지 모르므로
    # 소유와 상관없이 Paseo 경로는 남긴다.
    if inside(path, PASEO_ROOT) and not env.paseo_ok:
        return done("keep", "paseo 상태 확인 불가")
    if ws:
        if not env.paseo_ok:
            return done("keep", "paseo 상태 확인 불가")
        busy = [w for w in ws if w.get("workspaceId") in env.paseo_busy_ws]
        if busy:
            return done("keep", "paseo 에이전트 작업 중 (%s)" % busy[0]["workspaceId"])
        if owner != "paseo":
            return done("keep", "paseo 워크스페이스 %s 가 %s 경로를 사용 중" % (ws[0]["workspaceId"], owner))
        item["delete"] = {"method": "paseo", "workspace": ws[0]["workspaceId"]}
        item["details"]["paseo_name"] = ws[0].get("name")
    elif owner == "paseo":
        if not env.paseo_ok:
            return done("keep", "paseo 상태 확인 불가")
        item["delete"] = {"method": "git"}
        item["details"]["orphan"] = True
    elif owner == "orca":
        if not env.orca_ok:
            return done("keep", "Orca 확인 불가 (%s)" % (env.orca_error or "응답 없음"))
        if real(path) in env.orca_paths:
            item["delete"] = {"method": "orca"}
        elif not env.orca_complete:
            return done("keep", "Orca 목록이 잘려 이 worktree 가 Orca 것인지 알 수 없음")
        else:
            # Orca 경로에 남았지만 Orca 가 잊은 worktree. orca 명령으로는 지울 수 없어 git 으로 지운다.
            item["delete"] = {"method": "git"}
            item["details"]["orphan"] = True
            must_review.append("Orca 경로에 있지만 Orca 목록에 없음 — git 으로 지웁니다")
    elif owner == "claude":
        # Claude 데스크톱 앱과 `claude -w` 가 이 폴더에 worktree 를 만든다. 앱은 세션을 아카이브할 때
        # 정리하지만, `claude -w` 로 만들고 남긴 것은 아무도 정리하지 않는다. 둘을 구분할 방법이 없어
        # 지우지 못하게 막는 대신, 세션이 남아 있을 수 있다는 이유를 붙여 사용자가 고르게 한다.
        item["delete"] = {"method": "git"}
        must_review.append("Claude Code 세션 worktree(데스크톱 앱·claude -w) — 그 세션을 계속 쓰려면 남기세요")
    else:
        item["delete"] = {"method": "git"}

    rc, status, err = git(path, "status", "--porcelain=v2", "--untracked-files=all", "--ignore-submodules=none", timeout=60)
    if rc != 0:
        return done("keep", "git status 실패: " + err.strip()[:100])
    changed = sum(1 for l in status.splitlines() if l[:1] in ("1", "2", "u"))
    untracked = sum(1 for l in status.splitlines() if l.startswith("? "))
    rc, gitdir, _ = git(path, "rev-parse", "--absolute-git-dir", timeout=10)
    gitdir = gitdir.strip()
    in_prog = [p for p in IN_PROGRESS if gitdir and os.path.exists(os.path.join(gitdir, p))]
    precious = precious_ignored(path)
    if precious is None:
        return done("keep", "ignored 파일 목록을 얻지 못함")
    last = max(mtime(os.path.join(gitdir, n)) for n in ("HEAD", "index", "logs/HEAD")) if gitdir else 0
    age = age_hours(last)
    item["details"].update({"changed": changed, "untracked": untracked, "precious": precious[:10],
                            "precious_count": len(precious), "last_used": fmt_age(age)})

    head = wt.get("head")
    finished = finished_reason(f, wt.get("branch"), head) if head else None
    item["details"]["finished"] = finished
    item["fingerprint"] = fingerprint(head, status, precious, wt.get("branch"))

    review = list(must_review)
    if in_prog:
        review.append("진행 중인 작업: " + ", ".join(in_prog))
    if changed or untracked:
        review.append("변경 %d개, untracked %d개 — 삭제하면 사라집니다" % (changed, untracked))
    if precious:
        review.append("gitignored 파일이 함께 삭제됩니다: " + ", ".join(precious[:5]) + (" 외 %d개" % (len(precious) - 5) if len(precious) > 5 else ""))
    if age is not None and age < recent_hours():
        review.append("최근 사용(%s) — 아직 작업 중일 수 있습니다" % fmt_age(age))
    if not finished:
        review.append("merge 된 증거 없음 — 진행 중인 작업일 수 있습니다")
    if review:
        if finished and len(review) == len(must_review):
            review.append("깨끗함, " + finished)
        return done("review", *review)
    return done("safe", "깨끗함, " + finished)


def judge_branch(f, env, name, wt_by_branch):
    sha = f.refs.get("refs/heads/" + name)
    item = {"kind": "branch", "repo": f.repo, "name": name, "tip": sha, "class": None,
            "reasons": [], "worktree_path": None, "finished": None, "unique": None,
            "pr": None, "remote": {"action": "none"}}
    R = item["reasons"]
    if name in f.protected_names:
        return None
    wt = wt_by_branch.get(name)
    if wt:
        item["worktree_path"] = wt
    up = f.upstream.get(name)
    up_ref = up[2] if up else None
    up_short = up_ref[len("refs/remotes/"):] if up_ref else None

    finished = finished_reason(f, name, sha)
    unique = unique_commits(f, sha, own_upstream=up_short)
    item["finished"] = finished
    item["unique"] = unique
    pr = (f.prs.get(name) or [None])[0]
    if pr:
        item["pr"] = {"number": pr["number"], "state": pr["state"]}

    # %ct 는 커밋 시각이라 '브랜치를 언제 만들었나'를 알 수 없다. reflog 항목 시각(%gd + --date=unix)을 쓴다.
    rc, out, _ = git(f.repo, "reflog", "show", "--date=unix", "--format=%gd", "-n1", "refs/heads/" + name, timeout=10)
    m = re.search(r"@\{(\d+)\}", out)
    ts = int(m.group(1)) if rc == 0 and m else 0
    if not ts:
        rc, out, _ = git(f.repo, "log", "-1", "--format=%ct", sha, timeout=10)
        ts = int(out.strip()) if out.strip().isdigit() else 0
    age = age_hours(ts)
    item["last_used"] = fmt_age(age)

    item["remote"] = judge_remote(f, name, up)
    item["fingerprint"] = fingerprint(sha, up_ref, f.refs.get(up_ref) if up_ref else None)

    # main checkout 에서 체크아웃 중인 브랜치도 끝까지 판정한다. HEAD 를 detach 한 뒤 지울 수 있는지는
    # inspect_repo 의 현재 브랜치 처리가 정한다.
    if unique is None:
        item["class"] = "keep"
        R.append("커밋 비교 실패")
        return item
    if name in f.pr_bases:
        # 다른 PR 이 이 브랜치로 merge 됐다면 통합 브랜치(stacked PR 의 base, 이름 규칙 밖의 release 등)일 수 있다.
        item["class"] = "review"
        R.append("다른 PR 의 base 로 쓰인 브랜치 — 통합 브랜치일 수 있습니다")
        if finished:
            R.append(finished)
    elif finished:
        item["class"] = "safe"
        R.append(finished)
    elif unique == 0 and (age is None or age >= recent_hours()):
        item["class"] = "safe"
        R.append("자기 커밋 없음")
    elif unique == 0:
        item["class"] = "review"
        R.append("자기 커밋은 없지만 최근(%s) 만든 브랜치 — 곧 쓸 수 있습니다" % fmt_age(age))
    else:
        item["class"] = "review"
        R.append("다른 곳에 없는 커밋 %d개 — 삭제하면 trash ref 에만 남습니다" % unique)
        if pr and pr["state"] == "MERGED":
            R.append("PR #%s 는 merge 됐지만 그 뒤 커밋이 더 있음" % pr["number"])
    return item


def judge_remote(f, name, up):
    if not up:
        return {"action": "none", "reason": "upstream 없음"}
    remote, rbranch, tracking = up
    tip = f.refs.get(tracking)
    r = {"action": "keep", "ref": "%s/%s" % (remote, rbranch), "remote": remote, "branch": rbranch, "tip": tip}
    if f.fetched is False:
        r["reason"] = "fetch 실패 — 원격 상태 확인 불가"
        return r
    if not tip:
        return {"action": "none", "reason": "원격에 이미 없음", "ref": r["ref"]}
    if rbranch in f.protected_names:
        r["reason"] = "보호 브랜치"
        return r
    if rbranch in f.pr_bases:
        r["reason"] = "다른 PR 의 base 로 쓰인 브랜치"
        return r
    if f.pr_system:
        if not f.gh_ok:
            r["reason"] = "PR 확인 불가(gh)"
            return r
        if f.open_pr(rbranch):
            r["reason"] = "열린 PR #%s" % f.open_pr(rbranch)["number"]
            return r
        if rbranch in f.open_base:
            r["reason"] = "다른 열린 PR 의 base 브랜치"
            return r
    rc, out, _ = git(f.repo, "reflog", "show", "--format=%gs", tracking, timeout=10)
    if "update by push" not in out:
        r["reason"] = "내가 push 한 기록 없음 — 다른 사람 브랜치일 수 있음"
        return r
    evidence = f.contains_protected(tip)
    if not evidence:
        pr = f.merged_pr(rbranch, tip)
        evidence = ("PR #%s MERGED" % pr["number"]) if pr else None
    if not evidence:
        r["reason"] = "merge 확인 안 됨"
        return r
    r["action"] = "delete"
    r["reason"] = evidence
    return r


def detach_check(path):
    """현재 브랜치를 지우려고 그 자리에서 HEAD 를 detach 할 수 있는지 본다. (막는 이유 또는 None, 커밋 안 한 변경 수).

    진행 중인 rebase·merge 는 detach 하면 중간 상태가 꼬이고, git 도 rebase 중인 브랜치는 지우지 않는다.
    커밋 안 한 변경은 막지 않는다. 제자리 detach 는 파일을 바꾸지 않아 변경이 작업 폴더에 그대로 남는다.
    다만 아직 작업 중일 수 있으므로 변경 수를 돌려주어, 사용자가 이를 보고 지울지 정하게 한다(2026-12-07 사용자 요청).
    untracked 파일은 detach 와 상관없고 작업 흔적으로 세지 않는다.
    """
    rc, status, err = git(path, "status", "--porcelain=v2", "--untracked-files=no", "--ignore-submodules=none", timeout=60)
    if rc != 0:
        return "git status 실패: " + err.strip()[:100], 0
    changed = sum(1 for l in status.splitlines() if l[:1] in ("1", "2", "u"))
    rc, gitdir, _ = git(path, "rev-parse", "--absolute-git-dir", timeout=10)
    gitdir = gitdir.strip()
    in_prog = [p for p in IN_PROGRESS if gitdir and os.path.exists(os.path.join(gitdir, p))]
    if in_prog:
        return "진행 중인 작업: " + ", ".join(in_prog), changed
    return None, changed


def other_commands(others):
    """'cmd(pid)' 목록에서 명령 이름만 모은다. apply 가 스캔 뒤 새 프로세스가 생겼는지 볼 때 쓴다.

    pid 로 비교하지 않는 이유: node·git 처럼 잠깐 떴다 사라지는 프로세스가 매번 다른 pid 로 잡혀,
    사용자가 이미 본 종류의 프로세스인데도 apply 가 건너뛰게 된다.
    """
    return sorted(set(o.rsplit("(", 1)[0] for o in others))


def main_checkout_block(f, env, main_path, linked):
    """main checkout 의 HEAD 를 detach 해 그 브랜치를 지울 수 있는지 본다.
    (막는 이유 또는 None, 커밋 안 한 변경 수, 같은 폴더를 쓰는 다른 프로세스).

    다른 브랜치로 바꾸지 않고 제자리에서 detach 한다(2026-12-07 사용자 요청: 브랜치 이동 없이 바로 지우기).
    그래서 기본 브랜치를 알 필요가 없다.
    """
    if not env.lsof_ok:
        return "main checkout 에서 체크아웃 중 — 사용 중인지 확인 불가(lsof 실패)", 0, []
    # main checkout 안의 linked worktree(.claude/worktrees 등)에 있는 프로세스와 이 세션의 프로세스는
    # main checkout 의 HEAD 와 상관없으므로 뺀다. 남은 프로세스는 막지 않고 질문에 쓴다(mark_current 참고).
    others = ["%s(%s)" % (cmd, pid) for pid, cmd, cwd in env.proc_cwds
              if pid not in env.session_pids and inside(cwd, main_path) and not any(inside(cwd, p) for p in linked)]
    why, changed = detach_check(main_path)
    if why:
        return "main checkout 에서 체크아웃 중 — %s, detach 할 수 없어 남깁니다" % why, changed, others
    return None, changed, others


def self_worktree_block(w):
    """이 세션이 서 있는 워크트리의 HEAD 를 detach 할 수 있는지 본다.
    (막는 이유 또는 None, 커밋 안 한 변경 수, 같은 폴더를 쓰는 다른 프로세스)."""
    path = w["path"]
    others = w["details"].get("others") or []
    if w["details"].get("locked"):
        return "이 세션의 워크트리 %s 가 git worktree lock 걸림" % short_home(path), 0, others
    why, changed = detach_check(path)
    if why:
        return "이 세션의 워크트리 %s 에 %s — detach 할 수 없어 남깁니다" % (short_home(path), why), changed, others
    return None, changed, others


def mark_current(b, check, current, note):
    """현재 브랜치(체크아웃 중이라 그냥은 지울 수 없는 브랜치)의 분류를 정한다.

    사용자가 '현재 브랜치도 지우되 지우기 전에 항상 묻기'를 원했다(2026-12-07). 그래서 지울 수 있어도
    '지워도 됨'으로 두지 않고 '확인 필요'로 올리고 current 표시를 붙인다. SKILL.md 는 current 항목을
    따로 묻고, apply.py 는 --current 로 다시 지정한 id 만 지운다. 커밋 안 한 변경 수는 current["changed"]
    에 넣어, 질문에 그 사실을 쓰고 apply 가 스캔 뒤 바뀌었는지 비교하게 한다.

    같은 폴더를 쓰는 다른 프로세스도 막지 않고 질문으로 넘긴다(2026-12-08 사용자 요청). 예전에는 막았는데,
    작업을 끝낸 세션에서 부르면 flutter run 이 띄운 adb 서버(부모가 launchd 라 세션 자손으로 안 잡힘)가
    폴더를 cwd 로 잡고 있어 PR 이 merge 된 브랜치도 지울 수 없었다. 제자리 detach 는 파일을 바꾸지 않아
    adb·node 같은 프로세스는 깨지지 않는다. 위험은 그 폴더에서 커밋하는 프로세스(다른 세션, 에디터)의
    다음 커밋이 브랜치 없이 쌓이는 것뿐이다. claude 가 node 로 보이기도 해서 이름으로 가려낼 수 없으므로,
    목록과 그 위험을 질문에 써서 사용자가 정하게 한다. current["others"] 는 apply 가 스캔 뒤 새 종류의
    프로세스가 생겼는지 비교하는 데 쓴다.
    """
    block, changed, others = check
    if b["class"] == "keep":
        return
    if block:
        b["class"] = "keep"
        b["reasons"] = [block]
        return
    current["changed"] = changed
    current["others"] = other_commands(others)
    b["current"] = current
    b["class"] = "review"
    dirty = ["커밋 안 한 변경 %d개 — 지워도 작업 폴더에 그대로 남지만, 아직 작업 중일 수 있습니다" % changed] if changed else []
    shown = ", ".join(others[:5]) + (" 외 %d개" % (len(others) - 5) if len(others) > 5 else "")
    busy = ["다른 프로세스도 이 폴더를 사용 중: %s — 그 프로세스가 커밋하면 브랜치 없이 쌓입니다" % shown] if others else []
    b["reasons"] = [note] + dirty + busy + b["reasons"]


def inspect_repo(repo, env, fetch=True):
    """저장소 하나를 판정해 {repo, facts 요약, worktrees, branches} 를 돌려준다."""
    f = collect_repo(repo, fetch=fetch)
    main_path = f.worktrees[0]["path"] if f.worktrees else repo
    wt_items, wt_by_branch = [], {}
    for wt in f.worktrees:
        if wt.get("branch"):
            wt_by_branch[wt["branch"]] = "main" if wt["path"] == main_path else wt["path"]
        it = judge_worktree(f, env, wt, main_path)
        if it:
            wt_items.append(it)
    br_items = []
    for ref in sorted(f.refs):
        if ref.startswith("refs/heads/"):
            it = judge_branch(f, env, ref[len("refs/heads/"):], wt_by_branch)
            if it:
                br_items.append(it)
    wt_class = {w["path"]: w["class"] for w in wt_items}
    wt_by_path = {w["path"]: w for w in wt_items}
    linked = [w["path"] for w in f.worktrees if w["path"] != main_path]
    for b in br_items:
        wp = b["worktree_path"]
        w = wt_by_path.get(wp) if wp and wp != "main" else None
        if wp == "main":
            mark_current(b, main_checkout_block(f, env, main_path, linked),
                         {"where": "main", "path": main_path, "action": "detach"},
                         "현재 브랜치(main checkout) — 지우면 main checkout 은 같은 커밋의 detached HEAD 로 남고 파일은 바뀌지 않습니다")
        elif w and w["class"] == "keep" and w["details"].get("self"):
            mark_current(b, self_worktree_block(w),
                         {"where": "worktree", "path": wp, "action": "detach"},
                         "현재 브랜치(이 세션의 워크트리 %s) — 지우면 워크트리는 detached HEAD 로 남고 폴더는 지우지 않습니다" % short_home(wp))
        # 워크트리가 '건드리지 않음'이면 그 브랜치도 지울 수 없다. 워크트리를 먼저 지워야 하기 때문이다.
        elif wp and wp != "main" and wt_class.get(wp) == "keep":
            b["class"] = "keep"
            b["reasons"] = ["워크트리 %s 가 체크아웃 중(건드리지 않음)" % short_home(wp)]
        elif wp and wp != "main" and wt_class.get(wp) == "review" and b["class"] == "safe":
            # 브랜치만 '지워도 됨'으로 두면 '모두 지우기'를 골라도 apply 가 건너뛴다(워크트리가 남아 있어서).
            # 워크트리와 같은 묶음으로 올려, 사용자가 둘을 함께 고르게 한다.
            b["class"] = "review"
            b["reasons"] = ["워크트리 %s 가 '확인 필요' — 그 워크트리를 함께 골라야 지워짐" % short_home(wp)]
    return {"repo": repo, "default_branch": f.default_branch, "fetched": f.fetched,
            "pr_system": f.pr_system, "gh_ok": f.gh_ok, "errors": f.errors,
            "worktrees": wt_items, "branches": br_items}
