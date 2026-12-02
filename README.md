# Таблетки (meds)

Medicine log for any number of profiles (me, kids, parents, pets). iPhone app + Go sync server.

- `ios/` — SwiftUI app (XcodeGen; never edit the .xcodeproj). `ios/scripts/install.sh` builds and
  installs it on the connected iPhone, baking the server URL and token into `Meds/ServerDefaults.json`
  (contains the token, keep it out of git). `ios/scripts/uitest.sh` runs the UI tests (XCUITest, app launched
  with `-uitest`: demo data, no server) and saves a screenshot of every step to `ios/build/uitest-shots`. `ios/scripts/icon.swift` draws the icon.
- `server/` — Go + SQLite, deployed with homebase to https://meds.semenov.ai (`server/deploy.sh`).
  Token in `server/secrets/token`. Daily JSON snapshots in /data/backups on the server (last 90).
- `server/import.py "<profile name>" [--emoji 🐶] < list.txt` (creates the profile if missing) — imports pasted notes lines like `21.11 01:55 мелатонин 3 мг`
  or `28.11 02:25 пробиотик омега-3 глюкозамин хондроитин` (several meds at once; a number after a name is its dose).
  Ids are derived from the line content, so re-importing the same lines adds nothing.

Data model: profiles (id, name, emoji, color, position) and entries (`subject` = profile id). Each entry has `taken_at` (when it was actually taken, whole unix seconds; can be set back when entering later)
and `updated_at` (newest edit wins on sync, unix milliseconds). All times are integers, never floats. Entries of one subject with the same `taken_at` form one intake (shown, edited and exported as one line;
one-tap buttons are built from the most frequent sets). Deletes are soft (`deleted: true`) so they sync.
The app groups entries by "day" starting at 05:00 (configurable), so after-midnight pills count toward
the previous evening.

Get everything: `curl -H "Authorization: Bearer $(<server/secrets/token)" https://meds.semenov.ai/api/export.txt`
