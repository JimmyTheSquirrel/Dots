"""The previews beside the menus that still have them: Apollo's deploy menus
and Help (app.py's MenuScreen draws one beside its list on a wide terminal).

The home screen has no previews: its box IS the preview (home.py). Until
2026-12 this file also held the old home's machine cards and a preview for
every menu row; those went with the menus.
"""
from __future__ import annotations

from rich.console import Group
from rich.text import Text

from . import help as HELP
from .ui import AQUA, FAINT, FG


def cmd(line: str, accent: str = AQUA) -> Text:
    return Text.assemble(("$ ", FAINT), (line, accent))


# What each apollo-* command does: the jump palette's subtitles (app.py).
APOLLO_TEXT = {
    "deploy": ("Install a machine from scratch: it boots from the stick, joins the tailnet, and nixos-anywhere "
               "partitions and installs over SSH. Dry run and a VM test come first.", "apollo-deploy <host>"),
    "ssh": ("A shell on the booted stick, wherever it is on the tailnet.", "apollo-connect"),
    "stick": ("Write the stick, or refresh it: the system is rewritten, its drive part kept.", "apollo-stick"),
    "key": ("Write a fresh tailnet auth key onto the stick so it joins by itself when it boots.", "apollo-key"),
}


def pv_help_page(key: str) -> Group:
    """A help page's outline: its headings and the things it explains."""
    title, accent, icon, blocks = HELP.PAGES[key]
    parts: list = []
    for b in blocks:
        if b[0] == "head":
            parts.append(Text.assemble(("◆ ", accent), (b[1], f"bold {accent}")))
        elif b[0] in ("item", "key"):
            parts.append(Text.assemble((f"  {b[1]}", FG)))
        if len(parts) >= 14:
            break
    return Group(*parts)
