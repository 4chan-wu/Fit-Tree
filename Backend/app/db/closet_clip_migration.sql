BEGIN;
SET LOCAL lock_timeout = '5s';
CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA extensions;
CREATE SCHEMA IF NOT EXISTS fitcommit_private;
REVOKE ALL ON SCHEMA fitcommit_private FROM PUBLIC, anon, authenticated;

-- All vectors in these tables use the same CLIP ViT-B/32 projection.
CREATE TABLE IF NOT EXISTS fitcommit_private.closet_clip (
    clothing_id uuid PRIMARY KEY REFERENCES public.clothes(id) ON DELETE CASCADE,
    object_id uuid NOT NULL,
    object_updated_at timestamptz NOT NULL,
    embedding extensions.vector(512) NOT NULL,
    embedded_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS fitcommit_private.clip_prompts (
    label text PRIMARY KEY,
    embedding extensions.vector(512) NOT NULL
);
ALTER TABLE fitcommit_private.closet_clip ENABLE ROW LEVEL SECURITY;
ALTER TABLE fitcommit_private.clip_prompts ENABLE ROW LEVEL SECURITY;

-- Prefer the cutout. Older Storage imports may lack owner_id, so always check the folder too.
CREATE OR REPLACE VIEW fitcommit_private.clip_sources AS
SELECT c.id AS clothing_id, c.user_id, c.main_category, src.id AS object_id,
       src.name AS path, src.updated_at AS object_updated_at
FROM public.clothes c
CROSS JOIN LATERAL (
    SELECT o.id, o.name, o.updated_at
    FROM storage.objects o
    WHERE o.bucket_id = 'clothing-images'
      AND o.name IN (c.background_removed_image_path, c.image_path)
      AND split_part(o.name, '/', 1) = c.user_id::text
      AND (o.owner_id IS NULL OR o.owner_id = c.user_id::text)
    ORDER BY (o.name = c.background_removed_image_path) DESC NULLS LAST
    LIMIT 1
) src
WHERE c.deleted_at IS NULL;
REVOKE ALL ON fitcommit_private.closet_clip, fitcommit_private.clip_prompts,
    fitcommit_private.clip_sources FROM PUBLIC, anon, authenticated;

-- Exact cosine search within one closet avoids losing small accounts in a global ANN index.
CREATE OR REPLACE FUNCTION public.patri_clip_matches(p_label text, p_anchor uuid DEFAULT NULL)
RETURNS TABLE(clothing_id uuid, category text, similarity double precision)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
    WITH owned AS MATERIALIZED (
        SELECT s.clothing_id, s.main_category::text AS category, e.embedding
        FROM fitcommit_private.clip_sources s
        JOIN fitcommit_private.closet_clip e USING (clothing_id, object_id, object_updated_at)
        WHERE s.user_id = (SELECT auth.uid())
    ), target AS (
        SELECT embedding FROM fitcommit_private.clip_prompts
        WHERE p_anchor IS NULL AND label = p_label
        UNION ALL
        SELECT embedding FROM owned WHERE clothing_id = p_anchor
    )
    SELECT o.clothing_id, o.category, 1 - (o.embedding OPERATOR(extensions.<=>) t.embedding)
    FROM owned o CROSS JOIN target t
    WHERE o.clothing_id IS DISTINCT FROM p_anchor
    ORDER BY 3 DESC, 1
    LIMIT 100;
$$;
REVOKE ALL ON FUNCTION public.patri_clip_matches(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.patri_clip_matches(text, uuid) TO authenticated;
COMMIT;
