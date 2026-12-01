// meds: sync server for the Meds iPhone app.
//
// Stores profiles (whose medicines these are: me, a child, a parent, a pet…) and intake
// entries in SQLite under $DATA_DIR, syncs with the app by a global, monotonically
// increasing sequence number, and writes a daily JSON snapshot to $DATA_DIR/backups
// (the last 90 are kept).
//
//	GET  /healthz
//	GET  /api/sync?since=N    records changed after seq N → {"profiles":[...],"entries":[...],"cursor":M}
//	POST /api/sync            {"profiles":[...],"entries":[...]}, newest updated_at wins → {"cursor":M}
//	GET  /api/export.txt      the whole log as text, one line per intake
//	GET  /api/backup.json     everything as JSON (deleted records included)
//
// Every /api call needs "Authorization: Bearer $MEDS_TOKEN".
package main

import (
	"crypto/subtle"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"time"

	_ "modernc.org/sqlite"
)

// Entry is one medicine given to one profile at one moment. Entries of a profile with the
// same taken_at form one intake.
type Entry struct {
	ID        string  `json:"id"`
	Subject   string  `json:"subject"` // profile id
	Name      string  `json:"name"`
	Dose      string  `json:"dose"`
	TakenAt   float64 `json:"taken_at"` // unix seconds
	Note      string  `json:"note"`
	Deleted   bool    `json:"deleted"`
	UpdatedAt float64 `json:"updated_at"` // unix seconds, set by the client that edited it
	Seq       int64   `json:"seq"`
}

// Profile is whoever takes the medicines.
type Profile struct {
	ID        string  `json:"id"`
	Name      string  `json:"name"`
	Emoji     string  `json:"emoji"`
	Color     int     `json:"color"`    // palette index in the app
	Position  float64 `json:"position"` // order in the app
	Deleted   bool    `json:"deleted"`
	UpdatedAt float64 `json:"updated_at"`
	Seq       int64   `json:"seq"`
}

type server struct {
	db    *sql.DB
	token string
	dir   string
}

const schema = `
CREATE TABLE IF NOT EXISTS entries (
	id TEXT PRIMARY KEY,
	subject TEXT NOT NULL,
	name TEXT NOT NULL,
	dose TEXT NOT NULL DEFAULT '',
	taken_at REAL NOT NULL,
	note TEXT NOT NULL DEFAULT '',
	deleted INTEGER NOT NULL DEFAULT 0,
	updated_at REAL NOT NULL,
	seq INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS entries_seq ON entries(seq);
CREATE TABLE IF NOT EXISTS profiles (
	id TEXT PRIMARY KEY,
	name TEXT NOT NULL,
	emoji TEXT NOT NULL DEFAULT '',
	color INTEGER NOT NULL DEFAULT 0,
	position REAL NOT NULL DEFAULT 0,
	deleted INTEGER NOT NULL DEFAULT 0,
	updated_at REAL NOT NULL,
	seq INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS profiles_seq ON profiles(seq);`

func main() {
	dir := envOr("DATA_DIR", "./data")
	if err := os.MkdirAll(filepath.Join(dir, "backups"), 0o755); err != nil {
		log.Fatal(err)
	}
	db, err := sql.Open("sqlite", "file:"+filepath.Join(dir, "meds.db")+"?_pragma=journal_mode(WAL)&_pragma=busy_timeout(5000)&_pragma=synchronous(NORMAL)&_txlock=immediate")
	if err != nil {
		log.Fatal(err)
	}
	db.SetMaxOpenConns(1)
	if _, err := db.Exec(schema); err != nil {
		log.Fatal(err)
	}
	s := &server{db: db, token: os.Getenv("MEDS_TOKEN"), dir: dir}
	if s.token == "" {
		log.Print("warning: MEDS_TOKEN is empty, /api is closed")
	}
	go s.backupLoop()

	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) { w.Write([]byte("ok")) })
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) { w.Write([]byte("meds\n")) })
	mux.HandleFunc("GET /api/sync", s.auth(s.pull))
	mux.HandleFunc("POST /api/sync", s.auth(s.push))
	mux.HandleFunc("GET /api/export.txt", s.auth(s.exportText))
	mux.HandleFunc("GET /api/backup.json", s.auth(s.backupJSON))

	addr := envOr("HOST", "0.0.0.0") + ":" + envOr("PORT", "8080")
	log.Printf("listening on %s, data in %s", addr, dir)
	log.Fatal(http.ListenAndServe(addr, mux))
}

func envOr(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}

func (s *server) auth(h http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		got := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
		if s.token == "" || subtle.ConstantTimeCompare([]byte(got), []byte(s.token)) != 1 {
			http.Error(w, "unauthorized", http.StatusUnauthorized)
			return
		}
		h(w, r)
	}
}

func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(v)
}

type querier interface {
	Query(string, ...any) (*sql.Rows, error)
	QueryRow(string, ...any) *sql.Row
}

func entries(q querier, where string, args ...any) ([]Entry, error) {
	rows, err := q.Query(`SELECT id, subject, name, dose, taken_at, note, deleted, updated_at, seq FROM entries `+where, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Entry{}
	for rows.Next() {
		var e Entry
		if err := rows.Scan(&e.ID, &e.Subject, &e.Name, &e.Dose, &e.TakenAt, &e.Note, &e.Deleted, &e.UpdatedAt, &e.Seq); err != nil {
			return nil, err
		}
		out = append(out, e)
	}
	return out, rows.Err()
}

func profiles(q querier, where string, args ...any) ([]Profile, error) {
	rows, err := q.Query(`SELECT id, name, emoji, color, position, deleted, updated_at, seq FROM profiles `+where, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Profile{}
	for rows.Next() {
		var p Profile
		if err := rows.Scan(&p.ID, &p.Name, &p.Emoji, &p.Color, &p.Position, &p.Deleted, &p.UpdatedAt, &p.Seq); err != nil {
			return nil, err
		}
		out = append(out, p)
	}
	return out, rows.Err()
}

func cursor(q querier) (int64, error) {
	var c int64
	err := q.QueryRow(`SELECT MAX(COALESCE((SELECT MAX(seq) FROM entries), 0), COALESCE((SELECT MAX(seq) FROM profiles), 0))`).Scan(&c)
	return c, err
}

func (s *server) pull(w http.ResponseWriter, r *http.Request) {
	since, _ := strconv.ParseInt(r.URL.Query().Get("since"), 10, 64)
	ps, err := profiles(s.db, `WHERE seq > ? ORDER BY seq`, since)
	if err != nil {
		http.Error(w, err.Error(), 500)
		return
	}
	es, err := entries(s.db, `WHERE seq > ? ORDER BY seq`, since)
	if err != nil {
		http.Error(w, err.Error(), 500)
		return
	}
	c, err := cursor(s.db)
	if err != nil {
		http.Error(w, err.Error(), 500)
		return
	}
	writeJSON(w, map[string]any{"profiles": ps, "entries": es, "cursor": c})
}

func (s *server) push(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Profiles []Profile `json:"profiles"`
		Entries  []Entry   `json:"entries"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 10<<20)).Decode(&in); err != nil {
		http.Error(w, "bad json: "+err.Error(), 400)
		return
	}
	for _, p := range in.Profiles {
		if p.ID == "" || len(p.ID) > 64 || strings.TrimSpace(p.Name) == "" {
			http.Error(w, fmt.Sprintf("invalid profile %q", p.ID), 400)
			return
		}
	}
	for _, e := range in.Entries {
		if e.ID == "" || e.Subject == "" || len(e.Subject) > 64 || strings.TrimSpace(e.Name) == "" || e.TakenAt <= 0 {
			http.Error(w, fmt.Sprintf("invalid entry %q", e.ID), 400)
			return
		}
	}
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		http.Error(w, err.Error(), 500)
		return
	}
	defer tx.Rollback()
	seq, err := cursor(tx)
	if err != nil {
		http.Error(w, err.Error(), 500)
		return
	}
	// newer reports whether the incoming version beats the stored one (or there is none).
	newer := func(table, id string, updated float64) (bool, error) {
		var cur float64
		err := tx.QueryRow(`SELECT updated_at FROM `+table+` WHERE id = ?`, id).Scan(&cur)
		if errors.Is(err, sql.ErrNoRows) {
			return true, nil
		}
		return err == nil && updated > cur, err
	}
	for _, p := range in.Profiles {
		ok, err := newer("profiles", p.ID, p.UpdatedAt)
		if err != nil {
			http.Error(w, err.Error(), 500)
			return
		}
		if !ok {
			continue
		}
		seq++
		if _, err := tx.Exec(`INSERT INTO profiles (id, name, emoji, color, position, deleted, updated_at, seq)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?)
			ON CONFLICT(id) DO UPDATE SET name=excluded.name, emoji=excluded.emoji, color=excluded.color,
			position=excluded.position, deleted=excluded.deleted, updated_at=excluded.updated_at, seq=excluded.seq`,
			p.ID, strings.TrimSpace(p.Name), p.Emoji, p.Color, p.Position, p.Deleted, p.UpdatedAt, seq); err != nil {
			http.Error(w, err.Error(), 500)
			return
		}
	}
	for _, e := range in.Entries {
		ok, err := newer("entries", e.ID, e.UpdatedAt)
		if err != nil {
			http.Error(w, err.Error(), 500)
			return
		}
		if !ok {
			continue
		}
		seq++
		if _, err := tx.Exec(`INSERT INTO entries (id, subject, name, dose, taken_at, note, deleted, updated_at, seq)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
			ON CONFLICT(id) DO UPDATE SET subject=excluded.subject, name=excluded.name, dose=excluded.dose,
			taken_at=excluded.taken_at, note=excluded.note, deleted=excluded.deleted,
			updated_at=excluded.updated_at, seq=excluded.seq`,
			e.ID, e.Subject, strings.TrimSpace(e.Name), strings.TrimSpace(e.Dose), e.TakenAt, e.Note, e.Deleted, e.UpdatedAt, seq); err != nil {
			http.Error(w, err.Error(), 500)
			return
		}
	}
	if err := tx.Commit(); err != nil {
		http.Error(w, err.Error(), 500)
		return
	}
	writeJSON(w, map[string]any{"cursor": seq})
}

func (s *server) exportText(w http.ResponseWriter, r *http.Request) {
	ps, err := profiles(s.db, `WHERE deleted = 0 ORDER BY position, name`)
	if err != nil {
		http.Error(w, err.Error(), 500)
		return
	}
	es, err := entries(s.db, `WHERE deleted = 0 ORDER BY taken_at, seq`)
	if err != nil {
		http.Error(w, err.Error(), 500)
		return
	}
	loc, err := time.LoadLocation(envOr("MEDS_TZ", "Europe/Belgrade"))
	if err != nil {
		loc = time.UTC
	}
	// Entries of profiles that are unknown here still get exported, under their id.
	known := map[string]bool{}
	for _, p := range ps {
		known[p.ID] = true
	}
	for _, e := range es {
		if !known[e.Subject] {
			known[e.Subject] = true
			ps = append(ps, Profile{ID: e.Subject, Name: e.Subject})
		}
	}
	var b strings.Builder
	for _, p := range ps {
		b.WriteString(strings.TrimSpace(p.Emoji+" "+p.Name) + "\n")
		// One line per intake: entries of the same moment go together, like in the notes.
		var line []string
		var at float64
		var note string
		flush := func() {
			if len(line) > 0 {
				s := time.Unix(int64(at), 0).In(loc).Format("02.01.2006 15:04") + " " + strings.Join(line, " ")
				if note != "" {
					s += " — " + note
				}
				b.WriteString(s + "\n")
			}
			line, note = nil, ""
		}
		for _, e := range es {
			if e.Subject != p.ID {
				continue
			}
			if e.TakenAt != at {
				flush()
				at = e.TakenAt
			}
			line = append(line, strings.TrimSpace(e.Name+" "+e.Dose))
			if e.Note != "" {
				note = e.Note
			}
		}
		flush()
		b.WriteString("\n")
	}
	w.Header().Set("Content-Type", "text/plain; charset=utf-8")
	w.Write([]byte(b.String()))
}

func (s *server) everything() (map[string]any, error) {
	ps, err := profiles(s.db, `ORDER BY position`)
	if err != nil {
		return nil, err
	}
	es, err := entries(s.db, `ORDER BY taken_at, seq`)
	if err != nil {
		return nil, err
	}
	return map[string]any{"profiles": ps, "entries": es, "at": time.Now().UTC()}, nil
}

func (s *server) backupJSON(w http.ResponseWriter, r *http.Request) {
	all, err := s.everything()
	if err != nil {
		http.Error(w, err.Error(), 500)
		return
	}
	writeJSON(w, all)
}

// backupLoop writes backups/meds-YYYY-MM-DD.json (refreshed every 6 hours) and keeps the last 90.
func (s *server) backupLoop() {
	for {
		if err := s.snapshot(); err != nil {
			log.Printf("backup: %v", err)
		}
		time.Sleep(6 * time.Hour)
	}
}

func (s *server) snapshot() error {
	all, err := s.everything()
	if err != nil {
		return err
	}
	dir := filepath.Join(s.dir, "backups")
	data, _ := json.MarshalIndent(all, "", " ")
	name := filepath.Join(dir, "meds-"+time.Now().UTC().Format("2006-01-02")+".json")
	if err := os.WriteFile(name+".tmp", data, 0o644); err != nil {
		return err
	}
	if err := os.Rename(name+".tmp", name); err != nil {
		return err
	}
	files, _ := filepath.Glob(filepath.Join(dir, "meds-*.json"))
	sort.Strings(files)
	for len(files) > 90 {
		os.Remove(files[0])
		files = files[1:]
	}
	return nil
}
