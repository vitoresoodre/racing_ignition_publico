-- Comissário: aviso do lobby sem resultado e registro do lobby no site (31/10, pedido do Vitor;
-- seções 20.3a e 45.4 da especificação).
--
-- 1. Aviso aos comissários (e ao administrador) quando uma competitiva fica sem resultado no
--    prazo e vai para o painel deles (status com_supervisor, que a visão lobby_status calcula
--    pelo horário: não há um momento em que o banco grave a passagem). Função própria,
--    aviso_sem_resultado(), chamada a cada 5 min pela tarefa `racing-ignition-sem-resultado`;
--    lobby.comissario_avisado_em guarda que o aviso saiu (uma vez por lobby). Os lobbies que já
--    estão com os comissários agora ficam marcados, sem aviso.
-- 2. Registro dos lobbies (seção 45) no Painel do comissário e na página do lobby: as linhas
--    ficam no banco depois de baixadas por `npm run registro`, que passa a marcar
--    lobby_registro.baixado_em e só apaga as baixadas com mais de `registro_banco_dias` (15).
--    A leitura pelos comissários já existia (política leitura de 20261011080000).

-- ---------------------------------------------------------------------------
-- 1. Aviso do lobby sem resultado
-- ---------------------------------------------------------------------------

alter table lobby add column comissario_avisado_em timestamptz;
comment on column lobby.comissario_avisado_em is
  'Quando os comissários foram avisados de que a competitiva ficou sem resultado no prazo (seção 20.3a).';

update lobby l set comissario_avisado_em = now()
from lobby_status s
where s.id = l.id and s.status = 'com_supervisor';

create function aviso_sem_resultado() returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby;
begin
  for l in
    select x.* from lobby x
    join lobby_status s on s.id = x.id
    where s.status = 'com_supervisor' and x.comissario_avisado_em is null
    for update of x skip locked
  loop
    insert into notificacao (usuario_id, tipo, lobby_id, texto, url)
    select p.id, 'sem_resultado', l.id,
           format('"%s" ficou sem resultado no prazo e foi para os comissários.', l.nome), '/comissario'
    from piloto p
    where p.papel in ('supervisor', 'administrador') and p.removido_em is null;

    update lobby set comissario_avisado_em = now() where id = l.id;
  end loop;
end;
$$;

revoke execute on function aviso_sem_resultado() from public, anon, authenticated;

select cron.schedule('racing-ignition-sem-resultado', '*/5 * * * *', 'select public.aviso_sem_resultado()');

-- ---------------------------------------------------------------------------
-- 2. Registro dos lobbies guardado por 15 dias depois de baixado
-- ---------------------------------------------------------------------------

alter table lobby_registro add column baixado_em timestamptz;
comment on column lobby_registro.baixado_em is
  'Quando `npm run registro` gravou a linha no arquivo; apagada depois de registro_banco_dias (seção 45.4).';

create index lobby_registro_lobby on lobby_registro (lobby_id, id);

insert into parametros (chave, valor, descricao) values
  ('registro_banco_dias', 15,
   'Dias que a linha do registro dos lobbies fica no banco depois de baixada, para o comissário ver no site (seção 45.4)');
