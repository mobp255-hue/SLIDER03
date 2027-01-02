-- Create a Zimbabwe service area and its first pickup/drop-off zone atomically.
-- No services or fares are copied from another market.
create or replace function public.admin_create_service_area(
  p_code text, p_city text, p_currency text, p_lat double precision,
  p_lng double precision, p_radius numeric)
returns public.service_areas language plpgsql security definer set search_path=public,pg_temp as $$
declare area public.service_areas;
begin
  if not public.is_admin() or not exists(select 1 from public.profiles
    where id=auth.uid() and not is_suspended and deleted_at is null) then
    raise exception 'ADMIN_REQUIRED' using errcode='42501';
  end if;
  if p_code is null or p_code !~ '^[a-z][a-z0-9_]{1,39}$'
     or coalesce(length(trim(p_city)),0) not between 2 and 80
     or p_currency is null or p_currency not in ('ZAR','USD')
     or p_lat is null or p_lat not between -90 and 90
     or p_lng is null or p_lng not between -180 and 180
     or p_radius is null or p_radius not between 0.1 and 500 then
    raise exception 'INVALID_SERVICE_AREA' using errcode='23514';
  end if;
  insert into public.service_areas(code,name,city,country_code,currency_code,centre_lat,centre_lng,is_active)
    values(p_code,trim(p_city),trim(p_city),'ZW',p_currency,p_lat,p_lng,true) returning * into area;
  perform public.write_audit_log('service_area.created','service_areas',area.id::text,null,to_jsonb(area));
  perform public.admin_upsert_service_zone(null,area.id,p_code||'_central',trim(p_city)||' Central',p_lat,p_lng,p_radius,true);
  return area;
end;
$$;
revoke all on function public.admin_create_service_area(text,text,text,double precision,double precision,numeric)
  from public,anon;
grant execute on function public.admin_create_service_area(text,text,text,double precision,double precision,numeric)
  to authenticated;
