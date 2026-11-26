-- Reproducible fictional catalogue and history. Create at least one Auth user first;
-- its profile is created by the migration trigger and is promoted to manager below.
begin;
do $$
declare
  wh uuid[]; cat uuid[]; prod uuid[]; supp uuid[]; users uuid[]; po uuid[];
  i int; j int; k int; vtype public.movement_kind; src int; dst int; qty numeric; vrelated uuid;
  vsku text; vproduct uuid; vwarehouse uuid; vorder uuid; vpid uuid; vuid uuid;
  cats text[] := array['Fasteners','Electrical','Plumbing','Tools','Safety','Packaging','Office supplies','Cleaning'];
  units text[] := array['pcs','pcs','m','kg','box','L','pair','roll'];
  names text[] := array['Hex bolt','LED panel','Copper pipe','Drill bit','Safety gloves','Packing tape','Thermal labels','Floor cleaner','Cable tie','Circuit breaker','PVC elbow','Measuring tape','Safety glasses','Bubble wrap','Marker pen','Hand soap'];
  statuses public.purchase_status[] := array['draft','ordered','partially_received','received','cancelled'];
begin
  if (select count(*) from auth.users)<12 then raise exception 'Create twelve Supabase Auth users before applying seed.sql'; end if;
  select array_agg(id order by created_at,id) into users from (select id,created_at from auth.users order by created_at limit 12) a;
  update public.profiles set role=case when id=users[1] then 'manager'::public.app_role when id=users[2] then 'warehouse_keeper'::public.app_role when id=users[3] then 'procurement'::public.app_role else 'employee'::public.app_role end where id=any(users);
  insert into public.warehouses(id,name,address) values
    ('10000000-0000-0000-0000-000000000001','Central warehouse','Fictional district A'),
    ('10000000-0000-0000-0000-000000000002','East depot','Fictional district B'),
    ('10000000-0000-0000-0000-000000000003','Workshop store','Fictional district C') on conflict(id) do nothing;
  select array_agg(id order by name) into wh from public.warehouses where id::text like '10000000-%';
  for i in 1..8 loop insert into public.categories(id,name,description) values(md5('category-'||i)::uuid,cats[i],'Fictional stock category') on conflict(name) do nothing; end loop;
  select array_agg(id order by name) into cat from public.categories where name=any(cats);
  for i in 1..100 loop
    vsku:='SC-'||lpad(i::text,3,'0');
    insert into public.products(id,category_id,sku,barcode,name,unit,image_path,lead_time_days,safety_stock,is_discrete)
    values(md5('product-'||i)::uuid,cat[((i-1)%8)+1],vsku,lpad((4600000000000+i)::text,13,'0'),names[((i-1)%array_length(names,1))+1]||' '||lpad(i::text,3,'0'),units[((i-1)%8)+1],case when i<=30 then 'products/'||vsku||'.svg' else null end,3+(i%15),1+(i%12),i%8 not in(2,3,5)) on conflict(sku) do nothing;
    insert into public.product_costs(product_id,unit_cost) values(md5('product-'||i)::uuid,25+(i*37)%2450) on conflict(product_id) do nothing;
  end loop;
  select array_agg(id order by sku) into prod from public.products where sku like 'SC-%';
  insert into public.warehouse_access(user_id,warehouse_id,can_operate) select u.id,w.id,u.role in('manager','warehouse_keeper','procurement') from public.profiles u cross join unnest(wh) w(id) where u.id=any(users) on conflict do nothing;
  insert into public.stock_balances(product_id,warehouse_id,quantity,min_quantity,location)
  select prod[((g.idx-1)/3)+1],wh[((g.idx-1)%3)+1],case when g.idx<=5 then 0 when g.idx<=18 then 2 else 80+(g.idx%41) end,5+(g.idx%14),format('A-%s-%s',((g.idx-1)/20)+1,(g.idx%20)+1)
  from generate_series(1,180) g(idx) on conflict(product_id,warehouse_id) do nothing;
  for i in 1..12 loop insert into public.suppliers(id,name,contact_name,email,phone,address) values(md5('supplier-'||i)::uuid,'Fictional Supply Co. '||i,'Contact '||i,format('contact%s@example.invalid',i),format('+70000000%04s',i),'Fictional address '||i) on conflict(name) do nothing; end loop;
  select array_agg(id order by name) into supp from public.suppliers where name like 'Fictional Supply Co.%';

  -- 500 balanced, deterministic sample events across all operation types.
  for i in 1..500 loop
    if exists(select 1 from public.stock_movements where operation_id=md5('movement-'||i)::uuid) then continue; end if;
    j:=((i*37-1)%162)+19;
    if i%9=6 then j:=(((i-3)*37-1)%162)+19; end if;
    src:=((j-1)%3)+1; vproduct:=prod[((j-1)/3)+1]; qty:=1;
    vtype:=case i%9 when 0 then 'receipt' when 1 then 'receipt' when 2 then 'receipt' when 3 then 'issue' when 4 then 'issue' when 5 then 'write_off' when 6 then 'return' when 7 then 'transfer' else 'adjustment' end;
    vwarehouse:=wh[src]; dst:=((src)%3)+1;
    if vtype in('issue','write_off') then update public.stock_balances set quantity=quantity-qty,version=version+1 where product_id=vproduct and warehouse_id=vwarehouse and quantity>=qty;
    elsif vtype='transfer' then update public.stock_balances set quantity=quantity-qty,version=version+1 where product_id=vproduct and warehouse_id=vwarehouse and quantity>=qty; update public.stock_balances set quantity=quantity+qty,version=version+1 where product_id=vproduct and warehouse_id=wh[dst];
    else update public.stock_balances set quantity=quantity+qty,version=version+1 where product_id=vproduct and warehouse_id=vwarehouse; end if;
    vrelated:=null;
    if vtype='return' then select id into vrelated from public.stock_movements where operation_id=md5('movement-'||(i-3))::uuid; end if;
    insert into public.stock_movements(operation_id,movement_type,product_id,quantity,warehouse_id,destination_warehouse_id,related_movement_id,reason,recipient,created_by,created_at)
    values(md5('movement-'||i)::uuid,vtype,vproduct,qty,vwarehouse,case when vtype='transfer' then wh[dst] end,vrelated,case when vtype='write_off' then 'Fictional damaged stock' end,case when vtype='issue' then 'Workshop team' end,users[((i-1)%array_length(users,1))+1],now()-((i%60)||' days')::interval+((i%23)||' hours')::interval) on conflict(operation_id) do nothing;
  end loop;

  -- 25 orders / 75 lines across every lifecycle state. Receipts are represented as stock movements.
  for i in 1..25 loop
    vorder:=md5('purchase-order-'||i)::uuid;
    insert into public.purchase_orders(id,po_number,supplier_id,warehouse_id,status,expected_at,created_by,created_at)
    values(vorder,'PO-'||lpad(i::text,4,'0'),supp[((i-1)%12)+1],wh[((i-1)%3)+1],statuses[((i-1)%5)+1],current_date+(i%28),users[3],now()-((i*2)||' days')::interval) on conflict(id) do nothing;
    for k in 1..3 loop
      vpid:=prod[20+((i*3+k-1)%41)];
      insert into public.purchase_items(purchase_order_id,product_id,ordered_qty,received_qty,unit_cost)
      values(vorder,vpid,10,case when i%5=2 then 4 when i%5=3 then 10 else 0 end,50+i*3+k)
      on conflict(purchase_order_id,product_id) do nothing;
      if i%5 in(2,3) then
        if exists(select 1 from public.stock_movements where operation_id=md5('purchase-receipt-'||i||'-'||k)::uuid) then continue; end if;
        qty:=case when i%5=2 then 4 else 10 end; vwarehouse:=wh[((i-1)%3)+1];
        update public.stock_balances set quantity=quantity+qty,version=version+1 where product_id=vpid and warehouse_id=vwarehouse;
        insert into public.stock_movements(operation_id,movement_type,product_id,quantity,warehouse_id,purchase_order_id,reason,created_by,created_at)
        values(md5('purchase-receipt-'||i||'-'||k)::uuid,'receipt',vpid,qty,vwarehouse,vorder,'Purchase receipt',users[3],now()-((i*2)||' days')::interval);
      end if;
    end loop;
  end loop;
  -- Ensure all four roles occur and at least twelve profiles when twelve auth users were created.
  update public.profiles set role='employee' where id=any(users[4:12]);
  update public.profiles set role='warehouse_keeper' where id=users[2];
  update public.profiles set role='procurement' where id=users[3];
  update public.profiles set role='manager' where id=users[1];

  -- Six sessions / 60 counted lines including both surpluses and shortages.
  for i in 1..6 loop
    vwarehouse:=wh[((i-1)%3)+1]; vorder:=md5('inventory-session-'||i)::uuid;
    insert into public.inventory_sessions(id,warehouse_id,status,created_by,approved_by,created_at,approved_at)
    values(vorder,vwarehouse,(case when i%2=0 then 'pending_approval' else 'approved' end)::public.inventory_status,users[2],case when i%2=1 then users[1] end,now()-((i*3)||' days')::interval,case when i%2=1 then now()-((i*2)||' days')::interval end) on conflict(id) do nothing;
    for k in 1..10 loop
      j:=((i*13+k-1)%60)+1; vpid:=prod[j];
      insert into public.inventory_items(session_id,product_id,expected_qty,counted_qty,balance_version)
      select vorder,vpid,coalesce(sb.quantity,0),greatest(0,coalesce(sb.quantity,0)+case when k%2=0 then 2 else -1 end),coalesce(sb.version,0) from public.stock_balances sb where sb.product_id=vpid and sb.warehouse_id=vwarehouse
      on conflict(session_id,product_id) do nothing;
    end loop;
  end loop;
  -- Thirty requests / sixty lines, in all workflow states.
  for i in 1..30 loop
    vorder:=md5('request-'||i)::uuid;
    insert into public.requests(id,request_number,requester_id,warehouse_id,status,note,reviewed_by,reviewed_at,issued_at,created_at)
    values(vorder,'REQ-'||lpad(i::text,4,'0'),users[((i+3)%array_length(users,1))+1],wh[((i-1)%3)+1],(array['new','approved','rejected','issued']::public.request_status[])[((i-1)%4)+1],'Fictional materials request',case when i%4<>1 then users[1] end,case when i%4<>1 then now() end,case when i%4=0 then now() end,now()-((i%25)||' days')::interval) on conflict(id) do nothing;
    for k in 1..2 loop
      vpid:=prod[20+((i*2+k-1)%41)]; qty:=1+k;
      insert into public.request_items(request_id,product_id,quantity) values(vorder,vpid,qty) on conflict(request_id,product_id) do nothing;
      if i%4=0 and not exists(select 1 from public.stock_movements where operation_id=md5('request-issue-'||i||'-'||k)::uuid) then
        update public.stock_balances set quantity=quantity-qty,version=version+1 where product_id=vpid and warehouse_id=wh[((i-1)%3)+1];
        insert into public.stock_movements(operation_id,movement_type,product_id,quantity,warehouse_id,request_id,recipient,reason,created_by,created_at)
        values(md5('request-issue-'||i||'-'||k)::uuid,'issue',vpid,qty,wh[((i-1)%3)+1],vorder,'Fictional requester','Request REQ-'||lpad(i::text,4,'0'),users[((i+3)%array_length(users,1))+1],now()-((i%25)||' days')::interval);
      end if;
    end loop;
  end loop;
  update public.inventory_items ii set expected_qty=sb.quantity,balance_version=sb.version,counted_qty=case when s.status='approved' then sb.quantity else greatest(0,sb.quantity+case when mod(hashtext(ii.id::text),2)=0 then 2 else -1 end) end from public.inventory_sessions s,public.stock_balances sb where ii.session_id=s.id and sb.product_id=ii.product_id and sb.warehouse_id=s.warehouse_id;
end $$;
commit;
