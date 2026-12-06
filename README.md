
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
docker compose exec db psql -U student -d archive_demo -f /sql/02_seed_demo.sql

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