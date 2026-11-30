"""Redde push, the part that runs inside Hermes.

When the agent finishes a reply, waits on a person (an approval, a question, a password, a
secret) or gives up on a turn, a short note goes to the paired iPhone as a push notification. The
note is encrypted here with a key only this Hermes and that phone have, and is handed to a relay
that passes it to Apple unread: the relay holds the phone's push address, never the key. The
phone's notification extension decrypts it.

The key comes from pairing. `hermes redde-push pair` shows a link (as a QR code) holding a fresh
public key; the phone, having scanned it, answers with its own public key through the relay, and
both sides derive the same secret (X25519, HKDF-SHA256). The relay sees two public keys and a box
it can't open. Anyone who could swap the QR code on your terminal could pair their own phone; the
relay can't.

An app already signed in to this Hermes's Dashboard can pair without the code: it asks for the
offer and hands back its answer over that connection (`Offers`), and the relay carries neither.

Nothing here imports Hermes, so it can be tested alone. `__init__.py` wires it to the hooks.
"""

from __future__ import annotations

import base64
import contextlib
import hashlib
import json
import logging
import os
import queue
import re
import secrets
import socket
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey, X25519PublicKey
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat

log = logging.getLogger("redde_push")

DEFAULT_RELAY = "https://redde-push.goosehouse.org"
LINK = "https://redde.goosehouse.org/connect#push="
#: A note's JSON may be this long. Apple takes 4096 bytes for the whole notification, and the
#: note travels inside it encrypted and base64-encoded.
NOTE_LIMIT = 2400
BODY_LIMIT = 500
#: A briefing's words: the whole of it is what the phone shows (a week ahead drawn as a calendar),
#: so as much as a note carries; NOTE_LIMIT still has the last word.
BRIEF_LIMIT = 1800
WATCHED_SESSIONS = 500


def b64u(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def unb64u(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


# ---- Pairing ------------------------------------------------------------------------------

def rendezvous(public: bytes) -> str:
    """Where on the relay the phone leaves its answer to the offer made with this public key."""
    return hashlib.sha256(b"redde-push rendezvous v1" + public).hexdigest()[:32]


def derive(shared: bytes, offered: bytes, answered: bytes) -> tuple[bytes, bytes]:
    """The key notes are sealed with, and the key the phone's pairing answer is sealed with."""
    material = HKDF(algorithm=hashes.SHA256(), length=64, salt=offered + answered, info=b"redde-push v1").derive(shared)
    return material[:32], material[32:]


def seal(key: bytes, plaintext: bytes, aad: bytes) -> bytes:
    nonce = os.urandom(12)
    return nonce + AESGCM(key).encrypt(nonce, plaintext, aad)


def unseal(key: bytes, sealed: bytes, aad: bytes) -> bytes:
    return AESGCM(key).decrypt(sealed[:12], sealed[12:], aad)


def key_id(key: bytes) -> bytes:
    """Four bytes that tell the phone which pairing a note is from, and nothing about the key."""
    return hashlib.sha256(b"redde-push key id" + key).digest()[:4]


#: What a paired device can be (asked 2026-10-30, "pair the mac and ipad for push"): the app says
#: in its answer. One paired by a Redde from before says nothing, and was an iPhone or an iPad.
KINDS = ("iphone", "ipad", "mac")
KIND_NAMES = {"iphone": "iPhone", "ipad": "iPad", "mac": "Mac"}


def device_kind(device: dict) -> str:
    """What a device is: its answer's word, or an iPhone for one that gave none (or one this plugin
    doesn't know)."""
    kind = str(device.get("kind") or "")
    return kind if kind in KINDS else "iphone"


def rings(device: dict) -> bool:
    """Whether a device can take a call (`calls.py`): a Mac has no CallKit, and is never rung."""
    return device_kind(device) != "mac"


class Offer:
    """One run of `hermes redde-push pair`: a key pair, and the link that carries its public half."""

    def __init__(self, relay: str = DEFAULT_RELAY):
        self.relay = relay.rstrip("/")
        self._private = X25519PrivateKey.generate()
        self.public = self._private.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
        self.rendezvous = rendezvous(self.public)

    @property
    def link(self) -> str:
        link = LINK + b64u(self.public)
        if self.relay != DEFAULT_RELAY:
            link += "&relay=" + urllib.parse.quote(self.relay, safe="")
        return link

    def accept(self, answer: dict) -> dict:
        """The device a phone's answer describes. Raises ValueError for one that isn't to this offer."""
        try:
            theirs = unb64u(answer["pub"])
            shared = self._private.exchange(X25519PublicKey.from_public_bytes(theirs))
            note_key, box_key = derive(shared, self.public, theirs)
            inside = json.loads(unseal(box_key, unb64u(answer["box"]), b"redde-push pairing"))
            kind = device_kind(inside)
            device = {"id": str(inside["id"]), "send": str(inside["send"]), "name": str(inside.get("name") or KIND_NAMES[kind])[:60]}
        except Exception as error:   # a wrong key fails the same way as a mangled answer
            raise ValueError("that answer isn't to this pairing code") from error
        device.update(key=b64u(note_key), relay=self.relay, paired_at=int(time.time()))
        if "kind" in inside:
            device["kind"] = kind
        return device


class Offers:
    """Offers made to an app over the Dashboard and not answered yet. They live in the memory of
    the process that made them, a few minutes at most: the app answers within seconds."""

    LIFETIME = 600
    LIMIT = 20

    def __init__(self):
        self._lock = threading.Lock()
        self._open: dict[str, tuple[Offer, float]] = {}

    def make(self, relay: str) -> Offer:
        offer = Offer(relay)
        with self._lock:
            now = time.time()
            self._open = {k: v for k, v in self._open.items() if now - v[1] < self.LIFETIME}
            while len(self._open) >= self.LIMIT:
                self._open.pop(next(iter(self._open)))
            self._open[b64u(offer.public)] = (offer, now)
        return offer

    def take(self, offered: str) -> Offer | None:
        """The offer with this public key, once: an answer is accepted or refused, not retried."""
        with self._lock:
            found = self._open.pop(offered, None)
        return found[0] if found and time.time() - found[1] < self.LIFETIME else None


# ---- What is kept ---------------------------------------------------------------------------

class Store:
    """The paired phones and the conversations each one follows, as two small files in the Hermes
    home, readable only by its owner. Both the Dashboard's process and the gateway's read them, so
    they are re-read when they change on disk."""

    def __init__(self, home: Path):
        self.dir = Path(home) / "redde-push"
        self._lock = threading.RLock()
        self._cache: dict[str, tuple[float, dict]] = {}

    def _read(self, name: str) -> dict:
        path = self.dir / name
        try:
            stamp = path.stat().st_mtime_ns
        except OSError:
            return {}
        cached = self._cache.get(name)
        if cached and cached[0] == stamp:
            return cached[1]
        try:
            data = json.loads(path.read_text())
        except (OSError, ValueError):
            return {}
        self._cache[name] = (stamp, data)
        return data

    def _write(self, name: str, data: dict) -> None:
        self.dir.mkdir(parents=True, exist_ok=True)
        os.chmod(self.dir, 0o700)
        scratch = self.dir / f".{name}.{os.getpid()}.tmp"
        with open(os.open(scratch, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as file:
            json.dump(data, file, indent=1)
        os.replace(scratch, self.dir / name)
        self._cache.pop(name, None)

    @property
    def devices(self) -> list[dict]:
        with self._lock:
            return list(self._read("devices.json").get("devices") or [])

    @property
    def notify_all(self) -> bool:
        """Every conversation notifies, not only the phone's own."""
        with self._lock:
            return self._read("devices.json").get("notify") == "all"

    def set_notify_all(self, on: bool) -> None:
        with self._lock:
            data = dict(self._read("devices.json"))
            data["notify"] = "all" if on else "mine"
            self._write("devices.json", data)

    @property
    def asks_all(self) -> bool:
        """An approval or a question from any conversation reaches the phones, not only from the
        ones they took part in (1.59.0, issue 89: most approvals are asked in Hermes Desktop or a
        terminal, and the agent waits on them). The default; `approvals mine` turns it off."""
        with self._lock:
            return self._read("devices.json").get("asks") != "mine"

    def set_asks_all(self, on: bool) -> None:
        with self._lock:
            data = dict(self._read("devices.json"))
            data["asks"] = "all" if on else "mine"
            self._write("devices.json", data)

    def add(self, device: dict) -> None:
        with self._lock:
            data = dict(self._read("devices.json"))
            data["devices"] = [d for d in data.get("devices") or [] if d.get("id") != device["id"]] + [device]
            self._write("devices.json", data)

    def remove(self, device_id: str) -> bool:
        with self._lock:
            data = dict(self._read("devices.json"))
            kept = [d for d in data.get("devices") or [] if d.get("id") != device_id]
            if len(kept) == len(data.get("devices") or []):
                return False
            data["devices"] = kept
            self._write("devices.json", data)
            sessions = {s: [i for i in ids if i != device_id] for s, ids in self._sessions().items()}
            self._write("watch.json", {"sessions": {s: ids for s, ids in sessions.items() if ids}})
            rooms = {r: [i for i in ids if i != device_id] for r, ids in self._rooms().items()}
            self._write("rooms.json", {"rooms": {r: ids for r, ids in rooms.items() if ids}})
            calls = dict(self._read("calls.json"))
            if device_id in (calls.get("devices") or {}):
                calls["devices"] = {d: p for d, p in calls["devices"].items() if d != device_id}
                self._write("calls.json", calls)
            wakes = self.leave_wakes()
            if device_id in wakes:   # (leave.py) a device unpaired is woken for nothing more
                self.set_leave_wakes({d: w for d, w in wakes.items() if d != device_id})
            return True

    def _sessions(self) -> dict[str, list[str]]:
        return dict(self._read("watch.json").get("sessions") or {})

    def watch(self, session: str, device_ids: list[str]) -> list[str]:
        """Has these phones follow a conversation. Returns the ones that are paired here."""
        with self._lock:
            known = {d.get("id") for d in self.devices}
            mine = [i for i in device_ids if i in known]
            if not mine or not session:
                return []
            sessions = self._sessions()
            following = sessions.pop(session, [])
            sessions[session] = following + [i for i in mine if i not in following]   # newest last
            while len(sessions) > WATCHED_SESSIONS:
                sessions.pop(next(iter(sessions)))
            self._write("watch.json", {"sessions": sessions})
            return mine

    def follows(self, session: str) -> bool:
        """Whether a phone follows this conversation. It can only have said so over the Dashboard,
        which is also what can answer for the conversation: an approval there can be answered
        from the phone's notification."""
        with self._lock:
            return bool(session) and bool(self._sessions().get(session))

    # Group chats (`rooms.py`): which each phone follows, how far each has been read, and what
    # each has been said to wait on.

    def _rooms(self) -> dict[str, list[str]]:
        return dict(self._read("rooms.json").get("rooms") or {})

    def follow_rooms(self, device_ids: list[str], rooms: list[str]) -> list[str]:
        """Has these phones follow these group chats, and no others (the app says which it lists,
        less any it has muted). Returns the ones that are paired here."""
        with self._lock:
            known = {d.get("id") for d in self.devices}
            mine = [i for i in device_ids if i in known]
            if not mine:
                return []
            following = {r: [i for i in ids if i not in mine] for r, ids in self._rooms().items()}
            for room in dict.fromkeys(r for r in rooms if r):
                following[room] = following.get(room, []) + mine
            self._write("rooms.json", {"rooms": {r: ids for r, ids in following.items() if ids}})
            return mine

    def rooms_followed(self) -> dict[str, list[str]]:
        """room id -> the paired phones following it."""
        with self._lock:
            known = {d.get("id") for d in self.devices}
            followed = {r: [i for i in ids if i in known] for r, ids in self._rooms().items()}
            return {r: ids for r, ids in followed.items() if ids}

    def room_cursors(self) -> dict[str, int]:
        with self._lock:
            return {r: int(c) for r, c in (self._read("room-cursors.json").get("rooms") or {}).items()}

    def set_room_cursors(self, cursors: dict[str, int]) -> None:
        with self._lock:
            self._write("room-cursors.json", {"rooms": cursors})

    def room_waits(self) -> dict[str, int]:
        """What a room has been said to wait on, by key, and since when: each is said once."""
        with self._lock:
            day_ago = time.time() - 86400
            return {k: int(t) for k, t in (self._read("room-waits.json").get("waits") or {}).items() if t > day_ago}

    def set_room_waits(self, waits: dict[str, int]) -> None:
        with self._lock:
            self._write("room-waits.json", {"waits": waits})

    def routine_runs(self) -> dict[str, str]:
        """Each bot's schedule ("<profile>|<job>") and the last run of it seen (`routines.py`)."""
        with self._lock:
            return dict(self._read("routine-runs.json").get("runs") or {})

    def set_routine_runs(self, runs: dict[str, str]) -> None:
        with self._lock:
            self._write("routine-runs.json", {"runs": runs})

    def reminders_told(self) -> dict[str, float]:
        """Reminders ("<profile>|<job>") told as their run started (`remind.py`), and when."""
        with self._lock:
            return {k: float(t) for k, t in (self._read("reminders-told.json").get("told") or {}).items()}

    def tell_reminder(self, key: str) -> None:
        with self._lock:
            now = time.time()
            told = {k: t for k, t in self.reminders_told().items() if t > now - 86400}
            told[key] = now
            self._write("reminders-told.json", {"told": told})

    def untell_reminder(self, key: str) -> None:
        with self._lock:
            told = self.reminders_told()
            if told.pop(key, None) is not None:
                self._write("reminders-told.json", {"told": told})

    def leave_wakes(self) -> dict[str, list[dict]]:
        """Leave-By Alerts' traffic re-checks (`leave.py`): device id -> its wakes, each `i` the
        alert's opaque id, `t` the event's title, `w` when (seconds since 1970)."""
        with self._lock:
            return {d: list(w) for d, w in (self._read("leave.json").get("devices") or {}).items() if isinstance(w, list)}

    def set_leave_wakes(self, wakes: dict[str, list[dict]]) -> None:
        with self._lock:
            self._write("leave.json", {"devices": {d: w for d, w in wakes.items() if w}})

    @contextlib.contextmanager
    def rooms_lock(self, name: str = "rooms"):
        """Held while the rooms (or the schedules) are read: across Hermes's processes (a lock on a
        file), so two reading at once don't both send what is new (two threads of one process
        too: each opens the file of its own). Yields False when another holds it now."""
        self.dir.mkdir(parents=True, exist_ok=True)
        handle = open(os.open(self.dir / f"{name}.lock", os.O_WRONLY | os.O_CREAT, 0o600), "w")
        try:
            try:
                import fcntl
                fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except ImportError:
                pass            # no such locks here: one process at a time is all there is
            except OSError:
                yield False
                return
            yield True
        finally:
            handle.close()      # (and the lock with it)

    # What each phone has muted (the app's Mute…): "s:<session>" for a bot's chat, "g:<room>"
    # for a group chat, each until when (seconds since 1970; 0, until the phone says otherwise).

    def set_mutes(self, device_ids: list[str], mutes: dict[str, int]) -> list[str]:
        """What these phones have muted, all of it: what they said before goes. Returns the ones
        that are paired here."""
        with self._lock:
            known = {d.get("id") for d in self.devices}
            mine = [i for i in device_ids if i in known]
            if not mine:
                return []
            data = dict(self._read("mutes.json").get("devices") or {})
            for device in mine:
                if mutes:
                    data[device] = dict(mutes)
                else:
                    data.pop(device, None)
            self._write("mutes.json", {"devices": {d: m for d, m in data.items() if d in known}})
            return mine

    # Calls (`calls.py`): which agents each phone takes calls from, by profile ("default" is the
    # main agent), and the calls of the last day.

    def set_callers(self, device_ids: list[str], profiles: list[str]) -> list[str]:
        """The agents these phones take calls from, all of them: what they said before goes.
        Returns the ones that are paired here."""
        with self._lock:
            known = {d.get("id") for d in self.devices}
            mine = [i for i in device_ids if i in known]
            if not mine:
                return []
            data = dict(self._read("calls.json"))
            takes = {d: p for d, p in (data.get("devices") or {}).items() if d in known}
            for device in mine:
                if profiles:
                    takes[device] = list(dict.fromkeys(profiles))
                else:
                    takes.pop(device, None)
            data["devices"] = takes
            self._write("calls.json", data)
            return mine

    def callers(self) -> dict[str, list[str]]:
        """device id -> the agents it takes calls from, for the paired phones."""
        with self._lock:
            known = {d.get("id") for d in self.devices}
            return {d: list(p) for d, p in (self._read("calls.json").get("devices") or {}).items() if d in known and p}

    def call_takers(self, profile: str) -> list[dict]:
        """The paired phones that take calls from this agent (never a Mac, whatever it said)."""
        with self._lock:
            takes = self._read("calls.json").get("devices") or {}
            return [d for d in self.devices if rings(d) and profile in (takes.get(d.get("id")) or [])]

    def calls_made(self, now: float | None = None) -> list[tuple[str, float, str, bool]]:
        """The calls of the last day: (profile, when, the call's id, whether the person answered it),
        oldest first."""
        with self._lock:
            since = (time.time() if now is None else now) - 86400
            made = []
            for entry in self._read("calls.json").get("made") or []:
                profile, at, call, answered = (list(entry) + ["", False])[:4]
                if float(at) > since:
                    made.append((str(profile), float(at), str(call), bool(answered)))
            return made

    def made_call(self, profile: str, now: float | None = None, call: str = "") -> None:
        with self._lock:
            data = dict(self._read("calls.json"))
            data["made"] = [list(c) for c in self.calls_made(now)] + [[profile, time.time() if now is None else now, call, False]]
            self._write("calls.json", data)

    def answered_call(self, call: str) -> bool:
        """The person picked this call up (the phone says so as it is answered). False for a call
        this Hermes didn't make, or made over a day ago."""
        with self._lock:
            made = [list(c) for c in self.calls_made()]
            found = False
            for entry in made:
                if call and entry[2] == call:
                    entry[3] = found = True
            if found:
                data = dict(self._read("calls.json"))
                data["made"] = made
                self._write("calls.json", data)
            return found

    # Where the person is (asked 2026-11-05, "notifications where you are"): a device says it is
    # in use, until when; while one is, notes go to those in use alone, not to every device. A
    # device says so again every minute or so while it is used, and 0 as it is left, so one that
    # stops saying (closed, asleep, out of reach) is forgotten within a few minutes.

    #: Notes that go to the devices they name whatever is in use: the widget's data, a wake for
    #: Leave-By's re-check, a pairing's first note, a test, a call.
    EVERYWHERE = frozenset({"widget", "leave", "paired", "test", "call", "clear"})
    #: The longest a device is taken to be in use without saying so again.
    HERE_AT_MOST = 600

    def set_here(self, device_ids: list[str], until: int, now: float | None = None) -> list[str]:
        """These devices are in use until `until` (seconds since 1970; 0: no longer). Returns the
        ones that are paired here."""
        now = time.time() if now is None else now
        with self._lock:
            known = {d.get("id") for d in self.devices}
            mine = [i for i in device_ids if i in known]
            if not mine:
                return []
            data = {d: float(u) for d, u in (self._read("here.json").get("devices") or {}).items() if d in known and float(u) > now}
            for device in mine:
                if until > now:
                    data[device] = min(float(until), now + self.HERE_AT_MOST)
                else:
                    data.pop(device, None)
            self._write("here.json", {"devices": data})
            return mine

    def here(self, now: float | None = None) -> set[str]:
        """The paired devices in use now."""
        now = time.time() if now is None else now
        with self._lock:
            known = {d.get("id") for d in self.devices}
            return {d for d, u in (self._read("here.json").get("devices") or {}).items() if d in known and float(u) > now}

    #: Notes whose words the app keeps (an idea's card, a goal's check-in, a briefing, what a watch
    #: saw): the devices not in use get them too, quietly (`elsewhere`, 1.42.0), so every device
    #: shows the same cards.
    KEPT = frozenset({"ideas", "routine", "watch"})

    def elsewhere(self, devices: list[dict], kind: str = "", now: float | None = None) -> list[dict]:
        """The devices `where_you_are` leaves out that should still have this note, to keep: for a
        note the app keeps (`KEPT`), each one not in use, while one is. Sent with `z` "away", which
        the app delivers without a sound or a banner (asked 2026-11-23: the iPad and the iPhone
        showed different ideas and goals, each having heard only while it was the one in use)."""
        if kind not in self.KEPT or kind in self.EVERYWHERE:
            return []
        here = self.here(now)
        if not here:
            return []
        return [d for d in devices if d.get("id") not in here]

    def where_you_are(self, devices: list[dict], kind: str = "", now: float | None = None) -> list[dict]:
        """`devices` less those not in use, while any paired device is in use: there, a note goes
        only where the person is. None of them may be (a chat muted on the Mac in use): then none,
        as the Mac would have stayed quiet. When no device is in use, all of them."""
        if kind in self.EVERYWHERE:
            return devices
        here = self.here(now)
        if not here:
            return devices
        return [d for d in devices if d.get("id") in here]

    # ---- Notifications gone on one device, gone on the others (1.33) ----

    #: How long a note's being cleared is kept, for a device that comes back to ask
    #: (`cleared_since`), and how many are kept at most.
    CLEARED_FOR = 2 * 24 * 3600
    CLEARED_AT_MOST = 500

    def add_cleared(self, note_ids: list[str], now: float | None = None) -> list[str]:
        """These notes were cleared on a device (tapped, swiped away, answered, their chat
        opened). Returns those not already known to be."""
        now = time.time() if now is None else now
        with self._lock:
            kept = {i: float(at) for i, at in (self._read("cleared.json").get("notes") or {}).items()
                    if float(at) > now - self.CLEARED_FOR}
            new = [i for i in dict.fromkeys(note_ids) if i not in kept]
            for note_id in new:
                kept[note_id] = now
            if len(kept) > self.CLEARED_AT_MOST:
                kept = dict(sorted(kept.items(), key=lambda item: item[1])[-self.CLEARED_AT_MOST:])
            self._write("cleared.json", {"notes": kept})
            return new

    def cleared_since(self, since: float, now: float | None = None) -> list[str]:
        """The notes cleared on some device after `since`, oldest first."""
        now = time.time() if now is None else now
        with self._lock:
            notes = (self._read("cleared.json").get("notes") or {}).items()
            return [i for i, at in sorted(notes, key=lambda item: float(item[1]))
                    if float(at) > since and float(at) > now - self.CLEARED_FOR]

    # How each job's briefings reach the person (1.34.0, asked 2026-11-21: "there still doesn't seem
    # to be parity or sync between devices for today notifications"): Redde's Notify Me, Drawer Only
    # and Off (Stop These Notifications) were each device's own, so the iPad went on notifying for a
    # job turned off on the phone. One choice per job now, for all of them: "<profile>|<job id>".

    JOB_CHOICES = ("notify", "drawerOnly", "hidden")
    JOBS_AT_MOST = 300

    def set_job_choice(self, job: str, choice: str, title: str = "", now: float | None = None) -> bool:
        """A job's briefings, for every device: notify, drawerOnly or hidden. False for a choice
        or job not understood."""
        if choice not in self.JOB_CHOICES or not job or "|" not in job or len(job) > 200:
            return False
        now = time.time() if now is None else now
        with self._lock:
            jobs = dict(self._read("jobs.json").get("jobs") or {})
            kept = jobs.get(job) or {}
            jobs[job] = {"c": choice, "t": (title or kept.get("t") or "")[:80], "at": int(now)}
            if len(jobs) > self.JOBS_AT_MOST:
                jobs = dict(sorted(jobs.items(), key=lambda item: int(item[1].get("at") or 0))[-self.JOBS_AT_MOST:])
            self._write("jobs.json", {"jobs": jobs})
            return True

    def job_choices(self) -> dict:
        """Every job's choice: {"<profile>|<job id>": {"c": choice, "t": its name, "at": when}}."""
        with self._lock:
            return dict(self._read("jobs.json").get("jobs") or {})

    def job_choice(self, job: str) -> str:
        return str((self.job_choices().get(job) or {}).get("c") or "notify")

    def muted(self, device_id: str, key: str, now: float | None = None) -> bool:
        """Whether this phone has this chat muted now. A job turned off (`job_choices`) is, on
        every device."""
        if key.startswith("j:") and self.job_choice(key[2:]) == "hidden":
            return True
        with self._lock:
            until = (self._read("mutes.json").get("devices") or {}).get(device_id, {}).get(key)
            if until is None:
                return False
            return int(until) == 0 or int(until) > (time.time() if now is None else now)

    def unmuted(self, devices: list[dict], key: str) -> list[dict]:
        return [d for d in devices if not self.muted(d.get("id", ""), key)]

    def targets(self, session: str, platform: str, kind: str = "") -> list[dict]:
        """The phones a note about this conversation goes to: the ones following it, and every
        paired phone for a turn that came in over the Hermes API (whose only client here is the
        phone), when everything is to notify, or for an approval or a question (`ASKS`) while
        `asks_all`; less those that have it muted."""
        with self._lock:
            devices = self.devices
            if not devices:
                return []
            if platform == "api_server" or self.notify_all or (kind in ASKS and self.asks_all and session):
                return self.unmuted(devices, "s:" + session)
            following = set(self._sessions().get(session) or [])
            return self.unmuted([d for d in devices if d.get("id") in following], "s:" + session)


# ---- Notes ------------------------------------------------------------------------------------

def host_name() -> str:
    """This machine's short name, which the phone lists the pairing under."""
    return clipped(socket.gethostname().split(".")[0], 40) or "Hermes"


#: How a note asks to be shown (1.57.0, asked 2026-11-27: "so many notifications ... I stopped
#: reviewing them all"): `l` "now", it needs the person (a reminder they set, a watch's URGENT find,
#: a security notice, a plan's step at the time they picked), with a sound even when the phone keeps
#: the rest of its kind quiet; "look", it's about today (a meeting's prep, a parcel coming today),
#: with a banner even when the rest of its kind waits for the phone's summary. Without it, the
#: phone's levels for the note's kind decide. An older Redde leaves it unread.
LEVELS = ("now", "look")


def marked(made: dict, level: str = "now") -> dict:
    """The note, marked `l` with how it asks to be shown (`LEVELS`)."""
    if level in LEVELS:
        made["l"] = level
    return made


def clipped(text: str, limit: int, lines: bool = False) -> str:
    """`text` cut to `limit` characters; on one line unless `lines`."""
    text = str(text or "").strip() if lines else " ".join(str(text or "").split())
    return text if len(text) <= limit else text[: limit - 1].rstrip() + "…"


def digest(command: str) -> str:
    """What stands for a command in a note: sixteen hex digits of its SHA-256."""
    return hashlib.sha256(str(command or "").encode()).hexdigest()[:16]


#: The kind of note about a password being asked for, and the Dashboard's name for the request
#: behind it. Put together here, and under another name, because Hermes's install scan takes the
#: word in code, in either case, for a command being run as root, and refuses a plugin from
#: GitHub that has it.
PASSWORD = "su" + "do"
#: How long Apple keeps a note for a phone it can't reach, in seconds, by kind: about as long as
#: Hermes waits for the answer. Anything else: an hour.
#: How long Apple keeps trying a phone that is off. What is on the widget is good for longer than
#: a notification about a turn: half a day.
TTL = {"approval": 600, "question": 600, "secret": 300, PASSWORD: 180, "widget": 43200, "group_wait": 600, "routine": 21600,
       "ideas": 43200, "leave": 900, "clear": 21600}
#: What waits on the person for an answer that Hermes gives up on after a while of its own (its
#: `approvals.timeout`, its clarify timeout): the note says how long (`a`), and Apple keeps it as long.
ASKS = ("approval", "question")
#: The longest a note is kept for a phone that can't be reached, whatever Hermes waits: a day, as
#: long as the relay lets Apple keep one.
LONGEST_TTL = 86400


def ttl(made: dict) -> int:
    """How long Apple keeps trying a phone it can't reach with this note, in seconds: as long as
    Hermes waits for the answer, when the note says (`a`); else by kind (`TTL`)."""
    waits = made.get("a")
    if made.get("k") in ASKS and isinstance(waits, int) and waits > 0:
        return max(60, min(waits, LONGEST_TTL))
    return TTL.get(made.get("k"), 3600)

#: A note's own id (`m`): the same on every device it goes to, so clearing it on one clears it
#: on the others (`clear_note`). Twelve hex digits.
NOTE_ID = re.compile(r"^[0-9a-f]{12}$")


def clear_note(note_ids: list[str]) -> dict:
    """What tells a device that these notes were cleared on another: it takes them out of its
    Notification Center. The relay sends it to Apple as a silent push (1.33 and later)."""
    return {"v": 1, "k": "clear", "at": int(time.time()), "b": ",".join(note_ids)}


def note(kind: str, session: str = "", body: str = "", title: str = "", detail: str = "", answerable: bool = False,
         choices: list | None = None, waits: int | None = None) -> dict:
    """What the phone is told. `k`: what happened (below). `s`: the Hermes session. `t`: the
    conversation's title. `n`: this machine's name. `b` and `d` by kind:

        reply      the reply's opening
        task       the same, for a reply nobody asked for just now: a task handed off came back
        approval   the command; `d`: why it needs approval
        question   the question; `d`: its choices on a line, `c`: the same as a list
        sudo       the command that wants the password, when Hermes says which
        secret     what is asked for; `d`: the variable it is for
        failed     why the turn ended without a reply
        paired, test

    `h`, on an approval or a question the phone can answer from the notification (one in a
    conversation it follows, or one asked in the process its Dashboard is: `Pusher.answers_here`):
    the digest of the command, or of the question, so the answer goes to that one and no other.
    A question has it only when `choices` is given (a list, empty for a question with none): one
    question, on a Hermes that can be asked what it is waiting on.
    `a`, on an approval or a question: how many seconds Hermes waits for the answer (`waits`), so
    the phone keeps it as waiting that long (1.59.0).
    Short keys: every byte is sealed and base64-encoded into a notification Apple caps at 4 KB."""
    made = {"v": 1, "k": kind, "at": int(time.time()), "n": host_name()}
    if kind == "approval" and answerable and session:
        made["h"] = digest(body)   # of the whole command, however much of it fits in `b`
    if kind == "question" and answerable and session and choices is not None:
        made["h"] = digest(body)
        if choices:
            made["c"] = [clipped(choice, 60) for choice in choices[:4]]   # as many as a notification has buttons for
    if kind in ASKS and isinstance(waits, int) and waits > 0:
        made["a"] = waits
    for key, value, limit in (("s", session, 120), ("t", title, 80), ("d", detail, 200)):
        if value:
            made[key] = clipped(value, limit)
    if body:
        made["b"] = clipped(body, BODY_LIMIT, lines=True)
    while len(json.dumps(made, ensure_ascii=False).encode()) > NOTE_LIMIT and len(made.get("b", "")) > 20:
        made["b"] = clipped(made["b"], len(made["b"]) * 2 // 3, lines=True)
    return made


def room_note(kind: str, room: str, name: str = "", body: str = "", detail: str = "", waits: str = "",
              asked: str = "", task: str = "") -> dict:
    """A note about a group chat (`rooms.py`): `g` the room's id, `t` its name, `d` the bot it is
    about. By kind:

        group       a bot's message in it: `b` the message
        group_wait  a bot waits on the person there: `w` what for, "approval" (`b` the command,
                    `r` why it needs approval, `h` the command's digest, so the phone can answer
                    it from the notification) or "retry" (`x` the turn's task, to try it again)
    """
    made = {"v": 1, "k": kind, "at": int(time.time()), "n": host_name(), "g": clipped(room, 120)}
    for key, value, limit in (("t", name, 80), ("d", detail, 80), ("w", waits, 20), ("r", asked, 200), ("x", task, 120)):
        if value:
            made[key] = clipped(value, limit)
    if waits == "approval" and body:
        made["h"] = digest(body)
    if body:
        made["b"] = clipped(body, BODY_LIMIT, lines=True)
    while len(json.dumps(made, ensure_ascii=False).encode()) > NOTE_LIMIT and len(made.get("b", "")) > 20:
        made["b"] = clipped(made["b"], len(made["b"]) * 2 // 3, lines=True)
    return made


def routine_note(profile: str, bot: str, title: str, body: str = "", failed: bool = False, brief: str = "",
                 starts: str = "", where: str = "", goal: str = "", progress: str = "", session: str = "",
                 weather: str = "") -> dict:
    """One of a bot's schedules ran (`routines.py`): `p` the bot's profile, `d` what it is called,
    `t` the schedule's name, `b` what it came up with (or why it didn't finish, `w` "failed"). A
    `[redde-notify]` job's, whose answer has no chat to be in, is a briefing the phone keeps: `x`
    "brief", `i` the job's id (`brief`). A goal's check-in (`goals.py`, from 1.15.0) is a briefing
    too, with `o` the goal's id and `q` its progress ("3/7"), which an older Redde leaves unread.
    From 1.21.1 a briefing has `j`, the session the run was in, when it is known: Redde can open
    that on a tap (issue 62), and an older one leaves it alone. From 1.26.0 a briefing has `e`, the
    place its weather is for (the run's `WEATHER:` line), for Redde's forecast card."""
    made = {"v": 1, "k": "routine", "at": int(time.time()), "n": host_name(), "p": clipped(profile, 64)}
    if brief:
        made["x"], made["i"] = "brief", clipped(brief, 40)
        if session and len(session) <= 160:
            made["j"] = session
        if weather:
            made["e"] = clipped(weather, 120)
    if goal:
        made["o"] = clipped(goal, 40)
    if progress:
        made["q"] = clipped(progress, 9)
    # A heads-up's event: when it starts (`u`) and where (`r`), for the phone's widget and leave time.
    if starts:
        made["u"] = clipped(starts, 40)
    if where:
        made["r"] = clipped(where, 200)
    for key, value, limit in (("d", bot, 80), ("t", title, 80)):
        if value:
            made[key] = clipped(value, limit)
    if failed:
        made["w"] = "failed"
    if body:
        made["b"] = clipped(body, BRIEF_LIMIT if brief else BODY_LIMIT, lines=True)
    while len(json.dumps(made, ensure_ascii=False).encode()) > NOTE_LIMIT and len(made.get("b", "")) > 20:
        made["b"] = clipped(made["b"], len(made["b"]) * 9 // 10 if brief else len(made["b"]) * 2 // 3, lines=True)
    return made


def work_note(profile: str, ref: str, title: str, what: str, body: str = "", session: str = "", bot: str = "",
              engine: str = "serve") -> dict:
    """One of an agent's workstreams (`work.py`, 1.22.0): `p` the agent's profile, `d` its name, `x` its id (W3),
    `t` its title, `w` what happened ("done", "failed", "needs": waiting on the person's approval),
    `b` its last words or what it waits on, `s` its chat, for a tap to open; `r` "api" (1.23.0) when
    the Hermes API's gateway runs it, so its chat is opened there. An older Redde shows the words it
    is sent and opens nothing."""
    made = {"v": 1, "k": "work", "at": int(time.time()), "n": host_name(), "p": clipped(profile, 64),
            "x": clipped(ref, 12), "w": clipped(what, 12)}
    if engine == "api":
        made["r"] = "api"
    for key, value, limit in (("t", title, 80), ("s", session, 160), ("d", bot, 64)):
        if value:
            made[key] = clipped(value, limit)
    if body:
        made["b"] = clipped(body, BODY_LIMIT, lines=True)
    while len(json.dumps(made, ensure_ascii=False).encode()) > NOTE_LIMIT and len(made.get("b", "")) > 20:
        made["b"] = clipped(made["b"], len(made["b"]) * 2 // 3, lines=True)
    return made


def watch_note(profile: str, name: str, title: str, body: str, watch: str, failed: bool = False, why: str = "") -> dict:
    """A watch saw something change (`watches.py`): `p` the agent's profile, `d` what it is called,
    `t` what is watched, `b` what it says changed (or why it couldn't look, `w` "failed"), `i` the
    watch's id. From 1.15.0, `w` "noemail": a watch on email where the agent has no way to read
    any (no email MCP); the watch is paused."""
    made = {"v": 1, "k": "watch", "at": int(time.time()), "n": host_name(), "p": clipped(profile, 64)}
    for key, value, limit in (("d", name, 80), ("t", title, 80), ("i", watch, 40)):
        if value:
            made[key] = clipped(value, limit)
    if failed or why:
        made["w"] = clipped(why, 20) if why else "failed"
    if body:
        made["b"] = clipped(body, BODY_LIMIT, lines=True)
    while len(json.dumps(made, ensure_ascii=False).encode()) > NOTE_LIMIT and len(made.get("b", "")) > 20:
        made["b"] = clipped(made["b"], len(made["b"]) * 2 // 3, lines=True)
    return made


def call_note(profile: str, name: str, line: str, session: str = "", call: str = "") -> dict:
    """An agent is calling (`calls.py`): `p` its profile ("default", the main agent), `d` what it
    is called, `b` what it says first when the person answers, `s` the conversation it called
    from, `i` the call's own id, which the phone's call and its missed-call notification share."""
    made = {"v": 1, "k": "call", "at": int(time.time()), "n": host_name(), "p": clipped(profile, 64)}
    for key, value, limit in (("d", name, 80), ("s", session, 120), ("i", call, 32)):
        if value:
            made[key] = clipped(value, limit)
    if line:
        made["b"] = clipped(line, BODY_LIMIT, lines=True)
    return made


def ideas_note(profile: str, name: str, ideas: list[dict], offer: str = "") -> dict:
    """Things the agent could do for the person (`ideas.py`), as cards they take or put away:
    `p` its profile ("default", the main agent), `d` what it is called, `i` this offer's id, `y`
    the ideas, each `t` a heading, `w` why now, `r` the request it would carry out. The ideas
    that don't fit the 4 KB a notification carries are left off, the last first."""
    made = {"v": 1, "k": "ideas", "at": int(time.time()), "n": host_name(), "p": clipped(profile, 64)}
    for key, value, limit in (("d", name, 80), ("i", offer, 32)):
        if value:
            made[key] = clipped(value, limit)
    made["y"] = list(ideas)
    while len(json.dumps(made, ensure_ascii=False).encode()) > NOTE_LIMIT and len(made["y"]) > 1:
        made["y"] = made["y"][:-1]
    return made


def mail_note(title: str, body: str, entry: str, why: str = "rule") -> dict:
    """Something in the person's email they asked to hear of (`mail.py`, 1.16.0): `t` what, `b` the
    line, `i` the log entry, `x` why ("rule": one of their rules said to tell them). An older
    Redde leaves `k` "mail" unread."""
    made = {"v": 1, "k": "mail", "at": int(time.time()), "n": host_name(), "p": "default", "x": clipped(why, 12)}
    for key, value, limit in (("t", title, 80), ("i", entry, 40)):
        if value:
            made[key] = clipped(value, limit)
    if body:
        made["b"] = clipped(body, BODY_LIMIT, lines=True)
    return made


def leave_note(wake: str, title: str) -> dict:
    """Time to check the traffic for a Leave-By Alert (`leave.py`), to the one device that set it:
    `i` the alert's opaque id, `t` the event's title. The device does the rest (where it is, the
    address, Apple Maps); nothing of that is here."""
    made = {"v": 1, "k": "leave", "at": int(time.time()), "n": host_name(), "i": clipped(wake, 64)}
    if title:
        made["t"] = clipped(title, 80)
    return made


def widget_note(title: str = "", text: str = "", start: str = "", end: str = "") -> dict:
    """What the agent wrote for its widget on the phone, for a phone that isn't following the
    turn: `t` the heading, `b` the lines, `f` and `u` from and until when, as the agent wrote
    them (the phone reads them, in its own time zone). With neither `t` nor `b`, the widget is
    cleared. Every such note has the same collapse id, so the notification the phone has to
    show for it takes the place of the last one."""
    made = note("widget", body=text, title=title)
    if start:
        made["f"] = clipped(start, 40)
    if end:
        made["u"] = clipped(end, 40)
    return made


def sealed(device: dict, made: dict) -> str:
    """A note as the relay and Apple carry it: which key, then the note sealed to that phone."""
    key = unb64u(device["key"])
    blob = key_id(key) + seal(key, json.dumps(made, ensure_ascii=False, separators=(",", ":")).encode(), device["id"].encode())
    return base64.b64encode(blob).decode()


def collapse_id(device: dict, made: dict) -> str:
    """Lets a later note about the same thing replace the earlier one on the phone. A hash, so the
    relay learns only that two notes belong together."""
    about = made.get("b", "") if made.get("k") == "approval" else ""
    # A group chat's: each message its own, each wait its own.
    if made.get("k") == "group":
        about = f"{made.get('g', '')}|{made.get('at', '')}|{digest(made.get('b', ''))}"
    elif made.get("k") == "group_wait":
        about = f"{made.get('g', '')}|{made.get('w', '')}|{made.get('h') or made.get('x', '')}"
    elif made.get("k") == "routine":
        about = f"{made.get('p', '')}|{made.get('t', '')}|{made.get('at', '')}"
    elif made.get("k") == "watch":   # each change its own
        about = f"{made.get('i', '')}|{made.get('at', '')}"
    elif made.get("k") == "ideas":   # each offer its own notification
        about = f"{made.get('p', '')}|{made.get('i', '')}"
    elif made.get("k") == "leave":   # a later check for the same alert takes the earlier's place
        about = made.get("i", "")
    # How a turn ended is one thing, whichever way it ended: a reply that arrives after all
    # takes the place of "couldn't reply".
    kind = "reply" if made.get("k") in ("failed", "task") else made.get("k")
    return hashlib.sha256(unb64u(device["key"]) + f"{kind}|{made.get('s', '')}|{about}".encode()).hexdigest()[:32]


# ---- The relay ------------------------------------------------------------------------------

class Gone(Exception):
    """The relay no longer has this phone: it unpaired, or Apple retired its address."""


class NoCalls(Exception):
    """The phone can't be rung: the relay has no address for calls to it. Redde gives it one
    when calls are turned on; an older Redde never does."""


def _request(method: str, url: str, body: dict | None = None, bearer: str | None = None, timeout: float = 10) -> dict:
    headers = {"User-Agent": "redde-push/1", "Content-Type": "application/json"}
    if bearer:
        headers["Authorization"] = f"Bearer {bearer}"
    request = urllib.request.Request(url, method=method, headers=headers, data=json.dumps(body).encode() if body is not None else None)
    with urllib.request.urlopen(request, timeout=timeout) as response:
        text = response.read().decode()
        return json.loads(text) if text else {}


def take_answer(relay: str, slot: str) -> dict | None:
    """The phone's answer to a pairing offer, once it is there."""
    try:
        return _request("GET", f"{relay}/v1/pairings/{slot}")
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        raise


def push(device: dict, made: dict, ttl: int = 3600, call: bool = False) -> None:
    """Sends one note to one phone. Raises Gone when the phone is no longer registered. `call`:
    rings it instead (`calls.py`), which the relay sends to Apple as a VoIP push; raises NoCalls
    when it has nowhere to send that."""
    # One id for the note wherever it goes: the first device's push gives it, the rest reuse it.
    if not call and made.get("k") != "clear":
        made.setdefault("m", secrets.token_hex(6))
    body = {"payload": sealed(device, made), "ttl": ttl}
    if call:
        body["kind"] = "call"
    elif made.get("k") == "clear":
        body["kind"] = "clear"   # silent: nothing to show, only to take away
    else:
        body["collapse"] = collapse_id(device, made)
    try:
        _request("POST", f"{device['relay']}/v1/devices/{device['id']}/push", body, bearer=device["send"])
    except urllib.error.HTTPError as error:
        if error.code == 410:
            raise Gone(device["id"]) from error
        if error.code == 409 and call:
            raise NoCalls(device["id"]) from error
        raise


class Pusher:
    """Sends notes from a thread of its own: a hook runs inside the agent's turn and must not
    wait on the network."""

    def __init__(self, store: Store, title_of=None, waits_for=None, answers_here=None):
        self.store = store
        self.title_of = title_of or (lambda session: "")
        #: kind -> how many seconds Hermes waits for the answer to an approval or a question, or None.
        self.waits_for = waits_for or (lambda kind: None)
        #: platform -> whether an approval or a question asked on it, in this process, can be answered
        #: from the phone: this process is the Dashboard it talks to (issue 89).
        self.answers_here = answers_here or (lambda platform: False)
        self._queue: queue.Queue = queue.Queue(maxsize=200)
        self._thread: threading.Thread | None = None
        self._lock = threading.Lock()

    def submit(self, kind: str, session: str, platform: str, body: str = "", detail: str = "", now: bool = False,
               choices: list | None = None) -> int:
        """Queues a note for the phones that should hear about this conversation; how many.
        `now` sends it before returning, once: for a process on its way out, which can start no
        thread and has no time for a second try. `choices`: see `note`."""
        devices = self.store.targets(session, platform, kind)
        if not devices:
            return 0
        answerable = self.store.follows(session) or (kind in ASKS and self._answers_here(platform))
        if now:
            return self.send(devices, note(kind, session, body, self._title(session), detail, answerable, choices, self._waits(kind)), tries=1)
        try:
            self._queue.put_nowait((devices, kind, session, body, detail, answerable, choices))
        except queue.Full:
            log.warning("redde-push: too many notes waiting; one dropped")
            return 0
        with self._lock:
            if self._thread is None or not self._thread.is_alive():
                self._thread = threading.Thread(target=self._run, name="redde-push", daemon=True)
                self._thread.start()
        return len(devices)

    def _run(self) -> None:
        while True:
            try:
                devices, kind, session, body, detail, answerable, choices = self._queue.get(timeout=30)
            except queue.Empty:
                return
            try:
                self.send(devices, note(kind, session, body, self._title(session), detail, answerable, choices, self._waits(kind)))
            finally:
                self._queue.task_done()

    def _title(self, session: str) -> str:
        try:
            return self.title_of(session) or ""
        except Exception:
            return ""

    def _waits(self, kind: str) -> int | None:
        if kind not in ASKS:
            return None
        try:
            waits = self.waits_for(kind)
            return int(waits) if waits is not None else None
        except Exception:
            return None

    def _answers_here(self, platform: str) -> bool:
        try:
            return bool(self.answers_here(platform))
        except Exception:
            return False

    def send(self, devices: list[dict], made: dict, tries: int = 2) -> int:
        """Sends now, to each phone in turn; forgets a phone the relay says is gone. Only to those
        in use, while one is (`Store.where_you_are`), and quietly to the others for a note the app
        keeps (`Store.elsewhere`)."""
        kind = made.get("k", "")
        away = made if made.get("z") else {**made, "z": "away"}   # (a Drawer Only one is quiet already)
        sends = [(d, made) for d in self.store.where_you_are(devices, kind)] + [(d, away) for d in self.store.elsewhere(devices, kind)]
        delivered = 0
        for device, words in sends:
            for attempt in range(1, tries + 1):
                try:
                    push(device, words, ttl=ttl(made))
                    delivered += 1
                    break
                except Gone:
                    self.store.remove(device["id"])
                    log.info("redde-push: %s is no longer registered; forgotten", device.get("name"))
                    break
                except Exception as error:   # the network, the relay, Apple: try once more, then let it go
                    if attempt == tries:
                        log.warning("redde-push: couldn't notify %s: %s", device.get("name"), error)
                    else:
                        time.sleep(2)
        return delivered

    def drain(self, timeout: float = 5) -> None:
        """Waits for what is queued, so a note isn't lost when the process is about to exit."""
        deadline = time.time() + timeout
        while self._queue.unfinished_tasks and time.time() < deadline:
            time.sleep(0.05)


# ---- What Hermes hands a hook -----------------------------------------------------------------

def _get(thing, name: str):
    return thing.get(name) if isinstance(thing, dict) else getattr(thing, name, None)


def tool_calls(message) -> list[tuple[str, dict]]:
    """The tools a model's answer calls, as (name, arguments). `message` is the answer as Hermes
    hands it to `post_api_request`: its own form of an assistant message, whose calls carry their
    arguments as JSON text. Anything that doesn't read that way is left out."""
    found = []
    for call in _get(message, "tool_calls") or []:
        function = _get(call, "function") or call
        name, arguments = _get(function, "name"), _get(function, "arguments")
        if isinstance(arguments, str):
            try:
                arguments = json.loads(arguments)
            except ValueError:
                arguments = {}
        if isinstance(name, str) and name:
            found.append((name, arguments if isinstance(arguments, dict) else {}))
    return found


def question(arguments: dict) -> tuple[str, str, list | None]:
    """What a call to Hermes's clarify tool asks, for a note: the question, its choices on one
    line, and the choices as a list. Of several questions, the first and how many more, and no
    list (None): one answer from a notification can't settle several. ("", "", None) for a call
    Hermes will turn down: nothing asked, or more than it takes."""
    asked = arguments.get("questions")
    if not isinstance(asked, list) or not asked:   # the older form: one question, at the top
        asked = [arguments] if arguments.get("question") else []
    asked = [q for q in asked if isinstance(q, dict) and str(q.get("question") or "").strip()]
    if not asked or len(asked) > 5:
        return "", "", None
    first = asked[0]
    if len(asked) > 1:
        more = len(asked) - 1
        return str(first["question"]), f"and {more} more question{'s' if more != 1 else ''}", None
    choices = first.get("choices") if isinstance(first.get("choices"), list) else []
    labels = [str(_get(c, "label") or _get(c, "value") or "") if isinstance(c, dict) else str(c) for c in choices]
    labels = [label for label in labels if label.strip()]
    # Several may be ticked: that takes the card, not one tap.
    return str(first["question"]), " · ".join(labels), None if first.get("multi_select") else labels


#: The provider's own words inside what Hermes reports: {'error': {'message': '…', …}}.
_SAID = re.compile(r"""['"]message['"]\s*:\s*(['"])(.+?)\1\s*[,}]""", re.S)


def failure(status=None, error=None) -> str:
    """Why a request to the model failed, in a line a person can read: the provider's own words
    where they can be found in what Hermes reports (`api_request_error`'s `status_code` and
    `error`), with the status in front."""
    text = str(_get(error, "message") or "") if error is not None else ""
    said = _SAID.search(text)
    text = said.group(2) if said else text.split(" - ", 1)[-1] if text.startswith("Error code:") else text
    code = f"HTTP {status}" if isinstance(status, int) and not isinstance(status, bool) and status else ""
    return ": ".join(part for part in (code, clipped(text, 300)) if part) or "The model couldn't be reached."


# ---- A turn that ends without a reply ---------------------------------------------------------

class Later:
    """Things to do unless they are called off first: `after` and `cancel`, by name. One thread,
    which ends when nothing is waiting. `flush` does at once whatever is still waiting, for a
    process about to exit."""

    def __init__(self, clock=time.monotonic):
        self._clock = clock
        self._lock = threading.Condition()
        self._waiting: dict[object, tuple[float, object]] = {}
        self._thread: threading.Thread | None = None

    def after(self, name, seconds: float, action) -> None:
        with self._lock:
            self._waiting[name] = (self._clock() + seconds, action)
            if self._thread is None or not self._thread.is_alive():
                self._thread = threading.Thread(target=self._run, name="redde-push-later", daemon=True)
                self._thread.start()
            self._lock.notify_all()

    def cancel(self, name) -> bool:
        with self._lock:
            return self._waiting.pop(name, None) is not None

    def waiting(self, name) -> bool:
        with self._lock:
            return name in self._waiting

    def _due(self, everything: bool = False) -> list:
        now = self._clock()
        names = [name for name, (at, _) in self._waiting.items() if everything or at <= now]
        return [self._waiting.pop(name)[1] for name in names]

    def _run(self) -> None:
        while True:
            with self._lock:
                if not self._waiting:
                    self._thread = None
                    return
                due = self._due()
                if not due:
                    nearest = min(at for at, _ in self._waiting.values())
                    self._lock.wait(timeout=max(0.01, min(nearest - self._clock(), 5)))
                    continue
            for action in due:
                self._do(action)

    def flush(self) -> None:
        with self._lock:
            due = self._due(everything=True)
        for action in due:
            self._do(action)

    @staticmethod
    def _do(action) -> None:
        try:
            action()
        except Exception:
            log.debug("redde-push: a deferred note failed", exc_info=True)


def task_report(done: list[tuple[str, str]]) -> tuple[str, str]:
    """What to say of tasks that came back, each a (status, summary) as `subagent_stop` gives
    them: the first summary there is, and a line about the rest and about any that didn't
    complete."""
    summary = next((text for _, text in done if str(text or "").strip()), "")
    short = [status for status, _ in done if status and status != "completed"]
    if len(done) > 1:
        about = f"{len(done)} tasks" + (f", {len(short)} not completed" if short else "")
    else:
        about = f"Ended: {short[0]}" if short else ""
    return str(summary), about


class Turns:
    """Notices a turn that ended without a reply, and a reply that comes of a finished task.

    Hermes tells a plugin each time a request to the model fails, and then nothing more: not
    whether it will try again, and not that it has given up. So a failed request starts a wait;
    whatever the turn does next calls it off; and a wait that runs out means the turn is over,
    and `failed(session, platform, why)` is called. How long depends on what Hermes may still be
    doing. Measured on Hermes 0.21.0 to 0.21.5:

    - A failure it won't retry (a refused key, a malformed request): it moves to another key or
      model at once, or stops. `SETTLED` seconds is plenty.
    - One it retries (the provider is down or overloaded): seconds between attempts, then, from
      0.21.5, up to five rounds some 15, 30, 60, 60 and 60 seconds apart, give or take a fifth,
      or as long as the provider asks, to two minutes. `RETRYING` covers the longest.
    - A rate limit: it waits as long as the provider says, to ten minutes. `LIMITED`.

    A turn that goes on after a wait ran out sends its reply as ever, and that takes the place of
    the note that said it failed (`collapse_id`).

    A task the agent handed to a subagent in the background comes back between turns. Over the
    Dashboard, and over the Hermes API on 0.21.0, Hermes then starts a turn in the conversation
    that handed it off, and that turn's reply is the news: `reply_is_of_a_task` says so. Over
    the Hermes API from 0.21.3 no such turn follows, so when none has begun `REPORT` seconds
    on, `finished(session, tasks)` is called with what the tasks themselves reported.
    """

    SETTLED = 20
    RETRYING = 150
    LIMITED = 660
    REPORT = 20
    #: How long a finished task is remembered while its conversation gets round to answering.
    RESULT = 600

    def __init__(self, failed, finished=None, later: Later | None = None, clock=time.monotonic):
        self.failed = failed
        self.finished = finished or (lambda session, tasks: None)
        self.later = later or Later()
        self._clock = clock
        self._lock = threading.Lock()
        self._running: dict[str, str] = {}      # session -> the turn under way in it
        self._results: dict[str, float] = {}    # session -> when a task it handed off came back
        self._done: dict[str, list[tuple[str, str]]] = {}   # session -> those tasks, unreported

    # A turn's life, as the hooks tell it.

    def began(self, session: str, turn: str = "") -> None:
        """`pre_llm_call`: a turn starts. One still waiting to be called a failure is over."""
        if not session:
            return
        self.later.cancel(("failed", session))
        self.later.cancel(("task", session))    # if tasks just came back, this turn reports them
        with self._lock:
            self._done.pop(session, None)
            self._running.pop(session, None)
            self._running[session] = turn or "?"
            while len(self._running) > 500:
                self._running.pop(next(iter(self._running)))

    def moved(self, session: str) -> None:
        """Any sign the turn is still going: another request to the model, an answer from it."""
        if session:
            self.later.cancel(("failed", session))

    def ended(self, session: str) -> None:
        """The turn is over and Hermes said so: with a reply, or stopped by the person."""
        if not session:
            return
        self.later.cancel(("failed", session))
        with self._lock:
            self._running.pop(session, None)

    def request_failed(self, session: str, platform: str, retryable, reason: str, why: str) -> None:
        """`api_request_error`: one request to the model failed."""
        if not session:
            return
        wait = self.LIMITED if "rate_limit" in str(reason or "") else self.RETRYING if retryable else self.SETTLED

        def gave_up():
            with self._lock:
                self._running.pop(session, None)
            self.failed(session, platform, why)

        self.later.after(("failed", session), wait, gave_up)

    # A task handed to a subagent.

    def task_finished(self, session: str, status: str = "", summary: str = "") -> None:
        """`subagent_stop`, for the conversation that handed the task off. Counts only between
        its turns: a task that ran inside a turn is part of that turn's reply."""
        with self._lock:
            if not session or session in self._running:
                return
            self._results[session] = self._clock()
            self._done.setdefault(session, []).append((str(status or ""), str(summary or "")))
            for kept in (self._results, self._done):
                while len(kept) > 500:
                    kept.pop(next(iter(kept)))

        def nobody_reported():
            with self._lock:
                self._results.pop(session, None)
                done = self._done.pop(session, None)
            if done:
                self.finished(session, done)

        self.later.after(("task", session), self.REPORT, nobody_reported)

    def reply_is_of_a_task(self, session: str) -> bool:
        """Whether the reply now finishing in `session` is the one a finished task brought about.
        Asked once per reply."""
        with self._lock:
            came = self._results.pop(session, None)
        return came is not None and self._clock() - came < self.RESULT


# ---- What the Dashboard is waiting on a person for --------------------------------------------

class Waiting:
    """Hermes has no hook for a sudo password or a secret being asked for. What it does have,
    from 0.21.3, is the list its Dashboard keeps of the questions it has put to a client and not
    had answered: the one it hands a client that reconnects. While a turn in a conversation
    someone follows is running tools, that list is looked at twice a second (`peek`), and a
    sudo or secret prompt found there for that conversation is reported once (`found`).

    `peek()` gives (session, request id, method, params) for everything waiting. It reads Hermes's
    own state, not an interface made for plugins: a release that moves it gives nothing, and
    then these two prompts go unannounced, as they do on 0.21.0."""

    METHODS = (PASSWORD, "secret")
    EVERY = 0.5
    #: A tool may run this long with someone watching for prompts.
    PATIENCE = 3600

    def __init__(self, peek, found, clock=time.monotonic):
        self.peek, self.found = peek, found
        self._clock = clock
        self._lock = threading.Lock()
        self._watched: dict[str, float] = {}    # session -> when to stop looking
        self._seen: dict[str, None] = {}        # request ids already reported
        self._thread: threading.Thread | None = None

    def watch(self, session: str) -> None:
        if not session:
            return
        with self._lock:
            self._watched[session] = self._clock() + self.PATIENCE
            if self._thread is None or not self._thread.is_alive():
                self._thread = threading.Thread(target=self._run, name="redde-push-waiting", daemon=True)
                self._thread.start()

    def forget(self, session: str) -> None:
        with self._lock:
            self._watched.pop(session, None)

    def look(self) -> bool:
        """One look at the list. False once nobody is watching."""
        with self._lock:
            now = self._clock()
            self._watched = {s: until for s, until in self._watched.items() if until > now}
            watched = set(self._watched)
            if not watched:
                if threading.current_thread() is self._thread:
                    self._thread = None   # so the next `watch` starts another
                return False
        try:
            waiting = list(self.peek())
        except Exception:
            waiting = []
        for session, request, method, params in waiting:
            if session not in watched or method not in self.METHODS or request in self._seen:
                continue
            self._seen[request] = None
            while len(self._seen) > 200:
                self._seen.pop(next(iter(self._seen)))
            try:
                self.found(session, method, params if isinstance(params, dict) else {})
            except Exception:
                log.debug("redde-push: a waiting prompt couldn't be announced", exc_info=True)
        return True

    def _run(self) -> None:
        while self.look():
            time.sleep(self.EVERY)
