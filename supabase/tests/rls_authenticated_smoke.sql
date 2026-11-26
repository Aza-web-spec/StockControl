-- Run only against a disposable, seeded Supabase database as its DB owner:
-- psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_authenticated_smoke.sql
\set ON_ERROR_STOP on
select id as test_employee_id from public.profiles where role = 'employee' and active limit 1 \gset
select id as test_manager_id from public.profiles where role = 'manager' and active limit 1 \gset

begin;
set local role authenticated;
select set_config('request.jwt.claim.sub', :'test_employee_id', true);
select set_config('request.jwt.claims', json_build_object('sub', :'test_employee_id', 'role', 'authenticated')::text, true);
select set_config('stockcontrol.test_manager_id', :'test_manager_id', true);

do $$
declare
  v_rows bigint;
begin
  select count(*) into v_rows from public.product_costs;
  if v_rows <> 0 then
    raise exception 'An employee can read protected product costs';
  end if;

  update public.profiles
     set role = 'manager'
   where id = current_setting('stockcontrol.test_manager_id')::uuid;
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'An employee changed another profile role';
  end if;
end;
$$;

reset role;
select set_config('request.jwt.claim.sub', :'test_manager_id', true);
select set_config('request.jwt.claims', json_build_object('sub', :'test_manager_id', 'role', 'authenticated')::text, true);
set local role authenticated;
do $$
declare
  v_rows bigint;
begin
  select count(*) into v_rows from public.product_costs;
  if v_rows = 0 then
    raise exception 'A manager cannot read product costs';
  end if;
end;
$$;

rollback;
