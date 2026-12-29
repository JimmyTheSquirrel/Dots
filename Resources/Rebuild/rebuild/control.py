"""The Control tab: the rain on the glass, the wallpaper picker, and the two
streaming servers, Wolf and Sunshine, each its own switch. Each part shows only
where its command or unit exists, which today means Sisyphus.

  rain       `rainglass status|toggle|preset NAME|set lightning on|set drift on|flash`
             (Modules/Desktop/rainglass.nix, Claude/rainglass.md)
  wallpaper  `skwd-wall-v2` opens skwd's picker (Claude/skwd-wall.md)
  streaming  Wolf is the SYSTEM unit docker-wolf.service, Sunshine the USER
             unit sunshine.service. They run side by side on their own ports
             (Claude/wolf.md). Wolf needs sudo, so its switch asks for a
             password; Sunshine's doesn't. Off lasts until the next boot (or,
             for Sunshine, the next login): both start by themselves.
"""
from __future__ import annotations

import asyncio
import json
import shutil

from . import probe as P
from .runner import PtyRun

PRESETS = ["drizzle", "rain", "downpour", "storm"]
WOLF, SUNSHINE = "docker-wolf.service", "sunshine.service"


def have_rain() -> bool:
    return shutil.which("rainglass") is not None


def have_wallpaper() -> bool:
    return shutil.which("skwd-wall-v2") is not None


async def rain() -> dict | None:
    """rainglass's own status ({raining, preset, …}); None where it isn't installed."""
    if not have_rain():
        return None
    rc, out, _ = await P.run(["rainglass", "status"], timeout=4)
    try:
        d = json.loads(out) if rc == 0 else {}
    except ValueError:
        d = {}
    return d if isinstance(d, dict) else {}


async def _unit(user: bool, unit: str) -> tuple[bool, bool]:
    """(exists, active)"""
    argv = ["systemctl", *(["--user"] if user else []), "show", "-p", "LoadState", "-p", "ActiveState", unit]
    rc, out, _ = await P.run(argv, timeout=4)
    kv = dict(l.split("=", 1) for l in out.splitlines() if "=" in l)
    return kv.get("LoadState") == "loaded", kv.get("ActiveState") in ("active", "activating", "reloading")


async def stream() -> dict | None:
    """{"wolf": bool, "sunshine": bool, "on": "wolf"|"sunshine"|"both"|"off"};
    None where neither server is installed."""
    (we, wa), (se, sa) = await asyncio.gather(_unit(False, WOLF), _unit(True, SUNSHINE))
    if not we and not se:
        return None
    on = "both" if wa and sa else "wolf" if wa else "sunshine" if sa else "off"
    return {"wolf": we, "sunshine": se, "on": on}


async def status() -> dict:
    r, s = await asyncio.gather(rain(), stream())
    return {"rain": r, "wallpaper": have_wallpaper(), "stream": s}


async def set_stream(sink, which: str, on: bool) -> bool:
    """Start or stop one streaming server ("wolf" or "sunshine")."""
    verb = "start" if on else "stop"
    argv = (["sudo", "systemctl", verb, WOLF] if which == "wolf"
            else ["systemctl", "--user", verb, SUNSHINE])
    what = f"{'starting' if on else 'stopping'} {which.title()}"
    sink.step(what, "running")
    rc = await PtyRun(argv, on_line=sink.line, on_partial=sink.partial, ask=sink.ask).run()
    sink.step(what, "done" if rc == 0 else "failed")
    return rc == 0
