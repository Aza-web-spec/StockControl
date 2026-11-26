-- Complete the guided supplier and multi-product inventory workflows.
create policy supplier_manage
  on public.suppliers
  for all to authenticated
  using (public.current_role() in ('manager', 'procurement'))
  with check (public.current_role() in ('manager', 'procurement'));

grant insert, update on public.suppliers to authenticated;

create or replace function public.submit_inventory_counts(
  p_warehouse_id uuid,
  p_counts jsonb
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ids uuid[];
  v_session_id uuid;
  v_item jsonb;
begin
  if public.current_role() not in ('manager', 'warehouse_keeper')
    or not public.can_access_warehouse(p_warehouse_id, true) then
    raise exception 'Warehouse access denied';
  end if;
  if p_counts is null or jsonb_typeof(p_counts) <> 'array' then
    raise exception 'At least one counted product is required';
  end if;
  if jsonb_array_length(p_counts) = 0 then
    raise exception 'At least one counted product is required';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_counts) as item(value)
    where nullif(item.value->>'product_id', '') is null
       or (item.value->>'counted_qty') is null
       or (item.value->>'counted_qty')::numeric < 0
  ) then
    raise exception 'Every product needs a non-negative count';
  end if;
  select array_agg((item.value->>'product_id')::uuid)
    into v_ids
    from jsonb_array_elements(p_counts) as item(value);
  if cardinality(v_ids) <> (select count(distinct id) from unnest(v_ids) as ids(id)) then
    raise exception 'A product can only be counted once per session';
  end if;

  v_session_id := public.create_inventory_session(p_warehouse_id, v_ids);
  for v_item in select value from jsonb_array_elements(p_counts) loop
    perform public.set_inventory_count(
      v_session_id,
      (v_item->>'product_id')::uuid,
      (v_item->>'counted_qty')::numeric
    );
  end loop;
  perform public.submit_inventory(v_session_id);
  return v_session_id;
end;
$$;

revoke all on function public.submit_inventory_counts(uuid, jsonb) from public, anon;
grant execute on function public.submit_inventory_counts(uuid, jsonb) to authenticated;

create or replace function public.manager_update_staff(
  p_user_id uuid,
  p_role public.app_role,
  p_active boolean,
  p_access jsonb
) returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if public.current_role() <> 'manager' or p_user_id = auth.uid() then
    raise exception 'A manager may update another staff profile only';
  end if;
  if p_access is null or jsonb_typeof(p_access) <> 'array' then
    raise exception 'Warehouse access must be an array';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_access) as item(value)
    where nullif(item.value->>'warehouse_id', '') is null
       or (item.value->>'can_operate') is null
  ) then
    raise exception 'Every warehouse grant needs an id and operate permission';
  end if;
  if (select count(*) from jsonb_array_elements(p_access)) <>
     (select count(distinct (item.value->>'warehouse_id')::uuid)
        from jsonb_array_elements(p_access) as item(value)) then
    raise exception 'A warehouse may only be listed once';
  end if;

  update public.profiles
     set role = p_role, active = p_active
   where id = p_user_id;
  if not found then raise exception 'Staff profile not found'; end if;

  delete from public.warehouse_access where user_id = p_user_id;
  insert into public.warehouse_access(user_id, warehouse_id, can_operate)
  select p_user_id,
         (item.value->>'warehouse_id')::uuid,
         (item.value->>'can_operate')::boolean
    from jsonb_array_elements(p_access) as item(value);
end;
$$;

revoke all on function public.manager_update_staff(uuid, public.app_role, boolean, jsonb) from public, anon;
grant execute on function public.manager_update_staff(uuid, public.app_role, boolean, jsonb) to authenticated;
