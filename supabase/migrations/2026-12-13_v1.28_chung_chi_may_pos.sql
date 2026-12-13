-- Bản 1.28: một link chung cho mọi máy.
-- Chứng chỉ https thật (Let's Encrypt) cho tên pos.<tên miền> trỏ về máy POS trong quán.
-- Máy GitHub (workflow "Chứng chỉ máy POS") tự xin / gia hạn và ghi vào bảng này bằng khóa bí mật.
-- App Windows trên máy POS đọc qua hàm hub_cert() (chỉ tài khoản thuộc quán đọc được).
-- Chạy file này trong Supabase > SQL Editor (chạy lại không sao).

create table if not exists hub_certs (
  host text primary key,
  shop_id uuid not null references shops(id) on delete cascade,
  fullchain text not null,
  privkey text not null,
  expires_at timestamptz not null,
  updated_at timestamptz not null default now()
);

alter table hub_certs enable row level security;
-- Không tạo policy: app không đọc/ghi thẳng bảng, chỉ qua hàm bên dưới.

create or replace function hub_cert()
returns table (host text, fullchain text, privkey text, expires_at timestamptz)
language sql stable security definer set search_path = public as $$
  select c.host, c.fullchain, c.privkey, c.expires_at
  from hub_certs c
  where is_shop_member(c.shop_id)
  order by c.expires_at desc;
$$;

revoke all on function hub_cert() from public, anon;
grant execute on function hub_cert() to authenticated;
