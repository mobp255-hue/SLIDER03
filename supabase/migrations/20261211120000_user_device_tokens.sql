BEGIN;

CREATE TABLE IF NOT EXISTS public.user_device_tokens (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    token text NOT NULL,
    platform text NOT NULL
        CHECK (platform IN ('android', 'ios')),
    created_at timestamptz NOT NULL DEFAULT now(),
    last_seen_at timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT user_device_tokens_nonempty_token
        CHECK (length(btrim(token)) > 0),

    CONSTRAINT user_device_tokens_user_token_key
        UNIQUE (user_id, token)
);

ALTER TABLE public.user_device_tokens ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS user_device_tokens_owner_all
ON public.user_device_tokens;

CREATE POLICY user_device_tokens_owner_all
ON public.user_device_tokens
FOR ALL
TO authenticated
USING (user_id = auth.uid())
WITH CHECK (user_id = auth.uid());

REVOKE ALL PRIVILEGES
ON TABLE public.user_device_tokens
FROM PUBLIC, anon;

GRANT SELECT, INSERT, UPDATE, DELETE
ON TABLE public.user_device_tokens
TO authenticated;

REVOKE TRUNCATE, REFERENCES, TRIGGER
ON TABLE public.user_device_tokens
FROM authenticated;

GRANT ALL PRIVILEGES
ON TABLE public.user_device_tokens
TO service_role;

COMMENT ON TABLE public.user_device_tokens IS
    'Private FCM device tokens; authenticated users can access only their own devices.';

COMMIT;
