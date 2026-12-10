// Exclusão de conta (especificação, seção 28), usada pelo administrador (admin-usuarios) e pela
// exclusão pedida pelo próprio piloto depois do prazo (excluir-contas, seção 28.1).
// Sem histórico, o banco devolve 'apagar' e a conta sai inteira. Com histórico, ele já anonimizou o
// piloto (resultados ficam como "Removido-…"), e aqui o login fica com e-mail trocado e bloqueado:
// apagá-lo levaria o piloto junto (cascade).

import type { SupabaseClient } from 'npm:@supabase/supabase-js@2';

/** Devolve null se deu certo, ou a mensagem de erro. */
export async function excluirConta(servico: SupabaseClient, id: string): Promise<string | null> {
  const { data: modo, error: erroModo } = await servico.rpc('excluir_conta_piloto', { p_piloto: id });
  if (erroModo) return erroModo.message;

  // Foto e banner saem do Storage nos dois casos.
  for (const espaco of ['avatares', 'banners-pilotos']) {
    const { data: arquivos } = await servico.storage.from(espaco).list(id, { limit: 1000 });
    if (arquivos?.length) await servico.storage.from(espaco).remove(arquivos.map((a: { name: string }) => `${id}/${a.name}`));
  }

  if (modo === 'apagar') {
    const { error } = await servico.auth.admin.deleteUser(id);
    return error ? `Não foi possível excluir a conta: ${error.message}` : null;
  }

  const { error } = await servico.auth.admin.updateUserById(id, {
    email: `removido-${id}@removido.invalid`,
    email_confirm: true,
    password: crypto.randomUUID() + crypto.randomUUID(),
    user_metadata: {},
    ban_duration: '876000h',
  });
  return error ? `Dados apagados, mas o login não foi bloqueado (${error.message}). Tente excluir de novo.` : null;
}
