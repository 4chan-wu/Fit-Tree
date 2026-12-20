-- Requires ai_chat_launch_hardening_migration.sql. Older conversations have no card.
BEGIN;
ALTER TABLE public.chat_messages ADD COLUMN IF NOT EXISTS patri jsonb;
CREATE INDEX IF NOT EXISTS chat_messages_room_latest_idx ON public.chat_messages (chat_room_id, id DESC);
CREATE INDEX IF NOT EXISTS chat_messages_saved_idx ON public.chat_messages (id DESC)
    WHERE patri->>'saved' = 'true';

-- Serialize only the commit. Never hold the lock while waiting on a model or vector search.
CREATE OR REPLACE FUNCTION public.save_patri_turn(
    p_owner uuid, p_room bigint, p_previous bigint, p_question text,
    p_answer text, p_model text, p_patri jsonb
) RETURNS bigint LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
    latest bigint;
    reply_id bigint;
BEGIN
    PERFORM 1 FROM public.chat_rooms WHERE id = p_room AND user_id = p_owner FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT id INTO latest FROM public.chat_messages WHERE chat_room_id = p_room ORDER BY id DESC LIMIT 1;
    IF coalesce(latest, 0) IS DISTINCT FROM p_previous THEN RETURN NULL; END IF;

    INSERT INTO public.chat_messages (chat_room_id, sender_type, message_type, content)
        VALUES (p_room, 'user', 'text', p_question);
    INSERT INTO public.chat_messages (chat_room_id, sender_type, message_type, content, model_name, patri)
        VALUES (p_room, 'assistant', 'text', p_answer, p_model, p_patri)
        RETURNING id INTO reply_id;
    UPDATE public.chat_rooms SET updated_at = now(), title = coalesce(nullif(title, ''), left(p_question, 30))
        WHERE id = p_room;
    RETURN reply_id;
END;
$$;
REVOKE ALL ON FUNCTION public.save_patri_turn(uuid,bigint,bigint,text,text,text,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_patri_turn(uuid,bigint,bigint,text,text,text,jsonb) TO service_role;
GRANT SELECT, INSERT ON public.chat_messages TO service_role;
GRANT SELECT, UPDATE ON public.chat_rooms TO service_role;
NOTIFY pgrst, 'reload schema';
COMMIT;
