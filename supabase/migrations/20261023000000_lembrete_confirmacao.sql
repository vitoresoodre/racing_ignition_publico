-- Lembrete de que a confirmação de presença está acabando (23/10, pedido do Vitor; seção 5.2 da
-- especificação). `lembrete_confirmacao_min_antes` (10) minutos antes da largada, quem está no grid e
-- ainda não confirmou recebe um aviso (com push): com fila, que perde a vaga se não confirmar até a
-- remoção dos 5 min; sem fila, só que falta confirmar. O host (que entra confirmado) não recebe.
--
-- Fica fora do tick(): função própria, chamada a cada minuto pela tarefa `racing-ignition-lembrete`.
-- `lobby.lembrete_confirmacao_para` guarda o horário de largada para o qual o lembrete saiu; depois de
-- um adiamento o horário muda e o lembrete vale de novo, sem mexer em adiar_lobby.
-- 0 no parâmetro desliga.

insert into parametros (chave, valor, descricao) values
  ('lembrete_confirmacao_min_antes', 10, 'Minutos antes da largada do lembrete a quem não confirmou presença (0 desliga; seção 5.2)');

alter table lobby add column lembrete_confirmacao_para timestamptz;
comment on column lobby.lembrete_confirmacao_para is
  'Horário de largada para o qual saiu o lembrete de confirmação (seção 5.2); outro horário = adiado.';

create function lembrete_confirmacao() returns void
language plpgsql security definer set search_path = public as $$
declare
  l         lobby;
  v_min     numeric  := param('lembrete_confirmacao_min_antes');
  v_remocao interval := param('remocao_min_antes') * interval '1 minute';
  v_fila    integer;
  v_prazo   text;
begin
  if v_min <= 0 then
    return;
  end if;

  for l in
    select * from lobby
    where estado = 'agendado'
      and lembrete_confirmacao_para is distinct from horario_largada
      and now() >= horario_largada - v_min * interval '1 minute'
      and now() <  horario_largada - v_remocao
      -- etapa de campeonato sem pista: ninguém confirma ainda (seção 38)
      and not exists (select 1 from campeonato_lobby c where c.lobby_id = lobby.id and c.a_completar)
    for update skip locked
  loop
    select count(*) into v_fila from inscricao where lobby_id = l.id and situacao = 'fila';
    v_prazo := to_char((l.horario_largada - v_remocao) at time zone 'America/Sao_Paulo', 'HH24:MI');

    insert into notificacao (usuario_id, tipo, lobby_id, texto)
    select g.piloto_id, 'confirmacao_acabando', l.id,
      case when v_fila > 0
        then format('A confirmação de presença de "%s" acaba às %s. Confirme agora ou a vaga vai para a fila.', l.nome, v_prazo)
        else format('Você ainda não confirmou a presença em "%s". Confirme até %s.', l.nome, v_prazo)
      end
    from inscricao g
    where g.lobby_id = l.id and g.situacao = 'grid'
      and g.presenca_confirmada_em is null
      and g.piloto_id <> l.host_id;

    update lobby set lembrete_confirmacao_para = l.horario_largada where id = l.id;
  end loop;
end;
$$;

revoke execute on function lembrete_confirmacao() from public, anon, authenticated;

select cron.schedule('racing-ignition-lembrete', '* * * * *', 'select public.lembrete_confirmacao()');
