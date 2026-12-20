-- Apply before enabling the ai-chat Edge Function.
BEGIN;

-- Clients can read their own history through RLS. Only trusted server code writes messages.
DROP POLICY IF EXISTS chat_messages_own_all ON public.chat_messages;
DROP POLICY IF EXISTS chat_messages_read_own ON public.chat_messages;
CREATE POLICY chat_messages_read_own ON public.chat_messages
FOR SELECT TO authenticated
USING (
    EXISTS (
        SELECT 1 FROM public.chat_rooms
        WHERE chat_rooms.id = chat_messages.chat_room_id
          AND chat_rooms.user_id = auth.uid()
    )
);
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.chat_messages FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.chat_messages TO authenticated;
GRANT INSERT ON public.chat_messages TO service_role;

CREATE SCHEMA IF NOT EXISTS fitcommit_private;
REVOKE ALL ON SCHEMA fitcommit_private FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA fitcommit_private TO service_role;

CREATE TABLE IF NOT EXISTS fitcommit_private.ai_chat_quota (
    scope text NOT NULL,
    bucket bigint NOT NULL,
    used integer NOT NULL,
    PRIMARY KEY (scope, bucket)
);
REVOKE ALL ON fitcommit_private.ai_chat_quota FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON fitcommit_private.ai_chat_quota TO service_role;

CREATE OR REPLACE FUNCTION public.reserve_ai_chat_request(p_user uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
    epoch_seconds bigint := floor(extract(epoch FROM now()));
    minute_bucket bigint := epoch_seconds / 60;
    day_bucket bigint := epoch_seconds / 86400;
    reserved integer;
BEGIN
    IF p_user IS NULL THEN
        RETURN false;
    END IF;
    -- Bound the size of expired counters. Scope and slot are always acquired in this order.
    DELETE FROM fitcommit_private.ai_chat_quota
    WHERE scope = 'global' AND bucket < day_bucket - 1;
    DELETE FROM fitcommit_private.ai_chat_quota
    WHERE scope <> 'global' AND bucket < minute_bucket - 60;

    INSERT INTO fitcommit_private.ai_chat_quota AS q (scope, bucket, used)
    VALUES (p_user::text, minute_bucket, 1)
    ON CONFLICT (scope, bucket) DO UPDATE SET used = q.used + 1
        WHERE q.used < 5
    RETURNING used INTO reserved;
    IF reserved IS NULL THEN
        RETURN false;
    END IF;

    INSERT INTO fitcommit_private.ai_chat_quota AS q (scope, bucket, used)
    VALUES ('global', day_bucket, 1)
    ON CONFLICT (scope, bucket) DO UPDATE SET used = q.used + 1
        WHERE q.used < 500
    RETURNING used INTO reserved;
    IF reserved IS NULL THEN
        RAISE EXCEPTION 'ai_chat_quota_exhausted';
    END IF;
    RETURN true;
EXCEPTION
    WHEN raise_exception THEN
        IF SQLERRM <> 'ai_chat_quota_exhausted' THEN
            RAISE;
        END IF;
        RETURN false;
END;
$$;
REVOKE ALL ON FUNCTION public.reserve_ai_chat_request(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reserve_ai_chat_request(uuid) TO service_role;

COMMIT;
