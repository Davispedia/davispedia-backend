CREATE TABLE /*_*/cowlender_event (
  cwe_id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  cwe_title BLOB NOT NULL,
  cwe_description BLOB NOT NULL,
  cwe_location BLOB NOT NULL,
  cwe_start_utc BLOB DEFAULT NULL,
  cwe_end_utc BLOB DEFAULT NULL,
  cwe_start_date BLOB DEFAULT NULL,
  cwe_end_date BLOB DEFAULT NULL,
  cwe_timezone BLOB NOT NULL,
  cwe_all_day INTEGER NOT NULL DEFAULT 0,
  cwe_status BLOB NOT NULL,
  cwe_category BLOB DEFAULT NULL,
  cwe_external_url BLOB DEFAULT NULL,
  cwe_recurrence_rule BLOB DEFAULT NULL,
  cwe_created_by INTEGER NOT NULL,
  cwe_created_by_name BLOB NOT NULL,
  cwe_created_at BLOB NOT NULL,
  cwe_updated_by INTEGER NOT NULL,
  cwe_updated_by_name BLOB NOT NULL,
  cwe_updated_at BLOB NOT NULL,
  cwe_version INTEGER NOT NULL DEFAULT 1
);

CREATE INDEX /*i*/cowlender_event_timed_range
  ON /*_*/cowlender_event (cwe_all_day, cwe_start_utc, cwe_end_utc);

CREATE INDEX /*i*/cowlender_event_all_day_range
  ON /*_*/cowlender_event (cwe_all_day, cwe_start_date, cwe_end_date);

CREATE INDEX /*i*/cowlender_event_creator
  ON /*_*/cowlender_event (cwe_created_by, cwe_id);

CREATE INDEX /*i*/cowlender_event_category
  ON /*_*/cowlender_event (cwe_category, cwe_start_utc);
