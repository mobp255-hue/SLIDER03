\set ON_ERROR_STOP on

-- Prepare a second user's token as the database owner.
INSERT INTO public.user_device_tokens (user_id, token, platform)
VALUES (
    '22222222-2222-2222-2222-222222222222',
    'slide-test-foreign-device-token',
    'android'
)
ON CONFLICT (user_id, token)
DO UPDATE SET last_seen_at = now();

-- Anonymous callers must have no access.
SET ROLE anon;

SELECT tests.assert_raises(
    'SELECT count(*) FROM public.user_device_tokens',
    '42501',
    'anonymous callers cannot access device tokens'
);

RESET ROLE;

-- A signed-in user can register and refresh their own token.
SET ROLE authenticated;
SELECT set_config(
    'test.uid',
    '11111111-1111-1111-1111-111111111111',
    false
);

INSERT INTO public.user_device_tokens (user_id, token, platform)
VALUES (
    '11111111-1111-1111-1111-111111111111',
    'slide-test-own-device-token',
    'android'
)
ON CONFLICT (user_id, token)
DO UPDATE SET last_seen_at = now();

SELECT tests.assert_true(
    (
        SELECT count(*) = 1
        FROM public.user_device_tokens
        WHERE user_id = '11111111-1111-1111-1111-111111111111'::uuid
          AND token = 'slide-test-own-device-token'
    ),
    'user can register their own device token'
);

SELECT tests.assert_true(
    (
        SELECT count(*) = 0
        FROM public.user_device_tokens
        WHERE user_id = '22222222-2222-2222-2222-222222222222'
    ),
    'user cannot read another account device tokens'
);

SELECT tests.assert_raises(
    'INSERT INTO public.user_device_tokens (user_id, token, platform)
     VALUES (
       ''22222222-2222-2222-2222-222222222222'',
       ''slide-test-forged-device-token'',
       ''android''
     )',
    '42501',
    'user cannot register a device for another account'
);

DO $$
DECLARE
    affected integer;
BEGIN
    UPDATE public.user_device_tokens
    SET last_seen_at = now()
    WHERE user_id = '22222222-2222-2222-2222-222222222222';

    GET DIAGNOSTICS affected = ROW_COUNT;

    PERFORM tests.assert_true(
        affected = 0,
        'user cannot update another account device tokens'
    );
END;
$$;

DELETE FROM public.user_device_tokens
WHERE user_id = '11111111-1111-1111-1111-111111111111'::uuid
  AND token = 'slide-test-own-device-token';

SELECT tests.assert_true(
    NOT EXISTS (
        SELECT 1
        FROM public.user_device_tokens
        WHERE user_id = '11111111-1111-1111-1111-111111111111'::uuid
          AND token = 'slide-test-own-device-token'
    ),
    'user can remove their own device token'
);

RESET ROLE;

-- Remove the fixture row.
DELETE FROM public.user_device_tokens
WHERE token = 'slide-test-foreign-device-token';
