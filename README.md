# EventHive Event Booking System

## Project Overview
EventHive is a PostgreSQL database project for organizing events and booking tickets.  
It stores users, events and booking history, and answers practical questions such as which events have never been booked, which tech events have seats, and how much popular events have earned.

The project demonstrates relational design with primary keys, foreign keys and constraints, together with joins, existence checks, filtering and grouped reporting.

---

## Design Considerations
- The database has three tables: users, events and bookings.
- A user can book the same event more than once; there is no unique constraint on the user/event pair.
- Roles and booking statuses use `CHECK` constraints rather than PostgreSQL ENUM types.
- `book_tickets` locks the event row, prevents overbooking and own-event bookings, stores the current ticket-price total, and reduces availability atomically.
- A booking keeps its original `total_price`; later event price changes do not rewrite history.
- Cancelling a confirmed booking restores its seats once and keeps the booking row. A cancelled booking cannot be confirmed again.
- Event availability stays between zero and total capacity. If omitted during event creation, it starts at total capacity.
- Passwords are stored as hashes, never as plain text.
- Every table has identity primary keys plus automatic `created_at` and `updated_at` timestamps.
- Foreign keys use `ON DELETE RESTRICT` and are indexed.

---

## Database Tables

### Users Table
Stores people who organize events or book tickets.

Attributes:
- id (Primary Key, `BIGINT GENERATED ALWAYS AS IDENTITY`)
- name (required)
- email (Unique, required)
- password (required, hashed)
- role (`attendee` or `organizer`, default `attendee`)
- created_at, updated_at (`TIMESTAMPTZ`, automatic)

---

### Events Table
Stores events and their capacity, price and organizer.

Attributes:
- id (Primary Key, `BIGINT GENERATED ALWAYS AS IDENTITY`)
- title (required, not unique because different events can share a title)
- description (required)
- category (required)
- date (`TIMESTAMPTZ`, required)
- location (required)
- total_seats (greater than 0)
- available_seats (between 0 and total_seats; starts at total capacity when omitted)
- price (`NUMERIC(10,2)`, 0 or more)
- organizer_id (Foreign Key referencing Users, required)
- created_at, updated_at (`TIMESTAMPTZ`, automatic)

---

### Bookings Table
Stores every booking, including cancelled booking history. It links users and events.

Attributes:
- id (Primary Key, `BIGINT GENERATED ALWAYS AS IDENTITY`)
- event_id (Foreign Key referencing Events, required)
- attendee_id (Foreign Key referencing Users, required)
- tickets_booked (at least 1)
- total_price (`NUMERIC(10,2)`, 0 or more, fixed at booking time)
- status (`confirmed` or `cancelled`, default `confirmed`)
- created_at, updated_at (`TIMESTAMPTZ`, automatic)

---

## Table Relationships

| Relationship | Forward | Reverse | Meaning |
|---|:---:|:---:|---|
| User → Events | 1:N | N:1 | A user can organize zero or more events. Each event belongs to one organizer. |
| User → Bookings | 1:N | N:1 | A user can make zero or more bookings. Each booking belongs to one user. |
| Event → Bookings | 1:N | N:1 | An event can receive zero or more bookings. Each booking is for one event. |
| Users ↔ Events (attendance) | M:N | M:N | A user can attend many events and an event can have many attendees. This is implemented through bookings, which stores ticket quantity, price snapshot and status. |

The organizer relationship is separate from the many-to-many attendance relationship.

---

## ERD
ERD link: <https://drawsql.app/draw?t=d3624f0c-7845-40e4-835e-389c2475a6aa&view=1>

The repository also includes `erd.dbml` and `erd.mmd` as importable ERD source files.

---

## queries.sql Explanation

All four queries are in `queries.sql`, in order, and each is labelled with its query number.

---

### Query 1: INNER JOIN
Requirement:  
Show every booking with the attendee name and event details, including cancelled bookings.

Explanation:  
Bookings are joined to users through `attendee_id` and to events through `event_id`. The result includes all statuses and sorts by booking ID.

---

### Query 2: NOT EXISTS
Requirement:  
Find events that have never received a booking.

Explanation: 
For each event, `NOT EXISTS` checks that no booking row points to it. Cancelled bookings still count as history, so a cancelled-only event is not returned.

---

### Query 3: WHERE
Requirement:  
List tech events with an available seat that begin on or after the fixed Dhaka cutoff.

Explanation:  
The category, availability and timestamp conditions are joined with `AND`. Results are sorted by event time, then event ID.

---

### Query 4: GROUP BY and HAVING
Requirement:  
Show confirmed sales and revenue for events with more than two confirmed bookings.

Explanation:  
`WHERE` removes cancelled bookings before grouping. Grouping by event ID keeps same-title events separate. `HAVING` filters the groups after `COUNT` and `SUM` are calculated, then revenue is sorted highest first.

---

## Key Features
- Three-table design with identity keys, indexed foreign keys and database constraints
- Atomic booking function with row locking and overbooking prevention
- Immutable booking-price snapshots and one-time seat restoration on cancellation
- Reports using `INNER JOIN`, `NOT EXISTS`, `WHERE`, `GROUP BY`, `HAVING`, `COUNT` and `SUM`
- PostgreSQL sample dataset with 5 users, 7 events and 15 bookings

---

## Viva Video
Viva video link: V1:<https://drive.google.com/file/d/1y1ZIjjhX7otL13eIyzQ3YHXnL3kU2tAh/view?usp=sharing>
Viva video link: V2:<https://drive.google.com/file/d/1PPEMOJuIz3CuxoRA2aSxOJxeMMtao6eF/view?usp=sharing>
Viva video link: V3:<https://drive.google.com/file/d/1J65jr9w4JarFpoAuRiwJ9vgnhHV9dkKZ/view?usp=sharing>
Viva video link: V4:<https://drive.google.com/file/d/1GLmMZOTfnJhXCjJfKVFD7QnJJt_9517s/view?usp=sharing>

---

## Conclusion
EventHive shows how an event-booking system can preserve reliable booking history, enforce capacity and ownership rules, and produce useful operational and revenue reports.
