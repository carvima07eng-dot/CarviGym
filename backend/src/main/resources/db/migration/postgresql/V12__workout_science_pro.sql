-- V12: CarviGym v4.0.0 Workout Science Pro (SetTypes, Decimal RPE, Supersets, Exercise Taxonomy, Custom Scoped Uniqueness, Favorites & Program Integrity) (PostgreSQL)

-- 1. Workouts: expand notes column to varchar(500) matching Workout entity
alter table workouts alter column notes set data type varchar(500);

-- 2. Workout Sets: SetType, Superset Group, Set Notes & Decimal RPE (float(53))
alter table workout_sets add column set_type varchar(16) not null default 'NORMAL';
alter table workout_sets add constraint chk_workout_sets_set_type check (set_type in ('NORMAL','WARMUP','DROPSET','FAILURE'));
alter table workout_sets add column superset_group varchar(8);
alter table workout_sets add column notes varchar(255);

do $$
declare
    c_name text;
begin
    for c_name in
        select con.conname
          from pg_constraint con
          join pg_class rel on rel.oid = con.conrelid
          join pg_attribute att on att.attrelid = rel.oid and att.attnum = any(con.conkey)
         where rel.relname = 'workout_sets'
           and pg_table_is_visible(rel.oid)
           and con.contype = 'c'
           and att.attname = 'rpe'
    loop
        execute format('alter table workout_sets drop constraint %I', c_name);
    end loop;
end $$;

alter table workout_sets alter column rpe type float(53) using rpe::double precision;
alter table workout_sets add constraint chk_workout_sets_rpe check (rpe is null or (rpe >= 1.0 and rpe <= 10.0));
create index idx_workout_sets_workout_ex_type on workout_sets (workout_id, exercise_id, set_type);

-- 3. Routine Exercises: Superset Group
alter table routine_exercises add column superset_group varchar(8);

-- 4. Exercises: Taxonomy (Equipment, Difficulty, MovementPattern, DefaultRestSeconds), Soft-Archive & Scoped Uniqueness
alter table exercises add column equipment varchar(24) not null default 'MACHINE';
alter table exercises add constraint chk_exercises_equipment check (equipment in ('BARBELL','DUMBBELL','CABLE','MACHINE','BODYWEIGHT','KETTLEBELL','BAND','OTHER'));
alter table exercises add column difficulty varchar(16) not null default 'INTERMEDIATE';
alter table exercises add constraint chk_exercises_difficulty check (difficulty in ('BEGINNER','INTERMEDIATE','ADVANCED'));
alter table exercises add column movement_pattern varchar(24);
alter table exercises add constraint chk_exercises_movement_pattern check (movement_pattern is null or movement_pattern in ('PUSH_HORIZONTAL','PUSH_VERTICAL','PULL_HORIZONTAL','PULL_VERTICAL','SQUAT','HINGE','LUNGE','CARRY','CORE','ISOLATION'));
alter table exercises add column default_rest_seconds integer;
alter table exercises add constraint chk_exercises_default_rest check (default_rest_seconds is null or (default_rest_seconds >= 15 and default_rest_seconds <= 600));
alter table exercises add column archived boolean not null default false;
create index idx_exercises_equipment_diff on exercises (equipment, difficulty, archived);

do $$
declare
    c_name text;
begin
    for c_name in
        select con.conname
          from pg_constraint con
          join pg_class rel on rel.oid = con.conrelid
          join pg_attribute att on att.attrelid = rel.oid and att.attnum = any(con.conkey)
         where rel.relname = 'exercises'
           and pg_table_is_visible(rel.oid)
           and con.contype = 'u'
           and array_length(con.conkey, 1) = 1
           and att.attname = 'name'
    loop
        execute format('alter table exercises drop constraint %I', c_name);
    end loop;
end $$;

create unique index uq_exercises_default_name on exercises (lower(name)) where is_default = true;
create unique index uq_exercises_custom_owner_name on exercises (created_by_id, lower(name)) where is_default = false and archived = false and created_by_id is not null;

-- 5. User Favorite Exercises
create table user_favorite_exercises (
    id bigserial not null,
    user_id bigint not null,
    exercise_id bigint not null,
    created_at timestamp(6) not null,
    primary key (id),
    constraint uk_user_fav_exercise unique (user_id, exercise_id),
    constraint fk_user_fav_exercise_user foreign key (user_id) references users(id) on delete cascade,
    constraint fk_user_fav_exercise_ex foreign key (exercise_id) references exercises(id) on delete cascade
);
create index idx_user_fav_exercises_user on user_favorite_exercises (user_id, created_at desc);

-- 6. Program Days: One Finished Workout Cannot Be Linked Twice
create unique index uq_program_days_completed_workout on program_days (completed_workout_id) where completed_workout_id is not null;
