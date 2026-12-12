-- =============================================================================
-- 20261212150000: Enforce the Beitbridge CHIPI shared-seat service settings
--
-- The original seed uses ON CONFLICT DO NOTHING. Existing service rows created
-- before shared-seat pricing was enabled can therefore retain is_shared=false
-- or a one-seat capacity. quote_fare_v2 branches on is_shared, so those stale
-- rows silently use the flat non-shared fare for every passenger count.
-- =============================================================================

UPDATE public.services AS s
   SET is_shared = true,
       max_passengers = 4,
       updated_at = now()
  FROM public.service_areas AS sa
 WHERE s.service_area_id = sa.id
   AND sa.code = 'beitbridge'
   AND s.code = 'chipi_shared'
   AND (s.is_shared IS DISTINCT FROM true OR s.max_passengers IS DISTINCT FROM 4);

-- Keep the shared-seat fare branch tied to a valid active Beitbridge ZAR rule.
-- The tiered USD/ZAR calculations themselves remain server-side in
-- quote_fare_v2; this migration only repairs the service metadata gate.
