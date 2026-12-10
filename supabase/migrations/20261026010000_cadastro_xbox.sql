-- Cadastro pelo Xbox (seção 62.8, 26/10; junto da v2.13.0, decidido com o Vitor).
--
-- O cadastro escolhe a plataforma: PlayStation (ID da PSN, como sempre) ou Xbox (Gamertag).
-- A Gamertag fica na mesma coluna do nome no app (piloto.psn_id, que continua único sem
-- diferenciar maiúsculas), com piloto.plataforma = 'xbox'. Quem é do Xbox não tem nome no GT7,
-- informa o EA ID já no cadastro e só corre lobby de F1. Liberado junto com a F1 (modulo_f1).
--
-- Gamertag (regras da Microsoft): nome de até 12 caracteres (15 nas clássicas) com letras,
-- números e espaço, e um sufixo numérico depois de "#" quando o nome já existe ("Major Nelson#881").
-- Aceitamos de 1 a 15 caracteres no nome e até 14 números no sufixo; vírgula fica de fora
-- (atrapalha a leitura do resultado), como no nome no GT7.
--
-- Funções recriadas copiadas do banco (pg_get_functiondef em 26/10): criar_piloto,
-- personalizar_perfil e exigir_nome_gt7 (já com a regra da F1 da migration anterior).

alter table piloto
  add column plataforma text not null default 'psn' check (plataforma in ('psn', 'xbox'));

alter table piloto drop constraint piloto_psn_id_check;
alter table piloto add constraint piloto_psn_id_check check (
  (plataforma = 'psn' and psn_id ~ '^[A-Za-z][A-Za-z0-9_-]{2,15}$')
  or (plataforma = 'xbox' and psn_id ~ '^[[:alnum:]]([[:alnum:] ]{0,13}[[:alnum:]])?(#[0-9]{1,14})?$'
      and psn_id !~ '  '));

-- O cadastro pelo Xbox aparece na tela de entrar (ainda sem login) quando a F1 está liberada.
create function cadastro_xbox_liberado() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(param('modulo_f1'), 0) >= 1
$$;

revoke execute on function cadastro_xbox_liberado() from public;
grant  execute on function cadastro_xbox_liberado() to anon, authenticated;

-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.criar_piloto()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_ate  timestamptz;
  v_xbox boolean := coalesce(new.raw_user_meta_data ->> 'plataforma', 'psn') = 'xbox';
  v_ea   text    := normalizar_nome_gt7(new.raw_user_meta_data ->> 'ea_id');
begin
  if v_xbox then
    -- Xbox (seção 62.8): Gamertag no lugar do ID da PSN, sem nome no GT7, com o EA ID.
    if coalesce(param('modulo_f1'), 0) < 1 then
      raise exception 'O cadastro pelo Xbox ainda não está liberado.';
    end if;
    if v_ea is null or char_length(v_ea) not between 2 and 30 or v_ea ~ '[;,[:cntrl:]]' then
      raise exception 'Informe o seu EA ID (de 2 a 30 caracteres, sem vírgula).';
    end if;
    insert into piloto (id, psn_id, nome_gt7, pi, plataforma, ea_id)
    values (new.id, normalizar_nome_gt7(new.raw_user_meta_data ->> 'psn_id'), null, param('pi_entrada'), 'xbox', v_ea);
  else
    insert into piloto (id, psn_id, nome_gt7, pi)
    values (new.id, trim(new.raw_user_meta_data ->> 'psn_id'),
            normalizar_nome_gt7(new.raw_user_meta_data ->> 'nome_gt7'), param('pi_entrada'));
  end if;

  if coalesce((new.raw_user_meta_data ->> 'aceite_termos')::boolean, false) then
    insert into aceite_termos (piloto_id, termos_versao, privacidade_versao, origem)
    values (new.id, param('termos_versao'), param('privacidade_versao'), 'cadastro');
  elsif not coalesce((new.raw_user_meta_data ->> 'criado_pelo_admin')::boolean, false) then
    raise exception 'Para criar a conta, aceite os Termos de uso e a Política de privacidade.';
  end if;

  -- Teste grátis do Plus (seção 29.7): só quem se cadastra pelo site.
  if coalesce(param('modulo_teste_plus'), 0) >= 1
     and not coalesce((new.raw_user_meta_data ->> 'criado_pelo_admin')::boolean, false) then
    v_ate := now() + param('teste_plus_dias') * interval '1 day';
    update piloto set plano = 'plus', plano_ate = v_ate, teste_plus_ate = v_ate where id = new.id;
  end if;
  return new;
end
$function$;

-- ---------------------------------------------------------------------------
-- Editar perfil: quem é do Xbox não tem nome no GT7 (pode deixar vazio).
CREATE OR REPLACE FUNCTION public.personalizar_perfil(p_piloto uuid, p_nome_gt7 text, p_frase text, p_banner_fundo text, p_banner_escurecer integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_alvo  uuid := alvo_do_perfil(p_piloto);
  v_nome  text := normalizar_nome_gt7(p_nome_gt7);
  v_frase text := nullif(btrim(regexp_replace(coalesce(p_frase, ''), '\s+', ' ', 'g')), '');
  v_xbox  boolean := exists (select 1 from piloto where id = v_alvo and plataforma = 'xbox');
begin
  if v_nome is null and not v_xbox then
    raise exception 'Informe o seu nome no GT7.';
  end if;
  if char_length(v_nome) > 30 then
    raise exception 'O nome no GT7 pode ter no máximo 30 caracteres.';
  end if;
  if v_nome ~ '[;,]' then
    raise exception 'O nome no GT7 não pode ter ponto e vírgula nem vírgula.';
  end if;
  if char_length(v_frase) > 80 then
    raise exception 'A frase pode ter no máximo 80 caracteres.';
  end if;
  if p_banner_fundo is null or p_banner_fundo not in ('asfalto', 'bandeira', 'ignicao', 'noite', 'zebra') then
    raise exception 'Fundo do banner inválido.';
  end if;
  if p_banner_escurecer is null or p_banner_escurecer not between 0 and 90 then
    raise exception 'O escurecimento vai de 0 a 90%%.';
  end if;
  update piloto set
    nome_gt7         = v_nome,
    frase            = v_frase,
    banner_fundo     = p_banner_fundo,
    banner_escurecer = p_banner_escurecer
  where id = v_alvo;
end
$function$;

-- ---------------------------------------------------------------------------
-- Entrar no grid ou na fila: conta do Xbox só em lobby de F1.
CREATE OR REPLACE FUNCTION public.exigir_nome_gt7()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_f1 boolean;
begin
  if new.situacao in ('grid', 'fila')
     and (tg_op = 'INSERT' or old.situacao not in ('grid', 'fila')) then
    v_f1 := exists (select 1 from lobby where id = new.lobby_id and jogo = 'f1');
    if v_f1 and exists (select 1 from piloto where id = new.piloto_id and ea_id is null) then
      raise exception 'Informe o seu EA ID no perfil antes de entrar em um lobby de F1.';
    end if;
    if not v_f1 and exists (select 1 from piloto where id = new.piloto_id and plataforma = 'xbox') then
      raise exception 'Conta do Xbox corre só lobby de F1.';
    end if;
    if not v_f1 and exists (select 1 from piloto where id = new.piloto_id and nome_gt7 is null) then
      raise exception 'Informe o seu nome no GT7 no perfil antes de entrar em um lobby.';
    end if;
  end if;
  return new;
end
$function$;
