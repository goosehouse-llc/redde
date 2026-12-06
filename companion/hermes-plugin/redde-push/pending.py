"""Everything a conversation waits on the person for (an approval, a question, the sudo password),
kept in the profile's home while it waits, so Redde can list them all in one place, the same on
every device: its drawer's Waiting and the Needs You widget (GitHub issue 89, point 5: "today it
only knows what a push told it").

Hermes 0.22.2 and later tell plugins when an agent starts waiting on a person and when that wait
ends (`on_human_input_request`, `on_human_input_resolved`), in whatever process the agent runs: the
Dashboard's, the gateway's, a TUI of its own. Each process writes here and `/redde-push waiting`
reads it back. An entry goes when its wait ends, when its time is up, or when the process that
waits on it is gone (it stopped before it could say).

Each entry: `id` (Hermes's request id), `kind` (approval, question, sudo), `session`, `platform`,
`title` (the conversation's), `text` (the command or the question, as Hermes shows it to plugins:
redacted), `at` and `until` (seconds), `pid`.
"""
from __future__ import annotations

import contextlib
import json
import os
import time
from pathlib import Path

FILE = "redde-pending.json"
#: Hermes's names for what it waits on, and Redde's.
KINDS = {"approval": "approval", "clarify": "question", "sudo": "sudo"}
#: How long a password prompt for a root command waits: two minutes on the Dashboard (`tui_gateway.agent_callbacks`),
#: 45 seconds at a terminal; the longer, so it isn't dropped while it still waits.
SUDO_WAIT = 120
#: However long Hermes says it waits, an entry is kept no longer than this (a wait with no end
#: is listed again by the process that still waits on it, as long as it runs).
LONGEST = 86_400
TEXT = 300


def _path(home: Path) -> Path:
    return Path(home) / FILE


@contextlib.contextmanager
def _locked(home: Path):
    """One writer at a time across every process with this home."""
    folder = Path(home) / "redde-push"
    folder.mkdir(parents=True, exist_ok=True)
    handle = open(os.open(folder / "pending.lock", os.O_WRONLY | os.O_CREAT, 0o600), "w")
    try:
        try:
            import fcntl
            fcntl.flock(handle, fcntl.LOCK_EX)
        except (ImportError, OSError):
            pass
        yield
    finally:
        handle.close()


def _alive(pid: int) -> bool:
    if pid <= 0:
        return True
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except OSError:   # someone else's: there, if not ours to signal
        return True
    return True


def _load(home: Path) -> list[dict]:
    try:
        items = json.loads(_path(home).read_text())
    except (OSError, ValueError):
        return []
    return [item for item in items if isinstance(item, dict)] if isinstance(items, list) else []


def _save(home: Path, items: list[dict]) -> None:
    path = _path(home)
    if not items:
        with contextlib.suppress(OSError):
            path.unlink()
        return
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(items, ensure_ascii=False))
    os.chmod(tmp, 0o600)
    tmp.replace(path)


def _current(items: list[dict], now: float) -> list[dict]:
    """Those still waiting: not past their time, and their process still there."""
    out = []
    for item in items:
        try:
            until, pid = float(item.get("until") or 0), int(item.get("pid") or 0)
        except (TypeError, ValueError):
            continue
        if until > now and _alive(pid):
            out.append(item)
    return out


def asked(home: Path, request: str, kind: str, session: str, *, platform: str = "", title: str = "",
          text: str = "", wait: float | None = None, now: float | None = None) -> bool:
    """A conversation started waiting on the person. False when it isn't one to list: a kind
    Redde doesn't show, or no conversation to open for it."""
    kind = KINDS.get(kind, "")
    if not kind or not request or not session:
        return False
    now = time.time() if now is None else now
    wait = SUDO_WAIT if kind == "sudo" else wait
    wait = LONGEST if not wait or wait <= 0 else min(float(wait), LONGEST)
    entry = {"id": str(request), "kind": kind, "session": str(session), "platform": str(platform or ""),
             "title": str(title or "")[:200], "text": str(text or "").strip()[:TEXT], "at": int(now),
             "until": int(now + wait), "pid": os.getpid()}
    with _locked(home):
        items = [item for item in _current(_load(home), now) if item.get("id") != entry["id"]]
        _save(home, items + [entry])
    return True


def ended(home: Path, request: str, now: float | None = None) -> bool:
    """That wait is over: answered, timed out, or its turn stopped. False when it wasn't listed."""
    if not request:
        return False
    now = time.time() if now is None else now
    with _locked(home):
        items = _load(home)
        found = any(item.get("id") == str(request) for item in items)
        kept = [item for item in _current(items, now) if item.get("id") != str(request)]
        if found or len(kept) != len(items):
            _save(home, kept)
    return found


def read(home: Path, now: float | None = None) -> list[dict]:
    """A profile's open asks, as the app gets them (without the process)."""
    now = time.time() if now is None else now
    out = []
    for item in _current(_load(home), now):
        if item.get("kind") not in KINDS.values() or not isinstance(item.get("session"), str):
            continue
        out.append({key: item.get(key) for key in ("id", "kind", "session", "platform", "title", "text", "at", "until")})
    return out


def listing(homes: list[tuple[str, Path]], now: float | None = None) -> list[dict]:
    """Every profile's open asks, each with its profile, oldest first."""
    found = [{**item, "profile": profile} for profile, home in homes for item in read(home, now)]
    return sorted(found, key=lambda item: (item.get("at") or 0, item.get("id") or ""))
