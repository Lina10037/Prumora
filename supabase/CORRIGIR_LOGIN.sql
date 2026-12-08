-- =====================================================================
-- PRUMORA - Corrige cadastro e login (cole no SQL Editor e clique Run)
-- 1. Confirma automaticamente as contas do Prumora (o login não usa e-mail)
-- 2. Destrava as contas que já foram criadas e ficaram sem confirmar
-- 3. Cria o perfil das contas que ficaram sem perfil
-- Pode rodar mais de uma vez sem problema.
-- =====================================================================

create or replace function public.trg_autoconfirmar() returns trigger
language plpgsql security definer set search_path = public, auth as $$
begin
  if new.email like '%@usuarios.prumora.app' and new.email_confirmed_at is null then
    new.email_confirmed_at := now();
  end if;
  return new;
end $$;

drop trigger if exists prumora_autoconfirmar on auth.users;
create trigger prumora_autoconfirmar before insert on auth.users
  for each row execute function public.trg_autoconfirmar();

update auth.users set email_confirmed_at = now()
where email like '%@usuarios.prumora.app' and email_confirmed_at is null;

insert into public.usuarios (id, usuario, nome_exibicao, perfil)
select u.id,
       lower(coalesce(u.raw_user_meta_data->>'usuario', split_part(u.email, '@', 1))),
       coalesce(nullif(trim(u.raw_user_meta_data->>'nome_exibicao'), ''), split_part(u.email, '@', 1)),
       coalesce(u.raw_user_meta_data->>'perfil', 'profissional')
from auth.users u
where u.email like '%@usuarios.prumora.app'
  and not exists (select 1 from public.usuarios p where p.id = u.id)
on conflict do nothing;

-- Confira o resultado: cada conta deve aparecer com "confirmada = true" e um perfil
select split_part(u.email, '@', 1) as usuario,
       u.email_confirmed_at is not null as confirmada,
       p.perfil,
       u.created_at as criada_em
from auth.users u
left join public.usuarios p on p.id = u.id
where u.email like '%@usuarios.prumora.app'
order by u.created_at;
