-- щоб файл можна було запускати повторно: прибираємо індекси з минулого запуску
DROP INDEX IF EXISTS findings_response_id_idx;
DROP INDEX IF EXISTS events_object_id_idx;
DROP INDEX IF EXISTS event_participants_event_id_idx;
DROP INDEX IF EXISTS documents_event_id_idx;

-- вимикаємо паралельні воркери, щоб плани було легше читати і порівнювати
SET max_parallel_workers_per_gather = 0;

-- свіжа статистика для планувальника
VACUUM ANALYZE;

\echo '--- Кількість рядків'
SELECT 'findings' AS table_name, COUNT(*) FROM findings
UNION ALL SELECT 'responses',          COUNT(*) FROM responses
UNION ALL SELECT 'documents',          COUNT(*) FROM documents
UNION ALL SELECT 'events',             COUNT(*) FROM events
UNION ALL SELECT 'event_participants', COUNT(*) FROM event_participants
UNION ALL SELECT 'people',             COUNT(*) FROM people;


-- ---------- ДО: без індексів ----------

\echo '--- Q2 ДО'
-- очікуємо Seq Scan on findings: переглядає всі ~250 тис. рядків, щоб знайти 1
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
WITH final_response AS (
    SELECT response_id, request_id, version_number, issued_at
    FROM responses
    WHERE request_id = 3 AND issued_at IS NOT NULL
    ORDER BY version_number DESC
    LIMIT 1
)
SELECT fr.request_id, fr.version_number, d.document_id,
       'ф. ' || d.fond_number || ', оп. ' || d.inventory_number ||
       ', спр. ' || d.file_number || ', арк. ' || d.sheet_number AS archival_reference,
       p.name AS signed_by, ev.event_type, ev.event_date
FROM final_response fr
JOIN findings  f  ON f.response_id = fr.response_id
JOIN documents d  ON d.document_id = f.document_id
JOIN events    ev ON ev.event_id   = d.event_id
JOIN people    p  ON p.person_id   = d.signed_by
ORDER BY d.document_id;

\echo '--- Q3 ДО'
-- очікуємо Seq Scan on events і on event_participants,
-- а ще Seq Scan on documents у SubPlan, який повторюється для кожної угоди
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT ev.event_id, ev.event_date, ev.event_type, ev.price,
       string_agg(p.name || ' (' || ep.role || ')', ', ' ORDER BY p.name) AS participants,
       (SELECT COUNT(*) FROM documents d WHERE d.event_id = ev.event_id) AS documents_in_archive
FROM events ev
JOIN event_participants ep ON ep.event_id = ev.event_id
JOIN people             p  ON p.person_id = ep.person_id
WHERE ev.object_id = 6
GROUP BY ev.event_id
ORDER BY ev.event_date;

-- зберігаємо результати, щоб потім перевірити, що з індексами вони ті самі
CREATE TEMP TABLE q2_before AS
WITH final_response AS (
    SELECT response_id, request_id, version_number
    FROM responses
    WHERE request_id = 3 AND issued_at IS NOT NULL
    ORDER BY version_number DESC
    LIMIT 1
)
SELECT fr.request_id, fr.version_number, f.document_id
FROM final_response fr
JOIN findings f ON f.response_id = fr.response_id;

CREATE TEMP TABLE q3_before AS
SELECT ev.event_id,
       string_agg(p.name || ' (' || ep.role || ')', ', ' ORDER BY p.name) AS participants,
       (SELECT COUNT(*) FROM documents d WHERE d.event_id = ev.event_id) AS documents_in_archive
FROM events ev
JOIN event_participants ep ON ep.event_id = ev.event_id
JOIN people             p  ON p.person_id = ep.person_id
WHERE ev.object_id = 6
GROUP BY ev.event_id;


-- ---------- Зміна: додаємо індекси ----------

\echo '--- Створюємо індекси'
-- для Q2: пошук findings за відповіддю
CREATE INDEX findings_response_id_idx ON findings (response_id);

-- для Q3: угоди об'єкта, учасники угоди, документи угоди
-- (PK event_participants = (person_id, event_id) починається з person_id,
--  тому для пошуку за event_id він не допомагає)
CREATE INDEX events_object_id_idx            ON events (object_id);
CREATE INDEX event_participants_event_id_idx ON event_participants (event_id);
CREATE INDEX documents_event_id_idx          ON documents (event_id);

ANALYZE findings, events, event_participants, documents;


-- ---------- ПІСЛЯ: з індексами ----------

\echo '--- Q2 ПІСЛЯ'
-- очікуємо Index Scan using findings_response_id_idx
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
WITH final_response AS (
    SELECT response_id, request_id, version_number, issued_at
    FROM responses
    WHERE request_id = 3 AND issued_at IS NOT NULL
    ORDER BY version_number DESC
    LIMIT 1
)
SELECT fr.request_id, fr.version_number, d.document_id,
       'ф. ' || d.fond_number || ', оп. ' || d.inventory_number ||
       ', спр. ' || d.file_number || ', арк. ' || d.sheet_number AS archival_reference,
       p.name AS signed_by, ev.event_type, ev.event_date
FROM final_response fr
JOIN findings  f  ON f.response_id = fr.response_id
JOIN documents d  ON d.document_id = f.document_id
JOIN events    ev ON ev.event_id   = d.event_id
JOIN people    p  ON p.person_id   = d.signed_by
ORDER BY d.document_id;

\echo '--- Q3 ПІСЛЯ'
-- очікуємо індексні проходи замість трьох Seq Scan
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT ev.event_id, ev.event_date, ev.event_type, ev.price,
       string_agg(p.name || ' (' || ep.role || ')', ', ' ORDER BY p.name) AS participants,
       (SELECT COUNT(*) FROM documents d WHERE d.event_id = ev.event_id) AS documents_in_archive
FROM events ev
JOIN event_participants ep ON ep.event_id = ev.event_id
JOIN people             p  ON p.person_id = ep.person_id
WHERE ev.object_id = 6
GROUP BY ev.event_id
ORDER BY ev.event_date;


-- ---------- Результати ті самі? ----------

\echo '--- Різниця в результатах (має бути 0 і 0)'
-- рядки, які є тільки до або тільки після
SELECT 'Q2' AS query, COUNT(*) AS different_rows FROM (
    (SELECT * FROM q2_before
     EXCEPT
     SELECT fr.request_id, fr.version_number, f.document_id
     FROM (SELECT response_id, request_id, version_number
           FROM responses
           WHERE request_id = 3 AND issued_at IS NOT NULL
           ORDER BY version_number DESC LIMIT 1) fr
     JOIN findings f ON f.response_id = fr.response_id)
    UNION ALL
    (SELECT fr.request_id, fr.version_number, f.document_id
     FROM (SELECT response_id, request_id, version_number
           FROM responses
           WHERE request_id = 3 AND issued_at IS NOT NULL
           ORDER BY version_number DESC LIMIT 1) fr
     JOIN findings f ON f.response_id = fr.response_id
     EXCEPT
     SELECT * FROM q2_before)
) diff
UNION ALL
SELECT 'Q3', COUNT(*) FROM (
    (SELECT * FROM q3_before
     EXCEPT
     SELECT ev.event_id,
            string_agg(p.name || ' (' || ep.role || ')', ', ' ORDER BY p.name),
            (SELECT COUNT(*) FROM documents d WHERE d.event_id = ev.event_id)
     FROM events ev
     JOIN event_participants ep ON ep.event_id = ev.event_id
     JOIN people             p  ON p.person_id = ep.person_id
     WHERE ev.object_id = 6
     GROUP BY ev.event_id)
    UNION ALL
    (SELECT ev.event_id,
            string_agg(p.name || ' (' || ep.role || ')', ', ' ORDER BY p.name),
            (SELECT COUNT(*) FROM documents d WHERE d.event_id = ev.event_id)
     FROM events ev
     JOIN event_participants ep ON ep.event_id = ev.event_id
     JOIN people             p  ON p.person_id = ep.person_id
     WHERE ev.object_id = 6
     GROUP BY ev.event_id
     EXCEPT
     SELECT * FROM q3_before)
) diff;


-- ---------- Ціна індексів ----------

\echo '--- Розмір нових індексів і самих таблиць'
SELECT indexrelid::regclass                         AS index_name,
       indrelid::regclass                           AS table_name,
       pg_size_pretty(pg_relation_size(indexrelid)) AS index_size,
       pg_size_pretty(pg_relation_size(indrelid))   AS table_size
FROM pg_index
WHERE indexrelid::regclass::text IN ('findings_response_id_idx', 'events_object_id_idx',
                                     'event_participants_event_id_idx', 'documents_event_id_idx');

\echo '--- Вставка 10 000 findings з індексом (потім ROLLBACK)'
-- кожен новий рядок тепер треба додати і в таблицю, і в індекс
BEGIN;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
INSERT INTO findings (request_id, document_id, employee_id, note)
SELECT g, g, 11, 'test' FROM generate_series(1, 10000) AS g;
ROLLBACK;

\echo '--- Та сама вставка без індексу findings_response_id_idx (потім ROLLBACK)'
-- DROP INDEX теж відкочується разом з ROLLBACK
BEGIN;
DROP INDEX findings_response_id_idx;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
INSERT INTO findings (request_id, document_id, employee_id, note)
SELECT g, g, 11, 'test' FROM generate_series(1, 10000) AS g;
ROLLBACK;

RESET max_parallel_workers_per_gather;
-- індекси залишаються в базі