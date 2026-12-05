--
-- TARGET SIZES (edit the numbers in the generation_params table below)
--   people              100 000
--   employees                60   (fixed, see ID layout)
--   objects              50 000
--   events              150 000
--   event_participants  300 000   (2 per event)
--   documents           165 000   (1 per event + 15 000 second documents)
--   requests            100 000
--   responses           ~95 000   (version 1 + ~5 % corrections + drafts)
--   findings           ~250 000   (1–4 per request)
--
-- ID LAYOUT (IDs are computed by formula, so tables can reference each other)
--   people     1–50   notaries (sign documents), 51+ applicants and participants
--   employees  1–10   intake workers, 11–50 archivists, 51–60 reviewers
--   documents  document N describes event N (N <= n_events);
--              documents above n_events are a second document for a random event
--   documents  notary office k = N % 50 → fond 1001+k, notary person 1+k
--
-- ARCHIVAL REFERENCE (fond, inventory, file, sheet) — why it is always unique
--   For document N: k = N % 50, q = N / 50 (integer division).
--   fond = 1001 + k, inventory = 1 + q / 200, file = 1 + (q / 10) % 20,
--   sheet = 1 + (q % 10) * 7. The pair (k, q) identifies N, and q is fully
--   recoverable from (inventory, file, sheet), so no two documents collide.
--
-- DISTRIBUTIONS (chosen so that the index experiment is interpretable)
--   object type     60 % apartment, 25 % house, 10 % land plot, 5 % garage
--   event type      50 % sale, 20 % gift, 25 % inheritance, 5 % exchange
--   events/object   mild skew toward low object IDs: median 3, max ~19,
--                   ~6 % of objects have no transactions at all
--   request status  90 % finished, 7 % in progress, 3 % created
--                   (open requests are rare → selective filter on status)
--   request target  80 % ask about an existing transaction type of the object,
--                   20 % ask about a different type (often → 'not found')
--   archivist load  skewed: low archivist IDs get more requests
--   result          'found' only if the object really has a transaction of
--                   the requested type (same process rule as in the demo data)
--
-- REPRODUCIBILITY
--   setseed() plus disabled parallel workers → the same data on every run,
--   so before/after measurements always compare identical data.
--
-- CONVENTIONS
--   * IDs are inserted explicitly (OVERRIDING SYSTEM VALUE); at the end the
--     identity sequences are moved past the max ID (setval), so ordinary
--     INSERTs without an ID still work afterwards.
--   * The whole generation runs in one transaction: on any error nothing
--     is left half-filled.
--   * Temporary helper tables/functions (pg_temp) disappear when the
--     session ends.
-- =====================================================================

BEGIN;

SELECT setseed(0.42);

-- Generation parameters generation_params
CREATE TEMP TABLE generation_params AS
SELECT 100000 AS n_people,
       50000  AS n_objects,
       150000 AS n_events,
       15000  AS n_extra_documents,
       100000 AS n_requests;


-- Helper: random integer in [lo, hi]
       CREATE FUNCTION pg_temp.rand_int(lo int, hi int) 
              RETURNS int
              LANGUAGE sql VOLATILE AS 
       $$
       SELECT lo + floor(random() * (hi - lo + 1))::int
       $$;


-- Helper: random Ukrainian full name (surname, first name, patronymic)
       CREATE FUNCTION pg_temp.random_name() 
              RETURNS text
              LANGUAGE sql VOLATILE AS 
       $$
       SELECT (ARRAY['Коваленко','Шевчук','Бондар','Ткаченко','Мельник','Кравець','Поліщук','Бойко',
                     'Лисенко','Руденко','Савченко','Гончар','Олійник','Марченко','Кравчук','Мороз',
                     'Литвин','Гнатюк','Остапенко','Зінченко','Петренко','Іваненко','Савчук','Дорошенко',
                     'Захарченко','Ярошенко','Гриценко','Шевченко','Бондаренко','Романюк'])[pg_temp.rand_int(1, 30)]
              || ' ' ||
              CASE WHEN random() < 0.5 THEN -- 50% for man and woman
                     (ARRAY['Олександр','Андрій','Сергій','Петро','Іван','Дмитро','Юрій','Олег',
                            'Василь','Микола','Віктор','Тарас','Максим','Ігор','Богдан'])[pg_temp.rand_int(1, 15)]
                     || ' ' ||
                     (ARRAY['Іванович','Петрович','Миколайович','Олександрович','Андрійович',
                            'Сергійович','Васильович','Степанович','Олегович','Богданович'])[pg_temp.rand_int(1, 10)]
              ELSE
                     (ARRAY['Марія','Олена','Ірина','Наталія','Тетяна','Галина','Оксана','Людмила',
                            'Ніна','Ольга','Лариса','Алла','Світлана','Катерина','Юлія'])[pg_temp.rand_int(1, 15)]
                     || ' ' ||
                     (ARRAY['Іванівна','Петрівна','Миколаївна','Олександрівна','Андріївна',
                            'Сергіївна','Василівна','Степанівна','Олегівна','Богданівна'])[pg_temp.rand_int(1, 10)]
              END
       $$;




-- people and employees
       INSERT INTO people (person_id, name) OVERRIDING SYSTEM VALUE
       SELECT g, pg_temp.random_name()
       FROM generation_params, generate_series(1, n_people) AS g;


       INSERT INTO employees (employee_id, name, position) OVERRIDING SYSTEM VALUE
       SELECT g,
              pg_temp.random_name(),
              CASE WHEN g <= 10 THEN 'intake worker'
                   WHEN g <= 50 THEN 'archivist'
                   ELSE 'reviewer' END
       FROM generate_series(1, 60) AS g;


-- Objects
WITH o AS MATERIALIZED (
    SELECT g,
           CASE WHEN r < 0.60 THEN 'apartment'
                WHEN r < 0.85 THEN 'house'
                WHEN r < 0.95 THEN 'land plot'
                ELSE 'garage' END AS t
    FROM (SELECT g, random() AS r
          FROM generation_params, generate_series(1, n_objects) AS g) As s)
INSERT INTO objects (object_id, name, address, object_type, area_m2) OVERRIDING SYSTEM VALUE
SELECT g,
       CASE t WHEN 'apartment' THEN 'Квартира'
              WHEN 'house'     THEN 'Будинок'
              WHEN 'land plot' THEN 'Земельна ділянка'
              ELSE 'Гараж' END || ' №' || g,
       'м. ' || (ARRAY['Київ','Бровари','Бориспіль','Біла Церква',
                       'Ірпінь','Фастів','Обухів','Вишгород'])[pg_temp.rand_int(1, 8)]
             || ', вул. ' || (ARRAY['Садова','Лісова','Шевченка','Франка','Миру',
                                    'Центральна','Набережна','Соборна','Вишнева','Польова'])[pg_temp.rand_int(1, 10)]
             || ', ' || pg_temp.rand_int(1, 150)
             || CASE WHEN t = 'apartment' THEN ', кв. ' || pg_temp.rand_int(1, 200) ELSE '' END,
       t,
       CASE t WHEN 'apartment' THEN pg_temp.rand_int(25, 120)
              WHEN 'house'     THEN pg_temp.rand_int(60, 300)
              WHEN 'garage'    THEN pg_temp.rand_int(12, 30)
              ELSE CASE WHEN random() < 0.5 THEN NULL               -- land plot: area often unknown
                        ELSE pg_temp.rand_int(300, 2500) END
       END
FROM o;


-- Events (transactions)
WITH ev AS MATERIALIZED (
    SELECT g, random() AS r, n_objects
    FROM generation_params, generate_series(1, n_events) AS g
)
INSERT INTO events (event_id, event_type, event_date, price, object_id) OVERRIDING SYSTEM VALUE
SELECT g,
       (CASE WHEN r < 0.50 THEN 'sale'
             WHEN r < 0.70 THEN 'gift'
             WHEN r < 0.95 THEN 'inheritance'
             ELSE 'exchange' END)::event_type,
       DATE '1950-01-01' + pg_temp.rand_int(0, DATE '2020-12-31' - DATE '1950-01-01'),
       pg_temp.rand_int(1000, 200000),
       1 + floor(n_objects * power(random(), 1.2))::int          -- mild skew toward low object IDs
FROM ev;



-- Event participants: two different people per event
WITH e AS MATERIALIZED (
    SELECT event_id, event_type,
           51 + floor(random() * (n_people - 50))::int AS p1,
           n_people - 50 AS m
    FROM events, generation_params
), pairs AS MATERIALIZED (
    SELECT event_id, event_type, p1,
           51 + ((p1 - 51) + 1 + floor(random() * (m - 1))::int) % m AS p2  -- offset 1..m-1 → never equals p1
    FROM e
)
INSERT INTO event_participants (person_id, event_id, role)
SELECT p1, event_id,
       CASE event_type WHEN 'sale' THEN 'seller' WHEN 'gift' THEN 'donor'
                       WHEN 'inheritance' THEN 'testator' ELSE 'party' END
FROM pairs
UNION ALL
SELECT p2, event_id,
       CASE event_type WHEN 'sale' THEN 'buyer' WHEN 'gift' THEN 'donee'
                       WHEN 'inheritance' THEN 'heir' ELSE 'party' END
FROM pairs;


-- Documents (archival reference formula: see header)
WITH d AS MATERIALIZED (
    SELECT g AS document_id,
           CASE WHEN g <= n_events THEN g
                ELSE pg_temp.rand_int(1, n_events) END AS event_id   -- extra = second document
    FROM generation_params, generate_series(1, n_events + n_extra_documents) AS g
)
INSERT INTO documents (document_id, document_date, event_id, signed_by, signatory_position,
                       competent_authority, fond_number, inventory_number, file_number, sheet_number)
OVERRIDING SYSTEM VALUE
SELECT d.document_id,
       e.event_date,
       d.event_id,
       1 + d.document_id % 50,                                       -- notary of the office
       'державний нотаріус',
       'Державна нотаріальна контора № ' || (1 + d.document_id % 50),
       1001 + d.document_id % 50,                                    -- fond
       1 + (d.document_id / 50) / 200,                               -- inventory
       1 + ((d.document_id / 50) / 10) % 20,                         -- file
       1 + ((d.document_id / 50) % 10) * 7                           -- sheet
FROM d
JOIN events e ON e.event_id = d.event_id;




-- Requests: each is based on a random existing transaction (source event)
       CREATE TEMP TABLE request_plan AS
       SELECT g                             AS request_id,
              pg_temp.rand_int(1, n_events) AS src_event,
              random() < 0.8                AS same_type,
              (CASE WHEN random() < 0.90 THEN 'finished'
              WHEN random() < 0.70 THEN 'in progress'                 -- 0.10 * 0.70 = 7 %
              ELSE 'created' END)::status_type AS status
       FROM generation_params, generate_series(1, n_requests) AS g;

       INSERT INTO requests (request_id, date_of_request, requester_id, event_type, object_id,
                            status, registered_by, assigned_to)
       OVERRIDING SYSTEM VALUE
       SELECT p.request_id,
              CURRENT_DATE - CASE p.status WHEN 'finished'    THEN pg_temp.rand_int(30, 2000)
                                          WHEN 'in progress' THEN pg_temp.rand_int(1, 60)
                                          ELSE pg_temp.rand_int(0, 14) END,
              pg_temp.rand_int(51, n_people),
              CASE WHEN p.same_type THEN e.event_type
              ELSE (CASE e.event_type WHEN 'sale' THEN 'gift' WHEN 'gift' THEN 'sale'
                                          WHEN 'inheritance' THEN 'exchange'
                                          ELSE 'inheritance' END)::event_type END,
              e.object_id,
              p.status,
              pg_temp.rand_int(1, 10),                                      -- intake worker
              CASE WHEN p.status = 'created' THEN NULL
              ELSE 11 + floor(40 * power(random(), 1.5))::int END      -- archivist, skewed load
       FROM request_plan p
       CROSS JOIN generation_params
       JOIN events e ON e.event_id = p.src_event;


-- Matching document per request: object AND transaction type must match
       CREATE TEMP TABLE request_match AS
       SELECT r.request_id, MIN(d.document_id) AS match_doc
       FROM requests r
       JOIN events e    ON e.object_id = r.object_id AND e.event_type = r.event_type
       JOIN documents d ON d.event_id = e.event_id
       WHERE r.status <> 'created'
       GROUP BY r.request_id;


-- Responses, version 1: issued for finished requests, draft for ~30 % of open ones
       INSERT INTO responses (request_id, version_number, response_text, result, reviewed_by, issued_at)
       SELECT r.request_id,
              1,
              'Архівна довідка за запитом № ' || r.request_id ||
              CASE WHEN m.match_doc IS NOT NULL THEN ': відомості про угоду знайдено.'
              ELSE ': документів не виявлено.' END,
              (CASE WHEN m.match_doc IS NOT NULL THEN 'found' ELSE 'not found' END)::result_type,
              CASE WHEN r.status = 'finished' THEN pg_temp.rand_int(51, 60) END,
              CASE WHEN r.status = 'finished'
              THEN LEAST(r.date_of_request + pg_temp.rand_int(1, 30), CURRENT_DATE) END
       FROM requests r
       LEFT JOIN request_match m USING (request_id)
       WHERE r.status = 'finished'
       OR (r.status = 'in progress' AND random() < 0.3)
       ORDER BY r.request_id;

-- Responses, version 2: corrections for ~5 % of issued responses
       INSERT INTO responses (request_id, version_number, response_text, result, reviewed_by, issued_at)
       SELECT request_id,
              2,
              'Виправлена архівна довідка за запитом № ' || request_id || '.',
              result,
              pg_temp.rand_int(51, 60),
              LEAST(issued_at + pg_temp.rand_int(1, 20), CURRENT_DATE)
       FROM responses
       WHERE version_number = 1
       AND issued_at IS NOT NULL
       AND random() < 0.05
       ORDER BY request_id;


-- Findings: matching document, linked to every issued version (one row per version)
INSERT INTO findings (request_id, document_id, employee_id, response_id, note)
SELECT r.request_id, m.match_doc, r.assigned_to, rs.response_id,
       'Об''єкт і тип угоди збігаються'
FROM requests r
JOIN request_match m USING (request_id)
JOIN responses rs    ON rs.request_id = r.request_id AND rs.issued_at IS NOT NULL;

-- Findings: matching document already found, response not issued yet
INSERT INTO findings (request_id, document_id, employee_id, response_id, note)
SELECT r.request_id, m.match_doc, r.assigned_to, NULL,
       'Об''єкт і тип угоди збігаються'
FROM requests r
JOIN request_match m USING (request_id)
WHERE r.status = 'in progress';

-- Findings: examined but not used (0–3 per request, at least 1 if nothing matched)
       INSERT INTO findings (request_id, document_id, employee_id, response_id, note)
       SELECT r.request_id,
              pg_temp.rand_int(1, n_events + n_extra_documents),
              r.assigned_to,
              NULL,
              'Переглянуто, не відповідає запиту'
       FROM requests r
       CROSS JOIN generation_params
       LEFT JOIN request_match m USING (request_id)
       CROSS JOIN LATERAL generate_series(
       1, pg_temp.rand_int(0, 3) + CASE WHEN m.match_doc IS NULL THEN 1 ELSE 0 END) AS k
       WHERE r.status <> 'created';




-- Move insetrt index past explicitly inserted IDs
SELECT setval(pg_get_serial_sequence('people',    'person_id'),   (SELECT MAX(person_id)   FROM people))    AS people_seq,
       setval(pg_get_serial_sequence('employees', 'employee_id'), (SELECT MAX(employee_id) FROM employees)) AS employees_seq,
       setval(pg_get_serial_sequence('objects',   'object_id'),   (SELECT MAX(object_id)   FROM objects))   AS objects_seq,
       setval(pg_get_serial_sequence('events',    'event_id'),    (SELECT MAX(event_id)    FROM events))    AS events_seq,
       setval(pg_get_serial_sequence('documents', 'document_id'), (SELECT MAX(document_id) FROM documents)) AS documents_seq,
       setval(pg_get_serial_sequence('requests',  'request_id'),  (SELECT MAX(request_id)  FROM requests))  AS requests_seq;

COMMIT;


-- Refresh planner statistics after the bulk load
ANALYZE;


-- Row counts
SELECT 'people' AS table_name, COUNT(*) FROM people
UNION ALL SELECT 'employees',          COUNT(*) FROM employees
UNION ALL SELECT 'objects',            COUNT(*) FROM objects
UNION ALL SELECT 'events',             COUNT(*) FROM events
UNION ALL SELECT 'event_participants', COUNT(*) FROM event_participants
UNION ALL SELECT 'documents',          COUNT(*) FROM documents
UNION ALL SELECT 'requests',           COUNT(*) FROM requests
UNION ALL SELECT 'responses',          COUNT(*) FROM responses
UNION ALL SELECT 'findings',           COUNT(*) FROM findings;