-- ACPM: bucket Supabase Storage untuk foto produk.
-- Jalankan di SQL Editor proyek ipktwifbornanhrntvlb
-- (https://supabase.com/dashboard/project/ipktwifbornanhrntvlb/sql).
-- Foto di bucket ini bisa dilihat SEMUA pelanggan (public read).
-- Upload / ganti / hapus HANYA untuk pemilik yang login (authenticated).
-- Tamu/pelanggan (anon) tetap tidak bisa mengunggah apa pun.

insert into storage.buckets (id, name, public)
values ('acpm-images', 'acpm-images', true)
on conflict (id) do update set public = true;

do $$
declare pol record;
begin
  for pol in
    select policyname from pg_policies
    where schemaname = 'storage'
      and tablename = 'objects'
      and policyname like 'acpm_images_%'
  loop
    execute format('drop policy %I on storage.objects', pol.policyname);
  end loop;
end $$;

create policy "acpm_images_public_read"
  on storage.objects for select
  using (bucket_id = 'acpm-images');

create policy "acpm_images_owner_write"
  on storage.objects for all
  to authenticated
  using (bucket_id = 'acpm-images')
  with check (bucket_id = 'acpm-images');

select id, name, public from storage.buckets where id = 'acpm-images';
select policyname, roles, cmd from pg_policies
where schemaname = 'storage' and tablename = 'objects'
  and policyname like 'acpm_images_%'
order by policyname;
