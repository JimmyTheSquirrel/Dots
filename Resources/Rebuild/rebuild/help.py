"""The help pages: the basics, one per part of the home screen, the noctalia
panel, the machines, the command line and the words. A page is a list of
blocks — (head, text), (text, …), (note, …), (item, label, text),
(key, label, text), (cmd, command, text) — drawn by app.HelpPage. `?` on the
home screen opens Getting around; the Help row's ⏎ lists them all.

The bash half (`system-rebuild help`, the classic menus) keeps its own copy of
its pages in system-rebuild.sh — that's what the command line prints, and it
describes the --classic menus, not this app.
"""
from __future__ import annotations

from .hosts import HOSTS

AQUA, BLUE, PURPLE, YELLOW, RED, GREEN = "#8ec07c", "#83a598", "#d3869b", "#fabd2f", "#fb4934", "#b8bb26"

BASICS = [
    ("head", "What this is"),
    ("text", "The control panel for this repo: deploy any machine — this one in place, the others over the "
             "tailnet — keep the repo and the Nix store tidy, and drive the Apollo USB. Every job is also a "
             "plain command (see Command line), and on Sisyphus the constellation in the bar opens the same "
             "thing as a panel (see The panel)."),
    ("head", "The home screen"),
    ("item", "the top", "DOTS, this machine and you, where the repo is (branch, ✔ clean or ● uncommitted, ↓ "
             "commits to pull), the time, and one sentence about what matters most right now: a machine that "
             "needs a rebuild, a build kept for review, a reboot still to do."),
    ("item", "the list", "The machines — Sisyphus, Elektra, Asgard, Apollo — then the tools: Control, Maintain, "
             "History, Help. A machine's row says how it is: ▲ rebuild (building it now would change it), "
             "▲ reboot (it's built and set, and a reboot is all that's left), ◉ built (a build kept for review), "
             "up to date, checking, asleep."),
    ("item", "the box", "Whatever the list has selected. The keys it takes are drawn along its bottom as "
             "buttons: press the key or click the button. Deploying a machine happens inside it (see Deploying)."),
    ("text", "This machine is looked at every 30 seconds, the others every 3 minutes (over ssh, while they're "
             "online), so the box is never more than a few minutes behind."),
    ("head", "Keys"),
    ("key", "↑ ↓  j k", "move along the list (or click a row)"),
    ("key", "1 – 4", "jump to a machine (on Control, while the rain tools are there, they pick a rain preset)"),
    ("key", "⏎", "the box's main button — on a machine, Build & review"),
    ("key", "ctrl+p  /", "jump to anything: type a few letters — \"asg\", \"gc\", \"help deploy\" — and ⏎"),
    ("key", "pgup pgdn", "scroll the box"),
    ("key", "?", "this page"),
    ("key", "q", "quit"),
    ("note", "A maintenance job (Git sync, Update inputs, Clean up) takes the screen while it runs: a clock and how long it "
             "usually takes, a progress rail, each stage's time, then a card with the numbers. ⏎ or esc goes "
             "back. The terminal's title follows along, and if you're in another window when a job finishes — "
             "or when it wants a password — it rings the bell and sends a desktop notification."),
    ("head", "Passwords and questions"),
    ("text", "When sudo wants a password, or ssh asks whether to trust a machine it hasn't met, a box pops up "
             "and asks you instead — the password is typed straight into that one command, never shown, logged "
             "or kept. esc in the box stops the command; at a deploy it goes back to the changes instead, and "
             "the build is kept."),
    ("head", "Colours"),
    ("item", "aqua", "this machine, and the step a deploy is on"),
    ("item", "green", "it worked; a machine that's online; in the changes, a newer version (↑) or a new "
             "package (+)"),
    ("item", "yellow · orange", "something for you to look at: a build kept for review, a machine that "
             "needs a rebuild or a reboot"),
    ("item", "red", "it didn't work — or a choice that erases something you can't easily undo, which always "
             "asks first; a machine that isn't online; in the changes, an older version (↓) or a package taken "
             "out (−)"),
]

DEPLOY = [
    ("text", "Pick a machine and press ⏎. Deploying is always three steps, all in the box, and nothing asks for "
             "a password until the third:"),
    ("item", "1  Build", "here, as you: the whole system for that machine, drawn live — every derivation "
             "building, every download, how far along it is. No password, and nothing changes anywhere. esc "
             "stops it."),
    ("item", "2  Review", "every package that would change against what the machine runs now (dix): ↑ upgraded, "
             "↓ downgraded, + added, − removed, ~ rebuilt — up or in is green, down or out is red. Below it, "
             "the commits it was built from. ↑↓ scrolls."),
    ("item", "3  Switch", "⏎ switches now: services restart as needed, no reboot. b sets it for the next boot "
             "instead — nothing changes until then. Either way it asks for the password: yours here, or the "
             "machine's own sudo password when it's another machine."),
    ("item", "safer at boot", "Next boot is safer, said at the top of the review with why, when the build "
             "changes what a live switch can leave half old and half new: a new kernel, the graphics driver "
             "(mesa, NVIDIA), glibc or the login modules, systemd, or the desktop itself (niri, Hyprland, "
             "noctalia). Then ⏎ sets the next boot, and s switches anyway."),
    ("note", "esc at the review is Not now: the build is KEPT (a GC root under ~/.local/state/system-rebuild), "
             "so ⏎ on that machine later goes straight back to the changes without building again — here or in "
             "the panel. Closing the password box does the same."),
    ("head", "What the box shows for a machine"),
    ("item", "the first line", "this machine, online (direct or relay), or asleep and when it was last seen; "
             "the generation it runs and when it was made"),
    ("item", "the second", "NixOS and kernel versions, failed units, and whether a newer kernel waits for a "
             "reboot"),
    ("item", "needs", "a rebuild, a reboot or nothing. It's worked out, not guessed: Nix says which system the "
             "repo makes for that machine, uncommitted changes included, and that's compared with the one it "
             "runs. It takes ten seconds or so a machine, and is only done again when the repo changes. Under "
             "it, the commits since it was last switched; the ones that are only notes, or for another machine, "
             "don't make it need anything."),
    ("item", "usually", "how long its builds take, and the last few as a sparkline"),
    ("head", "Its buttons"),
    ("item", "⏎  Build & review", "the three steps above (Review the changes, when a build is kept)"),
    ("item", "g  Generations", "every generation it has, newest first; ⏎ on an older one makes it the one the "
             "next boot starts — the way back from a bad deploy. It asks for the password."),
    ("item", "x  Clean up", "garbage-collect that machine: delete its old generations and their boot menu "
             "lines, collect the store, hard-link duplicates, prune Docker if it has any. It ends with "
             "whatever still holds on to the store, and how to let go of it. It asks first."),
    ("item", "s  SSH", "a shell on it (the app steps aside until you log out)"),
    ("head", "When it doesn't work"),
    ("item", "the build fails", "the failing derivation's last lines. Nothing was activated anywhere; b builds "
             "again."),
    ("item", "the switch fails", "what it said, then ⏎ goes back to the review: the build is still kept, so "
             "trying again is one key."),
    ("item", "a unit fails", "the switch still happened; the failed units are listed. Usually it's a module "
             "built for the new kernel (Asgard's it87): reboot and it's fine."),
    ("item", "identical", "the build matches what it runs: nothing to switch, nothing asked."),
    ("note", "After a deploy the box shows the numbers — took, built, changes, closure, generation — and what "
             "restarted. r reboots the machine (it asks first): the next step after Next boot, and the fix for "
             "a kernel that waits."),
]

CONTROL = [
    ("text", "This desktop's switches, without opening anything. Each part shows only where its command or "
             "service exists, which today means Sisyphus."),
    ("item", "Rain", "rain on the glass behind the windows (rainglass). r turns it on or off, 1–4 pick a "
             "preset (drizzle, rain, downpour, storm — never touching the drop size, lightning or drift), "
             "l lightning, d the drift (the view through the glass wandering slowly), f one flash. Lightning "
             "and drift last until the rain next stops; my.rainglass is the lasting setting."),
    ("item", "Wallpaper", "w opens skwd's picker."),
    ("item", "Streaming", "Two servers, each its own switch: T for Wolf (games on the TV, asks your password) and "
             "t for Sunshine (this desktop on your phone). Off lasts until the next boot."),
]

MAINTAIN = [
    ("item", "g  Git sync", "Keep your changes and bring GitHub's in: commit every change (it asks for a "
             "message), pull --rebase (GitHub's new commits go underneath yours), push. Anything it can't "
             "commit is stashed and put back. The same as running git-sync."),
    ("item", "u  Update inputs", "nix flake update: fetch the newest nixpkgs, home-manager and every other "
             "input, drawn live — which input it's asking GitHub about, which new commit it's downloading and "
             "how much has come, which ones moved — then list what moved (old → new, and how old each was). "
             "flake.lock changes but isn't committed."),
    ("item", "x  Clean up", "Garbage-collect this machine: delete every old generation, take them off the boot "
             "menu and /boot, then everything in the Nix store only they used; hard-link duplicate files; on "
             "Sisyphus also prune stopped Docker containers. It keeps the newest generation, and the one the "
             "machine was started from if that's another (after a Next boot, until you restart), and ends by "
             "listing whatever still holds on to the store. It asks first."),
    ("item", "c  Check hosts", "Evaluate all four machines' configs at once, building nothing. A fast \"did my "
             "edit break something\" check; a failure shows its error."),
    ("item", "k  Sync books", "Sisyphus only. Keeps ~/Server/Books as a FLAT copy of Asgard's ebook library — "
             "every book one file, no folders — so books drag straight onto a Kindle. A mirror, not a pile: it "
             "shows the plan with the file names and asks first, defaults to no when something would be "
             "deleted, and refuses outright if Asgard reports an empty library (that means /data/media didn't "
             "mount)."),
    ("item", "R  Reset to GitHub", "The \"just overwrite it\" pull: fetch, then make ~/Dots exactly GitHub's "
             "main. It lists what would go (changed files, untracked files, commits that aren't on GitHub) and "
             "asks — twice if anything would be lost — and keeps a copy first: the files in a stash, the "
             "commits on a backup/reset-<when> branch."),
    ("item", "c  Get the repo", "Only on a machine without ~/Dots (Elektra, usually): clone it, so Git sync and "
             "Update inputs work there. Until then, deploys build GitHub's main (and Check hosts is C)."),
    ("head", "History"),
    ("text", "Every job the app or the panel has run, newest first: what, which machine, how it went, how long "
             "it took. ⏎ on History shows them all by day, with each machine's build times. Kept in "
             "~/.local/state/system-rebuild/history.jsonl; delete it and the app just forgets. Runs from the "
             "command line (system-rebuild rock Asgard) aren't in it."),
    ("note", "A weekly automatic garbage collect runs anyway; Clean up is \"do it now, and delete every old "
             "generation\"."),
]

APOLLO = [
    ("text", "Apollo is the rescue USB stick: a full NixOS that boots on any computer, signed in and on the "
             "tailnet, and forgets everything at shutdown. Boot it to fix a machine (apollo-rescue, on the "
             "stick) or to install one from here. Its box says whether a computer booted from it is on the "
             "tailnet, and whether the stick is plugged into THIS machine."),
    ("item", "d  Deploy", "Install one of the machines onto the computer booted from the stick. Pick the "
             "machine, then:"),
    ("item", "  Dry run", "print the script that will partition the disks. Read the disk name in it. Changes "
             "nothing."),
    ("item", "  VM test", "try that disk layout in a throwaway VM. Changes nothing."),
    ("item", "  INSTALL", "ERASES that computer's disks and installs the machine. You type its name to "
             "confirm."),
    ("item", "s  SSH", "connect to the booted stick (waits for it to appear first)"),
    ("item", "i  Put it on the stick", "update the Apollo stick that's plugged in here, keeping what it had in "
             "its boot menu. A USB drive without Apollo is WIPED first: it shows what's on it and you type "
             "apollo to go ahead."),
    ("note", "The tailnet key comes from the secrets and lasts 90 days at most: put a new one there, then do i "
             "again."),
    ("note", "These run as their own commands: the app steps aside while they do, and comes back after. They "
             "live on Sisyphus."),
]

PANEL = [
    ("text", "On Sisyphus, the constellation at the right of the bar is this app as a noctalia panel. Click it, "
             "or press Mod+R, and a window opens in the middle of the screen; right-click it to look at every "
             "machine again."),
    ("item", "the button", "plain while all is quiet. Amber, with words, when something wants doing: Rebuild "
             "Asgard, 2 to rebuild, Sisyphus built, Password. While a machine builds it joins up as far as the "
             "build is and says how far; red when something failed; green for a few minutes after it worked."),
    ("item", "the window", "every machine is a constellation: white is fine, amber needs something, hollow is "
             "off, and light runs through it while it builds. Home shows what they're all doing. A machine's own "
             "page has the same three steps and the same review — Switch now, Switch at next boot or Forget it "
             "(at next boot is the filled one when it's the safer choice) — and everything else that can be done "
             "to it. The password goes in a field there, straight to sudo."),
    ("note", "Both drive the same pipeline: a build kept in one is reviewed in the other, and the history is "
             "shared. Closing the window doesn't stop anything — the job runs on, the button follows it, and "
             "a notification says when it's done or when it wants you."),
]


def _machines():
    out = []
    for h in HOSTS:
        mode = ("Deployed from whichever machine runs this (in place when it's this one)."
                if h.mode == "push" else
                "A USB stick: plug it in and update it (Apollo, i).")
        extra = "" if h.profile in ("system", "") else f" Its versions are kept in a profile of their own ({h.profile})."
        out.append(("item", f"{h.icon}  {h.name}", f"{h.role} · {h.key}. {mode}{extra}"))
    out.append(("note", "\"This machine\" is whichever one system-rebuild runs on: on Elektra, Elektra's ⏎ "
                        "rebuilds Elektra in place."))
    return out


CLI = [
    ("cmd", "system-rebuild", "this app"),
    ("cmd", "system-rebuild --classic", "the old inline menus, drawn in the scrollback"),
    ("cmd", "system-rebuild help", "the command line's help pages, printed"),
    ("cmd", "system-rebuild rock Sisyphus", "switch Sisyphus — in place on Sisyphus, pushed from anywhere else"),
    ("cmd", "system-rebuild rock Sisyphus --boot", "the same, for the next boot instead"),
    ("cmd", "system-rebuild rock Sisyphus --build", "build and show the changes only"),
    ("cmd", "system-rebuild kitkat Elektra", "push to Elektra (on Elektra: rebuild in place)"),
    ("cmd", "system-rebuild rock Asgard", "push to Asgard"),
    ("cmd", 'git-sync ["message"]', "commit, pull --rebase, push"),
    ("cmd", "nix-gc", "clean up now: what Clean up runs"),
    ("cmd", "apollo-install", "put Apollo on the USB stick plugged in here, or update it"),
    ("cmd", "apollo-connect", "SSH to the booted stick"),
    ("cmd", "apollo-deploy [--dry-run|--vm-test] kitkat-Elektra", "install a machine onto the computer booted "
            "from the stick"),
    ("note", "The command line deploys straight through — build, changes, switch — with no review stop. The "
             "review is the app's (and the panel's)."),
]

WORDS = [
    ("item", "generation", "One numbered version of a machine's system. Every Switch or Next boot makes a new "
             "one, and the boot menu lists them by number and machine, so an older one can always be booted."),
    ("item", "profile", "A machine's list of generations. Sisyphus's is called sisyphus; the others use "
             "the default one, system."),
    ("item", "switch · next boot", "Make the new system live now · from the next reboot."),
    ("item", "kept build", "A finished build waiting at its review. It's a GC root, so it survives garbage "
             "collection until it's switched to, set for boot, or replaced by a new build."),
    ("item", "closure", "A system plus everything it needs: what gets built, and what's copied to another "
             "machine. The review shows its size, and how much it grew or shrank."),
    ("item", "flake inputs", "The outside sources this repo builds from — nixpkgs, home-manager, noctalia and "
             "the rest — pinned to exact versions in flake.lock. Update inputs moves the pins forward."),
    ("item", "tailnet", "The private Tailscale network the machines reach each other over. direct means a "
             "straight connection; relay means through Tailscale's relay — it works, just slower."),
    ("item", "store · GC", "/nix/store holds everything ever built; garbage collection deletes whatever no "
             "remaining generation (or kept build) uses."),
    ("item", "derivation", "One thing to build — a package, a config file, the system itself. The build step "
             "lists the ones building right now."),
    ("item", "dix", "Lists the package changes between two systems: the Review step."),
]

# key → (title, accent, icon, blocks). The icons are Nerd Font (Font Awesome) code points.
PAGES = {
    "basics": ("Getting around", GREEN, "", BASICS),
    "deploy": ("Deploying", AQUA, "", DEPLOY),
    "control": ("Control", BLUE, "", CONTROL),
    "maintain": ("Maintain", YELLOW, "", MAINTAIN),
    "apollo": ("Apollo", PURPLE, "", APOLLO),
    "panel": ("The panel", AQUA, "", PANEL),
    "machines": ("The machines", GREEN, "", _machines()),
    "cli": ("Command line", GREEN, "", CLI),
    "words": ("Words", GREEN, "", WORDS),
}

# One line each for the list of pages (app.HelpMenu).
BLURB = {
    "basics": "the home screen, the keys, the colours",
    "deploy": "build · review · switch, and the way back",
    "control": "rain · wallpaper · Wolf · Sunshine",
    "maintain": "sync · update · clean up · check · history",
    "apollo": "the rescue USB",
    "panel": "the constellation in the bar, on Sisyphus",
    "machines": "who's who, and how each is deployed",
    "cli": "the same jobs without the app",
    "words": "generation · kept build · closure · inputs",
}
