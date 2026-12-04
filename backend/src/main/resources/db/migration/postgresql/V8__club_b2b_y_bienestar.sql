-- V8: Plataforma B2B para Gimnasios y Empresas (Clubs OS) + Bienestar y Nutrición Diaria (PostgreSQL)

create table organizations (
    id bigserial not null,
    name varchar(120) not null,
    slug varchar(80) not null unique,
    org_type varchar(20) not null,
    invite_code varchar(24) not null unique,
    description varchar(500),
    city varchar(80),
    address varchar(200),
    brand_color varchar(16) not null default '#7C5CFF',
    secondary_color varchar(16) not null default '#00D9FF',
    subscription_tier varchar(20) not null default 'PRO',
    max_members integer not null default 500,
    max_capacity integer not null default 80,
    monthly_fee_eur float(53) not null default 49.0,
    is_public_directory boolean not null default true,
    owner_id bigint not null,
    created_at timestamp(6) not null,
    updated_at timestamp(6) not null,
    primary key (id)
);

create table organization_members (
    id bigserial not null,
    organization_id bigint not null,
    user_id bigint not null,
    role varchar(20) not null,
    membership_status varchar(20) not null default 'ACTIVE',
    plan_name varchar(60) not null default 'Plan Ilimitado',
    monthly_price_eur float(53) not null default 49.0,
    department varchar(80),
    pass_token varchar(40) not null unique,
    renewal_date date,
    joined_at timestamp(6) not null,
    last_outreach_at timestamp(6),
    primary key (id),
    constraint uk_org_member_org_user unique (organization_id, user_id)
);

create table gym_check_ins (
    id bigserial not null,
    organization_id bigint not null,
    user_id bigint not null,
    checked_in_by_user_id bigint,
    method varchar(20) not null default 'QR',
    checked_in_at timestamp(6) not null,
    checked_out_at timestamp(6),
    primary key (id)
);

create table gym_classes (
    id bigserial not null,
    organization_id bigint not null,
    title varchar(120) not null,
    description varchar(400),
    category varchar(30) not null,
    coach_name varchar(80) not null,
    room varchar(60),
    start_time timestamp(6) not null,
    duration_minutes integer not null default 50,
    capacity integer not null default 20,
    cancelled boolean not null default false,
    created_by_user_id bigint not null,
    created_at timestamp(6) not null,
    primary key (id)
);

create table gym_class_bookings (
    id bigserial not null,
    gym_class_id bigint not null,
    user_id bigint not null,
    status varchar(20) not null,
    booked_at timestamp(6) not null,
    primary key (id),
    constraint uk_gym_class_booking_class_user unique (gym_class_id, user_id)
);

create table club_announcements (
    id bigserial not null,
    organization_id bigint not null,
    author_id bigint not null,
    title varchar(120) not null,
    content varchar(600) not null,
    category varchar(24) not null default 'GENERAL',
    pinned boolean not null default false,
    created_at timestamp(6) not null,
    primary key (id)
);

create table daily_wellness_logs (
    id bigserial not null,
    user_id bigint not null,
    log_date date not null,
    calories_consumed integer not null default 0,
    calories_target integer not null default 2300,
    protein_g integer not null default 0,
    protein_target_g integer not null default 155,
    carbs_g integer not null default 0,
    carbs_target_g integer not null default 240,
    fat_g integer not null default 0,
    fat_target_g integer not null default 70,
    water_ml integer not null default 0,
    water_target_ml integer not null default 2800,
    sleep_hours float(53) not null default 0.0,
    energy_level integer not null default 3,
    stress_level integer not null default 2,
    body_weight_kg float(53),
    steps integer not null default 0,
    notes varchar(400),
    updated_at timestamp(6) not null,
    primary key (id),
    constraint uk_wellness_user_date unique (user_id, log_date)
);

create table nutrition_entries (
    id bigserial not null,
    user_id bigint not null,
    log_date date not null,
    meal_type varchar(20) not null,
    name varchar(120) not null,
    calories integer not null,
    protein_g integer not null default 0,
    carbs_g integer not null default 0,
    fat_g integer not null default 0,
    created_at timestamp(6) not null,
    primary key (id)
);

create index idx_org_members_user on organization_members (user_id);
create index idx_org_members_org_role on organization_members (organization_id, role);
create index idx_gym_checkins_org_time on gym_check_ins (organization_id, checked_in_at desc);
create index idx_gym_checkins_org_user_time on gym_check_ins (organization_id, user_id, checked_in_at desc);
create index idx_gym_classes_org_start on gym_classes (organization_id, start_time asc);
create index idx_gym_bookings_class_status on gym_class_bookings (gym_class_id, status);
create index idx_club_announcements_org on club_announcements (organization_id, pinned desc, created_at desc);
create index idx_wellness_user_date on daily_wellness_logs (user_id, log_date desc);
create index idx_nutrition_user_date on nutrition_entries (user_id, log_date desc);

alter table if exists organizations
    add constraint fk_org_owner foreign key (owner_id) references users;

alter table if exists organization_members
    add constraint fk_org_member_org foreign key (organization_id) references organizations;

alter table if exists organization_members
    add constraint fk_org_member_user foreign key (user_id) references users;

alter table if exists gym_check_ins
    add constraint fk_checkin_org foreign key (organization_id) references organizations;

alter table if exists gym_check_ins
    add constraint fk_checkin_user foreign key (user_id) references users;

alter table if exists gym_classes
    add constraint fk_class_org foreign key (organization_id) references organizations;

alter table if exists gym_classes
    add constraint fk_class_creator foreign key (created_by_user_id) references users;

alter table if exists gym_class_bookings
    add constraint fk_booking_class foreign key (gym_class_id) references gym_classes;

alter table if exists gym_class_bookings
    add constraint fk_booking_user foreign key (user_id) references users;

alter table if exists club_announcements
    add constraint fk_announcement_org foreign key (organization_id) references organizations;

alter table if exists club_announcements
    add constraint fk_announcement_author foreign key (author_id) references users;

alter table if exists daily_wellness_logs
    add constraint fk_wellness_user foreign key (user_id) references users;

alter table if exists nutrition_entries
    add constraint fk_nutrition_user foreign key (user_id) references users;
