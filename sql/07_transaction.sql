-- =====================================================================
-- 05_transaction.sql — atomic multi-table operations (COMMIT & ROLLBACK)
-- =====================================================================
--
-- HOW TO RUN
--   Reset the demo dataset first so the initial state matches the comments:
--     docker compose exec db psql -U student -d archive_demo -f /sql/01_schema.sql
--     docker compose exec db psql -U student -d archive_demo -f /sql/02_seed_demo.sql
--     docker compose exec db psql -U student -d archive_demo -f /sql/05_transaction.sql
--
-- WHY TRANSACTIONS ARE NEEDED HERE
--   Issuing an archival response requires updating three tables atomically:
--     1. responses — insert the approved response version (reviewed_by, issued_at);
--     2. findings  — link the supporting document(s) to that response_id;
--     3. requests  — change request status from 'in progress' to 'finished'.
--   Without a transaction, a failure in step 2 or 3 would leave either an
--   issued response with no linked evidence or a 'finished' request with no
--   response.
-- =====================================================================


-- =====================================================================
-- PART 1: Successful transaction (COMMIT)
-- Scenario: Archivist #4 (Savchuk) finished searching for Request #4
--           (inheritance of apartment in Bila Tserkva, finding_id = 9).
--           Reviewer #6 (Petrenko) approves and issues version 1.
-- =====================================================================

-- Inspect state before the transaction
SELECT request_id, status, assigned_to
FROM requests
WHERE request_id = 4;

SELECT response_id, request_id, version_number, result, reviewed_by, issued_at
FROM responses
WHERE request_id = 4;

SELECT finding_id, request_id, document_id, employee_id, response_id
FROM findings
WHERE request_id = 4;


-- Execute atomic issuance
BEGIN;

INSERT INTO responses (request_id, version_number, response_text, result, reviewed_by, issued_at)
VALUES (
    4,
    1,
    'Архівна довідка: 19.07.2001 у Білоцерківській державній нотаріальній конторі посвідчено свідоцтво про право на спадщину на квартиру за адресою м. Біла Церква, вул. Ярослава Мудрого, 8, кв. 21. Спадкоємець — Зінченко І. О. Підстава: ф. 2310, оп. 1, спр. 64, арк. 9.',
    'found',
    6,
    CURRENT_DATE
);

UPDATE findings
SET response_id = (
    SELECT response_id
    FROM responses
    WHERE request_id = 4 AND version_number = 1
)
WHERE finding_id = 9
  AND request_id = 4;

UPDATE requests
SET status = 'finished'
WHERE request_id = 4
  AND status = 'in progress';

COMMIT;


-- Inspect state after commit (all three tables updated together)
SELECT request_id, status, assigned_to
FROM requests
WHERE request_id = 4;

SELECT response_id, request_id, version_number, result, reviewed_by, issued_at
FROM responses
WHERE request_id = 4;

SELECT finding_id, request_id, document_id, employee_id, response_id
FROM findings
WHERE request_id = 4;


-- =====================================================================
-- PART 2: Aborted transaction due to constraint violation (ROLLBACK)
-- Scenario: While finalizing Request #7 ('exchange', status = 'in progress'),
--           the request status is updated and a response is inserted,
--           but the next step attempts to attach finding_id = 3, which
--           belongs to Request #1. Composite FK finding_response_same_request
--           rejects the update, and ROLLBACK reverts the earlier changes.
-- =====================================================================

-- Inspect state before the failed transaction
SELECT request_id, status
FROM requests
WHERE request_id = 7;

SELECT COUNT(*) AS responses_for_req_7
FROM responses
WHERE request_id = 7;


-- Execute transaction that fails mid-way
BEGIN;

-- Step 1 succeeds inside the transaction
UPDATE requests
SET status = 'finished'
WHERE request_id = 7;

-- Step 2 succeeds inside the transaction
INSERT INTO responses (request_id, version_number, response_text, result, reviewed_by, issued_at)
VALUES (
    7,
    1,
    'Архівна довідка: 20.03.2007 посвідчено договір міни земельної ділянки у с. Гора, ділянка 17. Підстава: ф. 3105, оп. 3, спр. 41, арк. 2.',
    'found',
    7,
    CURRENT_DATE
);

-- Step 3 fails: finding_id = 3 belongs to request_id = 1, not request_id = 7
-- PostgreSQL raises: ERROR: insert or update on table "findings" violates
-- foreign key constraint "finding_response_same_request"
UPDATE findings
SET response_id = (
    SELECT response_id
    FROM responses
    WHERE request_id = 7 AND version_number = 1
)
WHERE finding_id = 3;

ROLLBACK;


-- Inspect state after ROLLBACK (Request #7 is still 'in progress', 0 responses)
SELECT request_id, status
FROM requests
WHERE request_id = 7;

SELECT COUNT(*) AS responses_for_req_7
FROM responses
WHERE request_id = 7;


-- =====================================================================
-- PART 3: Explicit manual ROLLBACK (cancelling mistaken work)
-- Scenario: Archivist #3 starts recording a finding and drafting a response
--           for Request #8, notices the wrong document was selected, and
--           rolls back the session before committing.
-- =====================================================================

BEGIN;

INSERT INTO findings (request_id, document_id, employee_id, response_id, note)
VALUES (8, 1, 3, NULL, 'Помилково обраний документ (спадщина 1985 р.)');

INSERT INTO responses (request_id, version_number, response_text, result, reviewed_by, issued_at)
VALUES (8, 1, 'Чернетка помилкової довідки за запитом № 8', 'found', NULL, NULL);

-- Realized the mistake before committing -> discard all changes in this transaction
ROLLBACK;

-- Verify nothing was persisted for Request #8
SELECT finding_id, document_id, note
FROM findings
WHERE request_id = 8;

SELECT COUNT(*) AS responses_for_req_8
FROM responses
WHERE request_id = 8;