-- V15: Prevent duplicate OPEN content reports per reporter/target (race-safe).
-- H2 lacks partial unique indexes; unique on (reporter,target,status) prevents duplicate OPEN rows
-- while still allowing a later OPEN report after a previous report was closed/resolved.
DELETE FROM content_reports
WHERE id IN (
    SELECT a.id
    FROM content_reports a
    JOIN content_reports b
      ON a.reporter_id = b.reporter_id
     AND a.target_type = b.target_type
     AND a.target_id = b.target_id
     AND a.status = 'OPEN'
     AND b.status = 'OPEN'
     AND a.id > b.id
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_content_reports_open_reporter_target_status
    ON content_reports (reporter_id, target_type, target_id, status);
