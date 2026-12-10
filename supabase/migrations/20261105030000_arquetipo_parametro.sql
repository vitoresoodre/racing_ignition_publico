-- Arquétipo de piloto no perfil (seção 70.1): fechado até o Vitor liberar (04/11).
-- `modulo_arquetipo` = 0: só o administrador vê (os outros recebem corridas 0 e o bloco some);
-- 1: todos.

insert into parametros (chave, valor, descricao) values
  ('modulo_arquetipo', 0, 'Arquétipo de piloto no perfil (seção 70.1): 0 só o administrador; 1 todos')
on conflict (chave) do nothing;

create or replace function arquetipo(p_piloto uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_aberto integer := (select numero from turno where fechado_em is null order by numero desc limit 1);
  v_fechado integer := (select numero from turno where fechado_em is not null order by numero desc limit 1);
  j jsonb;
begin
  if auth.uid() is null then raise exception 'Entre na sua conta.'; end if;
  if not eh_administrador() and param('modulo_arquetipo') < 1 then return jsonb_build_object('corridas', 0); end if;
  if v_aberto is not null then
    j := arquetipo_no_turno(p_piloto, v_aberto);
    if (j ->> 'corridas')::int >= 5 or v_fechado is null then return j; end if;
  end if;
  if v_fechado is not null then return arquetipo_no_turno(p_piloto, v_fechado); end if;
  return jsonb_build_object('corridas', 0);
end
$$;
