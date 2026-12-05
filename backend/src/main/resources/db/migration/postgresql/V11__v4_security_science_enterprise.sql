-- V11: CarviGym v4.0.0 Security Hardening, Auth Rotation, Social Safety, Wellness Presets, Coach Actions, B2B Enterprise Compliance & Performance Indexes (PostgreSQL)

-- 1. Users: token_version, case-insensitive username_normalized, privacy, avatar morphology & personalized wellness targets
alter table users add column token_version integer not null default 0;
alter table users add column username_normalized varchar(20);
update users set username_normalized = lower(username) where username_normalized is null;
alter table users alter column username_normalized set not null;
create unique index idx_users_username_norm on users (username_normalized);

alter table users add column profile_visibility varchar(20) not null default 'PUBLIC';
alter table users add column allow_dms_from varchar(24) not null default 'EVERYONE';
alter table users add column avatar_morphology varchar(20) not null default 'ATHLETIC';
alter table users add column custom_calories_target integer;
alter table users add column custom_protein_target_g integer;
alter table users add column custom_carbs_target_g integer;
alter table users add column custom_fat_target_g integer;
alter table users add column custom_water_target_ml integer;
alter table users add column biological_sex varchar(16);
alter table users add column birth_year integer;
alter table users add column activity_level varchar(24);

-- 2. Refresh Tokens: Rotation family tracking, absolute expiry cap, reuse detection & device metadata
alter table refresh_tokens add column family_id varchar(36);
alter table refresh_tokens add column created_at timestamp(6);
alter table refresh_tokens add column max_expires_at timestamp(6);
alter table refresh_tokens add column used_at timestamp(6);
alter table refresh_tokens add column revoked_at timestamp(6);
alter table refresh_tokens add column replaced_by_id varchar(36);
alter table refresh_tokens add column user_agent varchar(255);
alter table refresh_tokens add column ip_address varchar(64);

update refresh_tokens
   set family_id = id,
       created_at = current_timestamp,
       max_expires_at = expires_at
 where family_id is null;

alter table refresh_tokens alter column family_id set not null;
alter table refresh_tokens alter column created_at set not null;
alter table refresh_tokens alter column max_expires_at set not null;

create index idx_refresh_token_family on refresh_tokens (family_id);
drop index if exists idx_refresh_tokens_expires;
create index idx_refresh_token_expires_at on refresh_tokens (expires_at);

-- 3. Social Safety (Blocks & Reports) & Rich Post Reactions
create table user_blocks (
    id bigserial not null,
    blocker_id bigint not null,
    blocked_id bigint not null,
    created_at timestamp(6) not null,
    primary key (id),
    constraint uk_user_blocks_pair unique (blocker_id, blocked_id),
    constraint fk_user_blocks_blocker foreign key (blocker_id) references users(id),
    constraint fk_user_blocks_blocked foreign key (blocked_id) references users(id)
);

create table content_reports (
    id bigserial not null,
    reporter_id bigint not null,
    target_type varchar(20) not null,
    target_id bigint not null,
    reason varchar(64) not null,
    details varchar(500),
    status varchar(20) not null default 'OPEN',
    created_at timestamp(6) not null,
    primary key (id),
    constraint fk_content_reports_reporter foreign key (reporter_id) references users(id)
);

alter table post_likes add column reaction_type varchar(16) not null default 'FIRE';

-- 4. Wellness Meal Presets
create table meal_presets (
    id bigserial not null,
    user_id bigint,
    name varchar(120) not null,
    meal_type varchar(24) not null default 'SNACK',
    calories integer not null,
    protein_g integer not null default 0,
    carbs_g integer not null default 0,
    fat_g integer not null default 0,
    use_count integer not null default 0,
    created_at timestamp(6) not null,
    primary key (id),
    constraint fk_meal_presets_user foreign key (user_id) references users(id)
);

-- 5. Coach Action Cards
alter table coach_messages add column actions_json varchar(8000);

-- 6. Gamification & Progress Idempotency / Optimistic Locking
alter table xp_events add column event_key varchar(120);
create index idx_xp_events_user_key on xp_events (user_id, event_key);
alter table user_progress add column version bigint not null default 0;

-- 7. B2B Enterprise v4.0: Access Policy, Waivers/PAR-Q+, PT Packs/Ledger, Retention Playbooks, Audit Logs & Targeted Announcements
alter table organizations add column allow_self_check_in boolean not null default true;
alter table organizations add column require_waiver_for_access boolean not null default false;
alter table organizations add column late_cancel_hours integer not null default 0;
alter table organizations add column version bigint not null default 0;

alter table organization_members add column share_wellness_with_coach boolean not null default false;
alter table organization_members add column emergency_contact_name varchar(100);
alter table organization_members add column emergency_contact_phone varchar(32);
alter table organization_members add column emergency_contact_relation varchar(40);
alter table organization_members add column parq_clearance_status varchar(24) not null default 'UNSIGNED';
alter table organization_members add column pt_credits_remaining integer not null default 0;
alter table organization_members add column version bigint not null default 0;

alter table club_announcements add column audience_scope varchar(24) not null default 'ALL';
alter table club_announcements add column target_department varchar(80);
alter table club_announcements add column target_coach_user_id bigint;
alter table club_announcements add column priority varchar(16) not null default 'NORMAL';
alter table club_announcements add column expires_at timestamp(6);
alter table club_announcements add column updated_at timestamp(6);

alter table club_announcements
    add constraint fk_announcement_target_coach foreign key (target_coach_user_id) references users(id) on delete set null;

create table club_announcement_reads (
    id bigserial not null,
    announcement_id bigint not null,
    user_id bigint not null,
    read_at timestamp(6) not null,
    primary key (id),
    constraint uk_announcement_read_pair unique (announcement_id, user_id),
    constraint fk_announcement_read_ann foreign key (announcement_id) references club_announcements(id) on delete cascade,
    constraint fk_announcement_read_user foreign key (user_id) references users(id)
);

create table organization_audit_logs (
    id bigserial not null,
    organization_id bigint not null,
    actor_user_id bigint,
    action varchar(64) not null,
    target_type varchar(40),
    target_id bigint,
    summary varchar(500) not null,
    metadata_json varchar(4000),
    ip_address varchar(64),
    created_at timestamp(6) not null,
    primary key (id),
    constraint fk_org_audit_org foreign key (organization_id) references organizations(id) on delete cascade,
    constraint fk_org_audit_actor foreign key (actor_user_id) references users(id) on delete set null
);

create table club_waiver_templates (
    id bigserial not null,
    organization_id bigint not null,
    title varchar(140) not null,
    version_number integer not null default 1,
    legal_body varchar(8000) not null,
    require_parq boolean not null default true,
    require_emergency_contact boolean not null default true,
    active boolean not null default true,
    created_by_user_id bigint,
    created_at timestamp(6) not null,
    updated_at timestamp(6) not null,
    primary key (id),
    constraint fk_waiver_tpl_org foreign key (organization_id) references organizations(id) on delete cascade,
    constraint fk_waiver_tpl_creator foreign key (created_by_user_id) references users(id) on delete set null
);

create table member_waiver_acceptances (
    id bigserial not null,
    organization_id bigint not null,
    waiver_template_id bigint not null,
    user_id bigint not null,
    template_version integer not null,
    signed_full_name varchar(120) not null,
    parq_answers_json varchar(2000),
    parq_flagged boolean not null default false,
    clearance_status varchar(24) not null default 'CLEARED',
    emergency_contact_name varchar(100),
    emergency_contact_phone varchar(32),
    emergency_contact_relation varchar(40),
    ip_address varchar(64),
    accepted_at timestamp(6) not null,
    primary key (id),
    constraint fk_waiver_acc_org foreign key (organization_id) references organizations(id) on delete cascade,
    constraint fk_waiver_acc_tpl foreign key (waiver_template_id) references club_waiver_templates(id),
    constraint fk_waiver_acc_user foreign key (user_id) references users(id)
);

create table pt_session_packs (
    id bigserial not null,
    organization_id bigint not null,
    user_id bigint not null,
    coach_user_id bigint,
    pack_name varchar(120) not null,
    total_credits integer not null,
    remaining_credits integer not null,
    price_eur float(53) not null default 0.0,
    expires_at date,
    status varchar(24) not null default 'ACTIVE',
    notes varchar(400),
    created_by_user_id bigint,
    created_at timestamp(6) not null,
    updated_at timestamp(6) not null,
    primary key (id),
    constraint fk_pt_pack_org foreign key (organization_id) references organizations(id) on delete cascade,
    constraint fk_pt_pack_user foreign key (user_id) references users(id),
    constraint fk_pt_pack_coach foreign key (coach_user_id) references users(id) on delete set null,
    constraint fk_pt_pack_creator foreign key (created_by_user_id) references users(id) on delete set null
);

create table pt_credit_transactions (
    id bigserial not null,
    organization_id bigint not null,
    pack_id bigint,
    user_id bigint not null,
    delta_credits integer not null,
    balance_after integer not null,
    transaction_type varchar(24) not null,
    reason varchar(300),
    actor_user_id bigint,
    created_at timestamp(6) not null,
    primary key (id),
    constraint fk_pt_tx_org foreign key (organization_id) references organizations(id) on delete cascade,
    constraint fk_pt_tx_pack foreign key (pack_id) references pt_session_packs(id) on delete set null,
    constraint fk_pt_tx_user foreign key (user_id) references users(id),
    constraint fk_pt_tx_actor foreign key (actor_user_id) references users(id) on delete set null
);

create table retention_playbooks (
    id bigserial not null,
    organization_id bigint not null,
    name varchar(120) not null,
    trigger_type varchar(32) not null,
    inactivity_days integer not null default 14,
    channel varchar(24) not null default 'CHAT_NUDGE',
    message_template varchar(600) not null,
    active boolean not null default true,
    created_by_user_id bigint,
    created_at timestamp(6) not null,
    updated_at timestamp(6) not null,
    primary key (id),
    constraint fk_ret_pb_org foreign key (organization_id) references organizations(id) on delete cascade,
    constraint fk_ret_pb_creator foreign key (created_by_user_id) references users(id) on delete set null
);

create table retention_interventions (
    id bigserial not null,
    organization_id bigint not null,
    playbook_id bigint,
    user_id bigint not null,
    assigned_staff_user_id bigint,
    risk_score float(53) not null default 0.0,
    status varchar(24) not null default 'OPEN',
    outcome varchar(40),
    notes varchar(500),
    chat_message_id bigint,
    triggered_at timestamp(6) not null,
    resolved_at timestamp(6),
    primary key (id),
    constraint fk_ret_int_org foreign key (organization_id) references organizations(id) on delete cascade,
    constraint fk_ret_int_pb foreign key (playbook_id) references retention_playbooks(id) on delete set null,
    constraint fk_ret_int_user foreign key (user_id) references users(id),
    constraint fk_ret_int_staff foreign key (assigned_staff_user_id) references users(id) on delete set null,
    constraint fk_ret_int_chat foreign key (chat_message_id) references chat_messages(id) on delete set null
);

-- 8. Drop Redundant Non-FK-Bound Indexes & Create Performance / Anti-Deadlock Indexes
-- Note: H2 binds FKmxvu1mfmio4vj80lja1gnryg6 and FKpf8ql3wbw2drijbk1ugfvki3d directly to idx_umr_user / idx_workout_user,
-- so only PostgreSQL drops those two single-column indexes while both engines drop idx_umr_muscle_group and idx_wellness_user_date.
drop index if exists idx_umr_muscle_group;
drop index if exists idx_wellness_user_date;

create index idx_workouts_routine on workouts (routine_id);
create index idx_boss_damage_user on boss_damage_logs (user_id);
create index idx_challenge_participants_user on challenge_participants (user_id);
create index idx_streaks_last_workout_current on streaks (last_workout_date, current_streak);
create index idx_program_days_completed_workout on program_days (completed_workout_id);
create index idx_program_days_routine on program_days (routine_id);
create index idx_coaching_notes_workout on coaching_notes (related_workout_id);
create index idx_coaching_nudges_chat on coaching_nudges (chat_message_id);
create index idx_programs_org on training_programs (organization_id);
create index idx_routines_assigned_org_creator on routines (assigned_by_org_id, creator_id, assigned_at desc);
create index idx_routines_org_template on routines (organization_id, is_club_template);
create index idx_routines_source on routines (source_routine_id);
create index idx_org_members_status_role_renewal on organization_members (membership_status, role, renewal_date);
create index idx_wellness_user_wellbeing_date on daily_wellness_logs (user_id, wellbeing_check_in_logged, log_date);
create index idx_chat_receiver_read_sender on chat_messages (receiver_id, is_read, sender_id);
create index idx_chat_sender_receiver_created on chat_messages (sender_id, receiver_id, created_at desc);
create index idx_posts_visibility_created_id on posts (visibility, created_at desc, id desc);
create index idx_comments_post_created_id on comments (post_id, created_at asc, id asc);
create index idx_post_likes_user_post on post_likes (user_id, post_id);
create index idx_gym_checkins_org_open on gym_check_ins (organization_id, checked_out_at, checked_in_at);
create index idx_gym_bookings_user_status on gym_class_bookings (user_id, status);
create index idx_user_blocks_blocked_blocker on user_blocks (blocked_id, blocker_id);
create index idx_content_reports_status_created on content_reports (status, created_at desc);
create index idx_meal_presets_user_use on meal_presets (user_id, use_count desc);
create index idx_announcement_reads_user on club_announcement_reads (user_id, read_at desc);
create index idx_org_audit_org_created on organization_audit_logs (organization_id, created_at desc);
create index idx_org_audit_actor on organization_audit_logs (actor_user_id, created_at desc);
create index idx_waiver_tpl_org_active on club_waiver_templates (organization_id, active, version_number desc);
create index idx_waiver_acc_org_user on member_waiver_acceptances (organization_id, user_id, accepted_at desc);
create index idx_pt_packs_org_user_status on pt_session_packs (organization_id, user_id, status);
create index idx_pt_tx_org_user_created on pt_credit_transactions (organization_id, user_id, created_at desc);
create index idx_ret_pb_org_active on retention_playbooks (organization_id, active);
create index idx_ret_int_org_status on retention_interventions (organization_id, status, triggered_at desc);
create index idx_ret_int_user on retention_interventions (user_id, triggered_at desc);

-- PostgreSQL-only: drop redundant single-column indexes (H2 binds FKs to them) & enforce single active program per user
drop index if exists idx_umr_user;
drop index if exists idx_workout_user;
create unique index uq_training_programs_one_active_per_user on training_programs (user_id) where active = true;
