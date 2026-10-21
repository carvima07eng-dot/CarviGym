create table refresh_tokens (
    expires_at timestamp(6) not null,
    user_id bigint not null,
    id varchar(36) not null,
    primary key (id)
);

create index idx_refresh_token_user
    on refresh_tokens (user_id);

alter table if exists refresh_tokens
    add constraint fk_refresh_token_user
    foreign key (user_id)
    references users;
