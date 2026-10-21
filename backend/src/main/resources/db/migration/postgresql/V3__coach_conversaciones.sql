create table coach_conversations (
    created_at timestamp(6) not null,
    id bigserial not null,
    updated_at timestamp(6) not null,
    user_id bigint not null,
    title varchar(80) not null,
    primary key (id)
);

create index idx_coach_conversation_user
    on coach_conversations (user_id, updated_at);

alter table if exists coach_conversations
    add constraint fk_coach_conversation_user
    foreign key (user_id)
    references users;

-- Each user's earlier chat becomes their first saved conversation
insert into coach_conversations (user_id, title, created_at, updated_at)
    select user_id, 'Conversación anterior', min(created_at), max(created_at)
    from coach_messages
    group by user_id;

alter table coach_messages add column conversation_id bigint;

update coach_messages
    set conversation_id = (select c.id from coach_conversations c where c.user_id = coach_messages.user_id);

alter table coach_messages alter column conversation_id set not null;

create index idx_coach_message_conversation
    on coach_messages (conversation_id, created_at);

alter table if exists coach_messages
    add constraint fk_coach_message_conversation
    foreign key (conversation_id)
    references coach_conversations;
