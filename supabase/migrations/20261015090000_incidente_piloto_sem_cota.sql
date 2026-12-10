-- Racing Ignition — plano Piloto (grátis) não abre incidente de corrida (15/10, decisão do Vitor:
-- "no piloto grátis remove a questão da quantidade de incidentes para 0"; seções 26.1 e 29.2).
-- Como as outras cotas, só vale com `modulo_planos` = 1. Cota 0 = "é do plano Piloto Plus em diante".

update parametros set valor = 0 where chave = 'incidente_cota_mes_piloto';

-- Igual à de 20261015020000_incidente.sql, com a mensagem da cota zero.
create or replace function exigir_cota_incidente() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_cota  numeric := cota_plano(new.autor_id, 'incidente_cota_mes');
  v_feitos integer;
  v_mes   timestamptz := date_trunc('month', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
begin
  if v_cota is null then
    return new;
  end if;
  if v_cota <= 0 then
    raise exception 'Abrir incidente é do plano Piloto Plus em diante.';
  end if;
  select count(*) into v_feitos from incidente
  where autor_id = new.autor_id and criada_em >= v_mes and estado not in ('advertencia', 'penalidade', 'dsq');
  if v_feitos >= v_cota then
    raise exception 'Seu plano % abre % % por mês. No dia 1º libera de novo.',
      nome_plano(plano_vigente(new.autor_id)), v_cota::integer,
      case when v_cota = 1 then 'incidente' else 'incidentes' end;
  end if;
  return new;
end
$$;

revoke execute on function exigir_cota_incidente() from public, anon, authenticated;
