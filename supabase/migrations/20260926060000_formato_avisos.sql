-- Racing Ignition — números nos avisos no mesmo formato do site:
-- PI arredondado (1521) e variação com uma casa e sinal (+21,3 · −35 · 0).

create or replace function formatar_pi(p_valor numeric, p_sinal boolean default false) returns text
language sql immutable set search_path = public as $$
  select case
    when not p_sinal then round(p_valor)::text
    when round(p_valor, 1) = 0 then '0'
    else (case when p_valor > 0 then '+' else '−' end)
         || replace(regexp_replace(to_char(abs(round(p_valor, 1)), 'FM99990.0'), '\.0$', ''), '.', ',')
  end
$$;
