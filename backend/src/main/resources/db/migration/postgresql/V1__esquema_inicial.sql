create table badges (
    id bigserial not null,
    condition_value varchar(500),
    description varchar(500) not null,
    category varchar(255) not null check (category in ('STRENGTH','CONSISTENCY','SOCIAL','SPECIAL')),
    code varchar(255) not null unique,
    condition_type varchar(255) not null,
    icon_url varchar(255),
    name varchar(255) not null,
    primary key (id)
);

create table challenge_participants (
    current_value float(53) not null,
    challenge_id bigint not null,
    id bigserial not null,
    joined_at timestamp(6) not null,
    user_id bigint not null,
    primary key (id),
    unique (challenge_id, user_id)
);

create table challenges (
    end_date date not null,
    is_active boolean not null,
    start_date date not null,
    created_by_id bigint,
    id bigserial not null,
    target_exercise_id bigint,
    description varchar(500) not null,
    scope varchar(255) not null check (scope in ('GLOBAL','FRIENDS')),
    target_metric varchar(255) not null,
    target_muscle_group varchar(255) check (target_muscle_group in ('CHEST','BACK','SHOULDERS','BICEPS','TRICEPS','FOREARMS','QUADRICEPS','HAMSTRINGS','GLUTES','CALVES','ABS','CORE','TRAPS','LATS')),
    title varchar(255) not null,
    type varchar(255) not null check (type in ('WEEKLY','MONTHLY')),
    primary key (id)
);

create table chat_messages (
    is_read boolean not null,
    created_at timestamp(6),
    id bigserial not null,
    receiver_id bigint not null,
    sender_id bigint not null,
    content varchar(1000) not null,
    primary key (id)
);

create table coach_messages (
    created_at timestamp(6) not null,
    id bigserial not null,
    user_id bigint not null,
    role varchar(10) not null,
    content varchar(8000) not null,
    primary key (id)
);

create table comments (
    author_id bigint not null,
    created_at timestamp(6),
    id bigserial not null,
    post_id bigint not null,
    content varchar(500) not null,
    primary key (id)
);

create table exercises (
    is_default boolean not null,
    created_by_id bigint,
    id bigserial not null,
    category varchar(255) not null check (category in ('COMPOUND','ISOLATION')),
    description varchar(255),
    image_url varchar(255),
    muscle_group varchar(255) not null check (muscle_group in ('CHEST','BACK','SHOULDERS','BICEPS','TRICEPS','FOREARMS','QUADRICEPS','HAMSTRINGS','GLUTES','CALVES','ABS','CORE','TRAPS','LATS')),
    name varchar(255) not null unique,
    primary key (id)
);

create table follows (
    created_at timestamp(6),
    followed_id bigint not null,
    follower_id bigint not null,
    id bigserial not null,
    primary key (id),
    unique (follower_id, followed_id)
);

create table friend_requests (
    created_at timestamp(6),
    id bigserial not null,
    receiver_id bigint not null,
    responded_at timestamp(6),
    sender_id bigint not null,
    status varchar(255) not null check (status in ('PENDING','ACCEPTED','REJECTED')),
    primary key (id),
    unique (sender_id, receiver_id)
);

create table friendships (
    created_at timestamp(6),
    id bigserial not null,
    user1_id bigint not null,
    user2_id bigint not null,
    primary key (id),
    unique (user1_id, user2_id)
);

create table league_state (
    week_start date not null,
    id bigint not null,
    primary key (id)
);

create table post_likes (
    created_at timestamp(6),
    id bigserial not null,
    post_id bigint not null,
    user_id bigint not null,
    primary key (id),
    unique (post_id, user_id)
);

create table posts (
    comments_count integer not null,
    likes_count integer not null,
    author_id bigint not null,
    created_at timestamp(6),
    id bigserial not null,
    reference_id bigint,
    content varchar(1000) not null,
    image_url varchar(255),
    post_type varchar(255) not null check (post_type in ('GENERAL','WORKOUT_SUMMARY','ACHIEVEMENT','WEEKLY_SUMMARY','SHARED_ROUTINE')),
    visibility varchar(255) not null check (visibility in ('PUBLIC','FRIENDS_ONLY')),
    primary key (id)
);

create table reminders (
    is_read boolean not null,
    created_at timestamp(6),
    id bigserial not null,
    receiver_id bigint not null,
    sender_id bigint not null,
    message varchar(200) not null,
    primary key (id)
);

create table routine_exercises (
    order_index integer not null,
    rest_seconds integer not null,
    target_sets integer not null,
    target_weight float(53),
    exercise_id bigint not null,
    id bigserial not null,
    routine_id bigint not null,
    notes varchar(255),
    target_reps varchar(255) not null,
    primary key (id)
);

create table routines (
    is_public boolean not null,
    times_imported integer not null,
    created_at timestamp(6),
    creator_id bigint not null,
    id bigserial not null,
    description varchar(255),
    name varchar(255) not null,
    primary key (id)
);

create table streaks (
    current_streak integer not null,
    last_workout_date date,
    longest_streak integer not null,
    multiplier float(53) not null,
    id bigserial not null,
    user_id bigint not null unique,
    primary key (id)
);

create table user_badges (
    badge_id bigint not null,
    id bigserial not null,
    unlocked_at timestamp(6) not null,
    user_id bigint not null,
    primary key (id),
    unique (user_id, badge_id)
);

create table user_muscle_ranks (
    best1rm float(53),
    rank_points integer not null,
    total_volume float(53),
    id bigserial not null,
    updated_at timestamp(6),
    user_id bigint not null,
    current_rank varchar(255) not null check (current_rank in ('BRONZE_1','BRONZE_2','BRONZE_3','SILVER_1','SILVER_2','SILVER_3','GOLD_1','GOLD_2','GOLD_3','PLATINUM_1','PLATINUM_2','PLATINUM_3','DIAMOND','ELITE')),
    muscle_group varchar(255) not null check (muscle_group in ('CHEST','BACK','SHOULDERS','BICEPS','TRICEPS','FOREARMS','QUADRICEPS','HAMSTRINGS','GLUTES','CALVES','ABS','CORE','TRAPS','LATS')),
    primary key (id),
    unique (user_id, muscle_group)
);

create table user_progress (
    last_result_position integer,
    last_result_week date,
    id bigserial not null,
    total_xp bigint not null,
    user_id bigint not null unique,
    last_result varchar(20),
    last_result_from varchar(20) check (last_result_from in ('BRONZE','SILVER','GOLD','SAPPHIRE','RUBY','EMERALD','DIAMOND')),
    league varchar(20) not null check (league in ('BRONZE','SILVER','GOLD','SAPPHIRE','RUBY','EMERALD','DIAMOND')),
    primary key (id)
);

create table users (
    is_online boolean not null,
    onboarding_completed BOOLEAN DEFAULT FALSE NOT NULL not null,
    weekly_goal INTEGER DEFAULT 3 NOT NULL not null,
    created_at timestamp(6),
    id bigserial not null,
    last_seen timestamp(6),
    updated_at timestamp(6),
    experience_level varchar(20),
    fitness_goal varchar(20),
    username varchar(20) not null unique,
    display_name varchar(50),
    bio varchar(300),
    email varchar(255) not null unique,
    password_hash varchar(255) not null,
    profile_image_url varchar(255),
    primary key (id)
);

create table workout_sets (
    estimated1rm float(53),
    reps integer not null check (reps>=1),
    rpe integer check ((rpe>=1) and (rpe<=10)),
    set_number integer not null,
    weight float(53) not null check (weight>=0),
    completed_at timestamp(6) not null,
    exercise_id bigint not null,
    id bigserial not null,
    workout_id bigint not null,
    primary key (id)
);

create table workouts (
    duration_minutes integer,
    is_live boolean not null,
    total_volume float(53),
    finished_at timestamp(6),
    id bigserial not null,
    started_at timestamp(6) not null,
    user_id bigint not null,
    notes varchar(255),
    primary key (id)
);

create table xp_events (
    amount integer not null,
    created_at timestamp(6) not null,
    id bigserial not null,
    user_id bigint not null,
    workout_id bigint,
    description varchar(120) not null,
    primary key (id)
);

create index idx_chat_sender
    on chat_messages (sender_id);

create index idx_chat_receiver
    on chat_messages (receiver_id);

create index idx_chat_created_at
    on chat_messages (created_at);

create index IDXwix6dxuspjfpti6lulfxi2qr
    on coach_messages (user_id, created_at);

create index idx_comment_post
    on comments (post_id);

create index idx_exercise_muscle_group
    on exercises (muscle_group);

create index idx_exercise_name
    on exercises (name);

create index idx_post_author
    on posts (author_id);

create index idx_post_created_at
    on posts (created_at);

create index idx_umr_user
    on user_muscle_ranks (user_id);

create index idx_umr_muscle_group
    on user_muscle_ranks (muscle_group);

create index idx_umr_rank_points
    on user_muscle_ranks (rank_points);

create index idx_workout_set_workout
    on workout_sets (workout_id);

create index idx_workout_set_exercise
    on workout_sets (exercise_id);

create index idx_workout_user
    on workouts (user_id);

create index idx_workout_started_at
    on workouts (started_at);

create index IDXp3my8g909brpxbkmg2kgftfc7
    on xp_events (user_id, created_at);

alter table if exists challenge_participants
    add constraint FK8yestlu1dvje3mnx36fmsbog9
    foreign key (challenge_id)
    references challenges;

alter table if exists challenge_participants
    add constraint FKmaxbdxkphx8gcxws0wf9mo2ru
    foreign key (user_id)
    references users;

alter table if exists challenges
    add constraint FK9646b57dnmtg8o169fomnk6qg
    foreign key (created_by_id)
    references users;

alter table if exists challenges
    add constraint FK1ycwenewxlbj68chj7dpgkt3s
    foreign key (target_exercise_id)
    references exercises;

alter table if exists chat_messages
    add constraint FKand7mh9iu4kt3n1tn2w9i9of0
    foreign key (receiver_id)
    references users;

alter table if exists chat_messages
    add constraint FKgiqeap8ays4lf684x7m0r2729
    foreign key (sender_id)
    references users;

alter table if exists coach_messages
    add constraint FK2cthum1w77u1vverymushxqq7
    foreign key (user_id)
    references users;

alter table if exists comments
    add constraint FKn2na60ukhs76ibtpt9burkm27
    foreign key (author_id)
    references users;

alter table if exists comments
    add constraint FKh4c7lvsc298whoyd4w9ta25cr
    foreign key (post_id)
    references posts;

alter table if exists exercises
    add constraint FKb61q2cqigidqldpf82vi4gdr7
    foreign key (created_by_id)
    references users;

alter table if exists follows
    add constraint FK45sy1jkos9oy1j4by9y7225nm
    foreign key (followed_id)
    references users;

alter table if exists follows
    add constraint FKqnkw0cwwh6572nyhvdjqlr163
    foreign key (follower_id)
    references users;

alter table if exists friend_requests
    add constraint FKtcmqalc5v4qdt1slgcsa544i5
    foreign key (receiver_id)
    references users;

alter table if exists friend_requests
    add constraint FKcchlh48b4347amfvmke793bg7
    foreign key (sender_id)
    references users;

alter table if exists friendships
    add constraint FKbni8hh12wpbcinmrrm7icj9pa
    foreign key (user1_id)
    references users;

alter table if exists friendships
    add constraint FK3ii24jylf37bx29q6navneqa7
    foreign key (user2_id)
    references users;

alter table if exists post_likes
    add constraint FKa5wxsgl4doibhbed9gm7ikie2
    foreign key (post_id)
    references posts;

alter table if exists post_likes
    add constraint FKkgau5n0nlewg6o9lr4yibqgxj
    foreign key (user_id)
    references users;

alter table if exists posts
    add constraint FK6xvn0811tkyo3nfjk2xvqx6ns
    foreign key (author_id)
    references users;

alter table if exists reminders
    add constraint FKeg1951ty8mbtk3s03lhkvfwtf
    foreign key (receiver_id)
    references users;

alter table if exists reminders
    add constraint FKnepinbgoieqt6dyxwuweci47t
    foreign key (sender_id)
    references users;

alter table if exists routine_exercises
    add constraint FKl37yvf0sdf7iqg9l7aoa9mxkq
    foreign key (exercise_id)
    references exercises;

alter table if exists routine_exercises
    add constraint FK85bhq039u7fg33l5n92wqn9m
    foreign key (routine_id)
    references routines;

alter table if exists routines
    add constraint FKc6cb8ryvdu3gkr6t5jy1pg8pl
    foreign key (creator_id)
    references users;

alter table if exists streaks
    add constraint FKmk6t6bsujyp3m0p9aigwiciwy
    foreign key (user_id)
    references users;

alter table if exists user_badges
    add constraint FKk6e00pguaij0uke6xr81gt045
    foreign key (badge_id)
    references badges;

alter table if exists user_badges
    add constraint FKr46ah81sjymsn035m4ojstn5s
    foreign key (user_id)
    references users;

alter table if exists user_muscle_ranks
    add constraint FKmxvu1mfmio4vj80lja1gnryg6
    foreign key (user_id)
    references users;

alter table if exists user_progress
    add constraint FKrt37sneeps21829cuqetjm5ye
    foreign key (user_id)
    references users;

alter table if exists workout_sets
    add constraint FKdj0facklaf1f24fuwmubtv68x
    foreign key (exercise_id)
    references exercises;

alter table if exists workout_sets
    add constraint FKdufpnkcny23e143h3t08qsxr7
    foreign key (workout_id)
    references workouts;

alter table if exists workouts
    add constraint FKpf8ql3wbw2drijbk1ugfvki3d
    foreign key (user_id)
    references users;

alter table if exists xp_events
    add constraint FKk849fh25i4bp56bgg72kq0aev
    foreign key (user_id)
    references users;
