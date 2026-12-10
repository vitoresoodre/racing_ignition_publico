import { PNEUS } from './formato';

/** Cor do composto (seção 52.1a): macio vermelho, médio amarelo, duro branco, terra marrom, neve gelo. */
export const COR_PNEU: Record<string, string> = {
  Macio: '#e0452b',
  Médio: '#f2c230',
  Duro: '#ece6dc',
  Terra: '#b07a46',
  Neve: '#9fdcff',
  Intermediário: '#6fbf73',
  Chuva: '#5fb4f0',
};

export type EstadoPneu = 'permitido' | 'obrigatorio' | 'fora';

export interface LinhaPneus {
  /** Nome do grupo; null na competitiva só com pneus de Corrida. */
  grupo: string | null;
  pneus: { chave: string; tipo: string; estado: EstadoPneu }[];
}

/**
 * Uma linha por grupo que tem pelo menos um pneu marcado, com todos os tipos do grupo
 * (o que não vale fica "fora"). Na competitiva só com pneus de Corrida, sem o nome do grupo.
 */
export function linhasDePneus(permitidos: string[], obrigatorios: string[], competitiva: boolean): LinhaPneus[] {
  const todos = new Set([...permitidos, ...obrigatorios]);
  const semGrupo = competitiva && todos.size > 0 && [...todos].every((p) => p.startsWith('Corrida|'));
  return PNEUS
    .filter(({ grupo, tipos }) => tipos.some((t) => todos.has(`${grupo}|${t}`)))
    .map(({ grupo, tipos }) => ({
      grupo: semGrupo ? null : grupo,
      pneus: tipos.map((tipo) => {
        const chave = `${grupo}|${tipo}`;
        const estado: EstadoPneu = obrigatorios.includes(chave) ? 'obrigatorio' : todos.has(chave) ? 'permitido' : 'fora';
        return { chave, tipo, estado };
      }),
    }));
}

/** "4x" → 4; "Desligado" → 0; texto que não é multiplicador → null. */
export function nivelMultiplicador(valor: string | undefined | null): number | null {
  if (!valor) return null;
  if (/^deslig/i.test(valor.trim())) return 0;
  const m = valor.trim().match(/^(\d+(?:[.,]\d+)?)\s*[x×]$/i);
  return m ? Number(m[1].replace(',', '.')) : null;
}

/** Posição (0 a 1) de cada parada obrigatória na linha da corrida, espalhadas por igual. */
export function posicoesDasParadas(paradas: number | null | undefined): number[] {
  const n = Math.max(0, Math.min(paradas ?? 0, 6));
  return Array.from({ length: n }, (_, i) => (i + 1) / (n + 1));
}

/** Clima curto para o ícone: "Fixo (seco)" → "Seco". */
export function climaCurto(clima: string): string {
  return /^fixo/i.test(clima) ? 'Seco' : clima;
}
