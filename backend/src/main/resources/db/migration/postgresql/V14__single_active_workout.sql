-- V14: prevent duplicate active workouts per user.
-- Clean up any accidental duplicates by keeping the newest active workout.
WITH ranked AS (
  SELECT id,
         ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY started_at DESC, id DESC) AS rn
  FROM workouts
  WHERE finished_at IS NULL
)
UPDATE workouts
SET finished_at = COALESCE(finished_at, started_at),
    notes = CASE
      WHEN notes IS NULL OR btrim(notes) = '' THEN '[auto-cerrado: sesión activa duplicada]'
      ELSE notes
    END
WHERE id IN (SELECT id FROM ranked WHERE rn > 1);

CREATE UNIQUE INDEX IF NOT EXISTS uq_workouts_one_active_per_user
  ON workouts (user_id)
  WHERE finished_at IS NULL;
