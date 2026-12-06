-- Перевірка бізнес-правил: пробуємо вставити/змінити некоректні дані
-- і дивимось, що база їх не пропускає.
-- Запускати після 01_schema.sql і 02_seed_demo.sql:
-- docker compose exec db psql -U student -d archive_demo -f /sql/06_rule_checks.sql
-- Кожна погана команда має впасти з ERROR, тому дані не змінюються.
-- Коректні приклади виконуємо в BEGIN ... ROLLBACK, щоб теж нічого не лишилось.
 
 
\echo '--- R1: finding можна прив''язати тільки до відповіді свого запиту'
-- finding запиту 2 пробуємо прив'язати до відповіді 1 (це відповідь на запит 1)
-- очікуємо: foreign key finding_response_same_request
INSERT INTO findings (request_id, document_id, employee_id, response_id, note)
VALUES (2, 8, 4, 1, 'чужа відповідь');
 
-- а для свого запиту все ок
BEGIN;
INSERT INTO findings (request_id, document_id, employee_id, response_id, note)
VALUES (1, 12, 3, 1, 'додатковий документ');
ROLLBACK;
 
 
\echo '--- R2: не можна видати відповідь без рецензента'
-- відповідь 6 це чернетка, пробуємо поставити дату видачі без reviewed_by
-- очікуємо: check issued_requires_reviewer
UPDATE responses SET issued_at = CURRENT_DATE WHERE response_id = 6;
 
-- з рецензентом видати можна
BEGIN;
UPDATE responses SET reviewed_by = 6, issued_at = CURRENT_DATE WHERE response_id = 6;
ROLLBACK;
 
 
\echo '--- R3: у запиту не може бути двох однакових версій відповіді'
-- у запиту 3 вже є версія 2, виправлення має бути версією 3
-- очікуємо: unique unique_response_version
INSERT INTO responses (request_id, version_number, response_text, result)
VALUES (3, 2, 'ще одна версія 2', 'found');
 
 
\echo '--- R4: архівний шифр (фонд, опис, справа, аркуш) унікальний'
-- такий шифр уже має документ 2: ф. 1201, оп. 3, спр. 112, арк. 4
-- очікуємо: unique unique_archive_cipher
INSERT INTO documents (document_date, event_id, signed_by, signatory_position,
                       competent_authority, fond_number, inventory_number,
                       file_number, sheet_number)
VALUES ('1998-04-15', 2, 1, 'державний нотаріус',
        'Перша Київська державна нотаріальна контора', 1201, 3, 112, 4);
 
 
\echo '--- R5: запит стосується рівно одного об''єкта і одного типу угоди'
-- без об'єкта і без типу угоди запит не створюється
-- очікуємо: not null (object_id), потім not null (event_type)
INSERT INTO requests (requester_id, event_type, object_id, registered_by)
VALUES (20, 'sale', NULL, 1);
 
INSERT INTO requests (requester_id, event_type, object_id, registered_by)
VALUES (20, NULL, 1, 1);
 
 
\echo '--- R6: тільки цивільно-правові угоди'
-- оренди немає в enum event_type
-- очікуємо: invalid input value for enum
INSERT INTO events (event_type, event_date, price, object_id)
VALUES ('lease', '2005-01-01', 1000, 1);
 
 
\echo '--- R7: дата запиту не може бути в майбутньому'
-- очікуємо: check requests_date_of_request_check
INSERT INTO requests (date_of_request, requester_id, event_type, object_id, registered_by)
VALUES (CURRENT_DATE + 1, 20, 'sale', 1, 1);
 
 
\echo '--- R8: ціна угоди обов''язкова і більша за 0 (навіть для дарування)'
-- очікуємо: check events_price_check, потім not null (price)
INSERT INTO events (event_type, event_date, price, object_id)
VALUES ('gift', '2005-01-01', 0, 1);
 
INSERT INTO events (event_type, event_date, price, object_id)
VALUES ('sale', '2005-01-01', NULL, 1);
 
 
\echo '--- R9: площа, якщо вказана, більша за 0'
-- очікуємо: check objects_area_m2_check
INSERT INTO objects (name, address, object_type, area_m2)
VALUES ('Тестова квартира', 'м. Київ, вул. Тестова, 1', 'apartment', -10);
 
-- NULL можна: площа невідома (як у ділянки 3)
BEGIN;
INSERT INTO objects (name, address, object_type, area_m2)
VALUES ('Тестова ділянка', 'с. Тестове, ділянка 1', 'land plot', NULL);
ROLLBACK;
 
 
\echo '--- R10: людина не може двічі брати участь в одній угоді'
-- особа 9 вже є спадкодавцем в угоді 1, пробуємо додати її ще й спадкоємцем
-- очікуємо: unique event_participants_pkey
INSERT INTO event_participants (person_id, event_id, role)
VALUES (9, 1, 'heir');
 
 
\echo '--- R11: статус запиту і результат відповіді тільки з дозволених значень'
-- очікуємо: invalid input value for enum status_type, потім result_type
UPDATE requests SET status = 'cancelled' WHERE request_id = 6;
 
UPDATE responses SET result = 'partially found' WHERE response_id = 6;
 
 
\echo '--- Перевірка: дані не змінились (мають бути ті самі числа, що після 02)'
SELECT 'people' AS table_name, COUNT(*) FROM people
UNION ALL SELECT 'employees',          COUNT(*) FROM employees
UNION ALL SELECT 'objects',            COUNT(*) FROM objects
UNION ALL SELECT 'events',             COUNT(*) FROM events
UNION ALL SELECT 'event_participants', COUNT(*) FROM event_participants
UNION ALL SELECT 'documents',          COUNT(*) FROM documents
UNION ALL SELECT 'requests',           COUNT(*) FROM requests
UNION ALL SELECT 'responses',          COUNT(*) FROM responses
UNION ALL SELECT 'findings',           COUNT(*) FROM findings;
 
-- відповідь 6 так і лишилась чернеткою
SELECT response_id, reviewed_by, issued_at FROM responses WHERE response_id = 6;