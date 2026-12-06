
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


<!-- ### Process rules (followed by staff, not enforced by the database)
- The found transaction must match the property and event type of the request; otherwise the result is `not found`.
- Only employees with the archivist position are assigned to search.
- Findings are not added to a `finished` request.
- Only the assigned archivist records findings.
- An issued response is never edited; corrections create a new version.
- The reviewer must not be the archivist who performed the search. -->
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

в `02_seed_demo.sql` створюється кілька десятків рядків, щоб було наглядно видно різні еджкейси.
в `03_generate_bulk.sql` створюється близько мініона рядків, щоб перевіряти ефективність виконання кверів та роботу індексів

В генеруванні імен використав `|| ' ' ||` для того щоб обʼєднати імʼя прізвище та по батькову. 50% чоловіків та 50% жінок. Для bulk insert треба було використовувати `OVERRIDING SYSTEM VALUE` для того щоб можна було обходити `GENERATED ALWAYS AS IDENTITY PRIMARY KEY` та вставляти за індексами

Для згенерованих імен я взяв 31 унікальних surnames, 17 унікальних first_names та 13 унікальних patronymics. Я перемішав їх разом щоб отримати індивідуальне імʼя. За таким самим принципом генерувалися дані для адресу: 7 унікальних cities та 11 унікальних. 

для того щоб генерувати дані використовувалась функція `g = generate_series()` для того щоб створити список, а для того щоб вибрати з n варіантів треба я використав `g % n`

3650 days ≈ 10 years.

### Queries

### Transactions
Issuing an archival certificate is an atomic multi-table operation across `responses`, `findings`, and `requests`:
1. **Commit path (`request_id = 4`):** Inserts the approved response (`version_number = 1`, `reviewed_by`, `issued_at`), links the supporting finding (`finding_id = 9`) to the new `response_id`, and updates `requests.status` to `'finished'` in a single transaction.
2. **Rollback on constraint violation (`request_id = 7`):** Updates `requests.status` and inserts a response, then attempts to attach a finding belonging to `request_id = 1`. The composite foreign key `finding_response_same_request` rejects the update, and `ROLLBACK` reverts the earlier status change and response insert so no partial state persists.
3. **Explicit rollback (`request_id = 8`):** Demonstrates discarding mistaken draft findings and responses via `ROLLBACK` before commit.

### Concurrency
Two complex concurrent scenarios from the project brief are demonstrated using two interactive `psql` sessions on the demo dataset:

| Scenario | Anomaly under default `READ COMMITTED` | Prevention mechanism |
|---|---|---|
| **1. Request reassignment during search** (`request_id = 8`) | **Write skew / process violation:** An archivist checks `assigned_to` and inserts a finding while the archive head concurrently reassigns the request to another archivist, leaving a finding logged by an unassigned employee. | **Pessimistic row locking (`SELECT ... FOR UPDATE`):** Both sessions lock the parent `requests` row before reading/modifying assignments or inserting findings, serializing access to the request. |
| **2. Editing a draft while a reviewer issues it** (`request_id = 5`, `response_id = 6`) | **Lost update / mutating an issued response:** The reviewer sets `reviewed_by` and `issued_at`, while the archivist concurrently overwrites `response_text` on the same row—altering an already issued response without incrementing `version_number`. | **`REPEATABLE READ` isolation level:** When the reviewer commits first, the archivist's concurrent `UPDATE` fails with `ERROR: could not serialize access due to concurrent update`, forcing the correction to be saved as `version_number = 2`. |

### Performance

We tested indexes on the bulk data from `03_generate_bulk.sql` (~250k findings, 165k documents,
150k events, 300k event participants). Script: `09_index_experiment.sql`.

We picked two queries from `04_queries.sql` that the archive would run all the time:
- Q2 - which documents the issued response to request 3 is based on
- Q3 - all transactions of object 1 with participants and number of documents (12 transactions)

Both of them search by foreign keys. Postgres makes indexes for primary keys and unique constraints
automatically, but not for foreign keys, so at first it had to read whole tables:
- Q2 did a Seq Scan on `findings` (all 246k rows) to find 1 row
- Q3 did Seq Scans on `events` and `event_participants`, and the subquery that counts documents
  scanned the whole `documents` table 12 times, once per transaction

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

| | Buffers before | Buffers after | Time before | Time after |
|---|---|---|---|---|
| Q2 | 3 296 | 18 | 28.2 ms | 0.08 ms |
| Q3 | 43 102 | 183 | 104.3 ms | 0.44 ms |

We mostly look at buffers, because time changes a bit between runs and depends on the computer.
To make sure the indexes didn't change what the queries return, the script saves the results before
creating the indexes and compares them after with `EXCEPT`. There were 0 different rows for both queries.

Indexes also have a cost. Together they take about 14 MB (for example `findings_response_id_idx` is
2.9 MB, the `findings` table is 26 MB). Inserts get slower too, because every new row also goes into
the index. We inserted 10 000 findings with and without the index: 56 862 vs 30 298 buffers, but the
total time was 171 ms vs 161 ms, because most of the time is spent on foreign key checks anyway.

We decided to keep all 4 indexes. In the archive new requests and findings are added one by one,
while Q2 and Q3 are read much more often, so faster reads are worth it.

Measured on PostgreSQL 18 in Docker.


### Process demo, rule checks and index experiment

```bash
# process demo (on demo data)
docker compose exec db psql -U student -d archive_demo -f /sql/01_schema.sql
docker compose exec db psql -U student -d archive_demo -f /sql/02_seed_demo.sql
docker compose exec db psql -U student -d archive_demo -P pager=off -f /sql/05_process_demo.sql

# business rule checks (on demo data)
docker compose exec db psql -U student -d archive_demo -f /sql/01_schema.sql
docker compose exec db psql -U student -d archive_demo -f /sql/02_seed_demo.sql
docker compose exec db psql -U student -d archive_demo -P pager=off -f /sql/06_rule_checks.sql

# index experiment (on bulk data)
docker compose exec db psql -U student -d archive_demo -f /sql/01_schema.sql
docker compose exec db psql -U student -d archive_demo -f /sql/03_generate_bulk.sql
docker compose exec db psql -U student -d archive_demo -P pager=off -f /sql/09_index_experiment.sql
```

`05_process_demo.sql` shows the main scenario and two alternatives (`not found`, corrected version 2).
Two `ERROR`s are expected: issuing a response without a reviewer and creating version 2 twice.

`06_rule_checks.sql` is expected to print an `ERROR` for every rule: each one is an attempt to break
the rule that the database rejects. The row counts at the end must match those printed by `02_seed_demo.sql`.
