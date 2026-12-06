
## Overview
The database supports how a state archive handles a **property request**,
from registering the application to issuing an archival certificate.
Based on scenario 09, "State archive: archival evidence request", from the course catalogue.

## Scope
- Request type: **property requests**, limited to **civil-law transactions**
  (sale, gift, inheritance, exchange) involving real estate.
- Out of scope: decisions of public authorities, movable property, OCR and digitisation,
  legal assessment of the applicant's entitlement.
- All data is synthetic.

## Process
1. An intake worker registers the request: applicant, property, event type.
   The request starts with status `created`.
2. The request is assigned to an archivist (`in progress`).
3. The archivist examines documents and records findings.
4. A response is drafted (`found` / `not found`); corrections create a new version.
5. A reviewer approves and issues the response; the request becomes `finished`.

## Data model (9 tables)
| Table | Purpose |
|---|---|
| `requests` | Requests, their status, who registered them and who is handling them |
| `findings` | Search log: documents examined and which ones were used in a response |
| `responses` | Response versions, result, reviewer, issue date |
| `employees` | Archive staff: intake workers, archivists, reviewers |
| `documents` | Document catalogue with archival reference (fond, inventory, file, sheet) |
| `events` | Property transactions with type, date and price |
| `objects` | Real-estate objects: address, type, area |
| `people` | Applicants, transaction participants, document signatories |
| `event_participants` | Transaction participants and their roles (seller, buyer, …) |

## Business rules

### Enforced by the database
| # | Rule | Mechanism |
|---|---|---|
| 1 | A response may only rely on findings from its own request | Composite FK `finding_response_same_request` |
| 2 | A response cannot be issued without a reviewer | `CHECK issued_requires_reviewer` |
| 3 | A request cannot have two responses with the same version number | `UNIQUE unique_response_version` |
| 4 | The archival reference (fond, inventory, file, sheet) is unique | `UNIQUE unique_archive_cipher` |
| 5 | A request concerns exactly one property and one event type | `NOT NULL` single-valued columns |
| 6 | Only civil-law transactions are recorded | `ENUM event_type` |
| 7 | A request date cannot be in the future | `CHECK (date_of_request <= CURRENT_DATE)` |
| 8 | Every transaction has a positive price, including gifts (assessed value for tax and registry purposes) | `NOT NULL` + `CHECK (price > 0)` |
| 9 | A property's area, if recorded, must be positive | `CHECK (area_m2 > 0)` |
| 10 | A person cannot participate twice in the same transaction | Composite PK `(person_id, event_id)` |
| 11 | Request status and response result take only allowed values | `ENUM status_type`, `ENUM result_type` |


### Process rules (followed by staff, not enforced by the database)
- The found transaction must match the property and event type of the request; otherwise the result is `not found`.
- Only employees with the archivist position are assigned to search.
- Findings are not added to a `finished` request.
- Only the assigned archivist records findings.
- An issued response is never edited; corrections create a new version.
- The reviewer must not be the archivist who performed the search.



## Key assumptions
One document describes one transaction and one property · area is stored without change history ·
event types come from a fixed list, archive staff do not submit requests as applicants.
 report.




## Development
### Setup
in order to launch a postgres, you need to run the following scripts at the root directory

``` bash
# start postgres
docker compose up -d

# run file
docker compose exec db psql -U student -d archive_demo -f /sql/01_schema.sql

# open psql (\q for exit)
docker compose exec db psql -U student -d archive_demo

# stop and save data
docker compose down

# stop and delete data
docker compose down -v

```

for pdadmin `http://127.0.0.1:55050` ( student@course.local / archive-pgadmin-password)


### DB data

how to run 
``` bash
# demo data
docker compose exec db psql -U student -d archive_demo -f /sql/01_schema.sql
docker compose exec db psql -U student -d archive_demo -f /sql/02_seed_demo.sql

# bulk data generator
docker compose exec db psql -U student -d archive_demo -f /sql/01_schema.sql
docker compose exec db psql -U student -d archive_demo -f /sql/03_generate_bulk.sql
```

в нас є два файли де створюються дані. Оскільки ми для зручності працюємо в межах одного контейнера, то перед тим як міняти датасети треба ще раз викликати `01_schema.sql` щоб скинути базу даних.

The data in `02_seed_demo.sql` is fully synthetic and was generated with the help of AI. The order of the `INSERT` statements matters, because later tables reference rows inserted earlier. IDs are generated automatically on `INSERT`, so for readability each row is numbered with a comment such as `-- 1`. Example of a fond:
```
Fond 1201
 ├─ Inventory 1 — files 1970–1985   (files No. 1, 2, 3 …)
 ├─ Inventory 2 — files 1986–1995   (files No. 1, 2, 3 …)
 └─ Inventory 3 — files 1996–2000   (files No. 1, 2, 3 …)
```

`02_seed_demo.sql` creates a few dozen rows, so that the different edge cases are easy to see.
`03_generate_bulk.sql` creates about one million rows to test query performance and the effect of indexes.

Generated names are built by joining the surname, first name and patronymic with `|| ' ' ||`. 50 % of the people are men and 50 % are women.

For the generated names I used 31 unique surnames, 17 unique first names and 13 unique patronymics, combined to give each person an individual name. Addresses were generated the same way: 7 unique cities and 11 unique streets. The list sizes 31, 17 and 13 have no common divisor, so every combination appears before any name repeats (13 702 distinct names).

To generate the data, `generate_series(1, n) AS g` creates a list of numbers g = 1 … n, and `g % n` picks one of n options.

3650 days ≈ 10 years.

### Gueiries


where writer "-- parameter" values can be changed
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
--       Bulk:     request 1 → 1 document.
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
--                 The CTE keeps DISTINCT (document, request) pairs first, so two
--                 versions of the same request count once.
--       Demo:     document 2 (ф. 1201, оп. 3, спр. 112, арк. 4) → requests 1, 9.




<!-- 
-- ID LAYOUT (IDs come from GENERATED ALWAYS AS IDENTITY in insertion order)
--   people     1–50   notaries (sign documents), 51+ applicants and participants
--   employees  1–10   intake workers, 11–50 archivists, 51–60 reviewers
--   events     ordered by event number k, then object: first all first
--              transactions, then all second ones, …
--   documents  number N = event_id for the main document,
--              N = (number of events) + event_id / 10 for the second one 

-- DISTRIBUTIONS
--   object type     60 % apartment, 25 % house, 10 % land plot, 5 % garage
--   events/object   (object_id * 3) % 7 → 0..6 equally often, average 3;
--                   1 object in 7 has no transactions at all
--   event dates     k-th transaction of an object falls in the k-th decade
--                   after 1950 → each object's history is chronological
--   event type      50 % sale, 20 % gift, 25 % inheritance, 5 % exchange
--   request status  90 % finished, 7 % in progress, 3 % created
--                   (open requests are rare → selective filter on status)
--   request target  80 % ask about the type of an existing transaction,
--                   20 % ask about another type (often → 'not found')
--   archivist load  archivist = 11 + LEAST(r1, r2), r1 and r2 = 0..39 evenly:
--                   the smaller of two numbers is more often small → low IDs
--                   get more requests, but every archivist gets some
--   result          'found' only if the object really has a transaction of
--                   the requested type (same process rule as the demo data)

-- SIZES (people, objects, requests: edit generation_params below)
--   people              100 000
--   employees                60   (fixed, see ID layout)
--   objects              50 000
--   events             ~150 000   (0–6 per object, 3 on average)
--   event_participants ~300 000   (2 per event)
--   documents          ~165 000   (1 per event + a second one for every 10th event)
--   requests            100 000
--   responses           ~96 000   (version 1 + ~5 % corrections + drafts)
--   findings           ~240 000   (1–4 per request)
--
-- ARCHIVAL REFERENCE (fond, inventory, file, sheet) — why it is always unique
--   For document number N: k = N % 50, q = N / 50 (integer division).
--   fond = 1001 + k (one fond per notary office), inventory = 1 + q / 200,
--   file = 1 + (q / 10) % 20, sheet = 1 + (q % 10) * 7.
--   The pair (k, q) identifies N, and q can be recovered from
--   (inventory, file, sheet), so no two documents get the same reference.
--   Notary of document N = person 1 + k (the notary of that office).
--
-- CONVENTIONS
--   * Only constructs from the course practices (see cache/course_sql_scope.md).
--   * The whole generation runs in one transaction: on any error nothing
--     is left half-filled.
--   * TEMP tables (name lists, parameters, request_match) are private to this
--     connection and disappear when psql finishes the file.
--   * Data is fully synthetic. Text values are Ukrainian, comments English.
-- =====================================================================

-->


<!-- 
для зручності в `03_generate_bulk.sql` використовується функція `random()`. Вона генерує випадкове число від 0 до 1 включно. Для того щоб згенерувати ціле число відо 0 до a, треба `floor(random() * 31)::int` взяти нижнє число та кастанути int.  
-->


<!-- 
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
--   * Only constructs from the course practices (see cache/course_sql_scope.md):
--     JOIN / LEFT JOIN, GROUP BY / HAVING, CTE, scalar subquery, DISTINCT ON,
--     COUNT(*) FILTER, STRING_AGG(… ORDER BY …), LIMIT. Every non-aggregated
--     column in SELECT is listed in GROUP BY.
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
--       Bulk:     request 1 → 1 document.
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
--                 The CTE keeps DISTINCT (document, request) pairs first, so two
--                 versions of the same request count once.
--       Demo:     document 2 (ф. 1201, оп. 3, спр. 112, арк. 4) → requests 1, 9.
--
-- CANDIDATES FOR 09_index_experiment.sql
--   Q2 and Q3 look rows up by foreign keys that have NO index in the schema
--   (findings.response_id, events.object_id, event_participants.event_id —
--   the primary key of event_participants starts with person_id, so it does
--   not help a lookup by event_id). Q1 filters on a rare status value.
-- =====================================================================
 -->

### Concurrency
### Performance