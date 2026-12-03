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
  name text not null, role text not null check (role in ('owner','staff')),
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
  check_in timestamptz not null, check_out timestamptz,
  updated_at timestamptz not null default now(), deleted boolean not null default false
);

create table if not exists orders (
  id uuid primary key, shop_id uuid not null references shops(id),
  code text not null, table_label text, staff_id uuid not null references staff(id),
  status text not null default 'open' check (status in ('open','paid','cancelled')),
  subtotal bigint not null default 0, discount bigint not null default 0, total bigint not null default 0,
  payment_method text, created_at timestamptz not null default now(), paid_at timestamptz,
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
