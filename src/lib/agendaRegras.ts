import { formatarHora } from './formato';
import type { TipoCorrida } from './tipos';

/**
 * Agenda e trava de horário (seção 59 da especificação): cada lobby ocupa do início até
 * o fim estimado (qualificação + corrida + margem, calculado no banco por
 * `lobby_fim_estimado`). O piloto não entra no grid de um lobby que cruza com outro em
 * que já está no grid; a fila pode. O banco confere de novo (gatilho em `inscricao`).
 * Parte pura (testada em tests/agenda.test.ts); a leitura do banco fica em agenda.ts.
 */

export interface Compromisso {
  lobby_id: string;
  nome: string;
  pista: string;
  tipo: TipoCorrida;
  horario_largada: string;
  fim_estimado: string;
  situacao: 'grid' | 'fila';
}

export interface Janela { inicio: string; fim: string }

/** As duas janelas se cruzam? (encostar não conta: uma acaba 21:58, a outra começa 21:58) */
export function cruza(a: Janela, b: Janela): boolean {
  return Date.parse(a.inicio) < Date.parse(b.fim) && Date.parse(b.inicio) < Date.parse(a.fim);
}

/** Primeiro lobby em que estou no grid e que cruza com este (o próprio lobby fica de fora). */
export function conflitoNoGrid(lobbyId: string, janela: Janela, compromissos: Compromisso[]): Compromisso | null {
  return compromissos
    .filter((c) => c.situacao === 'grid' && c.lobby_id !== lobbyId)
    .sort((a, b) => a.horario_largada.localeCompare(b.horario_largada))
    .find((c) => cruza(janela, { inicio: c.horario_largada, fim: c.fim_estimado })) ?? null;
}

/** "Spa, das 21:00 às ~21:58" */
export function textoCompromisso(c: Pick<Compromisso, 'nome' | 'horario_largada' | 'fim_estimado'>): string {
  return `"${c.nome}", das ${formatarHora(c.horario_largada)} às ~${formatarHora(c.fim_estimado)}`;
}
