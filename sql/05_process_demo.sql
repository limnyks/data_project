-- основний сценарій: особа 15 питає про продаж квартири (об'єкт 4), документ 8 є

\echo '=== 1. реєстрація запиту'
INSERT INTO requests (requester_id, event_type, object_id, registered_by)
VALUES (15, 'sale', 4, 1)
RETURNING request_id AS main_request \gset

SELECT request_id, date_of_request, requester_id, event_type, object_id, status, assigned_to
FROM requests WHERE request_id = :main_request;


\echo '=== 2. призначаємо архівіста 4'
UPDATE requests SET assigned_to = 4, status = 'in progress'
WHERE request_id = :main_request;

SELECT request_id, status, assigned_to FROM requests WHERE request_id = :main_request;


\echo '=== 3. архівіст записує переглянуті документи'
-- 8 підходить, 11 ні
INSERT INTO findings (request_id, document_id, employee_id, note) VALUES
    (:main_request, 8,  4, 'Договір купівлі-продажу 1995, об''єкт і тип угоди збігаються'),
    (:main_request, 11, 4, 'Договір дарування іншого об''єкта, не підходить');

SELECT finding_id, document_id, employee_id, response_id, note
FROM findings WHERE request_id = :main_request;


\echo '=== 4. чернетка відповіді + документ 8'
INSERT INTO responses (request_id, version_number, response_text, result)
VALUES (:main_request, 1,
        'Архівна довідка: 02.11.1995 у Другій Київській державній нотаріальній конторі посвідчено '
        'договір купівлі-продажу квартири за адресою м. Київ, просп. Перемоги, 40, кв. 112. '
        'Підстава: ф. 1202, оп. 2, спр. 30, арк. 11.',
        'found')
RETURNING response_id AS main_response \gset

UPDATE findings SET response_id = :main_response
WHERE request_id = :main_request AND document_id = 8;

SELECT response_id, version_number, result, reviewed_by, issued_at
FROM responses WHERE response_id = :main_response;


\echo '=== 5а. видати без рецензента (має бути ERROR)'
UPDATE responses SET issued_at = CURRENT_DATE WHERE response_id = :main_response;


\echo '=== 5б. рецензент 7 видає відповідь'
UPDATE responses SET reviewed_by = 7, issued_at = CURRENT_DATE
WHERE response_id = :main_response;

UPDATE requests SET status = 'finished' WHERE request_id = :main_request;


\echo '=== результат'
SELECT r.request_id, r.status, resp.version_number, resp.result, resp.issued_at,
       'ф. ' || d.fond_number || ', оп. ' || d.inventory_number ||
       ', спр. ' || d.file_number || ', арк. ' || d.sheet_number AS archival_reference
FROM requests r
JOIN responses resp ON resp.request_id = r.request_id
JOIN findings f     ON f.response_id   = resp.response_id
JOIN documents d    ON d.document_id   = f.document_id
WHERE r.request_id = :main_request;


-- альтернатива 1: не знайдено
-- питають про дарування гаража (об'єкт 7), а є тільки продаж (документ 12)

\echo '=== альт. 1: not found'
INSERT INTO requests (requester_id, event_type, object_id, registered_by, assigned_to, status)
VALUES (16, 'gift', 7, 2, 5, 'in progress')
RETURNING request_id AS nf_request \gset

INSERT INTO findings (request_id, document_id, employee_id, note)
VALUES (:nf_request, 12, 5, 'Знайдено тільки договір купівлі-продажу 1999, дарування немає');

-- документ не прив'язуємо до відповіді
INSERT INTO responses (request_id, version_number, response_text, result, reviewed_by, issued_at)
VALUES (:nf_request, 1,
        'Архівна довідка: документів про дарування гаража за адресою м. Київ, вул. Садова, 12, гараж 3 не виявлено.',
        'not found', 6, CURRENT_DATE);

UPDATE requests SET status = 'finished' WHERE request_id = :nf_request;

SELECT r.request_id, r.status, resp.result, f.document_id, f.response_id, f.note
FROM requests r
JOIN responses resp ON resp.request_id = r.request_id
JOIN findings f     ON f.request_id    = r.request_id
WHERE r.request_id = :nf_request;


-- альтернатива 2: виправлення
-- в першій довідці немає сторін договору, робимо версію 2, версію 1 не чіпаємо

\echo '=== альт. 2: версія 2'
UPDATE requests SET status = 'in progress' WHERE request_id = :main_request;

INSERT INTO responses (request_id, version_number, response_text, result)
VALUES (:main_request, 2,
        'Архівна довідка (виправлена): 02.11.1995 у Другій Київській державній нотаріальній конторі '
        'посвідчено договір купівлі-продажу квартири за адресою м. Київ, просп. Перемоги, 40, кв. 112. '
        'Продавець — Остапенко Ю. Б., покупець — Кравець Л. А. Підстава: ф. 1202, оп. 2, спр. 30, арк. 11.',
        'found')
RETURNING response_id AS fix_response \gset

-- той самий документ для нової версії
INSERT INTO findings (request_id, document_id, employee_id, response_id, note)
VALUES (:main_request, 8, 4, :fix_response, 'Повторна перевірка: додано сторони договору');

\echo '=== ще раз версія 2 (має бути ERROR)'
INSERT INTO responses (request_id, version_number, response_text, result)
VALUES (:main_request, 2, 'дубль версії 2', 'found');

UPDATE responses SET reviewed_by = 7, issued_at = CURRENT_DATE WHERE response_id = :fix_response;
UPDATE requests SET status = 'finished' WHERE request_id = :main_request;

\echo '=== обидві версії'
SELECT response_id, version_number, reviewed_by, issued_at, left(response_text, 60) AS text_start
FROM responses
WHERE request_id = :main_request
ORDER BY version_number;