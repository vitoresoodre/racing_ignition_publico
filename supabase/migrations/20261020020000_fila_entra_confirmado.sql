-- Quem sobe da fila já entra com a presença confirmada (seção 5.1, 20/10, pedido do Vitor: "assim não temos
-- problemas de puxar alguém e ele não estar confirmado").
-- Vale para todo caminho que puxa da fila (saída, remoção, vaga a mais no Editar, remoção dos 5 min, suspensão,
-- troca de classe, exclusão de conta, paddock): todos passam por promover_fila. Confirmado em nome do piloto
-- (`confirmado_por` = 'piloto'), que entrou na fila por vontade própria. Na remoção dos 5 min, quem sobe da fila
-- não pode mais perder a vaga. A isenção de DNS de quem sobe perto da largada continua igual.
-- Copiada do banco (última versão em 20261019050000_multiclasse.sql); mudam só a confirmação e o aviso.

create or replace function promover_fila(p_lobby uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare
  l            lobby;
  i            inscricao;
  v_multi      boolean;
  v_limite     integer;
  v_promovidos integer := 0;
begin
  select * into l from lobby where id = p_lobby;
  if l.estado <> 'agendado' or now() >= l.horario_largada then
    return 0;
  end if;
  v_multi := lobby_eh_multiclasse(l.configuracoes);
  v_limite := case when v_multi then l.vagas / 2 else l.vagas end;

  for i in
    select * from inscricao
    where lobby_id = p_lobby and situacao = 'fila'
    order by entrou_fila_em
  loop
    -- Multiclasse: cada classe tem metade das vagas e a sua fila.
    if (select count(*) from inscricao g
        where g.lobby_id = p_lobby and g.situacao = 'grid' and (not v_multi or g.classe = i.classe)) >= v_limite then
      continue;
    end if;

    update inscricao set
      situacao = 'grid',
      entrou_grid_em = now(),
      isento_dns = now() > l.horario_largada - param('isencao_fila_min_antes') * interval '1 minute',
      presenca_confirmada_em = now(),
      confirmado_por = 'piloto'
    where id = i.id;

    perform notificar(i.piloto_id, 'entrou_no_grid', p_lobby,
      format('Abriu vaga: você entrou no grid de "%s", já com a presença confirmada.', l.nome));
    v_promovidos := v_promovidos + 1;
  end loop;

  return v_promovidos;
end $$;

-- Quem subiu da fila antes desta mudança e ainda não confirmou, em lobby que não largou: confirma agora.
update inscricao i set presenca_confirmada_em = now(), confirmado_por = 'piloto'
from lobby l
where l.id = i.lobby_id and l.estado = 'agendado' and now() < l.horario_largada
  and i.situacao = 'grid' and i.presenca_confirmada_em is null and i.entrou_fila_em is not null;
