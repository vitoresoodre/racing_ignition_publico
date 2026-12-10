-- Racing Ignition — rede de segurança da fila do PI
--
-- O site chama a Edge Function processar-pi logo depois de publicar ou corrigir
-- um resultado. Se essa chamada falhar, a corrida ficaria parada na fila até a
-- próxima publicação. Agora um vigia roda a cada minuto e, havendo corrida na
-- fila há mais de 1 minuto, aciona a função pelo pg_net.
--
-- Os dados da chamada ficam no Vault (fora do git), com estes nomes:
--   url_projeto      https://<ref>.supabase.co
--   chave_anon       chave anon (passa pelo gateway das Edge Functions)
--   segredo_interno  o mesmo valor do secret SEGREDO_INTERNO das Edge Functions
-- Sem eles, o vigia não faz nada.

create extension if not exists pg_net with schema extensions;

create function chamar_funcao_edge(p_nome text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_url     text;
  v_anon    text;
  v_segredo text;
begin
  select decrypted_secret into v_url     from vault.decrypted_secrets where name = 'url_projeto';
  select decrypted_secret into v_anon    from vault.decrypted_secrets where name = 'chave_anon';
  select decrypted_secret into v_segredo from vault.decrypted_secrets where name = 'segredo_interno';
  if v_url is null or v_anon is null or v_segredo is null then
    raise notice 'Vault sem url_projeto, chave_anon ou segredo_interno: % não foi acionada.', p_nome;
    return;
  end if;

  perform net.http_post(
    url     := v_url || '/functions/v1/' || p_nome,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || v_anon,
      'x-segredo-interno', v_segredo),
    body    := '{}'::jsonb,
    timeout_milliseconds := 30000);
end
$$;

create function vigiar_filas() returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from corrida
             where pi_processado_em is null
               and publicado_em < now() - interval '1 minute') then
    perform chamar_funcao_edge('processar-pi');
  end if;
end
$$;

revoke execute on function chamar_funcao_edge(text) from public, anon, authenticated;
revoke execute on function vigiar_filas()           from public, anon, authenticated;

select cron.schedule('racing-ignition-vigiar-filas', '* * * * *', 'select public.vigiar_filas()');
