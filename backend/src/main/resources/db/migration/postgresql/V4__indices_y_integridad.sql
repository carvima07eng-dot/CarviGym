-- Performance composite indexes and active-workout uniqueness (PostgreSQL)

create index if not exists idx_umr_muscle_points
    on user_muscle_ranks (muscle_group, rank_points desc);

create index if not exists idx_workouts_user_finished_started
    on workouts (user_id, finished_at, started_at desc);

create unique index if not exists uq_workouts_active_per_user
    on workouts (user_id)
    where finished_at is null;

create index if not exists idx_user_progress_league
    on user_progress (league);

create index if not exists idx_routines_creator_created
    on routines (creator_id, created_at desc);

create index if not exists idx_routines_public_imported
    on routines (is_public, times_imported desc);

create index if not exists idx_routine_exercises_routine_order
    on routine_exercises (routine_id, order_index);

create index if not exists idx_workout_sets_workout_completed
    on workout_sets (workout_id, completed_at);

create index if not exists idx_workout_sets_exercise_completed
    on workout_sets (exercise_id, completed_at);

create index if not exists idx_follows_followed
    on follows (followed_id);

create index if not exists idx_friendships_user2
    on friendships (user2_id);

create index if not exists idx_friend_requests_receiver_status
    on friend_requests (receiver_id, status);

create index if not exists idx_reminders_receiver_created
    on reminders (receiver_id, created_at desc);

create index if not exists idx_exercises_created_by
    on exercises (created_by_id);
