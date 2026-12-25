-- 018_reserva_de_pecas
-- Base: migrações 001 a 017. O app não precisa mudar.
--
--  1. Reabrir uma OS concluída volta a reservar as peças dela.
--  2. Trocar a peça de um item em OS aprovada libera a reserva da peça antiga.
--  3. Acerta as reservas que já estiverem diferentes da soma dos itens das OS.

-- ---------------------------------------------------------------- 1
-- O app não pode mexer nos saldos; as funções do servidor podem. Antes a trava não distinguia os
-- dois e desfazia, sem aviso, a reserva feita por reabrir_os.
-- Sem "security definer" de propósito: current_user mostra se quem grava é o app ou uma função.
create or replace function trg_pecas_before() returns trigger
language plpgsql set search_path = public as $$
begin
  if current_user in ('authenticated', 'anon') then
    if tg_op = 'INSERT' then
      new.estoque_atual := 0;
      new.estoque_reservado := 0;
    else
      new.estoque_atual := old.estoque_atual;
      new.estoque_reservado := old.estoque_reservado;
    end if;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- 2
-- Roda depois das validações de trg_os_itens_before (ordem alfabética). A reserva da peça nova
-- é feita em seguida por trg_os_itens_after.
create or replace function trg_os_itens_troca_peca() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update pecas set estoque_reservado = estoque_reservado - old.reservado_qtd where id = old.peca_id;
  new.reservado_qtd := 0;
  new.aguardando_peca := false;
  return new;
end $$;
revoke all on function trg_os_itens_troca_peca() from public, anon, authenticated;

create trigger trg_os_itens_troca_peca before update on os_itens
  for each row
  when (old.reservado_qtd <> 0 and (old.peca_id, old.tipo) is distinct from (new.peca_id, new.tipo))
  execute function trg_os_itens_troca_peca();

-- ---------------------------------------------------------------- 3
update pecas p set estoque_reservado = s.certo
from (select x.id, coalesce(sum(i.reservado_qtd), 0) as certo
      from pecas x left join os_itens i on i.peca_id = x.id
      group by x.id) s
where s.id = p.id and p.estoque_reservado <> s.certo;
