-- Pesanan tamu ACPM (v1.0.0+14): pelanggan wajib isi nama + nomor HP saat
-- checkout; pesanan tersimpan di sini agar admin bisa melihat + follow-up.
-- Tamu (anon) hanya boleh INSERT; baca/ubah/hapus hanya pemilik (role
-- authenticated) — nomor HP pelanggan tidak boleh bisa dibaca publik.
-- Jalankan di Supabase Dashboard -> SQL Editor -> Run.
create table if not exists public.acpm_orders (
  id uuid primary key default gen_random_uuid(),
  customer_name text not null,
  customer_phone text not null,
  items jsonb not null default '[]'::jsonb,
  total numeric,
  status text not null default 'baru' check (status in ('baru', 'selesai')),
  created_at timestamptz not null default now()
);

alter table public.acpm_orders enable row level security;

drop policy if exists acpm_orders_insert on public.acpm_orders;
create policy acpm_orders_insert on public.acpm_orders
  for insert to anon, authenticated with check (true);

drop policy if exists acpm_orders_select on public.acpm_orders;
create policy acpm_orders_select on public.acpm_orders
  for select to authenticated using (true);

drop policy if exists acpm_orders_update on public.acpm_orders;
create policy acpm_orders_update on public.acpm_orders
  for update to authenticated using (true) with check (true);

drop policy if exists acpm_orders_delete on public.acpm_orders;
create policy acpm_orders_delete on public.acpm_orders
  for delete to authenticated using (true);
