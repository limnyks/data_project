-- ДАНІ ЗГЕНЕРОВАНІ ЗА ДОПОМОГОЮ AI

BEGIN;

-- Parameters
CREATE TEMP TABLE generation_params AS
SELECT 100000 AS n_people,
       50000  AS n_objects,
       100000 AS n_requests;


-- Name parts
       CREATE TEMP TABLE surnames (i integer, surname text);
       INSERT INTO surnames VALUES
       (0, 'Коваленко'),    (1, 'Шевчук'),      (2, 'Бондар'),         (3, 'Ткаченко'),       (4, 'Мельник'),
       (5, 'Кравець'),      (6, 'Поліщук'),     (7, 'Бойко'),          (8, 'Лисенко'),        (9, 'Руденко'),
       (10,'Савченко'),     (11,'Гончар'),      (12,'Олійник'),        (13,'Марченко'),       (14,'Кравчук'),
       (15,'Мороз'),        (16,'Литвин'),      (17,'Гнатюк'),         (18,'Остапенко'),      (19,'Зінченко'),
       (20,'Петренко'),     (21,'Іваненко'),    (22,'Савчук'),         (23,'Дорошенко'),      (24,'Захарченко'),
       (25,'Ярошенко'),     (26,'Гриценко'),    (27,'Шевченко'),       (28,'Бондаренко'),     (29,'Романюк'),
       (30,'Ковальчук');

       CREATE TEMP TABLE first_names (gender integer, i integer, first_name text);
       INSERT INTO first_names VALUES
       -- male
       (0,0, 'Олександр'),  (0,1, 'Андрій'),    (0,2, 'Сергій'),       (0,3, 'Петро'),        (0,4, 'Іван'),
       (0,5, 'Дмитро'),     (0,6, 'Юрій'),      (0,7, 'Олег'),         (0,8, 'Василь'),       (0,9, 'Микола'),
       (0,10,'Віктор'),     (0,11,'Тарас'),     (0,12,'Максим'),       (0,13,'Ігор'),         (0,14,'Богдан'),
       (0,15,'Павло'),      (0,16,'Роман'),
       -- female
       (1,0, 'Марія'),      (1,1, 'Олена'),     (1,2, 'Ірина'),        (1,3, 'Наталія'),      (1,4, 'Тетяна'),
       (1,5, 'Галина'),     (1,6, 'Оксана'),    (1,7, 'Людмила'),      (1,8, 'Ніна'),         (1,9, 'Ольга'),
       (1,10,'Лариса'),     (1,11,'Алла'),      (1,12,'Світлана'),     (1,13,'Катерина'),     (1,14,'Юлія'),
       (1,15,'Віра'),       (1,16,'Ганна');

       CREATE TEMP TABLE patronymics (gender integer, i integer, patronymic text);
       INSERT INTO patronymics VALUES
       -- male
       (0,0, 'Іванович'),   (0,1, 'Петрович'),   (0,2, 'Миколайович'), (0,3,'Олександрович'), (0,4,'Андрійович'),
       (0,5, 'Сергійович'), (0,6, 'Васильович'), (0,7, 'Степанович'),  (0,8,'Олегович'),      (0,9,'Богданович'),
       (0,10,'Павлович'),   (0,11,'Романович'),  (0,12,'Дмитрович'),
       -- female
       (1,0, 'Іванівна'),   (1,1, 'Петрівна'),   (1,2, 'Миколаївна'),  (1,3,'Олександрівна'), (1,4,'Андріївна'),
       (1,5, 'Сергіївна'),  (1,6, 'Василівна'),  (1,7, 'Степанівна'),  (1,8,'Олегівна'),      (1,9,'Богданівна'),
       (1,10,'Павлівна'),    (1,11,'Романівна'),  (1,12,'Дмитрівна');


-- Address parts
       CREATE TEMP TABLE cities (i integer, city text);
       INSERT INTO cities VALUES
       (0,'Київ'),     (1,'Бровари'),  (2,'Бориспіль'), (3,'Біла Церква'),
       (4,'Ірпінь'),   (5,'Фастів'),   (6,'Обухів');

       CREATE TEMP TABLE streets (i integer, street text);
       INSERT INTO streets VALUES
       (0,'Садова'),    (1,'Лісова'),  (2,'Шевченка'),  (3,'Франка'),   (4,'Миру'),    (5,'Центральна'),
       (6,'Набережна'), (7,'Соборна'), (8,'Вишнева'),   (9,'Польова'),  (10,'Зелена');

------------------

-- people
       INSERT INTO people (name)
       SELECT s.surname || ' ' || f.first_name || ' ' || pt.patronymic
       FROM generation_params
       CROSS JOIN generate_series(1, n_people) AS g
       JOIN surnames    s  ON s.i = g % 31                            -- mod 31
       JOIN first_names f  ON f.gender = g % 2  AND f.i = g % 17      -- mod 17
       JOIN patronymics pt ON pt.gender = g % 2 AND pt.i = g % 13     -- mod 13
       ORDER BY g;



-- employees
       INSERT INTO employees (name, position)
       SELECT s.surname || ' ' || f.first_name || ' ' || pt.patronymic,
              CASE WHEN g <= 10 THEN 'intake worker'                  -- 10 intake workers
              WHEN g <= 50 THEN 'archivist'                      -- 40 archivists
              ELSE 'reviewer' END                                -- 10 reviewers
       FROM generate_series(1, 60) AS g
       JOIN surnames    as s  ON s.i = g % 31                         -- mod 31
       JOIN first_names as f  ON f.gender = g % 2 AND f.i = g % 17    -- mod 17
       JOIN patronymics as pt ON pt.gender = g % 2 AND pt.i = g % 13  -- mod 13
       ORDER BY g;



-- objects
       WITH o AS (
       SELECT g,
              CASE WHEN g % 20 < 12 THEN 'apartment'         -- apartment  ( 0  - 11 )
                     WHEN g % 20 < 17 THEN 'house'           -- house      ( 12 - 16 )
                     WHEN g % 20 < 19 THEN 'land plot'       -- land plot  ( 17 - 18 )
                     ELSE 'garage' END AS t                  -- garage     ( 19 - 20 )
       FROM generation_params
       CROSS JOIN generate_series(1, n_objects) AS g
       )
       INSERT INTO objects (name, address, object_type, area_m2)
       SELECT CASE o.t WHEN 'apartment' THEN 'Квартира'
                     WHEN 'house'     THEN 'Будинок'
                     WHEN 'land plot' THEN 'Земельна ділянка'
                     ELSE 'Гараж' END || ' №' || o.g,
              'м. ' || c.city || ', вул. ' || st.street || ', ' ||  (1 + o.g % 150)
              || CASE WHEN o.t = 'apartment' THEN ', кв. ' || (1 + o.g % 199) ELSE '' END,
              o.t,
              CASE o.t WHEN 'apartment' THEN 25 + o.g % 96        -- 25–120
                     WHEN 'house'     THEN 60 + o.g % 241         -- 60–300
                     WHEN 'garage'    THEN 12 + o.g % 19          -- 12–30
                     ELSE CASE WHEN o.g % 3 = 0 THEN NULL         -- land plot: area often unknown
                            ELSE 300 + o.g % 2201 END             -- 300–2500
              END
       FROM o
       JOIN cities  c  ON c.i  = o.g % 7         -- mod 7
       JOIN streets st ON st.i = o.g % 11        -- mod 11
       ORDER BY o.g;



-- events
       INSERT INTO events (event_type, event_date, price, object_id)
       SELECT (CASE WHEN (o.object_id + k * 3) % 20 < 10 THEN 'sale'
              WHEN (o.object_id + k * 3) % 20 < 14 THEN 'gift'
              WHEN (o.object_id + k * 3) % 20 < 19 THEN 'inheritance'
              ELSE 'exchange' END)::event_type,
              DATE '1940-01-01' + k * 3650 + o.object_id % 3650,      -- 3650 days ≈ 10 years.
              1000 + (o.object_id + k) % 199001,                      -- 1 000–200 000
              o.object_id
       FROM objects o
       CROSS JOIN generate_series(1, 6) AS k
       WHERE k <= o.object_id % 7
       ORDER BY k, o.object_id;


-- event participants
       INSERT INTO event_participants (person_id, event_id, role)
       SELECT 51 + e.event_id % (n_people - 50),                     -- first party: people 51+
              e.event_id,
              CASE e.event_type WHEN 'sale'        THEN 'seller'
                                WHEN 'gift'        THEN 'donor'
                                WHEN 'inheritance' THEN 'testator'
                                ELSE 'party' END
       FROM events e
       CROSS JOIN generation_params
       UNION ALL
       SELECT 51 + (e.event_id + 1) % (n_people - 50),               -- second party: the next person
              e.event_id,
              CASE e.event_type WHEN 'sale'        THEN 'buyer'
                                WHEN 'gift'        THEN 'donee'
                                WHEN 'inheritance' THEN 'heir'
                                ELSE 'party' END
       FROM events e
       CROSS JOIN generation_params;



-- documents
       WITH doc_plan AS (
       SELECT event_id, event_id AS n                                -- main document: n = event_id
       FROM events
       UNION ALL
       SELECT event_id, (SELECT COUNT(*) FROM events) + event_id / 10   -- second document
       FROM events
       WHERE event_id % 10 = 0                                       -- every 10th event
       )
       INSERT INTO documents (document_date, event_id, signed_by, signatory_position,
                              competent_authority, fond_number, inventory_number,
                              file_number, sheet_number)
       SELECT e.event_date,
              e.event_id,
              1 + dp.n % 50,                                         -- notary of the office (people 1–50)
              'державний нотаріус',
              'Державна нотаріальна контора № ' || (1 + dp.n % 50),
              1001 + dp.n % 50,                                      -- fond: one per office
              1 + (dp.n / 50) / 200,                                 -- inventory
              1 + ((dp.n / 50) / 10) % 20,                           -- file
              1 + ((dp.n / 50) % 10) * 7                             -- sheet
       FROM doc_plan dp
       JOIN events e ON e.event_id = dp.event_id
       ORDER BY dp.n;



-- requests
       WITH plan AS (
       SELECT g,
              1 + g % (SELECT COUNT(*) FROM events) AS src_event,    -- transaction the request is about
              g % 97 < 78 AS same_type,                              -- 80 % ask about the real type
              (CASE WHEN g % 101 < 91 THEN 'finished'                -- 90 %
                    WHEN g % 101 < 98 THEN 'in progress'             -- 7 %
                    ELSE 'created' END)::status_type AS status,      -- 3 %
              LEAST(g % 40, (g / 40) % 40) AS r                      -- 0–39, small values more often
       FROM generation_params
       CROSS JOIN generate_series(1, n_requests) AS g
       )
       INSERT INTO requests (date_of_request, requester_id, event_type, object_id,
                             status, registered_by, assigned_to)
       SELECT CURRENT_DATE - CASE p.status WHEN 'finished'    THEN 30 + p.g % 1971   -- 30–2000 days ago
                                           WHEN 'in progress' THEN 1 + p.g % 60      -- 1–60 days ago
                                           ELSE p.g % 15 END,                        -- 0–14 days ago
              51 + p.g % (n_people - 50),                            -- applicant: people 51+
              CASE WHEN p.same_type THEN e.event_type
                   ELSE (CASE e.event_type WHEN 'sale'        THEN 'gift'
                                           WHEN 'gift'        THEN 'sale'
                                           WHEN 'inheritance' THEN 'exchange'
                                           ELSE 'inheritance' END)::event_type END,
              e.object_id,
              p.status,
              1 + p.g % 10,                                          -- intake worker 1–10
              CASE WHEN p.status = 'created' THEN NULL               -- not assigned yet
                   ELSE 11 + p.r END                                 -- archivist 11–50
       FROM plan p
       CROSS JOIN generation_params
       JOIN events e ON e.event_id = p.src_event
       ORDER BY p.g;



-- request_match: matching document per request (object AND type must match)
       CREATE TEMP TABLE request_match AS
       SELECT r.request_id, MIN(d.document_id) AS match_doc
       FROM requests r
       JOIN events e    ON e.object_id = r.object_id AND e.event_type = r.event_type
       JOIN documents d ON d.event_id = e.event_id
       WHERE r.status <> 'created'
       GROUP BY r.request_id;



-- responses, version 1: issued for finished requests, draft for 2 in 7 open ones
       INSERT INTO responses (request_id, version_number, response_text, result, reviewed_by, issued_at)
       SELECT r.request_id,
              1,
              'Архівна довідка за запитом № ' || r.request_id ||
              CASE WHEN m.match_doc IS NOT NULL THEN ': відомості про угоду знайдено.'
                   ELSE ': документів не виявлено.' END,
              (CASE WHEN m.match_doc IS NOT NULL THEN 'found'
                    ELSE 'not found' END)::result_type,
              CASE WHEN r.status = 'finished'
                   THEN 51 + (r.request_id / 10) % 10 END,           -- reviewer 51–60, NULL for drafts
              CASE WHEN r.status = 'finished'
                   THEN LEAST(r.date_of_request + 1 + r.request_id % 30, CURRENT_DATE) END
       FROM requests r
       LEFT JOIN request_match m ON m.request_id = r.request_id
       WHERE r.status = 'finished'
          OR (r.status = 'in progress' AND r.request_id % 7 < 2)    -- drafts
       ORDER BY r.request_id;



-- responses, version 2: corrections for every 19th issued response (~5 %)
       INSERT INTO responses (request_id, version_number, response_text, result, reviewed_by, issued_at)
       SELECT request_id,
              2,
              'Виправлена архівна довідка за запитом № ' || request_id || '.',
              result,
              51 + (request_id / 100) % 10,                          -- reviewer 51–60
              LEAST(issued_at + 1 + request_id % 20, CURRENT_DATE)   -- after version 1
       FROM responses
       WHERE version_number = 1
         AND issued_at IS NOT NULL
         AND request_id % 19 = 0
       ORDER BY request_id;



-- findings: matching document, linked to every issued version (one row per version)
       INSERT INTO findings (request_id, document_id, employee_id, response_id, note)
       SELECT r.request_id,
              m.match_doc,
              r.assigned_to,
              rs.response_id,
              'Об''єкт і тип угоди збігаються'
       FROM requests r
       JOIN request_match m ON m.request_id = r.request_id
       JOIN responses rs    ON rs.request_id = r.request_id AND rs.issued_at IS NOT NULL;



-- findings: matching document already found, response not issued yet
       INSERT INTO findings (request_id, document_id, employee_id, response_id, note)
       SELECT r.request_id,
              m.match_doc,
              r.assigned_to,
              NULL,
              'Об''єкт і тип угоди збігаються'
       FROM requests r
       JOIN request_match m ON m.request_id = r.request_id
       WHERE r.status = 'in progress';



-- findings: examined but not used (0–3 per request, at least 1 if nothing matched)
       INSERT INTO findings (request_id, document_id, employee_id, response_id, note)
       SELECT r.request_id,
              1 + (r.request_id + k * 1000) % (SELECT COUNT(*) FROM documents),  -- unrelated document
              r.assigned_to,
              NULL,
              'Переглянуто, не відповідає запиту'
       FROM requests r
       LEFT JOIN request_match m ON m.request_id = r.request_id
       CROSS JOIN generate_series(1, 4) AS k
       WHERE r.status <> 'created'
         AND k <= r.request_id % 4                                   -- 0–3 extra documents
                  + CASE WHEN m.match_doc IS NULL THEN 1 ELSE 0 END; -- +1 if nothing matched

COMMIT;



-- statistics for the planner after the bulk load
       ANALYZE;



-- row counts
       SELECT 'people' AS table_name,  COUNT(*) FROM people
       UNION ALL SELECT 'employees',          COUNT(*) FROM employees
       UNION ALL SELECT 'objects',            COUNT(*) FROM objects
       UNION ALL SELECT 'events',             COUNT(*) FROM events
       UNION ALL SELECT 'event_participants', COUNT(*) FROM event_participants
       UNION ALL SELECT 'documents',          COUNT(*) FROM documents
       UNION ALL SELECT 'requests',           COUNT(*) FROM requests
       UNION ALL SELECT 'responses',          COUNT(*) FROM responses
       UNION ALL SELECT 'findings',           COUNT(*) FROM findings;


       SELECT (SELECT COUNT(*) = MAX(person_id)   FROM people)
          AND (SELECT COUNT(*) = MAX(employee_id) FROM employees)
          AND (SELECT COUNT(*) = MAX(event_id)    FROM events)
          AND (SELECT COUNT(*) = MAX(document_id) FROM documents) AS ids_start_at_1;
