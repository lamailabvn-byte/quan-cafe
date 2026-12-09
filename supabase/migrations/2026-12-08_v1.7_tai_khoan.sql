-- Bản 1.7: Admin + phân quyền + tên đăng nhập riêng cho từng người.
-- Chạy 1 lần trong Supabase > SQL Editor (gộp luôn các file nâng cấp trước, chạy lại nhiều lần cũng không sao).
-- Chỉ THÊM cột / hàm, không xóa hay sửa dữ liệu cũ.
-- Sau đó vào Authentication > Sign In / Providers, bật "Allow anonymous sign-ins"
-- (để máy nhân viên đăng nhập bằng tên đăng nhập, không cần email).

create extension if not exists pgcrypto with schema extensions;

-- Bản 1.5: lý do hủy đơn.
alter table orders add column if not exists cancel_reason text;
alter table orders add column if not exists cancelled_by uuid;

-- Bản 1.6: vai trò Admin + quyền riêng từng người.
alter table staff drop constraint if exists staff_role_check;
alter table staff add constraint staff_role_check
  check (role in ('admin','owner','staff','pos'));
alter table staff add column if not exists permissions text;

-- Bản 1.7: tên đăng nhập + mật khẩu riêng.
alter table staff add column if not exists username text;
alter table staff add column if not exists password_hash text;
create unique index if not exists staff_username_uq
  on staff (lower(username)) where username is not null and not deleted;

-- Chấm công: giờ bắt đầu tính công và lịch sử chủ quán sửa giờ.
alter table attendance add column if not exists paid_from timestamptz;
alter table attendance add column if not exists edit_log text;

-- Máy vào quán bằng tên đăng nhập: gắn với người đó; người đó bị khóa thì máy mất quyền.
alter table shop_members add column if not exists staff_id uuid;

create or replace function is_shop_member(sid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from shop_members m
    where m.shop_id = sid and m.user_id = auth.uid()
      and (m.staff_id is null or exists (
        select 1 from staff s where s.id = m.staff_id and s.active and not s.deleted))
  );
$$;

-- Kiểm tra tên đăng nhập + mật khẩu. Máy nhân viên (đăng nhập ẩn danh) được cho vào quán.
create or replace function staff_login(p_username text, p_password text)
returns json
language plpgsql security definer set search_path = public, extensions as $$
declare s staff%rowtype;
begin
  if auth.uid() is null then raise exception 'Chưa đăng nhập'; end if;
  select * into s from staff
   where lower(username) = lower(trim(p_username)) and not deleted
   limit 1;
  if s.id is null or s.password_hash is null
     or s.password_hash <> encode(digest(s.id::text || ':' || p_password, 'sha256'), 'hex') then
    perform pg_sleep(1); -- chống dò mật khẩu
    raise exception 'SAI_DANG_NHAP';
  end if;
  if not s.active then raise exception 'DA_NGHI'; end if;
  -- Chỉ máy ẩn danh mới được gắn vào quán; tài khoản email (Admin) giữ nguyên.
  if coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    delete from shop_members m where m.user_id = auth.uid() and m.staff_id is not null
      and m.shop_id <> s.shop_id;
    insert into shop_members as m (shop_id, user_id, staff_id) values (s.shop_id, auth.uid(), s.id)
      on conflict (shop_id, user_id) do update set staff_id = excluded.staff_id
      where m.staff_id is not null;
  end if;
  return json_build_object('shop_id', s.shop_id, 'staff_id', s.id, 'staff_name', s.name);
end $$;
grant execute on function staff_login(text, text) to authenticated;

-- Tên đăng nhập đã có người dùng chưa (ở mọi quán).
create or replace function username_taken(p_username text, p_staff_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from staff where lower(username) = lower(trim(p_username))
                 and not deleted and id <> p_staff_id);
$$;
grant execute on function username_taken(text, uuid) to authenticated;

-- Chốt ca / két tiền.
create table if not exists cash_closings (
  id uuid primary key, shop_id uuid not null references shops(id),
  staff_id uuid not null references staff(id),
  from_time timestamptz not null, closed_at timestamptz not null,
  opening_cash bigint not null default 0, cash_sales bigint not null default 0,
  transfer_sales bigint not null default 0, order_count int not null default 0,
  counted bigint not null default 0, withdrawn bigint not null default 0, note text,
  updated_at timestamptz not null default now(), deleted boolean not null default false,
  server_updated_at timestamptz not null default now()
);
alter table cash_closings enable row level security;
drop policy if exists shop_access on cash_closings;
create policy shop_access on cash_closings for all
  using (is_shop_member(shop_id)) with check (is_shop_member(shop_id));
grant select, insert, update, delete on cash_closings to authenticated;
create index if not exists cash_closings_sync_idx on cash_closings (shop_id, server_updated_at);
drop trigger if exists keep_newer on cash_closings;
create trigger keep_newer before update on cash_closings for each row execute function keep_newer();
drop trigger if exists stamp_insert on cash_closings;
create trigger stamp_insert before insert on cash_closings for each row execute function stamp_server_time();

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
