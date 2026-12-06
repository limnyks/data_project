# State Archive: Property Request Database

## Team

| Member | GitHub | Main responsibility |
|---|---|---|
| **Ангеліна Олексюк** | `limnyks` | Data model, schema (`01_schema.sql`), ER diagram |
| **Антон Федорів** (Anton) | `Superanton2` | Demo data, bulk data generator, business queries, setup, sources |
| **Катерина Садовська** (Kateryna) | `Shlyapkas` | Transaction, concurrent access |
| **Анна Тищенко** (Anna) | `Annnnnaaaaaaa` | Process demonstration, business-rule checks, index experiment |

- Practical group: **2**
- Database: **PostgreSQL 18.6** (Docker image `postgres:18.6`, see `compose.yaml`)
- Contribution record and AI disclosure: see the last two sections.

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

## Sources and assumptions

### Sources

| Source | What we used it for |
|---|---|
| Course scenario card 09, "Державний архів: Archival evidence request"  | Process steps, complex cases, scope boundaries |
| State Archival Service of Ukraine, overview of request types: <https://old.archives.gov.ua/Quests/Vydy_zapytiv.php?page=1> |  Property requests as a request type; information the applicant provides; response forms (archival certificate, copy, extract) |

### Assumptions (our simplifications, not taken from sources)
- One document describes one transaction and one property; a transaction may have several documents
  (e.g. a contract and a register entry).
- Event types come from a fixed list: sale, gift, inheritance, exchange.
- A property's area is stored without change history; for old land plots it may be unknown (`NULL`).
- Every transaction has a positive price; for gifts and inheritance it is the assessed value.
- All documents were certified by state notaries of state notary offices; position and office are
  stored on the document as they were at the moment of signing.
- The fond number is stored as a plain number (archives often write a prefix, e.g. "ф. Р-1201").
- Only the first sheet of a document is stored (archives cite ranges such as "арк. 12–13").
- Inventories roughly follow time periods; names of inventories and files are not stored.
- Any person may submit a request; checking their right to the information is out of scope.
- Archive staff do not submit requests as applicants.
- A correction of an issued response gets new rows in `findings`, because one finding can be linked
  to only one response version (a known limitation of the schema).

## Data model (9 tables)

![ER diagram](er-diagram_2.png)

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

### Keys and relationships
- Every table except `event_participants` has a surrogate primary key `GENERATED ALWAYS AS IDENTITY`.
- **Candidate keys:** the archival reference `(fond_number, inventory_number, file_number, sheet_number)`
  in `documents`; `(request_id, version_number)` in `responses`.
- **Many-to-many:** `event_participants` links people and transactions; its composite primary key
  `(person_id, event_id)` also stores the role. `findings` links requests and documents and records
  who examined the document and whether a response relies on it.
- **One-to-many:** object → transactions, transaction → documents, request → response versions,
  person → requests (as applicant), employee → requests (registered / assigned).
- **Optional relationships:** `requests.assigned_to` is `NULL` until the request is assigned;
  `findings.response_id` is `NULL` for documents that were examined but not used;
  `responses.reviewed_by` and `issued_at` are `NULL` while the response is a draft.
- **Composite foreign key** `findings (response_id, request_id) → responses (response_id, request_id)`
  makes sure a finding is used only by a response to its own request. It needs the extra
  `UNIQUE (response_id, request_id)` on `responses` as its target.

### Normalization
- Each fact is stored once: a person's name only in `people`, property data only in `objects`,
  transaction data only in `events`, participants and roles only in `event_participants` (3NF).
- A transaction (`events`) is separated from the paper that proves it (`documents`): the topic asks to
  distinguish a reference to evidence from the evidence itself.
- A request stores the **property and transaction type** the applicant asks about, not a transaction or
  document: at registration nobody knows yet which document fits, or whether one exists.
- `employees` is separate from `people`, because staff play a different role in the process.
- `signatory_position` and `competent_authority` are kept on each document on purpose: they must show
  the values at the moment of signing, not a person's current position.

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
These rules involve several tables or compare old and new values, so a `CHECK` or `FOREIGN KEY`
cannot express them; enforcing them would need triggers. We keep the schema simple and leave them
to the roles below.

| Rule | Who is responsible |
|---|---|
| The found transaction must match the property and event type of the request; otherwise the result is `not found`. | Archivist, checked again by the reviewer before issuing |
| Only employees with the archivist position are assigned to search. | Head of the archive when assigning a request |
| Findings are not added to a `finished` request. | Archivist; a finished request is reopened only by creating a new response version |
| Only the assigned archivist records findings. | Archivist; `findings.employee_id` shows who added each finding |
| An issued response is never edited; corrections create a new version. | Reviewer; `UNIQUE (request_id, version_number)` keeps versions distinct (rule 3) |
| The reviewer must not be the archivist who performed the search. | Head of the archive when choosing the reviewer |

## Setup and execution order

All commands run from the repository root. `-v ON_ERROR_STOP=1` stops a data script at the first
error; leave it out for `05`, `06` and `07`, which contain intentional errors.

```bash
# start PostgreSQL (pgAdmin is optional: docker compose --profile pgadmin up -d)
docker compose up -d --wait

# A. demo data: process, queries, rule checks, transaction
docker compose exec db psql -U student -d archive_demo -v ON_ERROR_STOP=1 -f /sql/01_schema.sql
docker compose exec db psql -U student -d archive_demo -v ON_ERROR_STOP=1 -f /sql/02_seed_demo.sql
docker compose exec db psql -U student -d archive_demo -f /sql/04_queries.sql
docker compose exec db psql -U student -d archive_demo -P pager=off -f /sql/05_process_demo.sql
docker compose exec db psql -U student -d archive_demo -P pager=off -f /sql/06_rule_checks.sql
docker compose exec db psql -U student -d archive_demo -P pager=off -f /sql/07_transaction.sql
# 08_concurrency.sql is run by hand in two terminals (see Concurrent access)

# B. bulk data: index experiment
docker compose exec db psql -U student -d archive_demo -v ON_ERROR_STOP=1 -f /sql/01_schema.sql
docker compose exec db psql -U student -d archive_demo -v ON_ERROR_STOP=1 -f /sql/03_generate_bulk.sql
docker compose exec db psql -U student -d archive_demo -f /sql/04_queries.sql          # optional
docker compose exec db psql -U student -d archive_demo -P pager=off -f /sql/09_index_experiment.sql

# open psql (\q to exit) · stop and keep data · stop and delete data
docker compose exec db psql -U student -d archive_demo
docker compose down
docker compose down -v
```

pgAdmin: `http://127.0.0.1:55050` (student@course.local / archive-pgadmin-password).

| File | Dataset | Expected `ERROR`s |
|---|---|---|
| `01_schema.sql` | — | 0 (only `NOTICE` on the first run) |
| `02_seed_demo.sql` / `03_generate_bulk.sql` | — | 0 |
| `04_queries.sql` | demo or bulk | 0 |
| `05_process_demo.sql` | demo | 2: issuing without a reviewer, version 2 created twice |
| `06_rule_checks.sql` | demo | 14: one or two per business rule |
| `07_transaction.sql` | demo | 1: the failed transaction that is rolled back |
| `09_index_experiment.sql` | bulk | 0 |

Notes:
- Both datasets use the same database. **Run `01_schema.sql` before switching datasets**: it drops and
  recreates all tables, so IDs start at 1 again.
- ID sequences are **not** rolled back with a failed transaction. If `03_generate_bulk.sql` stops with an
  error, run `01_schema.sql` again before the next attempt; otherwise IDs no longer start at 1 and the
  generator's formulas fail. The last query of the generator (`ids_start_at_1`) must return `t`.
- `05`, `06` and `07` change the demo data, so each of them expects a fresh `01` + `02` to match the
  results described below.

## Data

`02_seed_demo.sql` creates a few dozen rows, so that the different edge cases are easy to see.
`03_generate_bulk.sql` creates about one million rows to test query performance and the effect of indexes.

### Demo data (`02_seed_demo.sql`)
The data is fully synthetic and was generated with the help of AI (see *AI disclosure*). The order of the
`INSERT` statements matters, because later tables reference rows inserted earlier. IDs are generated
automatically on `INSERT`, so for readability each row is numbered with a comment such as `-- 1`.

| Table | Rows | Content |
|---|---|---|
| `people` | 20 | 5 notaries, 14 applicants and participants, 1 free applicant (person 20) |
| `employees` | 7 | 2 intake workers, 3 archivists, 2 reviewers |
| `objects` | 8 | apartments, houses, a land plot, a garage |
| `events` | 11 | all four transaction types; object 1 has three transactions |
| `event_participants` | 22 | sellers, buyers, donors, heirs, … |
| `documents` | 12 | notarial documents with archival references |
| `requests` | 9 | all three statuses |
| `responses` | 6 | including a correction (version 2) and a draft |
| `findings` | 13 | used and rejected documents |

| Request | Status | Edge case |
|---|---|---|
| 1 | finished | `found`, the response relies on 2 documents |
| 2 | finished | `not found`: only a sale exists, the applicant asked about a gift |
| 3 | finished | version 1 issued with a wrong date, version 2 corrects it |
| 4, 8 | in progress | findings recorded, no response yet (used by the transaction) |
| 5 | in progress | draft response without a reviewer (used by the concurrency demo) |
| 6 | created | not assigned to an archivist yet |
| 7 | in progress | search in progress |
| 9 | finished | uses the same document as request 1 (one document, several requests) |

Example of how an archival reference is organised (fond → inventory → file → sheet):
```
Fond 1201
 ├─ Inventory 1 — files 1970–1985   (files No. 1, 2, 3 …)
 ├─ Inventory 2 — files 1986–1995   (files No. 1, 2, 3 …)
 └─ Inventory 3 — files 1996–2000   (files No. 1, 2, 3 …)
```

### Bulk data (`03_generate_bulk.sql`)

| Table | Rows |
|---|---|
| `people` | 100 000 (1–50 notaries, 51+ applicants and participants) |
| `employees` | 60 (1–10 intake workers, 11–50 archivists, 51–60 reviewers) |
| `objects` | 50 000 |
| `events` | 150 003 (0–6 per object, 3 on average) |
| `event_participants` | 300 006 (2 per transaction) |
| `documents` | 165 003 (1 per transaction + a second one for every 10th) |
| `requests` | 100 000 |
| `responses` | 96 822 (version 1 + ~5 % corrections + drafts) |
| `findings` | 246 859 (1–4 per request) |

How the values are generated:
- `generate_series(1, n) AS g` creates a list of numbers g = 1 … n, and `g % n` picks one of n options.
  Because nothing is random, every run creates exactly the same data, so before/after index
  measurements always compare identical data.
- Generated names are built by joining the surname, first name and patronymic with `|| ' ' ||`.
  50 % of the people are men and 50 % are women. We used 31 unique surnames, 17 unique first names and
  13 unique patronymics. The list sizes 31, 17 and 13 have no common divisor, so every combination
  appears before any name repeats (13 702 distinct names). Addresses are built the same way from
  7 cities and 11 streets.
- IDs are assigned by `GENERATED ALWAYS AS IDENTITY` in insertion order, so `01_schema.sql` must run
  first to reset them to 1.
- The archival reference of document number N is computed from N (fond = 1001 + N % 50, …), which
  guarantees that no two documents get the same reference.

| Distribution | Value | Why |
|---|---|---|
| Object type | 60 % apartment, 25 % house, 10 % land plot, 5 % garage | realistic mix |
| Transactions per object | `object_id % 7` → 0–6, average 3; 1 object in 7 has none | gives `not found` cases |
| Transaction dates | the k-th transaction of an object falls in the k-th decade after 1950 (3650 days ≈ 10 years) | each object's history is chronological |
| Transaction type | 50 % sale, 20 % gift, 25 % inheritance, 5 % exchange | |
| Request status | 90 % finished, 7 % in progress, 3 % created | open requests are rare → selective filter |
| Request target | 80 % ask about an existing transaction type, 20 % about another type | ~10 % of answers are `not found` |
| Archivist load | `11 + LEAST(r1, r2)`: the smaller of two numbers is more often small | uneven workload, every archivist has some |
| Result | `found` only if the object really has a transaction of the requested type | same process rule as the demo data |

### Expected workload (scenario assumption)
- **Most frequent reads:** an archivist opens the transaction history of a property while searching
  (Q3); a reviewer checks which documents support a response before issuing it (Q2); the head of the
  archive checks archivists' open requests every day (Q1).
- **Writes:** requests, findings and responses are added **one row at a time** by staff (tens to hundreds
  per day). The document catalogue grows slowly, by batches of accepted documents.
- **Reports:** outcome statistics (Q4) and reused documents (Q5) are run occasionally, e.g. monthly.
- **Volume:** the bulk dataset models a regional archive with ~165 000 catalogued documents and
  100 000 requests over several years. Reads clearly dominate writes.

## Process demonstration (`05_process_demo.sql`)

**Main scenario.** Person 15 asks about the sale of the apartment on Peremohy Ave (object 4).

| Step | Action | Observed result |
|---|---|---|
| 1 | Intake worker 1 registers the request | request 10, status `created`, no archivist |
| 2 | The request is assigned to archivist 4 | status `in progress`, `assigned_to = 4` |
| 3 | The archivist records two findings | document 8 matches, document 11 does not |
| 4 | Draft response, document 8 linked to it | response 7, version 1, `found`, no reviewer, not issued |
| 5a | Issue without a reviewer | **ERROR** `issued_requires_reviewer` — expected |
| 5b | Reviewer 7 issues the response, request closed | status `finished`, reference "ф. 1202, оп. 2, спр. 30, арк. 11" |

**Alternative 1 — not found.** Request 11 asks about a gift of the garage (object 7), but the archive only
has a sale (document 12). The finding is recorded with a note but not linked to the response; the
response is `not found` and the request is `finished`.

**Alternative 2 — correction.** Version 1 of request 10 lacks the parties of the contract. Version 2 is
created with a new finding for document 8; creating version 2 a second time fails with
**ERROR** `unique_response_version` (expected). Both versions remain: version 1 unchanged, version 2 issued.

## Business queries (`04_queries.sql`)

Values marked `-- parameter` in the file (request in Q2, object in Q3) may be changed.
Results below are on the demo data.

### Q1. Archivist workload
How many requests is each archivist currently working on, and how long has the oldest one been waiting?
Asked by the head of the archive to (re)assign new requests. **One row = one archivist**; archivists
with no open requests appear with 0 thanks to `LEFT JOIN`.

| employee_id | archivist | open_requests | oldest_open_request |
|---|---|---|---|
| 4 | Савчук Наталія Олегівна | 2 | 2026-11-03 |
| 5 | Литвин Андрій Сергійович | 1 | 2026-11-06 |
| 3 | Іваненко Іван Петрович | 1 | 2026-11-12 |

Savchuk has the most work (requests 4 and 7), so a new request should go to someone else.
`oldest_waiting_days` (not shown) grows every day because it is counted from `CURRENT_DATE`.

### Q2. Evidence behind an issued response
Which archival documents support the final issued response to request X? The topic requires explaining
exactly which references support an issued response. **One row = one document the final response relies
on**; the final response is the issued one with the highest version number.

| request_id | version | document_id | archival_reference | competent_authority | signed_by |
|---|---|---|---|---|---|
| 1 | 1 | 2 | ф. 1201, оп. 3, спр. 112, арк. 4 | Перша Київська державна нотаріальна контора | Бондар Олег Миколайович |
| 1 | 1 | 3 | ф. 1201, оп. 3, спр. 113, арк. 27 | Перша Київська державна нотаріальна контора | Бондар Олег Миколайович |

Request 1 is supported by the sale contract and the register entry for it. For request 3 only version 2
(the correction) is shown; request 2 returns no rows because its answer was `not found`.

### Q3. Transaction history of a property
What transactions happened with object X, who took part, and how many documents about each are in the
archive? Used by the archivist during the search. **One row = one transaction of the object**, with
participants aggregated by `STRING_AGG`.

| event_id | event_date | event_type | price | participants | documents |
|---|---|---|---|---|---|
| 1 | 1985-06-10 | inheritance | 3500.00 | Ткаченко Галина Василівна (testator), Шевчук Петро Андрійович (heir) | 1 |
| 2 | 1998-04-15 | sale | 12000.00 | Коваленко Марія Іванівна (buyer), Шевчук Петро Андрійович (seller) | 2 |
| 3 | 2010-02-08 | gift | 30000.00 | Коваленко Іван Степанович (donee), Коваленко Марія Іванівна (donor) | 1 |

The apartment on Sadova St passed from Tkachenko to Shevchuk by inheritance, was sold to Kovalenko M.
and later given to Kovalenko I.

### Q4. Search outcome by transaction type
For each transaction type, how many finished requests got `found` vs `not found`, and how long did the
answer take? A reporting query for the head of the archive. **One row = one transaction type** (types
without finished requests do not appear); `DISTINCT ON` takes the final response of each request.

| event_type | finished_requests | found | not_found | found_pct | avg_days_to_final_response |
|---|---|---|---|---|---|
| sale | 3 | 3 | 0 | 100.0 | 10.7 |
| gift | 1 | 0 | 1 | 0.0 | 8.0 |

### Q5. Documents reused across requests
Which documents support responses to more than one request? Frequently requested documents are
candidates for priority digitisation or a ready-made copy. **One row = one document used in responses to
two or more different requests**; the CTE keeps distinct (document, request) pairs first, so two versions
of the same request count once.

| document_id | archival_reference | event_type | address | requests_supported | request_ids |
|---|---|---|---|---|---|
| 2 | ф. 1201, оп. 3, спр. 112, арк. 4 | sale | м. Київ, вул. Садова, 12, кв. 5 | 2 | 1, 9 |

Document 6 is linked twice too, but both times to request 3 (versions 1 and 2), so it is not listed.

## Business rule checks (`06_rule_checks.sql`)

Each rule from the table above is checked by a statement that tries to break it; the database rejects
it with the expected error. Where useful, a valid statement is shown inside `BEGIN … ROLLBACK`. At the
end the row counts are the same as after `02_seed_demo.sql`, so the failed statements left nothing behind.

| Rule | Attempt | Observed error |
|---|---|---|
| 1 | Link a finding of request 2 to the response of request 1 | FK `finding_response_same_request` |
| 2 | Set `issued_at` on draft 6 without a reviewer | CHECK `issued_requires_reviewer` |
| 3 | Insert a second version 2 for request 3 | UNIQUE `unique_response_version` |
| 4 | Insert a document with the reference of document 2 | UNIQUE `unique_archive_cipher` |
| 5 | Request without an object / without a type | `NOT NULL` on `object_id`, `event_type` |
| 6 | Transaction of type `lease` | invalid input value for enum `event_type` |
| 7 | Request dated tomorrow | CHECK `requests_date_of_request_check` |
| 8 | Price 0 / price `NULL` | CHECK `events_price_check`, `NOT NULL` |
| 9 | Area −10 m² (area `NULL` is allowed) | CHECK `objects_area_m2_check` |
| 10 | Same person twice in transaction 1 | PK `event_participants_pkey` |
| 11 | Status `cancelled`, result `partially found` | invalid input value for enums `status_type`, `result_type` |

## Transaction (`07_transaction.sql`)
Issuing an archival certificate is an atomic multi-table operation across `responses`, `findings`, and
`requests`. Without a transaction, a failure in the middle would leave either an issued response with no
linked evidence or a `finished` request with no response.

1. **Commit path (`request_id = 4`):** inserts the approved response (`version_number = 1`, `reviewed_by`,
   `issued_at`), links the supporting finding (`finding_id = 9`) to the new `response_id`, and updates
   `requests.status` to `'finished'` in a single transaction.
2. **Rollback on constraint violation (`request_id = 7`):** updates `requests.status` and inserts a
   response, then attempts to attach a finding belonging to `request_id = 1`. The composite foreign key
   `finding_response_same_request` rejects the update, and `ROLLBACK` reverts the earlier status change
   and response insert so no partial state persists.
3. **Explicit rollback (`request_id = 8`):** demonstrates discarding mistaken draft findings and responses
   via `ROLLBACK` before commit.

| | Before | After |
|---|---|---|
| Commit, request 4 | `in progress`, 0 responses, finding 9 not linked | `finished`, response 7 (issued, reviewer 6), finding 9 linked to response 7 |
| Rollback, request 7 | `in progress`, 0 responses | **ERROR** `finding_response_same_request` → still `in progress`, 0 responses |
| Manual rollback, request 8 | 1 finding, 0 responses | still 1 finding, 0 responses |

## Concurrent access (`08_concurrency.sql`)
Two concurrent scenarios from the project brief are demonstrated with two interactive `psql` sessions on
the demo dataset (reset with `01` + `02` before each case):

| Scenario | Anomaly under default `READ COMMITTED` | Prevention mechanism |
|---|---|---|
| **1. Request reassignment during search** (`request_id = 8`) | **Write skew / process violation:** an archivist checks `assigned_to` and inserts a finding while the archive head concurrently reassigns the request to another archivist, leaving a finding logged by an unassigned employee. | **Pessimistic row locking (`SELECT ... FOR UPDATE`):** both sessions lock the parent `requests` row before reading/modifying assignments or inserting findings, serializing access to the request. |
| **2. Editing a draft while a reviewer issues it** (`request_id = 5`, `response_id = 6`) | **Lost update / mutating an issued response:** the reviewer sets `reviewed_by` and `issued_at`, while the archivist concurrently overwrites `response_text` on the same row — altering an already issued response without incrementing `version_number`. | **`REPEATABLE READ` isolation level:** when the reviewer commits first, the archivist's concurrent `UPDATE` fails with `ERROR: could not serialize access due to concurrent update`, forcing the correction to be saved as `version_number = 2`. |

**Case 1 — order of actions**

| Step | T1: archivist 3 | T2: head of the archive |
|---|---|---|
| 1 | `BEGIN; SELECT … FROM requests WHERE request_id = 8 FOR UPDATE;` → row locked | |
| 2 | | `BEGIN; UPDATE requests SET assigned_to = 4 WHERE request_id = 8;` → **waits** for T1's lock |
| 3 | `INSERT INTO findings …; COMMIT;` → lock released | |
| 4 | | the `UPDATE` completes; `COMMIT;` |

Result: the finding was added while archivist 3 was still assigned; after the reassignment archivist 3
sees `assigned_to = 4`.

**Case 2 — order of actions**

| Step | T1: archivist 5 | T2: reviewer 6 |
|---|---|---|
| 1 | `BEGIN [ISOLATION LEVEL REPEATABLE READ]; SELECT …` → draft, not issued | |
| 2 | | `BEGIN …; UPDATE responses SET reviewed_by = 6, issued_at = CURRENT_DATE …; UPDATE requests …; COMMIT;` |
| 3 | `UPDATE responses SET response_text = …` | |
| | **READ COMMITTED:** the update succeeds and changes an issued response (anomaly) | |
| | **REPEATABLE READ:** `ERROR: could not serialize access due to concurrent update`; T1 rolls back | |
| 4 | the correction is inserted as version 2, waiting for review | |

We verified all three behaviours (waiting, the anomaly and the serialization error) by running the two
sessions in parallel.

## Workload and performance (`09_index_experiment.sql`)

We tested indexes on the bulk data from `03_generate_bulk.sql` (246 859 findings, 165 003 documents,
150 003 events, 300 006 event participants).

We picked two queries from `04_queries.sql` that the archive would run all the time (see *Expected
workload*):
- Q2 — which documents the issued response to request 3 is based on
- Q3 — all transactions of object 6 with participants and number of documents (6 transactions)

Both of them search by foreign keys. Postgres makes indexes for primary keys and unique constraints
automatically, but not for foreign keys, so at first it had to read whole tables:
- Q2 did a Seq Scan on `findings` (all 246 859 rows) to find 1 row
- Q3 did Seq Scans on `events` and `event_participants`, and the subquery that counts documents
  scanned the whole `documents` table 6 times, once per transaction

The primary key of `event_participants` is `(person_id, event_id)`, so it doesn't help when we
search by `event_id` only.

We added 4 indexes:
```sql
CREATE INDEX findings_response_id_idx        ON findings (response_id);
CREATE INDEX events_object_id_idx            ON events (object_id);
CREATE INDEX event_participants_event_id_idx ON event_participants (event_id);
CREATE INDEX documents_event_id_idx          ON documents (event_id);
```

Results (same queries, same parameters):

| | Buffers before | Buffers after | Time before | Time after | Plan after |
|---|---|---|---|---|---|
| Q2 | 3 300 | 18 | 13.9 ms | 0.03 ms | Index Scan on `findings_response_id_idx` |
| Q3 | 22 858 | 93 | 39.4 ms | 0.11 ms | Bitmap Index Scan on `events_object_id_idx`, Index Scan on `event_participants_event_id_idx`, Index Only Scan on `documents_event_id_idx` |

We mostly look at buffers, because time changes a bit between runs and depends on the computer.
To make sure the indexes didn't change what the queries return, the script saves the results before
creating the indexes and compares them after with `EXCEPT`. There were 0 different rows for both queries.

Indexes also have a cost. Together they take about 14 MB:

| Index | Size | Table size |
|---|---|---|
| `findings_response_id_idx` | 2.9 MB | 26 MB |
| `events_object_id_idx` | 2.0 MB | 7.5 MB |
| `event_participants_event_id_idx` | 5.8 MB | 13 MB |
| `documents_event_id_idx` | 3.5 MB | 26 MB |

Inserts get slower too, because every new row also goes into the index. We inserted 10 000 findings
with and without `findings_response_id_idx`: 56 884 vs 30 298 buffers, but the total time was 76 ms vs
70 ms, because most of the time is spent on foreign key checks anyway.

**Recommendation:** keep all 4 indexes. In the archive new requests and findings are added one by one,
while Q2 and Q3 are read much more often, so faster reads are worth the extra storage and the small
insert cost.

Measured on PostgreSQL 18.6 in Docker on 2026-12-06.

## Contribution record

| Student | Technical responsibility | Submitted artifacts |
|---|---|---|
| `limnyks`.   | Data model and schema | `sql/01_schema.sql`, `er-diagram_1.png`, model and business-rule sections |
| `Superanton2` | Demo data, bulk generator, business queries, setup, sources | `sql/02_seed_demo.sql`, `sql/03_generate_bulk.sql`, `sql/04_queries.sql`, `compose.yaml`, *Setup*, *Data*, *Business queries*, *Sources and assumptions* |
| `Shlyapkas` | Transaction, concurrent access | `sql/07_transaction.sql`, `sql/08_concurrency.sql`, *Transaction*, *Concurrent access* |
| `Annnnnaaaaaaa` | Process demo, rule checks, index experiment | `sql/05_process_demo.sql`, `sql/06_rule_checks.sql`, `sql/09_index_experiment.sql`, *Process demonstration*, *Business rule checks*, *Workload and performance* |

## AI disclosure

Original prompts (Anton, examples):
- "Поясни чи це має бути унікальна комбінації всіх цих пораметрів, чи кожен параметр має бути унікальним в межах своєї колонки?"
- "Треба щоб ти зараз допоміг мені зробити демонстраційні дані. Що мені для цього треба?"
- "Подивись на те що там [практики] і зробі собі нотатки … І на цій інформації перевір 03_generate_bulk"
- "треба щоб ти допоміг мені зробити злиття трьох гілок в одну"
- "допоможи мені збірати дані з готового коду та правильно відформатувати README.md"