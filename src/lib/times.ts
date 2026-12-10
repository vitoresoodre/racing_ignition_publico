import type { StatusResultado } from '@shared/pi.ts';

/**
 * Corrida em time (seção 35 da especificação): pontos de cada piloto e de cada time,
 * a partir da ordem de chegada. Puro, sem banco; não vale PI.
 */

export interface ChegadaPiloto {
  pilotoId: string | null;
  posicao: number | null;
  status: StatusResultado;
}

export interface MembroTime {
  pilotoId: string;
  time: number;
}

export interface PontuacaoTime {
  time: number;
  pilotos: { pilotoId: string; pontos: number; posicao: number | null }[];
  pontos: number;
  /** Melhor posição individual entre os que terminaram (desempate); null se ninguém terminou. */
  melhorPosicao: number | null;
}

/**
 * Pontos de um piloto pela posição, na escala do PI (seção 32): 25 × (N − posição) ÷ (N − 1)
 * entre os N que terminaram; com N = 1, 25. A posição conta só entre os FIN.
 */
export function pontosDaPosicao(posicao: number, terminaram: number): number {
  if (terminaram <= 1) return 25;
  return (25 * (terminaram - posicao)) / (terminaram - 1);
}

/**
 * Pontos de cada time, do melhor para o pior. Dupla: soma; trio: média × 2.
 * DNF, DSQ, DNS e quem não aparece no resultado valem 0. Desempate: o melhor piloto
 * (melhor posição); persistindo, o número do time.
 */
export function pontuarTimes(resultado: ChegadaPiloto[], membros: MembroTime[]): PontuacaoTime[] {
  const fin = resultado.filter((r) => r.status === 'FIN' && r.posicao != null)
    .sort((a, b) => a.posicao! - b.posicao!);
  // Posição entre os que terminaram (a publicada já é assim, mas não depende disso).
  const posicaoFin = new Map<string, number>();
  fin.forEach((r, i) => { if (r.pilotoId) posicaoFin.set(r.pilotoId, i + 1); });
  const n = fin.length;

  const porTime = new Map<number, string[]>();
  for (const m of membros) porTime.set(m.time, [...(porTime.get(m.time) ?? []), m.pilotoId]);

  const times: PontuacaoTime[] = [...porTime.entries()].map(([time, ids]) => {
    const pilotos = ids.map((pilotoId) => {
      const posicao = posicaoFin.get(pilotoId) ?? null;
      return { pilotoId, posicao, pontos: posicao ? pontosDaPosicao(posicao, n) : 0 };
    }).sort((a, b) => (a.posicao ?? Infinity) - (b.posicao ?? Infinity));
    const soma = pilotos.reduce((s, p) => s + p.pontos, 0);
    const posicoes = pilotos.map((p) => p.posicao).filter((p): p is number => p != null);
    return {
      time,
      pilotos,
      pontos: pilotos.length > 2 ? (soma / pilotos.length) * 2 : soma,
      melhorPosicao: posicoes.length ? Math.min(...posicoes) : null,
    };
  });

  return times.sort((a, b) => b.pontos - a.pontos
    || (a.melhorPosicao ?? Infinity) - (b.melhorPosicao ?? Infinity)
    || a.time - b.time);
}

/** Pontos com 2 casas, como na seção 35.5 (29,17). */
export function formatarPontosTime(pontos: number): string {
  return pontos.toLocaleString('pt-BR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
}
