-- where writer "-- parameter" values can be changed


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
       'ф. ' || d.fond_number || ', оп. ' || d.inventory_number ||
       ', спр. ' || d.file_number || ', арк. ' || d.sheet_number AS archival_reference,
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
       STRING_AGG(p.name || ' (' || ep.role || ')', ', ' ORDER BY p.name) AS participants,
       (SELECT COUNT(*) FROM documents d WHERE d.event_id = ev.event_id)   AS documents_in_archive
FROM events ev
JOIN event_participants ep ON ep.event_id = ev.event_id
JOIN people             p  ON p.person_id = ep.person_id
WHERE ev.object_id = 1                                    -- parameter
GROUP BY ev.event_id, ev.event_date, ev.event_type, ev.price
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
WITH used_documents AS (
    SELECT DISTINCT document_id, request_id               -- one row per document–request pair
    FROM findings
    WHERE response_id IS NOT NULL                         -- only documents used in a response
)
SELECT d.document_id,
       'ф. ' || d.fond_number || ', оп. ' || d.inventory_number ||
       ', спр. ' || d.file_number || ', арк. ' || d.sheet_number AS archival_reference,
       ev.event_type,
       o.address,
       COUNT(*)                        AS requests_supported,
       STRING_AGG(u.request_id::text, ', ' ORDER BY u.request_id) AS request_ids
FROM used_documents u
JOIN documents d  ON d.document_id = u.document_id
JOIN events    ev ON ev.event_id   = d.event_id
JOIN objects   o  ON o.object_id   = ev.object_id
GROUP BY d.document_id, d.fond_number, d.inventory_number, d.file_number, d.sheet_number,
         ev.event_type, o.address
HAVING COUNT(*) > 1
ORDER BY requests_supported DESC, d.document_id
LIMIT 20;                                                 -- bulk data has many such documents
