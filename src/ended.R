# Only the final transfer counts. Match both the event and its parent so a
# pool lists each child once, and a later Thaw stays with its own record.
ended_outcomes <- function(db,ids) {
  if (!length(ids)) return(list())
  rows <- query(db,paste0("SELECT g.id,z.id AS event_id,z.kind,z.occurred_at,
      e.effective_note AS reason,
      (SELECT json_group_array(json_object('id',c.id,'label',c.label) ORDER BY r.rowid)
       FROM group_relations r JOIN culture_groups c ON c.id=r.child_id
       WHERE r.event_id=z.id AND r.parent_id=g.id) AS children,
      f.id AS stock_id,f.label AS stock_label,s.label AS sample_label
    FROM json_each(?) page JOIN culture_groups g ON g.id=page.value
    ",group_exit_sql,"
    LEFT JOIN effective_events e ON e.id=z.id AND z.kind='end'
    LEFT JOIN frozen_stocks f ON f.freeze_event_id=z.id
    LEFT JOIN harvest_samples s ON s.event_id=z.id
    WHERE g.status='ended' ORDER BY page.key"),json(as.list(unique(ids))))
  setNames(lapply(records(rows[-1L]),function(row) {
    row$children <- decode(row$children)
    row
  }),rows$id)
}
