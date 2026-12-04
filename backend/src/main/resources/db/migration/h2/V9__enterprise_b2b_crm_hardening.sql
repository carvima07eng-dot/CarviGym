-- V9: Enterprise B2B SaaS, Personal Trainer Coaching CRM, Corporate HR Wellbeing & Hardening (H2)

-- 1. organizations additions
alter table organizations add column tagline varchar(140);
alter table organizations add column is_demo boolean not null default false;
alter table organizations add column logo_url varchar(500);
alter table organizations add column parent_organization_id bigint;
alter table organizations add column site_label varchar(80);
alter table organizations add column billing_cycle varchar(16) not null default 'MONTHLY';
alter table organizations add column trial_ends_at timestamp(6);
alter table organizations add column trial_tier varchar(20);
alter table organizations add column billing_email varchar(160);
alter table organizations add column default_departments varchar(400);
alter table organizations add column hr_daily_absenteeism_cost_eur float(53) not null default 180.0;
alter table organizations add column hr_baseline_absenteeism_days float(53) not null default 9.5;
alter table organizations add column require_join_approval boolean not null default false;

alter table organizations
    add constraint fk_org_parent foreign key (parent_organization_id) references organizations(id) on delete set null;

-- 2. users addition
alter table users add column is_demo boolean not null default false;

-- 3. organization_members additions
alter table organization_members add column share_wellness_aggregate boolean not null default false;
alter table organization_members add column wellness_consent_updated_at timestamp(6);
alter table organization_members add column assigned_coach_user_id bigint;
alter table organization_members add column coaching_capacity integer not null default 25;
alter table organization_members add column coach_specialty varchar(100);
alter table organization_members add column target_workouts_per_week integer;
alter table organization_members add column target_weight_kg float(53);
alter table organization_members add column target_calories integer;
alter table organization_members add column target_protein_g integer;
alter table organization_members add column body_goal_summary varchar(240);
alter table organization_members add column goal_target_date date;
alter table organization_members add column last_coach_checkin_at timestamp(6);

alter table organization_members
    add constraint fk_org_member_coach foreign key (assigned_coach_user_id) references users(id);

-- 4. routines additions & widened description
alter table routines alter column description set data type varchar(500);
alter table routines add column assigned_by_user_id bigint;
alter table routines add column assigned_by_org_id bigint;
alter table routines add column source_routine_id bigint;
alter table routines add column coach_note varchar(400);
alter table routines add column target_days_per_week integer;
alter table routines add column assigned_at timestamp(6);
alter table routines add column organization_id bigint;
alter table routines add column is_club_template boolean not null default false;

alter table routines
    add constraint fk_routine_assigned_by_user foreign key (assigned_by_user_id) references users(id);
alter table routines
    add constraint fk_routine_assigned_by_org foreign key (assigned_by_org_id) references organizations(id) on delete set null;
alter table routines
    add constraint fk_routine_source foreign key (source_routine_id) references routines(id) on delete set null;
alter table routines
    add constraint fk_routine_org foreign key (organization_id) references organizations(id) on delete set null;

-- 5. workouts addition
alter table workouts add column routine_id bigint;
alter table workouts
    add constraint fk_workout_routine foreign key (routine_id) references routines(id) on delete set null;

-- 6. gym_classes addition
alter table gym_classes add column coach_user_id bigint;
alter table gym_classes
    add constraint fk_gym_class_coach_user foreign key (coach_user_id) references users(id);

-- 7. daily_wellness_logs additions + backfill
alter table daily_wellness_logs add column wellbeing_check_in_logged boolean not null default false;
alter table daily_wellness_logs add column soreness_level integer;
update daily_wellness_logs
   set wellbeing_check_in_logged = true
 where sleep_hours > 0 or energy_level <> 3 or stress_level <> 2;

-- 8. challenges additions & expanded scope/type checks (H2-safe copy-drop-rename)
alter table challenges add column organization_id bigint;
alter table challenges add column team_mode varchar(20) not null default 'INDIVIDUAL';
alter table challenges add column target_value float(53);
alter table challenges add column reward_xp integer not null default 150;

alter table challenges
    add constraint fk_challenge_org foreign key (organization_id) references organizations(id) on delete set null;

alter table challenges add column scope_v2 varchar(255);
update challenges set scope_v2 = scope;
alter table challenges drop column scope;
alter table challenges alter column scope_v2 rename to scope;
alter table challenges alter column scope set not null;
alter table challenges add constraint chk_challenges_scope check (scope in ('GLOBAL','FRIENDS','ORGANIZATION'));

alter table challenges add column type_v2 varchar(255);
update challenges set type_v2 = type;
alter table challenges drop column type;
alter table challenges alter column type_v2 rename to type;
alter table challenges alter column type set not null;
alter table challenges add constraint chk_challenges_type check (type in ('WEEKLY','MONTHLY','CUSTOM'));

-- 9. challenge_participants addition
alter table challenge_participants add column reward_claimed boolean not null default false;

-- 10. New tables: coaching_notes, coaching_nudges, organization_quote_requests
create table coaching_notes (
    id bigint generated by default as identity,
    organization_id bigint not null,
    client_user_id bigint not null,
    author_user_id bigint not null,
    category varchar(24) not null default 'GENERAL',
    visibility varchar(24) not null default 'STAFF_ONLY',
    content varchar(1000) not null,
    pinned boolean not null default false,
    related_workout_id bigint,
    created_at timestamp(6) not null,
    updated_at timestamp(6) not null,
    primary key (id),
    constraint fk_coaching_note_org foreign key (organization_id) references organizations(id),
    constraint fk_coaching_note_client foreign key (client_user_id) references users(id),
    constraint fk_coaching_note_author foreign key (author_user_id) references users(id),
    constraint fk_coaching_note_workout foreign key (related_workout_id) references workouts(id) on delete set null
);

create table coaching_nudges (
    id bigint generated by default as identity,
    organization_id bigint not null,
    client_user_id bigint not null,
    sender_user_id bigint not null,
    nudge_type varchar(24) not null default 'CHECKIN',
    message varchar(500) not null,
    chat_message_id bigint,
    created_at timestamp(6) not null,
    primary key (id),
    constraint fk_coaching_nudge_org foreign key (organization_id) references organizations(id),
    constraint fk_coaching_nudge_client foreign key (client_user_id) references users(id),
    constraint fk_coaching_nudge_sender foreign key (sender_user_id) references users(id),
    constraint fk_coaching_nudge_chat foreign key (chat_message_id) references chat_messages(id) on delete set null
);

create table organization_quote_requests (
    id bigint generated by default as identity,
    organization_id bigint,
    requested_by_user_id bigint not null,
    org_type varchar(20) not null,
    requested_tier varchar(20) not null,
    billing_cycle varchar(16) not null default 'ANNUAL',
    estimated_seats integer not null,
    locations_count integer not null default 1,
    company_name varchar(120) not null,
    contact_name varchar(100) not null,
    contact_email varchar(160) not null,
    estimated_monthly_eur float(53) not null,
    estimated_annual_eur float(53) not null,
    notes varchar(800),
    status varchar(24) not null default 'NEW',
    created_at timestamp(6) not null,
    primary key (id),
    constraint fk_org_quote_org foreign key (organization_id) references organizations(id) on delete set null,
    constraint fk_org_quote_requester foreign key (requested_by_user_id) references users(id)
);

-- 11. Performance indexes
create index idx_org_public_created on organizations (is_public_directory, created_at desc);
create index idx_org_parent on organizations (parent_organization_id);
create index idx_org_members_org_coach on organization_members (organization_id, assigned_coach_user_id);
create index idx_org_members_org_status on organization_members (organization_id, membership_status);
create index idx_org_members_org_dept on organization_members (organization_id, department);
create index idx_gym_bookings_user on gym_class_bookings (user_id);
create index idx_gym_classes_org_coach on gym_classes (organization_id, coach_user_id);
create index idx_challenges_org_active on challenges (organization_id, is_active, end_date);
create index idx_workouts_finished_at on workouts (finished_at);
create index idx_workouts_user_routine_finished on workouts (user_id, routine_id, finished_at);
create index idx_refresh_tokens_expires on refresh_tokens (expires_at);
create index idx_wellness_wellbeing_date on daily_wellness_logs (wellbeing_check_in_logged, log_date);
create index idx_coaching_notes_org_client on coaching_notes (organization_id, client_user_id, pinned desc, created_at desc);
create index idx_coaching_nudges_org_client on coaching_nudges (organization_id, client_user_id, created_at desc);
create index idx_org_quotes_org_created on organization_quote_requests (organization_id, created_at desc);
