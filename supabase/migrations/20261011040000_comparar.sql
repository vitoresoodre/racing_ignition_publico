-- Racing Ignition — Comparar pilotos (11/10; seção 40.6 da especificação; etapa 4 dos selos)
--
-- Ver os indicadores de qualquer piloto é grátis (perfil_indicadores). A tela lado a
-- lado, "Comparar comigo", é do plano Piloto Elite (e do Líder do Paddock, que tem tudo
-- do Elite). Enquanto as cotas por plano não valem (modulo_planos = 0), fica aberta a
-- todos que enxergam os selos. O administrador sempre pode.
--
-- 1. Parâmetros comparar_<plano> (0 = não tem; 1 = tem), no padrão de cota_plano.
-- 2. pode_comparar e comparar_pilotos.

insert into parametros (chave, valor, descricao) values
  ('comparar_piloto', 0, 'Comparar pilotos lado a lado (seção 40.6): plano Piloto (0 = não tem; 1 = tem). Só vale com modulo_planos = 1'),
  ('comparar_plus',   0, 'Comparar pilotos lado a lado: plano Piloto Plus'),
  ('comparar_elite',  1, 'Comparar pilotos lado a lado: plano Piloto Elite'),
  ('comparar_lider',  1, 'Comparar pilotos lado a lado: plano Líder do Paddock');

-- O usuário pode abrir a tela Comparar: enxerga os selos e o plano dele tem a comparação
-- (sem cotas por plano, ou sendo o administrador, cota_plano devolve null = liberado).
create function pode_comparar() returns boolean
language sql stable security definer set search_path = public as $$
  select ve_selos() and coalesce(cota_plano(usuario_atual(), 'comparar'), 1) >= 1
$$;

revoke execute on function pode_comparar() from public, anon;
grant  execute on function pode_comparar() to authenticated;

-- Os dois lados da comparação: quem pede ("eu") e o outro piloto ("ele"), cada um com o
-- PI, a posição no ranking, os indicadores e os títulos (os de evento entram na conta).
create function comparar_pilotos(p_outro uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_eu uuid := usuario_atual();
begin
  if not pode_comparar() then
    raise exception 'A comparação lado a lado é do plano Piloto Elite.';
  end if;
  if p_outro = v_eu then
    raise exception 'Escolha outro piloto para comparar.';
  end if;
  if not exists (select 1 from piloto where id = p_outro and removido_em is null) then
    raise exception 'Piloto não encontrado.';
  end if;

  return (
    select jsonb_object_agg(x.lado, jsonb_build_object(
      'id', p.id, 'psn_id', p.psn_id, 'avatar_caminho', p.avatar_caminho, 'divisao', p.divisao, 'pi', p.pi,
      'posicao', (select r.posicao from ranking r where r.id = p.id),
      'eventos', (select count(*) from evento_selo s where s.piloto_id = p.id),
      'indicadores', perfil_indicadores(p.id)))
    from (values ('eu', v_eu), ('ele', p_outro)) as x (lado, id)
    join piloto p on p.id = x.id
  );
end
$$;

revoke execute on function comparar_pilotos(uuid) from public, anon;
grant  execute on function comparar_pilotos(uuid) to authenticated;
