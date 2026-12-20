-- After patri_conversation_migration.sql. No changes to existing messages or recommendations.
begin;
set local lock_timeout = '4s';
create schema if not exists fitcommit_private;
create table public.ai_message_feedback (
    user_id uuid not null references auth.users(id) on delete cascade,
    message_id bigint not null references public.chat_messages(id) on delete cascade,
    rating text not null check (rating in ('up','down')),
    reason text check (reason in ('taste','closet','occasion','detail','incorrect','other')),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    primary key (user_id,message_id),
    check (rating = 'down' or reason is null)
);
create index ai_feedback_message_idx on public.ai_message_feedback(message_id);

create table public.ai_message_reports (
    user_id uuid not null references auth.users(id) on delete cascade,
    message_id bigint not null references public.chat_messages(id) on delete cascade,
    reason text not null check (reason in ('offensive','hate','sexual','danger','privacy','incorrect','other')),
    details text check (char_length(details) <= 500),
    status text not null default 'pending' check (status in ('pending','reviewing','resolved','dismissed')),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    reviewed_at timestamptz,
    primary key (user_id,message_id)
);
create index ai_reports_message_idx on public.ai_message_reports(message_id);
create index ai_reports_queue_idx on public.ai_message_reports(status,created_at);

-- Only the five most recent successful submissions are needed for a rolling ten-minute limit.
create table fitcommit_private.patri_report_limits (
    user_id uuid primary key references auth.users(id) on delete cascade,
    submitted timestamptz[] not null default '{}'
);
alter table fitcommit_private.patri_report_limits enable row level security;
revoke all on fitcommit_private.patri_report_limits from public,anon,authenticated;
alter table public.ai_message_feedback enable row level security;
alter table public.ai_message_reports enable row level security;
revoke all on public.ai_message_feedback, public.ai_message_reports from public,anon,authenticated;
grant select on public.ai_message_feedback, public.ai_message_reports to authenticated;
create policy read_own_feedback on public.ai_message_feedback for select to authenticated
    using (user_id = (select auth.uid()));
create policy read_own_reports on public.ai_message_reports for select to authenticated
    using (user_id = (select auth.uid()));

create function fitcommit_private.patri_review_stamp() returns trigger
language plpgsql set search_path = '' as $$
begin
    new.updated_at := clock_timestamp();
    if new.status is distinct from old.status then
        new.reviewed_at := case when new.status in ('resolved','dismissed') then new.updated_at end;
    else
        new.reviewed_at := old.reviewed_at;
    end if;
    return new;
end;
$$;
create trigger patri_review_stamp before update on public.ai_message_reports
    for each row execute function fitcommit_private.patri_review_stamp();

create function fitcommit_private.require_patri_reply(p_message bigint) returns uuid
language plpgsql set search_path = '' as $$
declare actor uuid := auth.uid();
begin
    if actor is null or not exists (
        select 1 from public.chat_messages m join public.chat_rooms r on r.id=m.chat_room_id
        where m.id=p_message and m.sender_type='assistant' and r.user_id=actor
    ) then raise insufficient_privilege using message='reply_unavailable'; end if;
    return actor;
end;
$$;
revoke all on function fitcommit_private.require_patri_reply(bigint),
    fitcommit_private.patri_review_stamp() from public,anon,authenticated;

-- Set desired state explicitly so retries after a lost response do not toggle it twice.
create function public.set_patri_feedback(p_message bigint, p_rating text, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := fitcommit_private.require_patri_reply(p_message);
begin
    if p_rating is null then
        delete from public.ai_message_feedback where user_id=actor and message_id=p_message;
    else
        insert into public.ai_message_feedback as f(user_id,message_id,rating,reason)
        values(actor,p_message,p_rating,p_reason)
        on conflict(user_id,message_id) do update
        set rating=excluded.rating, reason=excluded.reason, updated_at=clock_timestamp()
        where (f.rating,f.reason) is distinct from (excluded.rating,excluded.reason);
    end if;
    return jsonb_build_object('ok',true);
end;
$$;

create function public.report_patri_reply(p_message bigint,p_reason text,p_details text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    actor uuid := fitcommit_private.require_patri_reply(p_message);
    recent timestamptz[];
    submitted_at timestamptz;
begin
    insert into fitcommit_private.patri_report_limits(user_id) values(actor) on conflict do nothing;
    select submitted into recent from fitcommit_private.patri_report_limits where user_id=actor for update;
    if exists(select 1 from public.ai_message_reports where user_id=actor and message_id=p_message)
        then return jsonb_build_object('ok',true,'duplicate',true); end if;
    submitted_at := clock_timestamp();
    select array(select t from unnest(recent) t where t>submitted_at-interval '10 minutes') into recent;
    if cardinality(recent)>=5 then return jsonb_build_object('ok',false,'limited',true); end if;
    insert into public.ai_message_reports(user_id,message_id,reason,details)
        values(actor,p_message,p_reason,nullif(btrim(p_details),''));
    update fitcommit_private.patri_report_limits set submitted=array_append(recent,submitted_at) where user_id=actor;
    return jsonb_build_object('ok',true);
end;
$$;
revoke all on function public.set_patri_feedback(bigint,text,text), public.report_patri_reply(bigint,text,text)
    from public, anon, authenticated;
grant execute on function public.set_patri_feedback(bigint,text,text), public.report_patri_reply(bigint,text,text)
    to authenticated;
notify pgrst, 'reload schema';
commit;
