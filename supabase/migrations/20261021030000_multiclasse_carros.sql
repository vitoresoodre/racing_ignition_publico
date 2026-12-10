-- Racing Ignition — carros válidos de cada classe no multiclasse (21/10, pedido do Vitor; seção 55.4)
--
-- No lobby multiclasse, o host escolhe os carros da Gr.3 e os da Gr.1 (sem os VGT) na mesma lista
-- de chips do Criar lobby. Fica em configuracoes.carros_por_classe = {"Gr.3": [...], "Gr.1": [...]};
-- a classe sem lista vale com todos. Conferido por gatilho (lobby e lobby salvo): só no multiclasse
-- (fora dele, a chave sai), só as classes Gr.3 e Gr.1, de 1 a 100 nomes de até 80 caracteres em
-- cada, sem espaços sobrando nem repetição.

create function validar_carros_por_classe() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_classe text;
  v_lista  jsonb;
  v_limpa  jsonb := '{}';
begin
  if not new.configuracoes ? 'carros_por_classe' then
    return new;
  end if;
  if not coalesce((new.configuracoes ->> 'multiclasse')::boolean, false) then
    new.configuracoes := new.configuracoes - 'carros_por_classe';
    return new;
  end if;
  if jsonb_typeof(new.configuracoes -> 'carros_por_classe') <> 'object' then
    raise exception 'Carros de cada classe inválidos.';
  end if;
  for v_classe, v_lista in select * from jsonb_each(new.configuracoes -> 'carros_por_classe') loop
    if v_classe not in ('Gr.3', 'Gr.1') then
      raise exception 'Classe desconhecida: %.', v_classe;
    end if;
    if jsonb_typeof(v_lista) <> 'array'
       or exists (select 1 from jsonb_array_elements(v_lista) x
                  where jsonb_typeof(x) <> 'string' or char_length(btrim(x #>> '{}')) not between 1 and 80) then
      raise exception 'Lista de carros da % inválida.', v_classe;
    end if;
    if jsonb_array_length(v_lista) = 0 then
      raise exception 'Escolha pelo menos um carro da %.', v_classe;
    end if;
    if jsonb_array_length(v_lista) > 100 then
      raise exception 'No máximo 100 carros da %.', v_classe;
    end if;
    v_limpa := v_limpa || jsonb_build_object(v_classe, (
      select jsonb_agg(c order by n)
      from (
        select btrim(regexp_replace(x, '\s+', ' ', 'g')) as c, min(n) as n
        from jsonb_array_elements_text(v_lista) with ordinality as t(x, n)
        group by 1
      ) s));
  end loop;
  new.configuracoes := case when v_limpa = '{}' then new.configuracoes - 'carros_por_classe'
                            else jsonb_set(new.configuracoes, '{carros_por_classe}', v_limpa) end;
  return new;
end $$;

revoke execute on function validar_carros_por_classe() from public, anon, authenticated;

create trigger lobby_carros_por_classe before insert or update of configuracoes on lobby
  for each row execute function validar_carros_por_classe();
create trigger lobby_salvo_carros_por_classe before insert or update of configuracoes on lobby_salvo
  for each row execute function validar_carros_por_classe();
