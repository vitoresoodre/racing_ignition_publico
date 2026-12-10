-- Pesquisa "controle ou volante" (seção 58, 20/10, pedido do Vitor).
-- A resposta fica no perfil do piloto (`piloto.equipamento`); a pergunta abre por cima do app para quem
-- ainda não respondeu. Liberada pelo parâmetro `modulo_pesquisa_equipamento` (0 só o administrador,
-- para conferir; 1 todos). O piloto muda a resposta em Editar perfil.

insert into parametros (chave, valor, descricao) values
  ('modulo_pesquisa_equipamento', 0, 'Pesquisa controle ou volante (seção 58): 0 só administrador, 1 todos')
on conflict (chave) do nothing;

alter table piloto
  add column equipamento    text check (equipamento in ('controle', 'volante')),
  add column equipamento_em timestamptz;

-- Grava a resposta do próprio piloto (o administrador pode gravar por outro, em Editar perfil).
create function definir_equipamento(p_valor text, p_piloto uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_alvo uuid := coalesce(p_piloto, auth.uid());
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta.';
  end if;
  if v_alvo <> auth.uid() and not eh_administrador() then
    raise exception 'Só o próprio piloto responde.';
  end if;
  if p_valor not in ('controle', 'volante') then
    raise exception 'Resposta inválida: controle ou volante.';
  end if;
  update piloto set equipamento = p_valor, equipamento_em = now() where id = v_alvo;
end $$;

revoke execute on function definir_equipamento(text, uuid) from public, anon;
grant  execute on function definir_equipamento(text, uuid) to authenticated;
