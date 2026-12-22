-- Openshelf Famille : stockage privé partagé, à utiliser seulement si kDrive ne convient pas.
-- 1. Remplace les deux adresses ci-dessous par celles des comptes créés dans Authentication > Users.
-- 2. Colle tout dans SQL Editor, puis Run.

create or replace function public.est_famille() returns boolean
language sql stable set search_path = '' as $$
  select coalesce(lower(auth.jwt() ->> 'email'), '') in (
    'famille-1@exemple.ch',
    'famille-2@exemple.ch'
  )
$$;

insert into storage.buckets (id, name, public, file_size_limit)
values ('livres', 'livres', false, 20971520)
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit;

drop policy if exists "famille lit" on storage.objects;
drop policy if exists "famille ajoute" on storage.objects;
drop policy if exists "famille modifie" on storage.objects;

create policy "famille lit" on storage.objects for select to authenticated
  using (bucket_id = 'livres' and public.est_famille());
create policy "famille ajoute" on storage.objects for insert to authenticated
  with check (bucket_id = 'livres' and public.est_famille());
create policy "famille modifie" on storage.objects for update to authenticated
  using (bucket_id = 'livres' and public.est_famille())
  with check (bucket_id = 'livres' and public.est_famille());
