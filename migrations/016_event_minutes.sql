-- Keep original timestamps intact. Events in one minute tie on sort_at
-- and use the existing insertion-order tie breaker.
DROP VIEW main.ordered_events;
CREATE VIEW main.ordered_events AS
  SELECT e.rowid AS rowid,e.*,
    substr(coalesce(d.sort_at,e.occurred_at),1,16) || ':00Z' AS sort_at
  FROM events e LEFT JOIN event_day_order d ON d.event_id=e.id;
