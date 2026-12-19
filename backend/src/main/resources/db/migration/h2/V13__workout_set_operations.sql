-- A deleted set must not be re-created by a delayed retry from another device.
create table workout_set_operations (
    workout_id bigint not null references workouts(id) on delete cascade,
    operation_id varchar(32) not null,
    request_hash varchar(64) not null,
    set_id bigint unique references workout_sets(id) on delete set null,
    primary key (workout_id, operation_id)
);
