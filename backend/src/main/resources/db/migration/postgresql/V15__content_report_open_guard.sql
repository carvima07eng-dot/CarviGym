-- V15: Prevent duplicate OPEN content reports per reporter/target (race-safe).
DELETE FROM content_reports a
USING content_reports b
WHERE a.id > b.id
  AND a.reporter_id = b.reporter_id
  AND a.target_type = b.target_type
  AND a.target_id = b.target_id
  AND a.status = 'OPEN'
  AND b.status = 'OPEN';

CREATE UNIQUE INDEX IF NOT EXISTS uq_content_reports_open_reporter_target
    ON content_reports (reporter_id, target_type, target_id)
    WHERE status = 'OPEN';
