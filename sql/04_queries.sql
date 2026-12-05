-- =====================================================================
-- 04_queries.sql — business questions answered by the database
-- =====================================================================
--
-- HOW TO RUN
--   Works on both datasets (run 01_schema.sql first, then ONE of them):
--     02_seed_demo.sql     small data → every result row can be explained
--     03_generate_bulk.sql ~1M rows   → realistic plans for 09_index_experiment.sql
--   docker compose exec db psql -U student -d archive_demo -f /sql/04_queries.sql
--
-- CONVENTIONS
--   * Each query starts with a short "Qn." comment; the full description
--     (question, who asks, meaning of one result row, expected demo result)
--     is in the list below.
--   * Lines marked "-- parameter" hold a value you may change
--     (e.g. which request or object to look at).
--   * Archival reference is printed in the Ukrainian archive format:
--     "ф. <fond>, оп. <inventory>, спр. <file>, арк. <sheet>".
--   * "Final response" = the issued response with the highest version_number
--     (corrections create a new version; the old one stays unchanged).
--
-- QUERIES
--
--   Q1. Archivist workload
--       Question: how many requests is each archivist currently working on,
--                 and how long has the oldest one been waiting?
--       Who asks: head of the archive, to (re)assign new requests.
--       One row:  one archivist (archivists with no open requests are shown
--                 with 0 thanks to LEFT JOIN).
--       Demo:     Savchuk 2 open (oldest 2026-11-03), Lytvyn 1, Ivanenko 1.
--                 oldest_waiting_days grows every day (counted from CURRENT_DATE).
--
--   Q2. Evidence behind an issued response
--       Question: which archival documents support the final issued response
--                 to request X?
--       Who asks: reviewer or applicant — the topic requires explaining
--                 exactly which references support an issued response.
--       One row:  one document the final response relies on.
--       Demo:     request 1 → documents 2 and 3 (contract + register entry);
--                 request 3 → only version 2 (the correction) is shown;
--                 request 2 → no rows, because the answer was 'not found'.
--       Bulk:     request 1 is 'not found' there (0 rows); use e.g. 3 or 9.
--
--   Q3. Transaction history of a property
--       Question: what transactions happened with object X, who took part,
--                 and how many documents about each are in the archive?
--       Who asks: archivist during the search.
--       One row:  one transaction of the object, participants aggregated
--                 into one text field.
--       Demo:     object 1 → inheritance 1985, sale 1998 (2 documents),
--                 gift 2010.
--
--   Q4. Search outcome by transaction type
--       Question: for each transaction type, how many finished requests got
--                 'found' vs 'not found', and how long did the answer take?
--       Who asks: head of the archive, for reporting.
--       One row:  one transaction type (types without finished requests
--                 do not appear). Uses the final response of each request.
--       Demo:     sale 3 requests, 100 % found; gift 1 request, 0 % found.
--
--   Q5. Documents reused across requests
--       Question: which documents support responses to more than one
--                 request?
--       Who asks: archive staff — frequently requested documents are
--                 candidates for priority digitisation or a ready-made copy.
--       One row:  one document used in responses to 2+ different requests.
--                 Two versions of the same request count once (DISTINCT).
--       Demo:     document 2 (ф. 1201, оп. 3, спр. 112, арк. 4) → requests 1, 9.
--
-- CANDIDATES FOR 09_index_experiment.sql
--   Q2 and Q3 look rows up by foreign keys that have NO index in the schema
--   (findings.response_id, events.object_id, event_participants.event_id —
--   the primary key of event_participants starts with person_id, so it does
--   not help a lookup by event_id). Q1 filters on a rare status value.
-- =====================================================================


-- Q1. Archivist workload
SELECT e.employee_id,
       e.name                          AS archivist,
       COUNT(r.request_id)             AS open_requests,
       MIN(r.date_of_request)          AS oldest_open_request,
       CURRENT_DATE - MIN(r.date_of_request) AS oldest_waiting_days
FROM employees e
LEFT JOIN requests r
       ON r.assigned_to = e.employee_id
      AND r.status = 'in progress'
WHERE e.position = 'archivist'
GROUP BY e.employee_id, e.name
ORDER BY open_requests DESC, oldest_open_request;


-- Q2. Evidence behind the final issued response
WITH final_response AS (
    SELECT response_id, request_id, version_number, result, issued_at
    FROM responses
    WHERE request_id = 1                                  -- parameter
      AND issued_at IS NOT NULL
    ORDER BY version_number DESC
    LIMIT 1
)
SELECT fr.request_id,
       fr.version_number,
       fr.issued_at,
       d.document_id,
       format('ф. %s, оп. %s, спр. %s, арк. %s',
              d.fond_number, d.inventory_number, d.file_number, d.sheet_number) AS archival_reference,
       d.document_date,
       d.competent_authority,
       p.name                          AS signed_by,
       ev.event_type,
       ev.event_date
FROM final_response fr
JOIN findings  f  ON f.response_id = fr.response_id
JOIN documents d  ON d.document_id = f.document_id
JOIN events    ev ON ev.event_id   = d.event_id
JOIN people    p  ON p.person_id   = d.signed_by
ORDER BY d.document_id;


-- Q3. Transaction history of a property
SELECT ev.event_id,
       ev.event_date,
       ev.event_type,
       ev.price,
       string_agg(p.name || ' (' || ep.role || ')', ', ' ORDER BY p.name) AS participants,
       (SELECT COUNT(*) FROM documents d WHERE d.event_id = ev.event_id)   AS documents_in_archive
FROM events ev
JOIN event_participants ep ON ep.event_id = ev.event_id
JOIN people             p  ON p.person_id = ep.person_id
WHERE ev.object_id = 1                                    -- parameter
GROUP BY ev.event_id
ORDER BY ev.event_date;


-- Q4. Search outcome by transaction type
WITH final_responses AS (
    SELECT DISTINCT ON (request_id)                       -- latest issued version per request
           request_id, result, issued_at
    FROM responses
    WHERE issued_at IS NOT NULL
    ORDER BY request_id, version_number DESC
)
SELECT r.event_type,
       COUNT(*)                                            AS finished_requests,
       COUNT(*) FILTER (WHERE fr.result = 'found')         AS found,
       COUNT(*) FILTER (WHERE fr.result = 'not found')     AS not_found,
       ROUND(100.0 * COUNT(*) FILTER (WHERE fr.result = 'found') / COUNT(*), 1) AS found_pct,
       ROUND(AVG(fr.issued_at - r.date_of_request), 1)     AS avg_days_to_final_response
FROM requests r
JOIN final_responses fr ON fr.request_id = r.request_id
GROUP BY r.event_type
ORDER BY r.event_type;


-- Q5. Documents reused across requests
SELECT d.document_id,
       format('ф. %s, оп. %s, спр. %s, арк. %s',
              d.fond_number, d.inventory_number, d.file_number, d.sheet_number) AS archival_reference,
       ev.event_type,
       o.address,
       COUNT(DISTINCT f.request_id)    AS requests_supported,
       string_agg(DISTINCT f.request_id::text, ', ') AS request_ids
FROM findings  f
JOIN documents d  ON d.document_id = f.document_id
JOIN events    ev ON ev.event_id   = d.event_id
JOIN objects   o  ON o.object_id   = ev.object_id
WHERE f.response_id IS NOT NULL                           -- only documents used in a response
GROUP BY d.document_id, ev.event_id, o.object_id
HAVING COUNT(DISTINCT f.request_id) > 1
ORDER BY requests_supported DESC, d.document_id
LIMIT 20;                                                 -- bulk data has many such documents
