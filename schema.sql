-- EventHive database schema
-- PostgreSQL

CREATE TABLE users (
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name       TEXT        NOT NULL,
    email      TEXT        NOT NULL UNIQUE,
    password   TEXT        NOT NULL,
    role       TEXT        NOT NULL DEFAULT 'attendee',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT users_role_check CHECK (role IN ('attendee', 'organizer'))
);

CREATE TABLE events (
    id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title           TEXT           NOT NULL,
    description     TEXT           NOT NULL,
    category        TEXT           NOT NULL,
    date            TIMESTAMPTZ    NOT NULL,
    location        TEXT           NOT NULL,
    total_seats     INTEGER        NOT NULL,
    available_seats INTEGER        NOT NULL,
    price           NUMERIC(10, 2) NOT NULL,
    organizer_id    BIGINT         NOT NULL,
    created_at      TIMESTAMPTZ    NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ    NOT NULL DEFAULT now(),
    CONSTRAINT events_total_seats_check CHECK (total_seats > 0),
    CONSTRAINT events_available_seats_check
        CHECK (available_seats >= 0 AND available_seats <= total_seats),
    CONSTRAINT events_price_check CHECK (price >= 0),
    CONSTRAINT events_organizer_id_fkey
        FOREIGN KEY (organizer_id) REFERENCES users (id) ON DELETE RESTRICT
);

CREATE TABLE bookings (
    id             BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_id       BIGINT         NOT NULL,
    attendee_id    BIGINT         NOT NULL,
    tickets_booked INTEGER        NOT NULL,
    total_price    NUMERIC(10, 2) NOT NULL,
    status         TEXT           NOT NULL DEFAULT 'confirmed',
    created_at     TIMESTAMPTZ    NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ    NOT NULL DEFAULT now(),
    CONSTRAINT bookings_tickets_booked_check CHECK (tickets_booked >= 1),
    CONSTRAINT bookings_total_price_check CHECK (total_price >= 0),
    CONSTRAINT bookings_status_check CHECK (status IN ('confirmed', 'cancelled')),
    CONSTRAINT bookings_event_id_fkey
        FOREIGN KEY (event_id) REFERENCES events (id) ON DELETE RESTRICT,
    CONSTRAINT bookings_attendee_id_fkey
        FOREIGN KEY (attendee_id) REFERENCES users (id) ON DELETE RESTRICT
);

CREATE INDEX events_organizer_id_idx ON events (organizer_id);
CREATE INDEX bookings_event_id_idx ON bookings (event_id);
CREATE INDEX bookings_attendee_id_idx ON bookings (attendee_id);

-- If availability is omitted, a new event starts with its full capacity.
CREATE FUNCTION set_initial_available_seats()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.available_seats IS NULL THEN
        NEW.available_seats := NEW.total_seats;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER events_set_initial_available_seats
BEFORE INSERT ON events
FOR EACH ROW
EXECUTE FUNCTION set_initial_available_seats();

-- One reusable timestamp function serves all three tables.
CREATE FUNCTION set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;

CREATE TRIGGER users_set_updated_at
BEFORE UPDATE ON users
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER events_set_updated_at
BEFORE UPDATE ON events
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER bookings_set_updated_at
BEFORE UPDATE ON bookings
FOR EACH ROW
EXECUTE FUNCTION set_updated_at();

-- Direct inserts are allowed for imports, but never for one's own event.
CREATE FUNCTION reject_own_event_booking()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_organizer_id BIGINT;
BEGIN
    SELECT e.organizer_id
    INTO v_organizer_id
    FROM events AS e
    WHERE e.id = NEW.event_id;

    IF NEW.attendee_id = v_organizer_id THEN
        RAISE EXCEPTION 'an organizer cannot book their own event';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER bookings_reject_own_event
BEFORE INSERT ON bookings
FOR EACH ROW
EXECUTE FUNCTION reject_own_event_booking();

-- The application entry point for an atomic, correctly priced booking.
CREATE FUNCTION book_tickets(
    p_event_id BIGINT,
    p_attendee_id BIGINT,
    p_tickets INTEGER
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_event events%ROWTYPE;
    v_booking_id BIGINT;
BEGIN
    IF p_tickets IS NULL OR p_tickets < 1 THEN
        RAISE EXCEPTION 'ticket quantity must be at least 1';
    END IF;

    SELECT e.*
    INTO STRICT v_event
    FROM events AS e
    WHERE e.id = p_event_id
    FOR UPDATE;

    IF p_attendee_id = v_event.organizer_id THEN
        RAISE EXCEPTION 'an organizer cannot book their own event';
    END IF;

    IF v_event.available_seats < p_tickets THEN
        RAISE EXCEPTION 'not enough available seats';
    END IF;

    INSERT INTO bookings (event_id, attendee_id, tickets_booked, total_price, status)
    VALUES (
        p_event_id,
        p_attendee_id,
        p_tickets,
        p_tickets * v_event.price,
        'confirmed'
    )
    RETURNING id INTO v_booking_id;

    UPDATE events
    SET available_seats = available_seats - p_tickets
    WHERE id = p_event_id;

    RETURN v_booking_id;
END;
$$;

-- Restore seats once and prevent a cancelled booking from being confirmed again.
CREATE FUNCTION handle_booking_status_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.status = 'cancelled' AND NEW.status = 'confirmed' THEN
        RAISE EXCEPTION 'a cancelled booking cannot be confirmed again';
    END IF;

    IF OLD.status = 'confirmed' AND NEW.status = 'cancelled' THEN
        UPDATE events
        SET available_seats = available_seats + OLD.tickets_booked
        WHERE id = OLD.event_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER bookings_handle_status_change
AFTER UPDATE OF status ON bookings
FOR EACH ROW
WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION handle_booking_status_change();

CREATE FUNCTION cancel_booking(p_booking_id BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_status TEXT;
BEGIN
    SELECT b.status
    INTO STRICT v_status
    FROM bookings AS b
    WHERE b.id = p_booking_id
    FOR UPDATE;

    IF v_status = 'cancelled' THEN
        RETURN FALSE;
    END IF;

    UPDATE bookings
    SET status = 'cancelled'
    WHERE id = p_booking_id;

    RETURN TRUE;
END;
$$;
