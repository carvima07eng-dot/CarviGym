-- V10: AI Mesocycle Periodization Programs, Body Transformation Measurements & B2B Pro Class Operations (PostgreSQL)

-- 1. Training Programs (Periodized Mesocycles)
create table training_programs (
    id bigserial not null,
    user_id bigint not null,
    organization_id bigint,
    assigned_by_user_id bigint,
    name varchar(120) not null,
    description varchar(400),
    goal varchar(24) not null,
    duration_weeks integer not null,
    days_per_week integer not null,
    current_week integer not null default 1,
    deload_week integer,
    active boolean not null default true,
    started_at date not null,
    completed_at timestamp(6),
    created_at timestamp(6) not null,
    primary key (id),
    constraint fk_program_user foreign key (user_id) references users(id),
    constraint fk_program_org foreign key (organization_id) references organizations(id) on delete set null,
    constraint fk_program_assigned_by foreign key (assigned_by_user_id) references users(id)
);

-- 2. Program Days (Weekly periodized sessions)
create table program_days (
    id bigserial not null,
    program_id bigint not null,
    week_number integer not null,
    day_number integer not null,
    title varchar(120) not null,
    focus_muscles varchar(120),
    is_deload boolean not null default false,
    intensity_rpe_target float(53) not null default 8.0,
    volume_multiplier float(53) not null default 1.0,
    routine_id bigint,
    completed_workout_id bigint,
    completed_at timestamp(6),
    primary key (id),
    constraint uk_program_day_slot unique (program_id, week_number, day_number),
    constraint fk_program_day_program foreign key (program_id) references training_programs(id) on delete cascade,
    constraint fk_program_day_routine foreign key (routine_id) references routines(id) on delete set null,
    constraint fk_program_day_workout foreign key (completed_workout_id) references workouts(id) on delete set null
);

-- 3. Body Measurements & Anthropometric Transformation Tracker
create table body_measurements (
    id bigserial not null,
    user_id bigint not null,
    measured_on date not null,
    weight_kg float(53),
    body_fat_pct float(53),
    neck_cm float(53),
    shoulders_cm float(53),
    chest_cm float(53),
    waist_cm float(53),
    hips_cm float(53),
    left_bicep_cm float(53),
    right_bicep_cm float(53),
    left_thigh_cm float(53),
    right_thigh_cm float(53),
    left_calf_cm float(53),
    right_calf_cm float(53),
    notes varchar(300),
    created_at timestamp(6) not null,
    primary key (id),
    constraint uk_body_meas_user_date unique (user_id, measured_on),
    constraint fk_body_meas_user foreign key (user_id) references users(id)
);

-- 4. B2B Recurring Classes & Live Attendance Tracking
alter table gym_classes add column recurrence_group_id varchar(36);
alter table gym_class_bookings add column attendance_marked_at timestamp(6);
alter table gym_class_bookings add column attendance_marked_by_user_id bigint;

-- 5. Performance Indexes
create index idx_programs_user_active on training_programs (user_id, active, created_at desc);
create index idx_program_days_prog_week on program_days (program_id, week_number, day_number);
create index idx_body_meas_user_date on body_measurements (user_id, measured_on desc);
create index idx_gym_classes_recurrence on gym_classes (organization_id, recurrence_group_id);
