-- Racing Ignition — lista dos apoiadores iniciais (22/10; seção 60, pedido do Vitor)
--
-- Pedido do Vitor (22/10): guardar quem é membro comum dos paddocks hoje, para que esses pilotos
-- virem apoiadores quando o lobby exclusivo entrar no ar (parte 4). A lista é tirada agora, antes de
-- o paddock aberto trazer gente nova; o líder e os moderadores ficam de fora (já participam de tudo).
-- Tabela interna: o site não lê (sem grant), só a migration da parte 4 usa.

create table paddock_apoiador_inicial (
  paddock_id uuid not null references paddock (id) on delete cascade,
  piloto_id  uuid not null references piloto (id) on delete cascade,
  membro_desde timestamptz not null,
  salvo_em   timestamptz not null default now(),
  primary key (paddock_id, piloto_id)
);

alter table paddock_apoiador_inicial enable row level security;

insert into paddock_apoiador_inicial (paddock_id, piloto_id, membro_desde)
select m.paddock_id, m.piloto_id, m.entrou_em
from paddock_membro m
join paddock p on p.id = m.paddock_id
where m.papel = 'membro' and p.estado <> 'arquivado';
