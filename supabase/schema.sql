-- Schema Supabase cho app Quán Cafe.
-- Mỗi bảng giống bảng SQLite trên máy, thêm shop_id để sau này bán cho nhiều quán.
-- Đồng bộ: máy đẩy các dòng synced = 0 lên bằng upsert; dòng nào updated_at mới hơn thì thắng.
-- Chạy file này trong Supabase > SQL Editor.

create table if not exists shops (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  created_at timestamptz not null default now()
);

-- Tài khoản Supabase (đăng nhập trên máy tính tiền) thuộc quán nào.
create table if not exists shop_members (
  shop_id uuid not null references shops(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  primary key (shop_id, user_id)
);

create or replace function is_shop_member(sid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from shop_members where shop_id = sid and user_id = auth.uid());
$$;

create table if not exists categories (
  id uuid primary key, shop_id uuid not null references shops(id),
  parent_id uuid references categories(id),
  name text not null, sort_order int not null default 0,
  updated_at timestamptz not null default now(), deleted boolean not null default false
);

create table if not exists products (
  id uuid primary key, shop_id uuid not null references shops(id),
  category_id uuid not null references categories(id),
  name text not null, price bigint not null, unit text not null default 'phần',
  track_stock boolean not null default false,
  stock_qty numeric not null default 0, low_stock_threshold numeric not null default 5,
  active boolean not null default true, sort_order int not null default 0,
  updated_at timestamptz not null default now(), deleted boolean not null default false
);

create table if not exists staff (
  id uuid primary key, shop_id uuid not null references shops(id),
  name text not null, role text not null check (role in ('admin','owner','staff','pos')),
  permissions text, username text, password_hash text,
  pin_hash text not null, phone text, hourly_rate bigint not null default 0,
  active boolean not null default true,
  updated_at timestamptz not null default now(), deleted boolean not null default false
);

create table if not exists stock_entries (
  id uuid primary key, shop_id uuid not null references shops(id),
  product_id uuid not null references products(id),
  quantity numeric not null, unit_cost bigint not null default 0,
  supplier text, note text, staff_id uuid references staff(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(), deleted boolean not null default false
);

create table if not exists shifts (
  id uuid primary key, shop_id uuid not null references shops(id),
  name text not null, start_time text not null, end_time text not null,
  updated_at timestamptz not null default now(), deleted boolean not null default false
);

create table if not exists shift_registrations (
  id uuid primary key, shop_id uuid not null references shops(id),
  staff_id uuid not null references staff(id), shift_id uuid not null references shifts(id),
  work_date date not null,
  updated_at timestamptz not null default now(), deleted boolean not null default false
);

create table if not exists attendance (
  id uuid primary key, shop_id uuid not null references shops(id),
  staff_id uuid not null references staff(id), shift_id uuid references shifts(id),
  check_in timestamptz not null, check_out timestamptz, paid_from timestamptz, edit_log text,
  updated_at timestamptz not null default now(), deleted boolean not null default false
);

create table if not exists orders (
  id uuid primary key, shop_id uuid not null references shops(id),
  code text not null, table_label text, staff_id uuid not null references staff(id),
  status text not null default 'open' check (status in ('open','paid','cancelled')),
  subtotal bigint not null default 0, discount bigint not null default 0, total bigint not null default 0,
  payment_method text, created_at timestamptz not null default now(), paid_at timestamptz,
  cancel_reason text, cancelled_by uuid,
  updated_at timestamptz not null default now(), deleted boolean not null default false
);

create table if not exists order_items (
  id uuid primary key, shop_id uuid not null references shops(id),
  order_id uuid not null references orders(id), product_id uuid not null references products(id),
  product_name text not null, unit_price bigint not null, quantity int not null, note text,
  updated_at timestamptz not null default now(), deleted boolean not null default false
);

create index if not exists orders_shop_paid_idx on orders (shop_id, paid_at);
create index if not exists order_items_order_idx on order_items (order_id);

-- Bật bảo mật theo dòng: mỗi tài khoản chỉ thấy dữ liệu quán của mình.
do $$
declare t text;
begin
  foreach t in array array['categories','products','staff','stock_entries','shifts',
                           'shift_registrations','attendance','orders','order_items'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists shop_access on %I', t);
    execute format('create policy shop_access on %I for all
                    using (is_shop_member(shop_id)) with check (is_shop_member(shop_id))', t);
  end loop;
end $$;

alter table shops enable row level security;
drop policy if exists shop_read on shops;
create policy shop_read on shops for select using (is_shop_member(id));
alter table shop_members enable row level security;
drop policy if exists member_read on shop_members;
create policy member_read on shop_members for select using (user_id = auth.uid());

-- Cho phép tài khoản đã đăng nhập dùng các bảng qua API (bảo mật theo dòng ở trên vẫn áp dụng).
grant usage on schema public to authenticated;
grant select on shops, shop_members to authenticated;
grant select, insert, update, delete on categories, products, staff, stock_entries, shifts,
  shift_registrations, attendance, orders, order_items to authenticated;
grant execute on function is_shop_member(uuid) to authenticated;

-- ===================== Đồng bộ (bước 4) =====================

-- Hai máy cùng sửa một dòng: giữ bản có updated_at mới hơn.
create or replace function keep_newer() returns trigger language plpgsql as $$
begin
  if new.updated_at < old.updated_at then
    return null; -- bỏ qua bản cũ hơn
  end if;
  new.server_updated_at := now();
  return new;
end $$;

create or replace function stamp_server_time() returns trigger language plpgsql as $$
begin
  new.server_updated_at := now();
  return new;
end $$;

-- Lấy quán của tài khoản đang đăng nhập; chưa có thì tạo mới.
create or replace function ensure_shop(p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select shop_id into sid from shop_members where user_id = auth.uid() limit 1;
  if sid is null then
    insert into shops (name) values (coalesce(nullif(trim(p_name), ''), 'Quán Cafe')) returning id into sid;
    insert into shop_members (shop_id, user_id) values (sid, auth.uid());
  end if;
  return sid;
end $$;
grant execute on function ensure_shop(text) to authenticated;
-- Ngày làm việc lưu dạng thời điểm để không lệch múi giờ.
alter table shift_registrations alter column work_date type timestamptz using work_date::timestamptz;

-- server_updated_at do server tự ghi: máy khác kéo dữ liệu mới theo cột này,
-- nên không phụ thuộc đồng hồ của từng máy.
do $$
declare t text;
begin
  foreach t in array array['categories','products','staff','stock_entries','shifts',
                           'shift_registrations','attendance','orders','order_items'] loop
    execute format('alter table %I add column if not exists server_updated_at timestamptz not null default now()', t);
    execute format('create index if not exists %I on %I (shop_id, server_updated_at)', t || '_sync_idx', t);
    execute format('drop trigger if exists keep_newer on %I', t);
    execute format('create trigger keep_newer before update on %I for each row execute function keep_newer()', t);
    execute format('drop trigger if exists stamp_insert on %I', t);
    execute format('create trigger stamp_insert before insert on %I for each row execute function stamp_server_time()', t);
  end loop;
end $$;

-- Bản 1.6-1.7 (Admin, phân quyền, tên đăng nhập): xem supabase/migrations/2026-12-08_v1.7_tai_khoan.sql
-- Bản 1.10: size M/L mang về, topping, sổ thu chi.
alter table products add column if not exists price_m bigint;
alter table products add column if not exists price_l bigint;
alter table products add column if not exists is_topping boolean not null default false;
alter table order_items add column if not exists variant text;

create table if not exists expenses (
  id uuid primary key, shop_id uuid not null references shops(id),
  kind text not null check (kind in ('chi', 'thu')),
  category text not null, amount bigint not null, note text,
  staff_id uuid references staff(id), at timestamptz not null,
  updated_at timestamptz not null default now(), deleted boolean not null default false,
  server_updated_at timestamptz not null default now()
);
alter table expenses enable row level security;
drop policy if exists shop_access on expenses;
create policy shop_access on expenses for all
  using (is_shop_member(shop_id)) with check (is_shop_member(shop_id));
grant select, insert, update, delete on expenses to authenticated;
create index if not exists expenses_sync_idx on expenses (shop_id, server_updated_at);
drop trigger if exists keep_newer on expenses;
create trigger keep_newer before update on expenses for each row execute function keep_newer();
drop trigger if exists stamp_insert on expenses;
create trigger stamp_insert before insert on expenses for each row execute function stamp_server_time();

-- Bản 1.11: đồng bộ thời gian thực (máy khác thấy bàn, món mới trong 1-3 giây).
do $$
declare t text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  foreach t in array array['orders','order_items','products','stock_entries','attendance',
                           'cash_closings','expenses','staff'] loop
    if not exists (select 1 from pg_publication_tables
                   where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- Bản 1.12: ca theo ngày trong tuần, ca riêng 1 ngày.
alter table shifts add column if not exists days text;
-- Bản 1.13: nhật ký bớt món, cài đặt chung cả quán, lương theo ca, in qua máy tính tiền.
alter table staff add column if not exists pay_mode text;
alter table staff add column if not exists shift_rate bigint not null default 0;

create table if not exists item_voids (
  id uuid primary key, shop_id uuid not null references shops(id),
  order_id uuid not null references orders(id),
  product_name text not null, quantity int not null, unit_price bigint not null default 0,
  reason text not null, staff_id uuid references staff(id), at timestamptz not null,
  updated_at timestamptz not null default now(), deleted boolean not null default false,
  server_updated_at timestamptz not null default now()
);
create table if not exists shop_config (
  id uuid primary key, shop_id uuid not null references shops(id),
  name text not null, value text not null,
  updated_at timestamptz not null default now(), deleted boolean not null default false,
  server_updated_at timestamptz not null default now()
);
do $$
declare t text;
begin
  foreach t in array array['item_voids','shop_config'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists shop_access on %I', t);
    execute format('create policy shop_access on %I for all using (is_shop_member(shop_id)) with check (is_shop_member(shop_id))', t);
    execute format('grant select, insert, update, delete on %I to authenticated', t);
    execute format('create index if not exists %I on %I (shop_id, server_updated_at)', t || '_sync_idx', t);
    execute format('drop trigger if exists keep_newer on %I', t);
    execute format('create trigger keep_newer before update on %I for each row execute function keep_newer()', t);
    execute format('drop trigger if exists stamp_insert on %I', t);
    execute format('create trigger stamp_insert before insert on %I for each row execute function stamp_server_time()', t);
  end loop;
end $$;

-- Lệnh in gửi từ điện thoại sang máy tính tiền (máy bật "in giúp các máy khác").
create table if not exists print_jobs (
  id uuid primary key, shop_id uuid not null references shops(id) on delete cascade,
  kind text not null, data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  done_at timestamptz, done_by text, error text
);
alter table print_jobs enable row level security;
drop policy if exists shop_access on print_jobs;
create policy shop_access on print_jobs for all
  using (is_shop_member(shop_id)) with check (is_shop_member(shop_id));
grant select, insert, update, delete on print_jobs to authenticated;
create index if not exists print_jobs_wait_idx on print_jobs (shop_id, created_at);
-- Tự dọn lệnh in cũ hơn 1 ngày.
create or replace function prune_print_jobs() returns trigger language plpgsql as $$
begin
  delete from print_jobs where shop_id = new.shop_id and created_at < now() - interval '1 day';
  return new;
end $$;
drop trigger if exists prune_old on print_jobs;
create trigger prune_old after insert on print_jobs for each row execute function prune_print_jobs();

do $$
begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'print_jobs') then
    alter publication supabase_realtime add table public.print_jobs;
  end if;
end $$;
-- Bản 1.15: thưởng / phạt / ứng lương theo tháng.
create table if not exists pay_adjustments (
  id uuid primary key, shop_id uuid not null references shops(id),
  staff_id uuid not null references staff(id), month timestamptz not null,
  kind text not null check (kind in ('thuong','phat','ung')),
  amount bigint not null, note text, created_by uuid, at timestamptz not null,
  updated_at timestamptz not null default now(), deleted boolean not null default false,
  server_updated_at timestamptz not null default now()
);
alter table pay_adjustments enable row level security;
drop policy if exists shop_access on pay_adjustments;
create policy shop_access on pay_adjustments for all
  using (is_shop_member(shop_id)) with check (is_shop_member(shop_id));
grant select, insert, update, delete on pay_adjustments to authenticated;
create index if not exists pay_adjustments_sync_idx on pay_adjustments (shop_id, server_updated_at);
drop trigger if exists keep_newer on pay_adjustments;
create trigger keep_newer before update on pay_adjustments for each row execute function keep_newer();
drop trigger if exists stamp_insert on pay_adjustments;
create trigger stamp_insert before insert on pay_adjustments for each row execute function stamp_server_time();

-- Bản 1.17: nhật ký thao tác (ai thêm/bớt/sửa giá món, giảm giá, bán, hủy, nhập kho, thu chi).
create table if not exists activity_log (
  id uuid primary key, shop_id uuid not null references shops(id),
  at timestamptz not null, staff_id uuid, action text not null, detail text not null,
  table_label text, order_id uuid, amount bigint,
  updated_at timestamptz not null default now(), deleted boolean not null default false,
  server_updated_at timestamptz not null default now()
);
alter table activity_log enable row level security;
drop policy if exists shop_access on activity_log;
create policy shop_access on activity_log for all
  using (is_shop_member(shop_id)) with check (is_shop_member(shop_id));
grant select, insert, update, delete on activity_log to authenticated;
create index if not exists activity_log_sync_idx on activity_log (shop_id, server_updated_at);
drop trigger if exists keep_newer on activity_log;
create trigger keep_newer before update on activity_log for each row execute function keep_newer();
drop trigger if exists stamp_insert on activity_log;
create trigger stamp_insert before insert on activity_log for each row execute function stamp_server_time();

-- Bản 1.17: đồng bộ nhanh thêm cho bớt món, cài đặt chung, ca, lịch làm, danh mục, thưởng phạt.
do $$
declare t text;
begin
  foreach t in array array['item_voids','shop_config','shifts','shift_registrations',
                           'categories','pay_adjustments'] loop
    if not exists (select 1 from pg_publication_tables
                   where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- Bản 1.22: phiếu chốt ca lưu tổng chi và tổng thu khác trong ca.
alter table cash_closings add column if not exists expense_total bigint not null default 0;
alter table cash_closings add column if not exists other_income bigint not null default 0;
