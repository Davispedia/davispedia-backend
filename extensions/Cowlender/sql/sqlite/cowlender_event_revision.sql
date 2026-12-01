CREATE TABLE /*_*/cowlender_event_revision (
  cwr_id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  cwr_event_id INTEGER NOT NULL,
  cwr_event_version INTEGER NOT NULL,
  cwr_action BLOB NOT NULL,
  cwr_actor_id INTEGER NOT NULL,
  cwr_actor_name BLOB NOT NULL,
  cwr_changed_at BLOB NOT NULL,
  cwr_snapshot BLOB NOT NULL
);

CREATE UNIQUE INDEX /*i*/cowlender_revision_event_version
  ON /*_*/cowlender_event_revision (cwr_event_id, cwr_event_version);

CREATE INDEX /*i*/cowlender_revision_actor
  ON /*_*/cowlender_event_revision (cwr_actor_id, cwr_changed_at);
