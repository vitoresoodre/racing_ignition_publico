-- Racing Ignition — piloto apoiador (22/10; seção 60, parte 3 de 5; itens 4, 5 e 6 da 60.6)
--
-- 1. Membros sem limite: o paddock aceita quantos membros quiser. O limite passa a ser de
--    apoiadores, pelo plano em vigor do líder: 32 no Líder do Paddock, 64 no Líder do Paddock Plus
--    (`paddock_apoiadores_max`, `paddock_apoiadores_max_lider_plus`; saem `paddock_membros_max` e
--    `paddock_membros_max_lider_plus`). Os moderadores continuam 3; o campeonato tem o próprio teto.
-- 2. Piloto apoiador: o líder (ou o moderador com a permissão nova "apoiador") marca e tira à mão,
--    sem data de validade (`definir_apoiador`). Só membro comum vira apoiador: o líder e os
--    moderadores já participam de tudo. O piloto é avisado quando vira e quando deixa de ser.
--    Voltar do Líder Plus ao Líder com mais de 32 apoiadores não tira ninguém, só trava marcar novos.
-- 3. Quem sai ou é removido do paddock perde a marca (a linha de membro some) e sai dos lobbies do
--    paddock que não começaram, como antes. Sair dos lobbies exclusivos ao deixar de ser apoiador
--    entra na parte 4, junto com o lobby exclusivo.

-- ---------------------------------------------------------------------------
-- 1. Membros sem limite; limite de apoiadores
-- ---------------------------------------------------------------------------

insert into parametros (chave, valor, descricao) values
  ('paddock_apoiadores_max',            32, 'Pilotos apoiadores por paddock (líder no plano Líder do Paddock)'),
  ('paddock_apoiadores_max_lider_plus', 64, 'Pilotos apoiadores por paddock (líder no plano Líder do Paddock Plus)');

delete from parametros where chave in ('paddock_membros_max', 'paddock_membros_max_lider_plus');

drop function paddock_membros_teto(uuid);

-- Teto de apoiadores do paddock: pelo plano em vigor do líder.
create function paddock_apoiadores_teto(p_paddock uuid) returns integer
language sql stable security definer set search_path = public as $$
  select case when plano_vigente(p.lider_id) = 'lider_plus'
              then coalesce(param('paddock_apoiadores_max_lider_plus'), param('paddock_apoiadores_max'))
              else param('paddock_apoiadores_max') end::integer
  from paddock p where p.id = p_paddock;
$$;

-- Desde 22/10 o paddock não tem limite de membros; fica para quem já a chama (convite, pedido, link).
create or replace function exigir_vaga_paddock(p_paddock uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  null;
end
$$;

-- ---------------------------------------------------------------------------
-- 2. Permissão nova do moderador: "apoiador"
-- ---------------------------------------------------------------------------

create or replace function permissoes_paddock_todas() returns text[]
language sql immutable set search_path = public as $$
  select array['criar_lobby', 'gerenciar_lobby', 'sala', 'convidar', 'pedidos', 'remover', 'recado', 'apoiador']
$$;

alter table paddock_membro drop constraint paddock_membro_permissoes_validas;
alter table paddock_membro add constraint paddock_membro_permissoes_validas
  check (permissoes <@ array['criar_lobby', 'gerenciar_lobby', 'sala', 'convidar', 'pedidos', 'remover', 'recado', 'apoiador']);

-- ---------------------------------------------------------------------------
-- 3. A marca de apoiador
-- ---------------------------------------------------------------------------

alter table paddock_membro
  add column apoiador_em  timestamptz,                                      -- null = não é apoiador
  add column apoiador_por uuid references piloto (id) on delete set null,   -- quem marcou
  add constraint paddock_membro_lider_nao_apoia check (apoiador_em is null or papel <> 'lider');

create function definir_apoiador(p_paddock uuid, p_piloto uuid, p_apoiador boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  p       paddock := travar_paddock_ativo(p_paddock);
  m       paddock_membro;
  v_teto  integer;
begin
  perform exigir_modulo_paddock();
  if not pode_no_paddock(p_paddock, 'apoiador') then
    raise exception 'Só o líder e os moderadores com permissão marcam apoiadores.';
  end if;
  select * into m from paddock_membro where paddock_id = p_paddock and piloto_id = p_piloto for update;
  if not found then
    raise exception 'Este piloto não é membro do paddock.';
  end if;

  if p_apoiador then
    if m.apoiador_em is not null then
      return;
    end if;
    if m.papel <> 'membro' then
      raise exception 'Só membros comuns viram apoiadores: o líder e os moderadores já participam de tudo.';
    end if;
    v_teto := paddock_apoiadores_teto(p_paddock);
    if not eh_administrador() and v_teto is not null
       and (select count(*) from paddock_membro
            where paddock_id = p_paddock and papel = 'membro' and apoiador_em is not null) >= v_teto then
      raise exception 'O paddock já tem % apoiadores, o limite do plano do líder.', v_teto;
    end if;
    update paddock_membro set apoiador_em = now(), apoiador_por = usuario_atual()
    where paddock_id = p_paddock and piloto_id = p_piloto;
    perform notificar_paddock(p_piloto, 'paddock_apoiador', p_paddock,
      format('Você agora é piloto apoiador do paddock %s.', p.nome));
  else
    if m.apoiador_em is null then
      return;
    end if;
    update paddock_membro set apoiador_em = null, apoiador_por = null
    where paddock_id = p_paddock and piloto_id = p_piloto;
    perform notificar_paddock(p_piloto, 'paddock_apoiador', p_paddock,
      format('Você deixou de ser piloto apoiador do paddock %s.', p.nome));
  end if;
end
$$;

-- Para a tela: quantos apoiadores o paddock tem e o teto (só para quem é do paddock).
create function apoiadores_do_paddock(p_paddock uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when eh_administrador() or exists (select 1 from paddock_membro
                                                 where paddock_id = p_paddock and piloto_id = auth.uid())
    then jsonb_build_object(
      'apoiadores', (select count(*) from paddock_membro
                     where paddock_id = p_paddock and papel = 'membro' and apoiador_em is not null),
      'teto', paddock_apoiadores_teto(p_paddock))
  end
$$;

-- ---------------------------------------------------------------------------
-- Permissões, uma a uma
-- ---------------------------------------------------------------------------

revoke execute on function paddock_apoiadores_teto(uuid)              from public, anon, authenticated;
revoke execute on function definir_apoiador(uuid, uuid, boolean)      from public, anon;
grant  execute on function definir_apoiador(uuid, uuid, boolean)      to authenticated;
revoke execute on function apoiadores_do_paddock(uuid)                from public, anon;
grant  execute on function apoiadores_do_paddock(uuid)                to authenticated;
-- exigir_vaga_paddock e permissoes_paddock_todas já existiam: `create or replace` mantém as permissões.
