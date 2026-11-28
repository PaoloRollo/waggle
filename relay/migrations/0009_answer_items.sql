-- WAG-420: a case with several items takes one answer for all items. The answer holds a JSON list of
-- { item_id, option, body }, one for each item. A single-ask answer leaves it null.
ALTER TABLE answers ADD COLUMN items TEXT;
