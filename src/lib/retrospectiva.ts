/**
 * Retrospectiva do turno (seção 69): os dados que o banco devolve (`retrospectiva`) e as regras
 * puras dos cartões (arquétipo do piloto, horário, textos). Nada aqui fala com o banco.
 */
import type { Divisao } from './tipos';

export interface Duelo { psn: string; n: number; eu: number; ele?: number }

export interface RetrospectivaDados {
  bloqueado: boolean;
  turno: number;
  psn: string;
  corridas: number;
  inicio?: string;
  fim?: string;
  fechado?: boolean;
  competitivas?: number;
  amistosas?: number;
  vitorias?: number;
  podios?: number;
  melhor_posicao?: number | null;
  media_posicao?: number | null;
  dnf?: number;
  dsq?: number;
  dns?: number;
  voltas?: number;
  voltas_mais_rapidas?: number;
  poles?: number;
  pi_turno?: number;
  minutos?: number | null;
  coruja?: number;
  total_pilotos?: number;
  pct?: { corridas: number; voltas: number; poles: number; vitorias?: number; vmr?: number; pos_corridas: number; pos_poles: number; pos_pi: number };
  pct_ganhas?: number;
  posicoes_ganhas?: number;
  pista?: { pista: string; n: number; melhor: number | null; no_site: number } | null;
  semana?: number[];
  hora?: number[];
  rival?: Duelo | null;
  fregues?: Duelo | null;
  melhor_corrida?: { nome: string; pista: string; horario: string; posicao: number | null; largada: number | null; status: string; delta_total: number; grid: number } | null;
  escalada?: { pista: string; largada: number; posicao: number } | null;
  vitoria?: { pista: string; da_pole: boolean } | null;
  pi?: { curva: number[]; inicio: number | null; fim: number | null; max: number | null };
  divisao_inicio?: Divisao | null;
  divisao_fim?: Divisao | null;
  fechamento?: { posicao: number; total: number; percentual: number } | null;
  host?: { n: number; pos: number; top: { psn: string; n: number }[] };
  comunidade?: {
    corridas: number; pilotos: number; minutos: number | null; voltas: number;
    pista: { nome: string; n: number } | null; dia: number | null; hora: number | null;
    mais_corridas: { psn: string; n: number } | null; rei_vmr: { psn: string; n: number } | null;
    escalada: { psn: string; pista: string; largada: number; posicao: number } | null;
    duelo: { a: string; b: string; n: number } | null;
  };
}

export const DIAS_CURTOS = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
export const DIAS = ['segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo'];

/** 960 → "16h00"; 45 → "45min". */
export function formatarTempoPista(minutos: number | null | undefined): { horas: number; minutos: number } {
  const m = Math.max(0, Math.round(minutos ?? 0));
  return { horas: Math.floor(m / 60), minutos: m % 60 };
}

/** Índice do maior valor (o primeiro, no empate); -1 se tudo zero. */
export function indiceDoMaior(valores: number[]): number {
  let melhor = -1;
  valores.forEach((v, i) => { if (v > 0 && (melhor < 0 || v > valores[melhor])) melhor = i; });
  return melhor;
}

/** Apelido pelo horário que o piloto mais corre (horário de Brasília). */
export function apelidoDoHorario(hora: number): string {
  if (hora >= 23 || hora < 5) return 'Piloto da madrugada';
  if (hora < 12) return 'Piloto da manhã';
  if (hora < 18) return 'Piloto da tarde';
  return 'Piloto da noite';
}

export interface Arquetipo { nome: string; texto: string }

/** O que o arquétipo usa (vem de `retrospectiva` ou de `arquetipo` no banco). */
export type DadosArquetipo = Pick<RetrospectivaDados, 'corridas' | 'poles' | 'voltas' | 'dnf' | 'dsq' | 'coruja' | 'posicoes_ganhas' | 'pct_ganhas'
  | 'vitorias' | 'voltas_mais_rapidas' | 'semana'>
  & { pct?: { poles: number; voltas: number; vitorias?: number; vmr?: number } | null; host?: { n: number } | null;
      pista?: { pista: string; n: number } | null };

/**
 * Arquétipo de piloto no turno (seção 70), na ordem: Vencedor, Caçador de pole, Relâmpago, Escalador,
 * Anfitrião, Especialista, Coruja, Piloto de fim de semana, Maratonista, Regular; sem nenhum,
 * Piloto de corrida (ou Estreante, com menos de 5 corridas).
 */
export function arquetipoDoPiloto(d: DadosArquetipo): Arquetipo {
  const corridas = d.corridas ?? 0;
  const pct = d.pct;
  if ((d.vitorias ?? 0) >= 4 && (pct?.vitorias ?? 0) >= 85)
    return { nome: 'Vencedor', texto: `${d.vitorias} vitórias no turno: mais que ${pct!.vitorias}% dos pilotos.` };
  if ((d.poles ?? 0) >= 2 && (pct?.poles ?? 0) >= 85)
    return { nome: 'Caçador de pole', texto: `${d.poles} poles em ${corridas} corridas te colocam na frente de ${pct!.poles}% dos pilotos nas largadas.` };
  if ((d.voltas_mais_rapidas ?? 0) >= 3 && (pct?.vmr ?? 0) >= 85)
    return { nome: 'Relâmpago', texto: `${d.voltas_mais_rapidas} voltas mais rápidas: o cronômetro é seu.` };
  if ((d.posicoes_ganhas ?? 0) >= 10 && (d.pct_ganhas ?? 0) >= 80)
    return { nome: 'Escalador', texto: `${d.posicoes_ganhas} posições ganhas da largada à chegada: mais que ${d.pct_ganhas}% dos pilotos.` };
  if ((d.host?.n ?? 0) >= 8)
    return { nome: 'Anfitrião', texto: `${d.host!.n} lobbies abertos por você. A sala do turno teve a sua cara.` };
  if (d.pista && d.pista.n >= 5 && corridas > 0 && d.pista.n / corridas >= 0.5)
    return { nome: 'Especialista', texto: `${d.pista.n} das suas ${corridas} corridas em ${d.pista.pista}. Você conhece cada zebra.` };
  if (corridas >= 5 && (d.coruja ?? 0) / corridas >= 0.4)
    return { nome: 'Coruja', texto: `${d.coruja} das suas ${corridas} corridas largaram entre 23h e 5h.` };
  const fimDeSemana = (d.semana?.[5] ?? 0) + (d.semana?.[6] ?? 0);
  if (corridas >= 5 && fimDeSemana / corridas >= 0.6)
    return { nome: 'Piloto de fim de semana', texto: `${fimDeSemana} das suas ${corridas} corridas no sábado e no domingo.` };
  if ((pct?.voltas ?? 0) >= 85)
    return { nome: 'Maratonista', texto: `${d.voltas} voltas: mais que ${pct!.voltas}% dos pilotos.` };
  if (corridas >= 8 && (d.dnf ?? 0) + (d.dsq ?? 0) === 0)
    return { nome: 'Regular', texto: `${corridas} corridas sem nenhum DNF ou DSQ.` };
  if (corridas < 5) return { nome: 'Estreante', texto: `${corridas} ${corridas === 1 ? 'corrida' : 'corridas'} no turno. O próximo é seu.` };
  return { nome: 'Piloto de corrida', texto: `${corridas} corridas no turno, sempre no grid.` };
}

export const NOME_DIVISAO: Record<Divisao, string> = { faisca: 'Faísca', chama: 'Chama', combustao: 'Combustão', ignicao: 'Ignição' };

/** 1234.5 → "1.234,50"; com sinal: "+260,56". */
export function numeroBr(v: number, casas = 0, sinal = false): string {
  const t = v.toLocaleString('pt-BR', { minimumFractionDigits: casas, maximumFractionDigits: casas });
  return sinal && v > 0 ? `+${t}` : t;
}

/** Pontos da curva do PI num quadro (para o SVG): x de pl a w - pr, y de pt a h - pb. */
export function pontosDaCurva(valores: number[], w: number, h: number, margem = { pl: 4, pr: 40, pt: 22, pb: 10 }) {
  if (valores.length === 0) return { pontos: [] as { x: number; y: number }[], lo: 0, hi: 0 };
  const min = Math.min(...valores), max = Math.max(...valores);
  const lo = Math.floor((min - 20) / 100) * 100, hi = Math.ceil((max + 20) / 100) * 100;
  const n = Math.max(1, valores.length - 1);
  const pontos = valores.map((v, i) => ({
    x: margem.pl + (i * (w - margem.pl - margem.pr)) / n,
    y: margem.pt + ((hi - v) * (h - margem.pt - margem.pb)) / (hi - lo || 1),
  }));
  return { pontos, lo, hi };
}
