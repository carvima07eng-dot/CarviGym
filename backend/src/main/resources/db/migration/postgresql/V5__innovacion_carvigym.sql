-- V5: Escáner de técnica verificada, Boss Fight cooperativo y Escudo de Descarga (PostgreSQL)

alter table workout_sets add column form_score integer;
alter table workout_sets add column verified boolean not null default false;
alter table workout_sets add column avg_velocity float(53);
alter table workout_sets add column form_feedback varchar(500);

alter table users add column deload_shield_until date;
alter table users add column deload_shield_last_used date;

create table boss_fights (
    id bigserial not null,
    week_start date not null unique,
    name varchar(120) not null,
    title varchar(180) not null,
    theme varchar(40) not null,
    max_hp float(53) not null,
    current_hp float(53) not null,
    defeated boolean not null default false,
    defeated_at timestamp(6),
    reward_xp integer not null default 250,
    created_at timestamp(6) not null,
    primary key (id)
);

create table boss_damage_logs (
    id bigserial not null,
    boss_id bigint not null,
    user_id bigint not null,
    workout_id bigint,
    damage float(53) not null,
    is_critical boolean not null default false,
    verified_bonus boolean not null default false,
    headline varchar(255) not null,
    created_at timestamp(6) not null,
    primary key (id)
);

create index idx_boss_damage_boss_created on boss_damage_logs (boss_id, created_at desc);
create index idx_boss_damage_boss_user on boss_damage_logs (boss_id, user_id);

alter table if exists boss_damage_logs
    add constraint fk_boss_damage_boss
    foreign key (boss_id)
    references boss_fights;

alter table if exists boss_damage_logs
    add constraint fk_boss_damage_user
    foreign key (user_id)
    references users;
