-- =====================================================================
-- 06_concurrency.sql — concurrent access scenarios & anomalies
-- =====================================================================
--
-- HOW TO RUN
--   Open TWO psql terminals connected to the same database:
--     Terminal 1 (Session 1): docker compose exec db psql -U student -d archive_demo
--     Terminal 2 (Session 2): docker compose exec db psql -U student -d archive_demo
--
--   Before each case, reset the demo data in one terminal:
--     docker compose exec db psql -U student -d archive_demo -f /sql/01_schema.sql
--     docker compose exec db psql -U student -d archive_demo -f /sql/02_seed_demo.sql
--
--   Execute the steps in exact chronological order (Step 1 -> Step 6),
--   pasting [Session 1] blocks into Terminal 1 and [Session 2] blocks into Terminal 2.
-- =====================================================================


-- =====================================================================
-- CASE 1: Work is reassigned while another archivist is updating findings
-- Target row: request_id = 8 (status = 'in progress', assigned_to = 3 [Ivanenko])
--
-- Problem (Write Skew / Process Rule Violation):
--   Under default READ COMMITTED without row locking, Session 1 (Archivist #3)
--   checks that request_id = 8 is assigned to them and inserts a new finding,
--   while Session 2 (Archive Head) concurrently reassigns request_id = 8 to
--   Archivist #4 (Savchuk). Both commit, leaving a finding recorded by
--   Archivist #3 after the request was already reassigned to Archivist #4.
--
-- Solution (Pessimistic locking with SELECT ... FOR UPDATE):
--   Both sessions lock the parent request row (requests.request_id = 8)
--   FOR UPDATE before checking/modifying assignments or adding findings.
-- =====================================================================

-- [Session 1 — Archivist #3 (Ivanenko)] Step 1:
-- Start transaction and lock the request row before adding a finding
BEGIN;
SELECT request_id, status, assigned_to
FROM requests
WHERE request_id = 8
FOR UPDATE;
-- Returns: assigned_to = 3, status = 'in progress'. Row lock acquired.


-- [Session 2 — Archive Head] Step 2:
-- Concurrently attempt to reassign request_id = 8 to Archivist #4 (Savchuk)
BEGIN;
UPDATE requests
SET assigned_to = 4
WHERE request_id = 8;
-- OBSERVE: Session 2 BLOCKS (waits) because Session 1 holds FOR UPDATE lock on request_id = 8.


-- [Session 1 — Archivist #3 (Ivanenko)] Step 3:
-- Since assigned_to = 3 is confirmed and locked, insert the finding and commit
INSERT INTO findings (request_id, document_id, employee_id, response_id, note)
VALUES (8, 2, 3, NULL, 'Переглянуто договір купівлі-продажу (1998) — інший тип угоди');
COMMIT;
-- OBSERVE: As soon as Session 1 commits, Session 2 unblocks and completes its UPDATE!


-- [Session 2 — Archive Head] Step 4:
-- Commit the reassignment
COMMIT;


-- [Either Session] Step 5:
-- Verify consistency: finding by employee_id = 3 was recorded BEFORE reassignment took effect,
-- and any subsequent attempt by employee_id = 3 would now see assigned_to = 4.
SELECT request_id, status, assigned_to
FROM requests
WHERE request_id = 8;

SELECT finding_id, request_id, document_id, employee_id, note
FROM findings
WHERE request_id = 8
ORDER BY finding_id;


-- =====================================================================
-- CASE 2A (ANOMALY): Draft response is edited while a reviewer issues it
-- Target rows: request_id = 5, response_id = 6 (draft: reviewed_by IS NULL, issued_at IS NULL)
--
-- Problem (Lost Update / Violation of "issued response is never edited"):
--   In default READ COMMITTED without locking:
--   - Session 2 (Reviewer #6) approves and issues response_id = 6.
--   - Session 1 (Archivist #5) concurrently updates response_text of response_id = 6.
--   Because PostgreSQL re-evaluates the WHERE clause on the latest row version
--   and merges disjoint column updates, Session 1 silently overwrites the text
--   of an ALREADY ISSUED response without creating version_number = 2!
-- =====================================================================

-- [Session 1 — Archivist #5 (Lytvyn)] Step 1:
-- Archivist opens draft response_id = 6 (sees issued_at IS NULL)
BEGIN;
SELECT response_id, version_number, response_text, reviewed_by, issued_at
FROM responses
WHERE response_id = 6;


-- [Session 2 — Reviewer #6 (Petrenko)] Step 2:
-- Reviewer approves and issues response_id = 6 and closes request_id = 5
BEGIN;
UPDATE responses
SET reviewed_by = 6,
    issued_at   = CURRENT_DATE
WHERE response_id = 6
  AND issued_at IS NULL;

UPDATE requests
SET status = 'finished'
WHERE request_id = 5;

COMMIT;
-- Response #6 is now issued


-- [Session 1 — Archivist #5 (Lytvyn)] Step 3:
-- Unaware that Reviewer #6 just issued it, Archivist updates the draft text
UPDATE responses
SET response_text = 'Архівна довідка (відредаговано архівістом): 14.05.2008 посвідчено договір купівлі-продажу будинку за адресою м. Бровари, вул. Шевченка, 25. Підстава: ф. 2455, оп. 2, спр. 88, арк. 6.'
WHERE response_id = 6;

UPDATE findings
SET response_id = 6
WHERE finding_id = 10;

COMMIT;


-- [Either Session] Step 4:
-- ANOMALY DETECTED: version_number = 1 now has both issued_at IS NOT NULL
-- AND the unreviewed post-approval edit!
SELECT response_id, version_number, reviewed_by, issued_at, response_text
FROM responses
WHERE response_id = 6;


-- =====================================================================
-- CASE 2B (FIX): Preventing concurrent draft edit & issuance
-- Reset demo data first (01_schema.sql + 02_seed_demo.sql) so response_id = 6
-- is back to its initial draft state (reviewed_by = NULL, issued_at = NULL).
--
-- Solution (REPEATABLE READ isolation level):
--   Both sessions run at ISOLATION LEVEL REPEATABLE READ. When Session 2
--   commits the issuance first, Session 1's concurrent UPDATE on the same
--   row fails with a serialization error, forcing the archivist to create
--   version_number = 2 instead of mutating an issued response.
-- =====================================================================

-- [Session 1 — Archivist #5 (Lytvyn)] Step 1:
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SELECT response_id, version_number, reviewed_by, issued_at
FROM responses
WHERE response_id = 6;


-- [Session 2 — Reviewer #6 (Petrenko)] Step 2:
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
UPDATE responses
SET reviewed_by = 6,
    issued_at   = CURRENT_DATE
WHERE response_id = 6
  AND issued_at IS NULL;

UPDATE requests
SET status = 'finished'
WHERE request_id = 5;

COMMIT;


-- [Session 1 — Archivist #5 (Lytvyn)] Step 3:
-- Attempt to edit the draft that Session 2 has just issued
UPDATE responses
SET response_text = 'Архівна довідка (спроба редагування після видачі)...'
WHERE response_id = 6;
-- OBSERVE: PostgreSQL immediately aborts the statement with:
--   ERROR: could not serialize access due to concurrent update

ROLLBACK;


-- [Session 1 — Archivist #5 (Lytvyn)] Step 4:
-- Proper recovery: since version 1 is already issued, submit the correction
-- as a new version (version_number = 2) awaiting reviewer approval
INSERT INTO responses (request_id, version_number, response_text, result, reviewed_by, issued_at)
VALUES (
    5,
    2,
    'Архівна довідка (виправлена версія): 14.05.2008 у Броварській державній нотаріальній конторі посвідчено договір купівлі-продажу будинку за адресою м. Бровари, вул. Шевченка, 25. Підстава: ф. 2455, оп. 2, спр. 88, арк. 6.',
    'found',
    NULL,
    NULL
);


-- [Either Session] Step 5:
-- Verify: version 1 stays intact as issued; version 2 exists as an unissued correction draft
SELECT response_id, request_id, version_number, reviewed_by, issued_at, LEFT(response_text, 45) AS text_preview
FROM responses
WHERE request_id = 5
ORDER BY version_number;