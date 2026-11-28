-- WAG-420: a teammate answers a shared ask on the page. The answer goes down to the Mac with the comments.

-- Who may answer. signed_in = "Only people invited" (the default): a signed-in person on the list of emails.
-- personal_link = "Personal links": a person who opened the link the owner made for them.
ALTER TABLE cases ADD COLUMN answer_mode TEXT NOT NULL DEFAULT 'signed_in' CHECK (answer_mode IN ('signed_in', 'personal_link'));

-- One link for one person. Only the hash of the token is stored. The plain link goes to the owner once.
CREATE TABLE person_links (
  token_hash TEXT PRIMARY KEY,
  case_id TEXT NOT NULL REFERENCES cases(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE UNIQUE INDEX person_links_by_name ON person_links (case_id, lower(name));

-- A session made by a personal link is a guest session with person = 1.
ALTER TABLE sessions ADD COLUMN person INTEGER NOT NULL DEFAULT 0;

-- The answers. Each one is kept with the name and the time. A second answer never replaces a first one.
-- option = the title of the option picked (or null). author_kind = member (signed in) | person (personal link).
CREATE TABLE answers (
  id TEXT PRIMARY KEY,
  case_id TEXT NOT NULL REFERENCES cases(id) ON DELETE CASCADE,
  round_seq INTEGER NOT NULL,
  option TEXT,
  body TEXT,
  author_kind TEXT NOT NULL CHECK (author_kind IN ('member', 'person')),
  author_name TEXT NOT NULL,
  author_email TEXT,
  author_user_id TEXT,
  author_key TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX answers_by_case ON answers (case_id, created_at, id);
