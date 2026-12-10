import { rpc } from './supabase';
import { conflitoNoGrid, type Compromisso } from './agendaRegras';

export * from './agendaRegras';

/** Agenda (seção 59): leitura do banco. As regras ficam em agendaRegras.ts. */

export function carregarCompromissos(): Promise<Compromisso[]> {
  return rpc<Compromisso[]>('meus_compromissos');
}

/** Fim estimado de cada lobby, por id. */
export async function carregarFins(ids: string[]): Promise<Record<string, string>> {
  if (!ids.length) return {};
  const linhas = await rpc<{ lobby_id: string; fim_estimado: string }[]>('lobbies_fim_estimado', { p_ids: ids });
  return Object.fromEntries(linhas.map((l) => [l.lobby_id, l.fim_estimado]));
}

/** Conflito do lobby com a minha agenda (null se não cruza ou se a trava não vale para mim). */
export async function conflitoDoLobby(lobbyId: string, inicio: string): Promise<Compromisso | null> {
  const [compromissos, fins] = await Promise.all([carregarCompromissos(), carregarFins([lobbyId])]);
  const fim = fins[lobbyId];
  return fim ? conflitoNoGrid(lobbyId, { inicio, fim }, compromissos) : null;
}
