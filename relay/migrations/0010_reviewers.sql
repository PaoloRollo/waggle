-- WAG-426: the owner names reviewers ("Must review") and the rule that makes the decision, as in a GitHub PR review.
-- No reviewer = today's rule (WAG-420): the first answer from anyone allowed decides.
-- decision_rule only counts with two or more reviewers: all = every reviewer must pick the same, any = the first reviewer pick decides.
ALTER TABLE cases ADD COLUMN decision_rule TEXT NOT NULL DEFAULT 'all' CHECK (decision_rule IN ('all', 'any'));

-- One row for each reviewer. key = the lower-case email (people invited) or the lower-case name (personal links), the same
-- value the answer carries as author_email or author_name.
CREATE TABLE case_reviewers (
  case_id TEXT NOT NULL REFERENCES cases(id) ON DELETE CASCADE,
  key TEXT NOT NULL,
  name TEXT NOT NULL,
  PRIMARY KEY (case_id, key)
);
