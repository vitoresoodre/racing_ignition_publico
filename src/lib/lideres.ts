import type { Divisao } from '@shared/pi.ts';

/**
 * Líderes do turno (seção 40.8 da especificação): o Top 1 de cada divisão e a maior
 * progressão de cada turno fechado. O banco grava (`turno_lider`); aqui ficam o
 * agrupamento por turno, o "quem mais liderou" e a regra do cartão. Puro, sem banco.
 */

export const ORDEM_DIVISAO: Divisao[] = ['ignicao', 'combustao', 'chama', 'faisca'];
export const NOME_DIVISAO: Record<Divisao, string> = { ignicao: 'Ignição', combustao: 'Combustão', chama: 'Chama', faisca: 'Faísca' };

/** Uma linha de `turno_lider`, com o piloto e o turno. */
export interface LinhaLider {
  turno_numero: number;
  tipo: 'top1' | 'progressao';
  divisao: Divisao | null;
  piloto_id: string;
  posicao_fim: number;
  posicao_inicio: number | null;
  posicoes: number | null;
  pi_fechamento: number;
  corridas_turno: number;
  piloto: { psn_id: string; avatar_caminho: string | null } | null;
  turno: { inicio: string; fim: string; fechado_em: string | null; ranking_total: number | null } | null;
}

export interface TurnoComLideres {
  numero: number;
  inicio: string;
  fim: string;
  fechadoEm: string | null;
  rankingTotal: number | null;
  /** Top 1 de cada divisão, da Ignição à Faísca (só as que tiveram piloto). */
  top1: LinhaLider[];
  progressao: LinhaLider | null;
}

/** Turnos do mais novo para o mais antigo, cada um com os seus líderes. */
export function agruparPorTurno(linhas: LinhaLider[]): TurnoComLideres[] {
  const turnos = new Map<number, TurnoComLideres>();
  for (const l of linhas) {
    let t = turnos.get(l.turno_numero);
    if (!t) {
      t = {
        numero: l.turno_numero, inicio: l.turno?.inicio ?? '', fim: l.turno?.fim ?? '',
        fechadoEm: l.turno?.fechado_em ?? null, rankingTotal: l.turno?.ranking_total ?? null, top1: [], progressao: null,
      };
      turnos.set(l.turno_numero, t);
    }
    if (l.tipo === 'progressao') t.progressao = l;
    else t.top1.push(l);
  }
  for (const t of turnos.values()) {
    t.top1.sort((a, b) => ORDEM_DIVISAO.indexOf(a.divisao!) - ORDEM_DIVISAO.indexOf(b.divisao!));
  }
  return [...turnos.values()].sort((a, b) => b.numero - a.numero);
}

export interface MaiorLider {
  pilotoId: string;
  psnId: string;
  avatarCaminho: string | null;
  total: number;
  /** Quantas vezes em cada divisão, da Ignição à Faísca. */
  porDivisao: { divisao: Divisao; vezes: number }[];
}

/**
 * "Quem mais liderou": pilotos por número de Top 1 (qualquer divisão). Empate: mais
 * vezes na divisão mais alta; persistindo, o nome.
 */
export function quemMaisLiderou(turnos: TurnoComLideres[], quantos = 5): MaiorLider[] {
  const conta = new Map<string, MaiorLider & { vezes: Map<Divisao, number> }>();
  for (const t of turnos) {
    for (const l of t.top1) {
      let m = conta.get(l.piloto_id);
      if (!m) {
        m = { pilotoId: l.piloto_id, psnId: l.piloto?.psn_id ?? 'Piloto', avatarCaminho: l.piloto?.avatar_caminho ?? null, total: 0, porDivisao: [], vezes: new Map() };
        conta.set(l.piloto_id, m);
      }
      m.total += 1;
      m.vezes.set(l.divisao!, (m.vezes.get(l.divisao!) ?? 0) + 1);
    }
  }
  const peso = (m: { vezes: Map<Divisao, number> }) => ORDEM_DIVISAO.map((d) => m.vezes.get(d) ?? 0);
  return [...conta.values()]
    .sort((a, b) => {
      if (b.total !== a.total) return b.total - a.total;
      const pa = peso(a), pb = peso(b);
      for (let i = 0; i < pa.length; i++) if (pb[i] !== pa[i]) return pb[i] - pa[i];
      return a.psnId.localeCompare(b.psnId);
    })
    .slice(0, quantos)
    .map(({ vezes, ...m }) => ({
      ...m,
      porDivisao: ORDEM_DIVISAO.filter((d) => vezes.has(d)).map((d) => ({ divisao: d, vezes: vezes.get(d)! })),
    }));
}

/** O cartão dos líderes fica no Início e no Ranking por `dias` depois do fechamento. */
export function cartaoVisivel(fechadoEm: string | null, dias: number, agora: Date = new Date()): boolean {
  if (!fechadoEm) return false;
  const passado = agora.getTime() - new Date(fechadoEm).getTime();
  return passado >= 0 && passado < dias * 86_400_000;
}

/** "06/10 a 05/11". */
export function periodoDoTurno(inicio: string, fim: string): string {
  const dia = (iso: string) => new Date(iso).toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit', timeZone: 'America/Sao_Paulo' });
  return inicio && fim ? `${dia(inicio)} a ${dia(fim)}` : '';
}

/** "+14 posições" / "+1 posição". */
export function textoPosicoes(posicoes: number): string {
  return `+${posicoes} ${posicoes === 1 ? 'posição' : 'posições'}`;
}

/** Quantas vezes o piloto foi Top 1 daquela divisão até aquele turno (para "2× Top 1 da divisão"). */
export function vezesTop1(turnos: TurnoComLideres[], pilotoId: string, divisao: Divisao, ateTurno: number): number {
  return turnos.filter((t) => t.numero <= ateTurno && t.top1.some((l) => l.piloto_id === pilotoId && l.divisao === divisao)).length;
}

/** Quantas vezes o piloto teve a maior progressão até aquele turno. */
export function vezesProgressao(turnos: TurnoComLideres[], pilotoId: string, ateTurno: number): number {
  return turnos.filter((t) => t.numero <= ateTurno && t.progressao?.piloto_id === pilotoId).length;
}
