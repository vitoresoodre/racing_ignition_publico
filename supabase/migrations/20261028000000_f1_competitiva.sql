-- Competitiva de F1 (seção 62.11, 28/10; cálculo do PI 4.9): o lobby de F1 deixa de ser só amistoso.
--
-- Decisões do Vitor (28/10), para incentivar a F1 com um evento:
-- * a competitiva de F1 vale o **mesmo PI** do GT7 (mesma fórmula, mesmo ranking, mesmas divisões);
-- * mínimo de pilotos igual ao GT7 (minimo_pilotos_competitiva; abaixo dele, vira amistosa na largada);
-- * **uma corrida só** (configuracoes.f1_corridas fica para a amistosa).
-- Decisões do Claude (revisar):
-- * performance **Igual** obrigatória (o "BoP ligado" da F1) e categoria **F1 ou F2** (o F1 World tem
--   carros montados, com desempenho diferente); o administrador fica de fora, como na seção 43;
-- * qualificação obrigatória como no GT7 (competitiva_exigir_duracao pede qualificacao_min: na F1,
--   One-shot, Curta ou Completa).
-- O resto já é do lobby competitivo, sem olhar o jogo: print obrigatório, contestação, DNS, incidente,
-- evento, classificação, cota de competitiva e o processar-pi. Sem código da sala na F1, a punição do
-- host sem código (seção 5.11) nunca vale (lobby_tem_codigo conta a F1 como informada).
-- Liberado pelo parâmetro modulo_f1_competitiva (0 só administrador, 1 todos).

insert into parametros (chave, valor, descricao) values
  ('modulo_f1_competitiva', 0, 'Competitiva de F1 (seção 62.11): 0 só administrador, 1 todos')
on conflict (chave) do nothing;

update parametros set valor = 4.9 where chave = 'versao_calculo_pi';

-- ---------------------------------------------------------------------------
create function pode_competitiva_f1() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or coalesce(param('modulo_f1_competitiva'), 0) >= 1
$$;

revoke execute on function pode_competitiva_f1() from public, anon;
grant  execute on function pode_competitiva_f1() to authenticated;

-- ---------------------------------------------------------------------------
-- Regras do lobby de F1: a competitiva passa a valer, com as regras dela.
create or replace function lobby_jogo_conferir() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_mudou boolean;
begin
  if tg_op = 'UPDATE' and new.jogo is distinct from old.jogo then
    raise exception 'O jogo do lobby não muda depois de criado.';
  end if;
  -- O lobby secundário (seção 53) é do mesmo jogo do original.
  if tg_op = 'INSERT' and new.secundario_de is not null then
    new.jogo := (select jogo from lobby where id = new.secundario_de);
  end if;
  if new.jogo <> 'f1' then
    new.configuracoes := new.configuracoes - 'f1_corridas';  -- mais de uma corrida é só da F1
    return new;
  end if;
  if tg_op = 'INSERT' and new.secundario_de is null and not pode_lobby_f1() then
    raise exception 'O lobby de F1 ainda não está liberado.';
  end if;
  if new.estrutura_id is not null then
    raise exception 'O lobby estruturado é só do GT7.';
  end if;
  if lobby_eh_multiclasse(new.configuracoes) then
    raise exception 'O multiclasse é só do GT7.';
  end if;

  -- Competitiva (seção 62.11): conferida ao criar e quando o tipo, os carros ou a configuração mudam
  -- (o tick() e as outras atualizações não passam por aqui de novo).
  v_mudou := tg_op = 'INSERT' or new.tipo is distinct from old.tipo or new.bop is distinct from old.bop
             or new.categoria is distinct from old.categoria or new.configuracoes is distinct from old.configuracoes;
  if new.tipo = 'competitiva' and v_mudou then
    if new.secundario_de is null and (tg_op = 'INSERT' or old.tipo <> 'competitiva') and not pode_competitiva_f1() then
      raise exception 'A competitiva de F1 ainda não está liberada.';
    end if;
    if jsonb_typeof(new.configuracoes -> 'f1_corridas') = 'array' and jsonb_array_length(new.configuracoes -> 'f1_corridas') > 0 then
      raise exception 'A competitiva de F1 tem uma corrida só.';
    end if;
    if not eh_administrador() and (coalesce(new.categoria, '') not in ('F1', 'F2') or not new.bop) then
      raise exception 'Competitiva de F1 exige a categoria F1 ou F2 e a performance igual.';
    end if;
  end if;
  return new;
end $$;

revoke execute on function lobby_jogo_conferir() from public, anon, authenticated;
