#!/usr/bin/env python3
"""Imports a pasted notes list into the meds server.

    ./import.py "Песик" < list.txt     add --dry-run to only print what it parsed

The first argument is a profile name (or id). A profile that does not exist yet is created
(--emoji 🐶 sets its emoji).

Lines look like "21.11 01:55 мелатонин 3 мг" or, several meds given together,
"28.11 02:25 пробиотик омега-3 глюкозамин хондроитин" (a number after a name is its dose). The year is optional: without it, the
latest year that does not put the date in the future). Ids are derived from the line's
content, so importing the same lines twice does not create duplicates.
"""
import datetime as dt, json, os, re, sys, uuid, urllib.request
from zoneinfo import ZoneInfo

args = [a for a in sys.argv[1:] if not a.startswith("--")]
who = args[0]
dry = "--dry-run" in sys.argv
emoji = next((sys.argv[i + 1] for i, a in enumerate(sys.argv) if a == "--emoji"), "")
url = os.environ.get("MEDS_URL", "https://meds.semenov.ai")
token = os.environ.get("MEDS_TOKEN") or open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "secrets/token")).read().strip()

def api(method, path, body=None):
    req = urllib.request.Request(url + path, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + token, "Content-Type": "application/json"})
    return json.loads(urllib.request.urlopen(req).read())

profiles = [p for p in api("GET", "/api/sync?since=0")["profiles"] if not p["deleted"]]
match = [p for p in profiles if who in (p["id"], p["name"]) or p["name"].lower() == who.lower()]
new_profile = None
if match:
    subject = match[0]["id"]
else:
    subject = str(uuid.uuid4()).upper()
    new_profile = {"id": subject, "name": who, "emoji": emoji, "color": len(profiles),
                   "position": len(profiles), "deleted": False, "updated_at": int(dt.datetime.now().timestamp() * 1000)}
    print(f"profile {who!r} does not exist yet; it will be created")
tz = ZoneInfo(os.environ.get("MEDS_TZ", "Europe/Belgrade"))
now = dt.datetime.now(tz)
line_re = re.compile(r"^\s*(\d{1,2})\.(\d{1,2})(?:\.(\d{2,4}))?\s+(\d{1,2})[:.](\d{2})\s+(.+?)\s*$")
num_re = re.compile(r"^\d[\d.,/]*")
unit_re = re.compile(r"^(мг|mg|мкг|г|g|мл|ml|таб|шт|капс|ед|iu|%)\.?$", re.I)

unsure = []

def parse_meds(rest):
    """'пробиотик омега-3' → [('Пробиотик',''),('Омега-3','')]; 'магний 200мг' → [('Магний','200 мг')]."""
    meds = []
    unsure.clear()
    toks = re.split(r"[\s,+]+", rest.strip())
    i = 0
    while i < len(toks):
        t = toks[i]
        if num_re.match(t) and meds:
            dose = t
            if i + 1 < len(toks) and unit_re.match(toks[i + 1]):
                dose += " " + toks[i + 1]; i += 1
            dose = re.sub(r"^([\d./]+)\s*([^\d\s./].*)$", r"\1 \2", dose.replace(",", "."))
            meds[-1] = (meds[-1][0], dose)
        elif t.strip("?"):
            name = t.strip("?")
            name = name[:1].upper() + name[1:].lower()
            if t.endswith("?"):
                unsure.append(name)  # "пробиотик?" in the notes: given, but not sure
            meds.append((name, ""))
        i += 1
    return meds

entries, bad = [], []
for raw in sys.stdin:
    if not raw.strip():
        continue
    m = line_re.match(raw)
    if not m:
        bad.append(raw.rstrip()); continue
    d, mo, y, h, mi, rest = m.groups()
    if y:
        year = int(y) + (2000 if len(y) == 2 else 0)
    else:
        year = now.year if dt.datetime(now.year, int(mo), int(d), tzinfo=tz) <= now + dt.timedelta(days=1) else now.year - 1
    t = dt.datetime(year, int(mo), int(d), int(h), int(mi), tzinfo=tz)
    ts = int(t.timestamp())  # whole unix seconds
    for name, dose in parse_meds(rest):
        eid = str(uuid.uuid5(uuid.NAMESPACE_URL, f"meds:{subject}:{ts}:{name.lower()}:{dose}")).upper()
        note = ("не уверен: " + ", ".join(unsure)) if unsure else ""
        entries.append({"id": eid, "subject": subject, "name": name, "dose": dose,
                        "taken_at": ts, "note": note, "deleted": False, "updated_at": 1000})  # unix ms: 1 s after the epoch, any app edit wins

for e in entries:
    print(dt.datetime.fromtimestamp(e["taken_at"], tz).strftime("%d.%m.%Y %H:%M"), "|", e["name"], "|", e["dose"], "|", e["note"])
for b in bad:
    print("SKIPPED:", b, file=sys.stderr)
if dry or not entries:
    sys.exit(0)
body = {"entries": entries, "profiles": [new_profile] if new_profile else []}
print(f"imported {len(entries)} entries:", api("POST", "/api/sync", body))
