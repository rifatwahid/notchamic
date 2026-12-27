-- Only sums. There is no row for a single person, Mac or request.
CREATE TABLE counts (
    period TEXT NOT NULL,   -- a day, 2026-12-26, or a month, 2026-12 (UTC)
    what   TEXT NOT NULL,   -- users, app, macos, chip or screen
    value  TEXT NOT NULL,   -- for example 27.3; empty for users
    n      INTEGER NOT NULL,
    PRIMARY KEY (period, what, value)
) WITHOUT ROWID;
