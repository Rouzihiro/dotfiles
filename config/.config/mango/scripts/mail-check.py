#!/usr/bin/env python3
"""Check optional local IMAP accounts (~/.config/mango/mail.local.json) for new unseen emails."""

from email.header import decode_header
import imaplib
import json
import os
import re
import ssl
import sys

CONF_PATH = os.path.expanduser("~/.config/mango/mail.local.json")
STATE_PATH = os.path.expanduser("~/.cache/mango/mail-state.json")


def decode_mime(raw: str) -> str:
    if not raw:
        return ""
    parts = []
    for chunk, charset in decode_header(raw):
        if isinstance(chunk, bytes):
            parts.append(chunk.decode(charset or "utf-8", errors="replace"))
        else:
            parts.append(chunk)
    return re.sub(r"\s+", " ", "".join(parts)).strip()


def clean_sender(raw: str) -> str:
    decoded = decode_mime(raw)
    if "<" in decoded:
        name = decoded.split("<", 1)[0].strip().strip('"').strip()
        if name:
            return name
        addr = decoded.split("<", 1)[1].split(">", 1)[0].strip()
        return addr or decoded
    return decoded or "Unknown"


def extract_headers(header_bytes: bytes) -> tuple[str, str]:
    sender = ""
    subject = ""
    cur_key = None
    cur_val: list[str] = []
    for line in header_bytes.decode("utf-8", errors="replace").splitlines():
        if line[:1] in (" ", "\t") and cur_key:
            cur_val.append(line.strip())
            continue
        if cur_key == "from":
            sender = " ".join(cur_val)
        elif cur_key == "subject":
            subject = " ".join(cur_val)
        cur_key = None
        cur_val = []
        if ":" in line:
            k, v = line.split(":", 1)
            kl = k.strip().lower()
            if kl in ("from", "subject"):
                cur_key = kl
                cur_val = [v.strip()]
    if cur_key == "from":
        sender = " ".join(cur_val)
    elif cur_key == "subject":
        subject = " ".join(cur_val)
    return clean_sender(sender), (decode_mime(subject) or "(No subject)")


def load_accounts() -> list[dict]:
    if not os.path.isfile(CONF_PATH):
        return []
    try:
        with open(CONF_PATH, "r", encoding="utf-8") as f:
            data = json.load(f)
    except Exception:
        return []
    raw_list = data if isinstance(data, list) else ([data] if isinstance(data, dict) else [])
    accounts = []
    for item in raw_list:
        if not isinstance(item, dict):
            continue
        user = str(item.get("user", "")).strip()
        pw = str(item.get("app_password") or item.get("password") or "").strip()
        if not user or not pw:
            continue
        accounts.append(
            {
                "host": str(item.get("host", "imap.gmail.com")).strip() or "imap.gmail.com",
                "port": int(item.get("port", 993)),
                "user": user,
                "password": pw,
                "folder": str(item.get("folder", "INBOX")).strip() or "INBOX",
            }
        )
    return accounts


def load_state() -> dict[str, int]:
    try:
        with open(STATE_PATH, "r", encoding="utf-8") as f:
            data = json.load(f)
        if isinstance(data, dict):
            return {str(k): int(v) for k, v in data.items()}
    except Exception:
        pass
    return {}


def save_state(state: dict[str, int]) -> None:
    os.makedirs(os.path.dirname(STATE_PATH), exist_ok=True)
    tmp = f"{STATE_PATH}.tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(state, f, indent=2)
    os.replace(tmp, STATE_PATH)


def main() -> int:
    accounts = load_accounts()
    if not accounts:
        print(json.dumps({"configured": False, "unseen": 0, "new": []}))
        return 0

    state = load_state()
    state_changed = False
    total_unseen = 0
    new_items: list[dict[str, str]] = []
    ctx = ssl.create_default_context()

    for acc in accounts:
        key = f"{acc['host']}:{acc['user']}:{acc['folder']}"
        try:
            with imaplib.IMAP4_SSL(acc["host"], acc["port"], ssl_context=ctx, timeout=8) as imap:
                imap.login(acc["user"], acc["password"])
                typ, _ = imap.select(acc["folder"], readonly=True)
                if typ != "OK":
                    continue
                typ, data = imap.uid("SEARCH", None, "UNSEEN")
                if typ != "OK" or not data or not data[0]:
                    continue
                uids = sorted(int(u) for u in data[0].split() if u.isdigit())
                total_unseen += len(uids)
                if not uids:
                    continue
                max_uid = uids[-1]
                prev_uid = state.get(key)
                if prev_uid is None:
                    # First baseline run: record highest unseen UID without replaying old backlog
                    state[key] = max_uid
                    state_changed = True
                    continue
                fresh_uids = [u for u in uids if u > prev_uid]
                if fresh_uids:
                    state[key] = max(prev_uid, max_uid)
                    state_changed = True
                    for uid in reversed(fresh_uids[-3:]):
                        ftyp, fdata = imap.uid(
                            "FETCH", str(uid), "(BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)])"
                        )
                        if ftyp != "OK" or not fdata:
                            continue
                        raw_hdr = b""
                        for item in fdata:
                            if isinstance(item, tuple) and len(item) >= 2 and isinstance(item[1], bytes):
                                raw_hdr = item[1]
                                break
                        if raw_hdr:
                            sender, subject = extract_headers(raw_hdr)
                            new_items.append({"from": sender, "subject": subject})
        except Exception:
            continue

    if state_changed:
        save_state(state)

    print(json.dumps({"configured": True, "unseen": total_unseen, "new": new_items}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
