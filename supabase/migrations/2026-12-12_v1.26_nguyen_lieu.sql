-- Bản 1.26: kho theo nguyên liệu (nguyên liệu, công thức từng món, phiếu nhập / kiểm kho).
-- Chạy 1 lần trong Supabase > SQL Editor. Chạy lại cũng không sao.

create table if not exists ingredients (
  id uuid primary key, shop_id uuid not null references shops(id),
  name text not null, unit text not null default 'gam',
  low_threshold numeric not null default 0,
  pack_name text, pack_size numeric,
  active boolean not null default true, sort_order int not null default 0,
  updated_at timestamptz not null default now(), deleted boolean not null default false,
  server_updated_at timestamptz not null default now()
);

create table if not exists recipe_items (
  id uuid primary key, shop_id uuid not null references shops(id),
  product_id uuid not null references products(id),
  size text not null default '',
  ingredient_id uuid not null references ingredients(id),
  amount numeric not null,
  updated_at timestamptz not null default now(), deleted boolean not null default false,
  server_updated_at timestamptz not null default now()
);

create table if not exists ingredient_entries (
  id uuid primary key, shop_id uuid not null references shops(id),
  ingredient_id uuid not null references ingredients(id),
  kind text not null default 'in' check (kind in ('in','count')),
  quantity numeric not null, total_cost bigint not null default 0,
  supplier text, note text, staff_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(), deleted boolean not null default false,
  server_updated_at timestamptz not null default now()
);

do $$
declare t text;
begin
  foreach t in array array['ingredients','recipe_items','ingredient_entries'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists shop_access on %I', t);
    execute format('create policy shop_access on %I for all using (is_shop_member(shop_id)) with check (is_shop_member(shop_id))', t);
    execute format('grant select, insert, update, delete on %I to authenticated', t);
    execute format('create index if not exists %I on %I (shop_id, server_updated_at)', t || '_sync_idx', t);
    execute format('drop trigger if exists keep_newer on %I', t);
    execute format('create trigger keep_newer before update on %I for each row execute function keep_newer()', t);
    execute format('drop trigger if exists stamp_insert on %I', t);
    execute format('create trigger stamp_insert before insert on %I for each row execute function stamp_server_time()', t);
    if not exists (select 1 from pg_publication_tables
                   where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
