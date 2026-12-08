-- =====================================================================
-- PRUMORA - Armazenamento de fotos (bucket privado "fotos")
-- Caminho dos arquivos: <obra_id>/<ano-mes>/<arquivo>
-- =====================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', false, 10485760, array['image/jpeg','image/png','image/webp','image/heic'])
on conflict (id) do nothing;

create or replace function public.obra_do_caminho(p_nome text) returns uuid
language plpgsql immutable as $$
begin
  return split_part(p_nome, '/', 1)::uuid;
exception when others then
  return null;
end $$;
grant execute on function public.obra_do_caminho(text) to authenticated;

create policy "prumora fotos ver" on storage.objects for select to authenticated
  using (bucket_id = 'fotos' and public.pode_ver(public.obra_do_caminho(name)));

create policy "prumora fotos enviar" on storage.objects for insert to authenticated
  with check (bucket_id = 'fotos' and public.pode_editar(public.obra_do_caminho(name), 'diario'));

create policy "prumora fotos apagar" on storage.objects for delete to authenticated
  using (bucket_id = 'fotos' and (owner = auth.uid() or public.eh_gestor(public.obra_do_caminho(name))));
