DROP TABLE IF EXISTS findings, responses, requests, documents,
                     event_participants, events, objects, employees, people CASCADE;
DROP TYPE IF EXISTS event_type, status_type, result_type CASCADE;


CREATE TYPE event_type  AS ENUM ('sale', 'gift', 'inheritance', 'exchange');
CREATE TYPE status_type AS ENUM ('created', 'in progress', 'finished');
CREATE TYPE result_type AS ENUM ('found', 'not found');


CREATE TABLE people (
    person_id  INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name       TEXT NOT NULL
);

CREATE TABLE employees (
    employee_id  INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name         TEXT NOT NULL,
    position     TEXT NOT NULL
);

CREATE TABLE objects (
    object_id    INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name         TEXT NOT NULL,
    address      TEXT NOT NULL,
    object_type  TEXT NOT NULL,
    area_m2      INTEGER CHECK (area_m2 > 0)
);


CREATE TABLE events (
    event_id    INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_type  event_type NOT NULL,
    event_date  DATE NOT NULL,
    price       NUMERIC(12, 2) NOT NULL CHECK (price > 0),
    object_id   INTEGER NOT NULL REFERENCES objects(object_id)
);

CREATE TABLE event_participants (
    person_id  INTEGER NOT NULL REFERENCES people(person_id),
    event_id   INTEGER NOT NULL REFERENCES events(event_id),
    role       TEXT NOT NULL,
    PRIMARY KEY (person_id, event_id)
);


CREATE TABLE documents (
    document_id          INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    document_date        DATE NOT NULL,
    event_id             INTEGER NOT NULL REFERENCES events(event_id),
    signed_by            INTEGER NOT NULL REFERENCES people(person_id),
    signatory_position   TEXT NOT NULL,
    competent_authority  TEXT NOT NULL,    -- орган що посвідчив документ
    fond_number          INTEGER NOT NULL, -- ідентифікаційний номер органу
    inventory_number     INTEGER NOT NULL, -- номер блоку докуменів
    file_number          INTEGER NOT NULL, -- номер справи
    sheet_number         INTEGER NOT NULL, -- номер сторінки
    CONSTRAINT unique_archive_cipher
        UNIQUE (fond_number, inventory_number, file_number, sheet_number)
);


CREATE TABLE requests (
    request_id       INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    date_of_request  DATE NOT NULL DEFAULT CURRENT_DATE
                     CHECK (date_of_request <= CURRENT_DATE),
    requester_id     INTEGER NOT NULL REFERENCES people(person_id),
    event_type       event_type NOT NULL,
    object_id        INTEGER NOT NULL REFERENCES objects(object_id),
    status           status_type NOT NULL DEFAULT 'created',
    registered_by    INTEGER NOT NULL REFERENCES employees(employee_id),
    assigned_to      INTEGER REFERENCES employees(employee_id)
);

CREATE TABLE responses (
    response_id     INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id      INTEGER NOT NULL REFERENCES requests(request_id),
    version_number  INTEGER NOT NULL,
    response_text   TEXT NOT NULL,
    result          result_type NOT NULL,
    reviewed_by     INTEGER REFERENCES employees(employee_id),
    issued_at       DATE CHECK (issued_at <= CURRENT_DATE),
    CONSTRAINT unique_response_version UNIQUE (request_id, version_number),
    CONSTRAINT issued_requires_reviewer
        CHECK (issued_at IS NULL OR reviewed_by IS NOT NULL),
    CONSTRAINT unique_response_request UNIQUE (response_id, request_id)
);

CREATE TABLE findings (
    finding_id   INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id   INTEGER NOT NULL REFERENCES requests(request_id),
    document_id  INTEGER NOT NULL REFERENCES documents(document_id),
    employee_id  INTEGER NOT NULL REFERENCES employees(employee_id),
    response_id  INTEGER,
    note         TEXT,
    CONSTRAINT finding_response_same_request
        FOREIGN KEY (response_id, request_id)
        REFERENCES responses(response_id, request_id)
);