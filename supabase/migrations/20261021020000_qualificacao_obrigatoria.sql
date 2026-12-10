-- Racing Ignition — tempo de qualificação obrigatório na competitiva (21/10, correção do Vitor; seção 59)
--
-- O pedido era tornar obrigatório o tempo da qualificação (quanto tempo ela dura), não a duração
-- da corrida. Agora:
-- - campo novo configuracoes.qualificacao_min (minutos, 1 a 180), obrigatório na competitiva
--   (com o módulo ligado; o administrador e o lobby secundário, que copia o original, ficam de fora);
-- - a duração da corrida (voltas ou minutos) volta a ser opcional, e o início da corrida também
--   deixa de ser conferido pelo banco (a tela continua pedindo);
-- - fim estimado = início do lobby + qualificação + corrida + margem; sem qualificacao_min,
--   vale o corrida_apos_min, como antes.

insert into parametros (chave, valor, descricao) values
  ('qualificacao_max_min', 180, 'Agenda: minutos máximos da qualificação no lobby');

create or replace function lobby_duracao_min(p_pista text, p_cfg jsonb) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((p_cfg ->> 'qualificacao_min')::numeric, (p_cfg ->> 'corrida_apos_min')::numeric,
                  param('agenda_qualificacao_padrao_min'))
       + case
           when p_cfg ? 'minutos' then (p_cfg ->> 'minutos')::numeric + pista_volta_s(p_pista) / 60
           when p_cfg ? 'voltas'  then (p_cfg ->> 'voltas')::numeric * pista_volta_s(p_pista) / 60
           else param('agenda_corrida_padrao_min')
         end
       + param('agenda_margem_min')
$$;

create or replace function competitiva_exigir_duracao() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.configuracoes ? 'qualificacao_min'
     and (jsonb_typeof(new.configuracoes -> 'qualificacao_min') <> 'number'
          or (new.configuracoes ->> 'qualificacao_min')::numeric
             not between 1 and coalesce(param('qualificacao_max_min'), 180)
          or (new.configuracoes ->> 'qualificacao_min')::numeric <> trunc((new.configuracoes ->> 'qualificacao_min')::numeric)) then
    raise exception 'Tempo de qualificação: de 1 a % minutos.', coalesce(param('qualificacao_max_min'), 180);
  end if;
  if new.tipo = 'competitiva' and coalesce(param('modulo_agenda'), 0) >= 1 and not eh_administrador()
     and new.secundario_de is null
     and (tg_op = 'INSERT' or old.configuracoes is distinct from new.configuracoes)
     and not new.configuracoes ? 'qualificacao_min' then
    raise exception 'Na competitiva, informe o tempo de qualificação (em minutos).';
  end if;
  return new;
end $$;
