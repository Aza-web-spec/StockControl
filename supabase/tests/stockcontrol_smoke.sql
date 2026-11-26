-- Read-only acceptance check for a migrated StockControl database.
-- Run with: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/stockcontrol_smoke.sql
do $stockcontrol_smoke$
declare
  required_table text;
  required_tables text[] := array[
    'profiles', 'warehouses', 'warehouse_access', 'products', 'product_costs',
    'stock_balances', 'stock_movements', 'requests', 'request_items',
    'purchase_orders', 'purchase_items', 'inventory_sessions', 'inventory_items'
  ];
  required_function text;
  required_functions text[] := array[
    'perform_stock_operation', 'create_request', 'review_request', 'issue_request',
    'create_purchase_order', 'receive_purchase_item', 'purchase_recommendations',
    'dashboard_metrics', 'approve_inventory', 'submit_inventory_counts',
    'manager_update_staff'
  ];
begin
  foreach required_table in array required_tables loop
    if to_regclass(format('public.%I', required_table)) is null then
      raise exception 'Missing required StockControl table: %', required_table;
    end if;
  end loop;

  foreach required_table in array array[
    'profiles', 'warehouse_access', 'product_costs', 'stock_balances',
    'stock_movements', 'requests', 'purchase_orders', 'inventory_sessions',
    'suppliers'
  ] loop
    if not (select relrowsecurity from pg_class where oid = to_regclass(format('public.%I', required_table))) then
      raise exception 'Row level security is not enabled for public.%', required_table;
    end if;
  end loop;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'suppliers'
      and policyname = 'supplier_manage'
  ) then
    raise exception 'Supplier management RLS policy is missing';
  end if;

  foreach required_function in array required_functions loop
    if not exists (
      select 1
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public' and p.proname = required_function
    ) then
      raise exception 'Missing required StockControl RPC: %', required_function;
    end if;
  end loop;
end
$stockcontrol_smoke$;
