-- A day-only event keeps its calendar date in events.occurred_at. This
-- separate key places it among timed events without inventing a clock reading.
CREATE TABLE event_day_order (
  event_id TEXT PRIMARY KEY REFERENCES events(id) ON DELETE CASCADE,
  sort_at TEXT NOT NULL
) STRICT;
CREATE VIEW ordered_events AS
  SELECT e.rowid AS rowid,e.*,coalesce(d.sort_at,e.occurred_at) AS sort_at
  FROM events e LEFT JOIN event_day_order d ON d.event_id=e.id;
