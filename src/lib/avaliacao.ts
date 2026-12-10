import type { Divisao, Piloto } from './tipos';

/**
 * Fase de avaliação do novato (seção 68.4, cálculo 5.0): nas primeiras competitivas o piloto fica
 * fora do ranking, sem divisão e com o PI escondido; no fim, vê a tela "Resultado da sua avaliação".
 * O banco decide quem está em avaliação (`piloto.em_avaliacao`); aqui ficam as regras de tela.
 */

/** Chave em `piloto.novidades_vistas` de quem já viu a tela do resultado (seção 6.2). */
export const CHAVE_TELA_AVALIACAO = 'avaliacao_resultado';

type ComAvaliacao = Pick<Piloto, 'em_avaliacao'> | null | undefined;

export function emAvaliacao(p: ComAvaliacao): boolean {
  return !!p?.em_avaliacao;
}

/** "Em avaliação · 2 de 5". */
export function textoAvaliacao(corridas: number, meta: number): string {
  return `Em avaliação · ${Math.min(Math.max(corridas, 0), meta)} de ${meta}`;
}

/** A tela do resultado aparece uma vez, depois da avaliação e já com a divisão (atualização das 4 h). */
export function precisaTelaAvaliacao(
  p: Pick<Piloto, 'em_avaliacao' | 'avaliacao_concluida_em' | 'divisao' | 'novidades_vistas'> | null,
): boolean {
  return !!p && !p.em_avaliacao && !!p.avaliacao_concluida_em && !!p.divisao && !p.novidades_vistas?.[CHAVE_TELA_AVALIACAO];
}

export interface CorridaDaAvaliacao {
  lobby_id: string;
  nome: string;
  pista: string;
  largada: string;
  status: 'FIN' | 'DNF' | 'DSQ' | 'DNS';
  posicao: number | null;
  pontos: number;
  fator_grid: number;
  superacao: number;
  pole: number;
  posicoes: number;
  penalidade: number;
  total: number;
  pi_depois: number;
}

/** O que `avaliacao_resultado` devolve. Durante a avaliação (para o dono), só o progresso. */
export interface ResultadoAvaliacao {
  em_avaliacao: boolean;
  corridas: number;
  meta: number;
  concluida_em?: string | null;
  pi_entrada?: number;
  pi?: number;
  divisao?: Divisao | null;
  percentual?: number | null;
  posicao?: number | null;
  total?: number | null;
  corridas_lista?: CorridaDaAvaliacao[];
}

export interface ResumoAvaliacao {
  corridas: CorridaDaAvaliacao[];
  dns: CorridaDaAvaliacao[];
  somaCorridas: number;
  somaDns: number;
  /** PI no fim da avaliação (depois da corrida que a concluiu). */
  piFinal: number;
  /** Punições fora das corridas e o reinício do turno: o que sobra entre a entrada, as corridas e o PI final. */
  outros: number;
}

const r2 = (x: number) => Math.round(x * 100) / 100 + 0;

/** A conta da tela: entrada + corridas + DNS + outros = PI final. */
export function resumoAvaliacao(r: ResultadoAvaliacao): ResumoAvaliacao {
  const lista = (r.corridas_lista ?? []).map((c) => ({ ...c, total: Number(c.total), pi_depois: Number(c.pi_depois) }));
  const corridas = lista.filter((c) => c.status !== 'DNS');
  const dns = lista.filter((c) => c.status === 'DNS');
  const somaCorridas = r2(corridas.reduce((s, c) => s + c.total, 0));
  const somaDns = r2(dns.reduce((s, c) => s + c.total, 0));
  const entrada = Number(r.pi_entrada ?? 1200);
  const piFinal = lista.length ? lista[lista.length - 1].pi_depois : Number(r.pi ?? entrada);
  return { corridas, dns, somaCorridas, somaDns, piFinal, outros: r2(piFinal - entrada - somaCorridas - somaDns) };
}

/** "Foram levados em conta estes resultados e por isso você entrou na Chama (Top 45%)." */
export function fraseAvaliacao(nomeDivisao: string | null, percentual: number | null | undefined): string {
  if (!nomeDivisao) return 'Foram levados em conta estes resultados. Sua divisão sai na próxima atualização das divisões (4 h).';
  return `Foram levados em conta estes resultados e por isso você entrou na ${nomeDivisao}${percentual ? ` (Top ${percentual}%)` : ''}.`;
}
