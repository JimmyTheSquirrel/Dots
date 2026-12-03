"""The maintenance jobs: git sync, update inputs, reset to GitHub, clone, check
the hosts, sync the books, collect garbage.

Each is an async function given the screen it runs in and drawing into it —
sections, lines, a result card. Two screens implement that: app.JobScreen in
the terminal, and jsonmode.JsonJob, which turns the same calls into events
for the noctalia panel. Anything that can't be undone asks first.

Deploying a machine is NOT here: that is deploy.py (build → review →
switch), the one pipeline both front ends drive. A job that leaves the
checkout changed (update, reset) ends with job.offer_deploy(this machine):
⏎ on its card builds it and stops at the review.
"""
from __future__ import annotations

import asyncio
import os
import platform
import tempfile
import time
from pathlib import Path, PurePosixPath

from rich.text import Text

from . import hosts as H
from . import probe as P
from .runner import plain
from .ui import AQUA, DIM, FG, GREEN, RED, YELLOW, Line, bad, info, warn

I_BUILD, I_DIFF, I_GO, I_NET = "", "", "", ""


def kv(text: str, extra: str = "") -> Text:
    return Text.assemble((text, FG), (f"  ({extra})" if extra else "", DIM))


# ── check ─────────────────────────────────────────────────────────────────────
async def check_hosts(job) -> bool:
    """Every host's toplevel evaluates (the drvPath check) — all four at once."""
    repo = job.app.repo
    job.begin(["Evaluate"], YELLOW, "CHECK", "every host evaluates", "nothing is built", repo.label, kind="check")
    t_all = time.monotonic()
    job.stage("Evaluate", "running")
    sec = await job.section(f"{len(H.HOSTS)} hosts, in parallel", YELLOW, "")
    rows = {h.name: await job.spin_line(sec, f"evaluating {h.key}…") for h in H.HOSTS}

    async def one(h: H.Host) -> bool:
        t0 = time.monotonic()
        rc, out, err = await P.run(["nix", "eval", "--raw",
                                    f"{repo.flake}#nixosConfigurations.{h.key}.config.system.build.toplevel.drvPath"],
                                   timeout=900)
        line = rows[h.name]
        if rc == 0:
            drv = out.strip().removeprefix("/nix/store/")
            line.finish(True, f"{h.key:<16}", f"{P.duration(time.monotonic() - t0)} · {drv[:12]}…")
            return True
        tail = [l for l in plain(err).splitlines() if l.strip()][-6:]
        line.finish(False, h.key, "\n".join(tail))
        return False

    results = await asyncio.gather(*(one(h) for h in H.HOSTS))
    fails = results.count(False)
    job.stage("Evaluate", "failed" if fails else "done")
    tiles = [("hosts", f"{len(H.HOSTS) - fails}/{len(H.HOSTS)}", "evaluate"),
             ("took", P.duration(time.monotonic() - t_all), "all at once")]
    if fails:
        job.card(False, f"{fails} of {len(H.HOSTS)} hosts don't evaluate",
                 [("", "The errors are above; nothing was built or changed.")], tiles)
        return False
    job.card(True, f"all {len(H.HOSTS)} hosts evaluate", [("flake", repo.label)], tiles)
    return True




RSYNC_OPTS = ["-t", "--no-relative", "--chmod=Du=rwx,Dgo=rx,Fu=rw,Fgo=r"]
# ⭐ --no-relative is what FLATTENS. --files-from normally implies --relative,
# which would faithfully recreate "Author/Title/book.epub" at the destination;
# --no-relative writes each file under its basename alone, so ~/Server/Books
# ends up one file per book with nothing to click into.
# -t is load-bearing (rsync skips on mtime+size, so without it everything
# re-copies each run). No -a/-p: Asgard's book files are media-group owned and
# some of those dirs are 0777, so --chmod normalises them instead and leaving
# out -p means permissions never show up as a false "changed". No --delete
# either — with --files-from rsync only knows the files it was told to fetch,
# so removals are worked out explicitly below.
EBOOK_FIND = (r"find '{root}' -type f \( -iname '*.epub' -o -iname '*.azw3' "
              r"-o -iname '*.mobi' -o -iname '*.pdf' \) -printf '%P\n'")


def _parse_itemized(text: str) -> tuple[list[str], list[str]]:
    """rsync --itemize-changes → (added, updated). Deletions are computed
    separately: with --files-from rsync cannot see a local book that is no
    longer in the library."""
    adds: list[str] = []
    ups: list[str] = []
    for line in text.splitlines():
        line = line.rstrip()
        if not line:
            continue
        code, _, path = line.partition(" ")
        if len(code) < 2 or code[1] != "f":
            continue
        (adds if "+++++++++" in code else ups).append(path.strip())
    return adds, ups


async def sync_books(job) -> bool:
    """Mirror Asgard's ebook library FLAT into ~/Server/Books, after showing the plan."""
    host = H.BY_NAME[H.BOOKS_HOST]
    src, dst = f"{host.target}:{H.BOOKS_SRC}", H.BOOKS_DST
    job.begin(["Plan", "Mirror"], YELLOW, "BOOKS", "mirror the ebook library",
              f"{host.name} → here", platform.node(), kind="books", host=host.name)

    job.stage("Plan", "running")
    sec = await job.section(f"{host.name} → {dst}", YELLOW, "")
    rc, _, _ = await P.run(["ssh", *P.SSH_QUIET, host.target, "true"], timeout=9)
    if rc != 0:
        job.stage("Plan", "failed")
        job.card(False, f"can't reach {host.name}",
                 [("tried", kv(host.target)), ("", "Nothing was copied.")])
        return False

    # ── what ebooks exist over there ──────────────────────────────────────────
    # %P is the path relative to the library root, which is what --files-from
    # wants. Ebook formats only: Audiobookshelf may drop cover.jpg and
    # metadata.json beside a book and those are noise on a Kindle.
    rc, out, _ = await P.run(["ssh", *P.SSH_QUIET, host.target,
                              EBOOK_FIND.format(root=H.BOOKS_SRC.rstrip("/"))], timeout=60)
    rel = [l for l in out.splitlines() if l.strip()] if rc == 0 else []

    # ⚠ THE GUARD. /data/media is a mergerfs mountpoint; unmounted it is simply
    # empty, and mirroring "nothing" would delete every book here.
    if not rel:
        job.stage("Plan", "failed")
        await sec.mount(bad(f"{host.name} reports an empty library — refusing to mirror"))
        await sec.mount(info("a mirror would delete every book here; check that /data/media "
                             f"is mounted on {host.name} (ssh {host.ssh} findmnt /data/media)"))
        job.card(False, f"{host.name}'s library looks empty — nothing done",
                 [("source", kv(src)), ("here", kv(dst))])
        return False

    dstp = Path(dst)
    dstp.mkdir(parents=True, exist_ok=True)
    want = {PurePosixPath(p).name for p in rel}

    # ⚠ Flattening can collide: two books at different paths sharing a file
    # name would silently become one file.
    seen: set[str] = set()
    dupes = sorted({n for n in (PurePosixPath(p).name for p in rel)
                    if n in seen or seen.add(n)})
    for d in dupes:
        await sec.mount(warn(f"two books share the name {d} — only one copy will survive"))

    with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False) as fh:
        fh.write("\n".join(rel) + "\n")
        listfile = fh.name
    try:
        rc, out, err = await P.run(["rsync", *RSYNC_OPTS, "-n", "--itemize-changes",
                                    f"--files-from={listfile}", src, dst], timeout=300)
        if rc != 0:
            job.stage("Plan", "failed")
            for l in [x for x in plain(err or out).splitlines() if x.strip()][-6:]:
                await sec.mount(bad(l))
            job.card(False, f"could not read {host.name}'s library",
                     [("", "The output is above.")])
            return False
        adds, ups = _parse_itemized(out)

        # Removals: stale top-level books, plus everything still sitting in the
        # old one-folder-per-book layout.
        here = {p.name for p in dstp.iterdir() if p.is_file()}
        dels = sorted(here - want)
        nested = [p for p in dstp.rglob("*") if p.is_file() and p.parent != dstp]
        job.stage("Plan", "done")

        if not (adds or ups or dels or nested):
            job.card(True, "already in sync — nothing to do",
                     [("library", kv(f"{len(rel)} book(s) on {host.name}")), ("here", kv(dst))])
            return True

        for label, mark, colour, items in (("add", "+", GREEN, adds),
                                           ("update", "~", YELLOW, ups),
                                           ("remove", "−", RED, dels)):
            if not items:
                continue
            await sec.mount(Line(Text.assemble((f"{mark} {label:<7}", colour),
                                               (f"{len(items)} file(s)", FG))))
            for p in items[:12]:
                await sec.mount(Line(Text.assemble(("      ", DIM), (f"{mark} ", colour), (p, FG))))
            if len(items) > 12:
                await sec.mount(Line(Text(f"      … and {len(items) - 12} more", DIM)))
        if nested:
            await sec.mount(Line(Text.assemble(("− flatten  ", RED),
                                               (f"{len(nested)} file(s) in old per-book folders, "
                                                "which will be removed", FG))))
        await sec.mount(info(f"{len(rel)} book(s) in {host.name}'s library · flat layout, "
                             "one file per book"))

        gone = len(dels) + len(nested)
        if gone:
            await sec.mount(warn(f"{gone} file(s) here will be DELETED"))
        pick = await job.choose(f"Add {len(adds)}, update {len(ups)}, remove {gone} — go ahead?",
                                [("yes", "Yes — mirror it now"), ("no", "No")],
                                detail=(f"{gone} file(s) will be deleted from {dst}" if gone
                                        else "Nothing here will be deleted."),
                                danger=bool(gone))
        if pick != "yes":
            job.card(False, "Nothing done", [("", "The plan above was not applied.")])
            return False

        job.stage("Mirror", "running")
        sec2 = await job.section("rsync", YELLOW, "")
        rc = await job.run(sec2, ["rsync", *RSYNC_OPTS, "--human-readable", "--stats",
                                  f"--files-from={listfile}", src, dst], where=host.name)
    finally:
        try:
            os.unlink(listfile)
        except OSError:
            pass

    job.stage("Mirror", "done" if rc == 0 else "failed")
    if rc != 0:
        job.card(False, "books not fully mirrored",
                 [("to", kv(dst)), ("", "The output is above.")])
        return False

    for name in dels:
        (dstp / name).unlink(missing_ok=True)
    for p in nested:
        p.unlink(missing_ok=True)
    for d in sorted((p for p in dstp.rglob("*") if p.is_dir()), reverse=True):
        try:
            d.rmdir()
        except OSError:
            pass

    here_n = sum(1 for p in dstp.iterdir() if p.is_file())
    job.card(True, f"books mirrored — {here_n} here, flat",
             [("from", kv(src)), ("to", kv(dst))],
             [("added", str(len(adds)), "new books"),
              ("updated", str(len(ups)), "replaced"),
              ("removed", str(len(dels) + len(nested)), "gone or un-nested")])
    return True


async def update_inputs(job) -> bool:
    repo = job.app.repo
    job.begin(["Fetch", "Changelog"], YELLOW, "UPDATE", "flake inputs", "nix flake update", repo.label, kind="update")
    lock = repo.path / "flake.lock"
    before = P.lock_table(lock)
    job.stage("Fetch", "running")
    sec = await job.section("nix flake update", YELLOW, "")
    # Read live from nix's JSON log (flakemon.py): plain `nix flake update` says
    # nothing at all until it's done, however long a download takes.
    from .flakemon import FlakeLog
    rc = await job.watch(sec, ["nix", "flake", "update"], FlakeLog(lock))
    if rc != 0:
        job.stage("Fetch", "failed")
        job.card(False, "nix flake update failed", [("", "The output is above; flake.lock is as it was.")])
        return False
    job.stage("Fetch", "done")
    job.stage("Changelog", "running")
    after = P.lock_table(lock)
    moved = [(n, rev, mod) for n, (rev, mod) in after.items() if rev != before.get(n, ("", 0))[0]]
    changed = len(moved)
    job.stats["changed"] = changed
    if moved:
        sec = await job.section("What moved", YELLOW, "")
        for name, rev, mod in moved:
            orev, omod = before.get(name, ("", 0))
            await sec.mount(_bump(name, orev or "new", rev, omod or mod, mod))
            await asyncio.sleep(0.06)             # one at a time, for the look of it
    job.stage("Changelog", "done")
    if not changed:
        job.card(True, "everything was already up to date", [("flake", repo.label)])
        return True
    newest = max((mod for _, _, mod in moved), default=0)
    job.card(True, f"{changed} input{'s' if changed > 1 else ''} updated",
             [("flake.lock", "changed, not committed")],
             [("moved", str(changed), f"of {len(after)} inputs"), ("newest", P.ago(newest), "commit pulled in")])
    if H.THIS:
        job.offer_deploy(H.THIS)            # ⏎ builds it and stops at the review
    return True


def _bump(name: str, old: str, new: str, omod: float, mod: float):
    from .ui import Line
    return Line(Text.assemble(("↑ ", f"bold {AQUA}"), (f"{name:<16}", f"bold {FG}"), (old, DIM), (" → ", DIM),
                              (new, FG), (f"   {P.ago(omod)} → {P.ago(mod)}", DIM)))


async def sync_repo(job) -> bool:
    repo = job.app.repo
    st = await P.repo_status(repo)
    job.begin(["Commit", "Sync"], YELLOW, "SYNC", "git sync", "commit · pull --rebase · push", st.branch if st else "",
              kind="sync")
    msg = ""
    if st and st.dirty:
        sec = await job.section(f"{st.dirty} file{'s' if st.dirty > 1 else ''} changed", YELLOW, "")
        await sec.mount(info("\n".join(st.files[:15]) + (f"\n… and {st.dirty - 15} more" if st.dirty > 15 else "")))
        msg = await job.ask_text("Commit message", "chore: sync")
        if msg is None:
            job.card(False, "Nothing done", [("", "No commit, nothing pushed.")])
            return False
    job.stage("Commit", "done" if msg else "skipped")
    job.stage("Sync", "running")
    sec = await job.section("git-sync", YELLOW, "")
    rc = await job.run(sec, ["git-sync", msg] if msg else ["git-sync"])
    job.stage("Sync", "done" if rc == 0 else "failed")
    if rc != 0:
        job.card(False, "Sync didn't finish", [("", "The output is above.")])
        return False
    job.card(True, "in sync with origin", [("branch", st.branch if st else "?")])
    return True


async def reset_repo(job) -> bool:
    """Make ~/Dots exactly GitHub's main — the "just overwrite it" pull. What
    would go (changed files, files git doesn't track, commits that are on no
    branch on GitHub) is listed first and asked about — twice when anything
    would be lost — and kept before the reset: the files in a stash, the
    commits on a backup/reset-<when> branch. Files git ignores (result links,
    .direnv) are left alone. Git sync is the one that keeps your changes and
    brings GitHub's in."""
    repo = job.app.repo
    job.begin(["Fetch", "Check", "Overwrite"], YELLOW, "RESET", "match GitHub", "overwrite ~/Dots with origin/main",
              repo.label, kind="reset")

    def git(*a: str):
        return P.run(["git", *a], timeout=30, cwd=repo.path)

    job.stage("Fetch", "running")
    sec = await job.section("git fetch", YELLOW, "")
    if await job.run(sec, ["git", "fetch", "--prune", "origin"]) != 0:
        job.stage("Fetch", "failed")
        job.card(False, "Couldn't reach GitHub", [("", "Nothing was changed. The output is above.")])
        return False
    job.stage("Fetch", "done")
    job.stage("Check", "running")
    if (await git("rev-parse", "-q", "--verify", "origin/main"))[0] != 0:
        job.stage("Check", "failed")
        job.card(False, "GitHub has no main branch", [("", "Nothing was changed.")])
        return False
    (_, branch, _), (_, st, _), (_, lost, _), (_, behind, _), (_, head, _), (_, main, _), (_, now, _), (_, then, _) = \
        await asyncio.gather(git("branch", "--show-current"), git("status", "--porcelain", "--untracked-files=all"),
                             git("log", "--format=%h %s", "HEAD", "--not", "--remotes"),
                             git("rev-list", "--count", "HEAD..origin/main"), git("rev-parse", "HEAD"),
                             git("rev-parse", "origin/main"), git("log", "-1", "--format=%h %s", "HEAD"),
                             git("log", "-1", "--format=%h %s", "origin/main"))
    files = [l for l in st.splitlines() if l.strip()]
    commits = [l for l in lost.splitlines() if l.strip()]
    branch, then = branch.strip(), then.strip()
    if not files and not commits and branch == "main" and head.strip() == main.strip():
        job.stage("Check", "done")
        job.stage("Overwrite", "skipped")
        job.card(True, "already exactly GitHub's main", [("main", then)])
        return True
    sec = await job.section("What changes", YELLOW, "")
    await sec.mount(info(f"now      {branch or 'no branch'} · {now.strip()}"))
    await sec.mount(info(f"becomes  main · {then}"))
    n = int(behind.strip() or 0)
    if n:
        await sec.mount(info(f"brings in {n} new commit{'s' if n > 1 else ''} from GitHub"))
    if files:
        sec = await job.section(f"{len(files)} file{'s' if len(files) > 1 else ''} changed or not in git — these go",
                                RED, "")
        await sec.mount(info("\n".join(files[:15]) + (f"\n… and {len(files) - 15} more" if len(files) > 15 else "")))
    if commits:
        one = len(commits) == 1
        sec = await job.section(f"{len(commits)} commit{'' if one else 's'} that {'isn' if one else 'aren'}'t on GitHub — "
                                f"{'it goes' if one else 'these go'}", RED, "")
        await sec.mount(info("\n".join(commits[:10]) + (f"\n… and {len(commits) - 10} more" if len(commits) > 10 else "")))
    job.stage("Check", "done")

    def cancelled() -> bool:
        job.stage("Overwrite", "skipped")
        job.card(False, "Nothing done", [("", "~/Dots is as it was.")])
        return False

    # The safe answer comes first, so a stray ⏎ never overwrites anything.
    if await job.choose("Overwrite ~/Dots with GitHub's main?", [("no", "Cancel"), ("go", "Overwrite")],
                        "~/Dots becomes exactly what's on GitHub.", danger=True) != "go":
        return cancelled()
    if files or commits:
        lose = " and ".join(x for x in (
            f"{len(files)} changed file{'s' if len(files) > 1 else ''}" if files else "",
            f"{len(commits)} unpushed commit{'s' if len(commits) > 1 else ''}" if commits else "") if x)
        if await job.choose(f"Sure? {lose} will leave ~/Dots.", [("no", "No, keep them"), ("go", "Yes, overwrite")],
                            "A copy is kept first (a stash for the files, a backup branch for the commits), "
                            "so they can still be got back.", danger=True) != "go":
            return cancelled()
    job.stage("Overwrite", "running")
    stamp = time.strftime("%Y%m%d-%H%M%S")
    sec = await job.section("Overwrite", YELLOW, "")
    kept: list[tuple[str, str]] = []
    if files:
        if await job.run(sec, ["git", "stash", "push", "--include-untracked", "-m", f"before reset {stamp}"]) != 0:
            job.stage("Overwrite", "failed")
            job.card(False, "Couldn't put the changes aside", [("", "So nothing was overwritten. The output is above.")])
            return False
        kept.append(("files", f"stash \"before reset {stamp}\" — git stash list"))
    if commits:
        if await job.run(sec, ["git", "branch", f"backup/reset-{stamp}", "HEAD"]) != 0:
            job.stage("Overwrite", "failed")
            job.card(False, "Couldn't keep the commits", [("", "So nothing was overwritten. The output is above.")])
            return False
        kept.append(("commits", f"branch backup/reset-{stamp}"))
    rc = await job.run(sec, ["git", "checkout", "-B", "main", "origin/main"])
    if rc == 0:
        rc = await job.run(sec, ["git", "branch", "--set-upstream-to=origin/main", "main"])
    job.stage("Overwrite", "done" if rc == 0 else "failed")
    if rc != 0:
        job.card(False, "The overwrite didn't finish", [("", "The output is above.")] + kept)
        return False
    _, new, _ = await git("log", "-1", "--format=%h %s")
    job.card(True, "~/Dots is GitHub's main", [("main", new.strip())] + kept,
             [("pulled", str(n), "new commits"), ("kept", str(len(kept)), "copies of yours")])
    if H.THIS:
        job.offer_deploy(H.THIS)            # ⏎ builds it and stops at the review
    return True


async def clone_repo(job) -> bool:
    dest = Path(os.environ.get("DOTS_DIR") or Path.home() / "Dots")
    job.begin(["Clone"], YELLOW, "CLONE", "the repo", H.DOTS_URL, str(dest), kind="clone")
    if dest.exists():
        job.card(False, f"{dest} already exists", [])
        return False
    job.stage("Clone", "running")
    sec = await job.section("git clone", YELLOW, "")
    rc = await job.run(sec, ["git", "clone", H.DOTS_URL, str(dest)])
    job.stage("Clone", "done" if rc == 0 else "failed")
    if rc != 0:
        job.card(False, "Clone failed", [])
        return False
    job.app.reload_repo()
    job.card(True, "cloned", [("", "Rebuilds now use it; Git sync and Update inputs are in Utilities.")])
    return True


# The same three steps as Resources/Scripts/nix-gc.sh, for a machine that is not
# this one. ⚠ Kept in step with that script BY HAND: nix-gc is a deploy-tools
# command and a remote host need not have deploy-tools at all (Asgard does not),
# so the steps are sent over ssh rather than calling nix-gc there. Change both.
#
# One ssh, not one per step: sudo caches its timestamp per tty, so a single
# remote shell asks for the password once instead of three times. The steps are
# separated by `;` and each only sets rc — an `&&` chain would stop at the first
# failure and silently skip the rest.
REMOTE_GC = (
    "set -u; rc=0; "
    "echo '-> deleting every old generation, then collecting garbage'; "
    "sudo nix-collect-garbage -d || rc=1; "
    "echo; echo '-> optimising the store (hard-linking duplicates)'; "
    "sudo nix-store --optimise || rc=1; "
    "found=; for engine in docker podman; do "
    "command -v $engine >/dev/null 2>&1 || continue; found=1; "
    "echo; echo \"-> pruning stopped containers, dangling images, unused networks ($engine)\"; "
    "sudo $engine system prune -f || rc=1; "
    "done; "
    "[ -n \"$found\" ] || { echo; echo '-> no container engine here, nothing to prune'; }; "
    "exit $rc"
)


async def collect_garbage(job, host: H.Host | None = None) -> bool:
    """Garbage-collect this machine (host=None), or a remote one over ssh."""
    local = host is None or bool(H.THIS and host.name == H.THIS.name)
    name = platform.node() if local else host.name
    target = None if local else host.target
    job.begin(["Collect"], YELLOW, "GC", "garbage collect", "old generations · store · docker", name,
              kind="gc", host=name)
    pick = await job.choose(f"Collect garbage on {name} now?",
                            [("yes", "Yes — delete every old generation"), ("no", "No")],
                            detail=f"You can't roll back past {name}'s current generation afterwards.", danger=True)
    if pick != "yes":
        job.card(False, "Nothing done", [])
        return False
    before = await P.store_free(target)
    job.stage("Collect", "running")
    if local:
        sec = await job.section("nix-gc", YELLOW, "")
        cmd = ["nix-gc"]
    else:
        sec = await job.section(f"nix-gc · {name}", YELLOW, "")
        quiet = await P.passwordless_sudo(target)
        await sec.mount(info(f"{name} has passwordless sudo — no password needed" if quiet else
                             f"{name} will ask for {host.user}'s sudo password — the one on {name}"))
        # -t gives a real tty on the far side so sudo can prompt and the app can
        # catch it; no BatchMode, for the same reason.
        cmd = ["ssh", "-t", "-o", "ConnectTimeout=5", "-o", "LogLevel=QUIET", target, REMOTE_GC]
    job.cancellable = False                      # never stop a collection halfway
    rc = await job.run(sec, cmd, where=name)
    job.cancellable = True
    after = await P.store_free(target)
    job.stage("Collect", "done" if rc == 0 else "failed")
    if rc != 0:
        job.card(False, f"Garbage collection didn't finish — {name}", [("", "The output is above.")])
        return False
    freed = max(0, (after or 0) - (before or 0))
    rows: list[tuple[str, Text | str]] = [] if local else [("host", kv(name, target))]
    job.card(True, f"freed {P.human_bytes(freed)} on {name}", rows,
             [("freed", P.human_bytes(freed), "old generations + store"),
              ("free now", P.human_bytes(after or 0), f"in {name}'s /nix/store")])
    return True
