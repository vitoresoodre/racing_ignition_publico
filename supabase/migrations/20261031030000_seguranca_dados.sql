-- Colunas privadas de piloto (31/10).
--
-- 1. Colunas de `piloto`: os outros pilotos não leem mais o teste grátis, o pedido de exclusão,
--    as telas de novidade, quando respondeu a pesquisa e o paddock do plano pelo apoio.
--    O próprio piloto lê essas colunas por `meu_piloto_privado()`; o administrador e as funções
--    do banco (security definer) continuam lendo tudo. Coluna nova em `piloto` que todos devem
--    ler: acrescentar no grant abaixo (numa migration nova) e em `src/lib/colunasPiloto.ts`.
-- 2. Sem login e logado: sem TRUNCATE, TRIGGER e REFERENCES nas tabelas (a API não usa;
--    TRUNCATE passa por cima do RLS). Vale também para as tabelas criadas daqui em diante.

-- 1. Colunas de `piloto`
revoke select on public.piloto from authenticated;
revoke select on public.piloto from anon;
grant select (
  id, psn_id, nome_gt7, papel, pi, corridas_competitivas, status_pi, divisao, divisao_percentual,
  faltas, ultima_competitiva_em, criado_em, pi_atualizado_em, avatar_caminho, frase, lider_paddock,
  banner_caminho, banner_fundo, banner_escurecer, removido_em, plano, plano_ate, carta_sem_foto,
  avatar_sem_fundo_caminho, carta_sem_fundo, carta_material, equipamento, ea_id, plataforma
) on public.piloto to authenticated;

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
    'novidade_apoio_vista_em', p.novidade_apoio_vista_em
  )
  from piloto p
  where p.id = auth.uid();
$$;
revoke execute on function public.meu_piloto_privado() from public;
revoke execute on function public.meu_piloto_privado() from anon;
grant execute on function public.meu_piloto_privado() to authenticated;

-- 2. TRUNCATE, TRIGGER e REFERENCES
revoke truncate, trigger, references on all tables in schema public from anon;
revoke truncate, trigger, references on all tables in schema public from authenticated;
alter default privileges for role postgres in schema public revoke truncate, trigger, references on tables from anon;
alter default privileges for role postgres in schema public revoke truncate, trigger, references on tables from authenticated;
