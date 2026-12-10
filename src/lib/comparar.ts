import type { Divisao } from '@shared/pi.ts';
import { INFO_SELO, indicadoresDe, type Indicador, type IndicadoresDoPerfil, type MarcosDosSelos, type Selo } from './selos';

/**
 * Comparar (seção 40.6 da especificação): os mesmos indicadores de dois pilotos, lado a
 * lado, com quem está na frente em cada um e o placar. Puro, sem banco.
 */

/** Um lado da comparação, como `comparar_pilotos` devolve. */
export interface LadoComparado {
  id: string;
  psn_id: string;
  avatar_caminho: string | null;
  divisao: Divisao | null;
  pi: number;
  posicao: number | null;
  /** Eventos vencidos (seção 42.4). */
  eventos: number;
  indicadores: IndicadoresDoPerfil;
}

export interface Comparacao { eu: LadoComparado; ele: LadoComparado }

export type Frente = 'eu' | 'ele' | 'empate';

export interface LinhaComparada {
  selo: Selo;
  nome: string;
  eu: Indicador;
  ele: Indicador;
  frente: Frente;
  /** Fatia de cada um na barra, de 0 a 1 (a soma dá 1; 0 × 0 fica meio a meio). */
  fatiaEu: number;
}

const frenteDe = (eu: number, ele: number): Frente => (eu > ele ? 'eu' : ele > eu ? 'ele' : 'empate');

/** Os 9 indicadores dos dois, na ordem da seção 40.2; quem tem o número maior está na frente. */
export function compararIndicadores(eu: IndicadoresDoPerfil, ele: IndicadoresDoPerfil, marcos: MarcosDosSelos): LinhaComparada[] {
  const meus = indicadoresDe(eu.marcos, marcos);
  const dele = indicadoresDe(ele.marcos, marcos);
  return meus.map((i, n) => {
    const outro = dele[n];
    const total = i.valor + outro.valor;
    return {
      selo: i.selo, nome: INFO_SELO[i.selo].nome, eu: i, ele: outro,
      frente: frenteDe(i.valor, outro.valor),
      fatiaEu: total === 0 ? 0.5 : i.valor / total,
    };
  });
}

export interface Placar { eu: number; ele: number; empates: number }

export function placarDe(linhas: LinhaComparada[]): Placar {
  return {
    eu: linhas.filter((l) => l.frente === 'eu').length,
    ele: linhas.filter((l) => l.frente === 'ele').length,
    empates: linhas.filter((l) => l.frente === 'empate').length,
  };
}

/** Quantas vezes o piloto tem cada título (o Top 1 soma todas as divisões). */
export function contagemDeTitulos(lado: Pick<LadoComparado, 'indicadores' | 'eventos'>): { nome: string; vezes: number }[] {
  const t = lado.indicadores.titulos;
  return [
    { nome: 'Campeão', vezes: t.campeao.length },
    { nome: 'Ignição', vezes: t.ignicao.length },
    { nome: 'Top 1', vezes: (t.top1 ?? []).reduce((soma, x) => soma + x.turnos.length, 0) },
    { nome: 'Progressão', vezes: (t.progressao ?? []).length },
    { nome: 'Zebra', vezes: t.zebra },
    { nome: 'Evento', vezes: lado.eventos },
  ];
}

export function totalDeTitulos(lado: Pick<LadoComparado, 'indicadores' | 'eventos'>): number {
  return contagemDeTitulos(lado).reduce((soma, t) => soma + t.vezes, 0);
}

/** "Campeão 1 × 1 · Ignição 0 × 2": os títulos que algum dos dois tem, no máximo `quantos`. */
export function resumoDeTitulos(eu: LadoComparado, ele: LadoComparado, quantos = 2): string {
  const meus = contagemDeTitulos(eu);
  const dele = contagemDeTitulos(ele);
  return meus
    .map((t, n) => ({ nome: t.nome, eu: t.vezes, ele: dele[n].vezes }))
    .filter((t) => t.eu + t.ele > 0)
    .sort((a, b) => b.eu + b.ele - (a.eu + a.ele))
    .slice(0, quantos)
    .map((t) => `${t.nome} ${t.eu} × ${t.ele}`)
    .join(' · ');
}

/** "1 empate" / "3 empates". */
export function textoEmpates(n: number): string {
  return n === 1 ? '1 empate' : `${n} empates`;
}
