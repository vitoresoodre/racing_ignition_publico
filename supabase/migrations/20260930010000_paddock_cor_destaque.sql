-- Racing Ignition — Cor de destaque do paddock (substitui a estampa; seção 18.14)
--
-- O fundo com estampa, 2 cores e intensidade não ficou bom. No lugar, uma cor de
-- destaque: "auto" (tirada do banner) ou uma das 8 cores. Ela forma um brilho no
-- topo da página, que some no fundo escuro, e aparece só nos detalhes (aba
-- escolhida, recado, links, anel do escudo).
--
-- A cor automática de um banner enviado é calculada no aparelho do líder ao
-- recortar a imagem e gravada em banner_cor; nos fundos prontos, cada um tem a sua
-- (definida no site).

alter table paddock
  add column cor_destaque text not null default 'auto'
    check (cor_destaque in ('auto', 'vermelho', 'laranja', 'amarelo', 'verde', 'azul', 'roxo', 'branco', 'grafite')),
  add column banner_cor text check (banner_cor ~ '^#[0-9a-f]{6}$');

-- Quem já tinha escolhido uma estampa ou cor fica com a 1ª cor; os demais, automática.
update paddock set cor_destaque = cores[1]
where cardinality(cores) > 0 and (estampa <> 'liso' or cores <> '{laranja}');

-- Recriadas antes de tirar as colunas antigas (usam a lista nova de campos).
drop function personalizar_paddock(uuid, text, text, text, modo_entrada, text, text, integer, text, text[], integer, jsonb);
drop function definir_banner_paddock(uuid, text);
drop function paddock_do_link(text);

alter table paddock drop column estampa, drop column cores, drop column intensidade;
delete from parametros where chave = 'paddock_cores_max';

-- Salva tudo da tela Personalizar numa vez. Nome, sigla, descrição, entrada e
-- requisitos seguem as regras de editar_paddock (chamada aqui dentro).
create function personalizar_paddock(
  p_paddock          uuid,
  p_nome             text,
  p_sigla            text,
  p_descricao        text,
  p_modo_entrada     modo_entrada,
  p_requisitos       text,
  p_banner_fundo     text,
  p_banner_escurecer integer,
  p_cor_destaque     text,
  p_links            jsonb
) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform editar_paddock(p_paddock, p_nome, p_sigla, p_descricao, p_modo_entrada, p_requisitos);

  if p_banner_fundo is null or p_banner_fundo not in ('asfalto', 'bandeira', 'ignicao', 'noite', 'zebra') then
    raise exception 'Fundo pronto desconhecido.';
  end if;
  if p_banner_escurecer is null or p_banner_escurecer not between 0 and 90 then
    raise exception 'O escurecimento vai de 0 a 90%%.';
  end if;
  if p_cor_destaque is null
     or p_cor_destaque not in ('auto', 'vermelho', 'laranja', 'amarelo', 'verde', 'azul', 'roxo', 'branco', 'grafite') then
    raise exception 'Cor desconhecida.';
  end if;

  update paddock set
    banner_fundo     = p_banner_fundo,
    banner_escurecer = p_banner_escurecer,
    cor_destaque     = p_cor_destaque,
    links            = validar_links_paddock(p_links)
  where id = p_paddock;
end
$$;

-- Banner: arquivo no Storage (espaço "banners"), na pasta do paddock, e a cor
-- tirada dele (para a cor automática). Null = sem imagem (vale o fundo pronto).
create function definir_banner_paddock(p_paddock uuid, p_caminho text, p_cor text default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  p paddock := travar_paddock_ativo(p_paddock);
begin
  perform exigir_lider_paddock(p);
  if p_caminho is not null and p_caminho not like p_paddock::text || '/%' then
    raise exception 'O banner precisa estar na pasta do paddock.';
  end if;
  if p_cor is not null and p_cor !~ '^#[0-9a-f]{6}$' then
    raise exception 'Cor do banner inválida.';
  end if;
  update paddock set banner_caminho = p_caminho, banner_cor = case when p_caminho is null then null else p_cor end
  where id = p_paddock;
end
$$;

-- Cartão do link de convite, com o visual (banner, cor de destaque, links).
create function paddock_do_link(p_token text)
returns table (id uuid, nome text, sigla text, escudo_caminho text, descricao text, lider_psn text,
               membros bigint, ja_membro boolean, modo_entrada modo_entrada,
               banner_caminho text, banner_fundo text, banner_escurecer smallint,
               cor_destaque text, banner_cor text, links jsonb)
language sql stable security definer set search_path = public as $$
  select p.id, p.nome, p.sigla, p.escudo_caminho, p.descricao, lp.psn_id,
         (select count(*) from paddock_membro m where m.paddock_id = p.id),
         exists (select 1 from paddock_membro m where m.paddock_id = p.id and m.piloto_id = auth.uid()),
         p.modo_entrada, p.banner_caminho, p.banner_fundo, p.banner_escurecer,
         p.cor_destaque, p.banner_cor, p.links
  from paddock_link k
  join paddock p on p.id = k.paddock_id
  join piloto lp on lp.id = p.lider_id
  where k.token = p_token and p.estado = 'ativo' and auth.uid() is not null
$$;

-- Permissões das funções (uma a uma)
revoke execute on function personalizar_paddock(uuid, text, text, text, modo_entrada, text, text, integer, text, jsonb) from public, anon;
revoke execute on function definir_banner_paddock(uuid, text, text)   from public, anon;
revoke execute on function paddock_do_link(text)                      from public, anon;

grant execute on function personalizar_paddock(uuid, text, text, text, modo_entrada, text, text, integer, text, jsonb) to authenticated;
grant execute on function definir_banner_paddock(uuid, text, text)    to authenticated;
grant execute on function paddock_do_link(text)                       to authenticated;
