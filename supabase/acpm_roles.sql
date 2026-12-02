-- ============================================================
-- ACPM — Peran pengguna dashboard (Admin / User)
-- Jalankan sekali di SQL Editor Supabase (project ipktwifbornanhrntvlb).
-- Idempotent: aman dijalankan ulang.
-- ============================================================

-- 1) Tabel peran: satu baris per akun Auth.
create table if not exists public.acpm_user_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('admin', 'user')),
  display_name text,
  created_at timestamptz not null default now()
);

alter table public.acpm_user_roles enable row level security;

-- 2) Fungsi pemeriksa admin (SECURITY DEFINER supaya tidak rekursi RLS).
create or replace function public.acpm_is_admin()
returns boolean
language sql
security definer
stable
as $$
  select exists (
    select 1 from public.acpm_user_roles
    where user_id = auth.uid() and role = 'admin'
  );
$$;

-- 3) Kebijakan: user yang login bisa baca perannya sendiri; admin bisa
--    baca semua dan menulis (tambah/ubah/hapus) peran. Anon tidak bisa apa-apa.
drop policy if exists acpm_roles_read_own on public.acpm_user_roles;
create policy acpm_roles_read_own on public.acpm_user_roles
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists acpm_roles_read_admin on public.acpm_user_roles;
create policy acpm_roles_read_admin on public.acpm_user_roles
  for select to authenticated using (public.acpm_is_admin());

drop policy if exists acpm_roles_write_admin on public.acpm_user_roles;
create policy acpm_roles_write_admin on public.acpm_user_roles
  for all to authenticated
  using (public.acpm_is_admin())
  with check (public.acpm_is_admin());

-- 4) Akun pemilik yang sudah ada menjadi Admin pertama.
--    UID dari Supabase Auth (dibuat 2 Des 2026).
insert into public.acpm_user_roles (user_id, role, display_name)
values ('5953ab43-fc46-4652-8e80-4146a3088996', 'admin', 'Pemilik')
on conflict (user_id) do update set role = 'admin', display_name = excluded.display_name;

-- 5) CATATAN: kebijakan tulis acpm_products / acpm_services TIDAK diubah
--    (ALL untuk authenticated) — sesuai keputusan: Admin DAN User boleh
--    ubah gambar, harga, dan katalog. Yang dibatasi hanya pengelolaan
--    pengguna (tabel ini + Edge Function manage-user).
