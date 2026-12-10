-- Aviso de lobby novo para todos (seção 6.3; decidido com o Vitor em 28/11).
--
-- Todo lobby público criado (competitiva ou amistosa, GT7, F1 ou ACC) manda um aviso, no sininho e
-- no push, para todos os pilotos ativos, menos quem criou e quem desligou em Avisos
-- ("Lobby novo", `piloto.aviso_lobby_novo`, coluna privada). O lobby do paddock continua
-- com o aviso dele, só para os membros (seção 18). Não avisam: o lobby secundário (a fila já recebe o
-- convite, seção 53), a Corrida 2 do lobby estruturado (o bloco avisa uma vez, pela Corrida 1) e a etapa
-- de campeonato (é do paddock).
--
-- O gatilho fica para o fim da transação (constraint trigger adiado): o lobby já está completo
-- (estrutura, secundário) e, se a criação falhar, ninguém é avisado.
-- Parâmetro `modulo_aviso_lobby_novo`: 1 liga, 0 desliga para todos.

insert into parametros (chave, valor, descricao) values
  ('modulo_aviso_lobby_novo', 1, 'Aviso de lobby público novo para todos os pilotos (seção 6.3): 1 liga, 0 desliga')
on conflict (chave) do nothing;

alter table piloto add column aviso_lobby_novo boolean not null default true;

-- O próprio piloto liga ou desliga.
create function public.definir_aviso_lobby_novo(p_ligado boolean) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta.';
  end if;
  update piloto set aviso_lobby_novo = coalesce(p_ligado, true) where id = auth.uid();
  return coalesce(p_ligado, true);
end $$;

revoke execute on function public.definir_aviso_lobby_novo(boolean) from public, anon;
grant  execute on function public.definir_aviso_lobby_novo(boolean) to authenticated;

-- O dono lê a escolha junto das outras colunas privadas (definição de 17/11 + aviso_lobby_novo).
create or replace function public.meu_piloto_privado()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'teste_plus_ate', p.teste_plus_ate,
    'teste_plus_visto_em', p.teste_plus_visto_em,
    'teste_plus_lembrete_em', p.teste_plus_lembrete_em,
    'exclusao_pedida_em', p.exclusao_pedida_em,
    'equipamento_em', p.equipamento_em,
    'novidade_f1_vista_em', p.novidade_f1_vista_em,
    'novidade_f1_competitiva_vista_em', p.novidade_f1_competitiva_vista_em,
    'plano_apoio_paddock', p.plano_apoio_paddock,
    'novidade_apoio_paddock', p.novidade_apoio_paddock,
    'novidade_apoio_vista_em', p.novidade_apoio_vista_em,
    'novidades_vistas', p.novidades_vistas,
    'discord_convite', p.discord_convite,
    'aviso_lobby_novo', p.aviso_lobby_novo
  )
  from piloto p
  where p.id = auth.uid();
$$;
revoke execute on function public.meu_piloto_privado() from public;
revoke execute on function public.meu_piloto_privado() from anon;
grant execute on function public.meu_piloto_privado() to authenticated;

-- Texto: 🏁 Lobby novo · Competitiva GT7: "Nome", 28/11 às 21:00.
create function public.avisar_lobby_novo() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  l lobby%rowtype;
begin
  if coalesce(param('modulo_aviso_lobby_novo'), 0) <> 1 then
    return null;
  end if;
  select * into l from lobby where id = new.id;
  if not found
     or l.paddock_id is not null
     or l.secundario_de is not null
     or coalesce(l.estrutura_ordem, 1) <> 1
     or l.estado = 'cancelado'
     or exists (select 1 from campeonato_lobby c where c.lobby_id = l.id) then
    return null;
  end if;

  insert into notificacao (usuario_id, tipo, lobby_id, texto)
  select p.id, 'lobby_novo', l.id,
         format('🏁 Lobby novo · %s %s: "%s", %s.',
                case when l.tipo = 'competitiva' then 'Competitiva' else 'Amistosa' end,
                case l.jogo when 'f1' then 'F1' when 'acc' then 'ACC' else 'GT7' end,
                l.nome,
                to_char(l.horario_largada at time zone 'America/Sao_Paulo', 'DD/MM "às" HH24:MI'))
  from piloto p
  where p.removido_em is null
    and p.exclusao_pedida_em is null
    and p.aviso_lobby_novo
    and p.id <> l.host_id;
  return null;
end $$;

revoke execute on function public.avisar_lobby_novo() from public, anon, authenticated;

create constraint trigger lobby_aviso_novo
  after insert on lobby
  deferrable initially deferred
  for each row execute function public.avisar_lobby_novo();
