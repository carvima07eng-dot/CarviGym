-- V14: prevent duplicate active workouts per user.
-- Clean up any accidental duplicates by keeping the newest active workout.
UPDATE workouts w
SET finished_at = COALESCE(w.finished_at, w.started_at),
    notes = CASE
      WHEN w.notes IS NULL OR TRIM(w.notes) = '' THEN '[auto-cerrado: sesión activa duplicada]'
      ELSE w.notes
    END
WHERE w.finished_at IS NULL
  AND EXISTS (
    SELECT 1 FROM workouts newer
    WHERE newer.user_id = w.user_id
      AND newer.finished_at IS NULL
      AND (newer.started_at > w.started_at OR (newer.started_at = w.started_at AND newer.id > w.id))
  );

ALTER TABLE workouts
  ADD COLUMN active_slot INT AS (CASE WHEN finished_at IS NULL THEN 1 ELSE NULL END);

CREATE UNIQUE INDEX uq_workouts_one_active_per_user
  ON workouts(user_id, active_slot);
