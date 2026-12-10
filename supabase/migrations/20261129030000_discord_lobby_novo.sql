-- Aviso de lobby novo no canal do Discord (seção 6.3a; pedido do Vitor em 29/11).
--
-- Todo lobby público criado manda um cartão (embed) para o canal de lobbies do Discord, por um
-- webhook, com o link para a página do lobby no site. Mesmos filtros do aviso do sininho (seção 6.3):
-- fora o lobby do paddock, o secundário, a Corrida 2 do estruturado e a etapa de campeonato.
--
-- A URL do webhook fica no Vault (fora do git), com o nome `discord_webhook_lobbies`. Sem ela, nada é
-- enviado. O envio é pelo pg_net, que só manda depois do commit: se a criação falhar, nada sai.
-- O gatilho é adiado para o fim da transação, como o `lobby_aviso_novo`.
-- Parâmetro `modulo_discord_lobby_novo`: nasce 0 (desligado); 1 liga.

insert into parametros (chave, valor, descricao) values
  ('modulo_discord_lobby_novo', 0, 'Aviso de lobby público novo no canal do Discord (seção 6.3a): 1 liga, 0 desliga')
on conflict (chave) do nothing;

create function public.discord_lobby_novo() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  l        lobby%rowtype;
  v_url    text;
  v_host   text;
  v_jogo   text;
  v_tipo   text;
  v_link   text;
  v_campos jsonb;
begin
  if coalesce(param('modulo_discord_lobby_novo'), 0) <> 1 then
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

  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'discord_webhook_lobbies';
  if nullif(trim(v_url), '') is null then
    return null;
  end if;

  select psn_id into v_host from piloto where id = l.host_id;
  v_jogo := case l.jogo when 'f1' then 'F1 25' when 'acc' then 'ACC' else 'GT7' end;
  v_tipo := case when l.tipo = 'competitiva' then 'Competitiva' else 'Amistosa' end;
  v_link := 'https://racingignition.com.br/lobby/' || l.id;

  v_campos := jsonb_build_array(
    jsonb_build_object('name', 'Tipo', 'value', v_tipo || ' · ' || v_jogo, 'inline', true),
    jsonb_build_object('name', 'Largada',
                       'value', format('<t:%s:F> (<t:%s:R>)',
                                       extract(epoch from l.horario_largada)::bigint,
                                       extract(epoch from l.horario_largada)::bigint),
                       'inline', true),
    jsonb_build_object('name', 'Pista', 'value', coalesce(nullif(trim(l.pista), ''), '—'), 'inline', true),
    jsonb_build_object('name', 'Categoria', 'value', coalesce(nullif(trim(l.categoria), ''), 'Livre'), 'inline', true),
    jsonb_build_object('name', 'Vagas', 'value', l.vagas::text, 'inline', true),
    jsonb_build_object('name', 'Host', 'value', coalesce(v_host, '—'), 'inline', true)
  );

  perform net.http_post(
    url     := v_url,
    headers := jsonb_build_object('Content-Type', 'application/json'),
    body    := jsonb_build_object(
      'username', 'Racing Ignition',
      'allowed_mentions', jsonb_build_object('parse', jsonb_build_array()),
      'embeds', jsonb_build_array(jsonb_build_object(
        'title', left('🏁 ' || l.nome, 256),
        'url', v_link,
        'description', '[Entrar no lobby](' || v_link || ')',
        'color', 14250778,  -- #D9731A
        'fields', v_campos,
        'footer', jsonb_build_object('text', 'racingignition.com.br')
      ))
    ),
    timeout_milliseconds := 10000);
  return null;
end $$;

revoke execute on function public.discord_lobby_novo() from public, anon, authenticated;

create constraint trigger lobby_discord_novo
  after insert on lobby
  deferrable initially deferred
  for each row execute function public.discord_lobby_novo();
