-- Make the live driver-location view obey the querying user's RLS policies.
alter view public.driver_latest_locations set (security_invoker = true);
