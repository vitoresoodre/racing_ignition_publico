import type { Divisao } from '@shared/pi.ts';

/**
 * Selos e indicadores do perfil (seção 40 da especificação): todo selo tem um número por
 * trás e quatro níveis. O banco entrega os números (`perfil_indicadores`); aqui ficam os
 * nomes, os marcos de cada nível e a conta do progresso. Puro, sem banco (a leitura fica
 * em `indicadores.ts`).
 */

export const SELOS = ['largada', 'vencedor', 'podio', 'sequencia', 'volta', 'viajante', 'anfitriao', 'presenca', 'dupla'] as const;
export type Selo = (typeof SELOS)[number];

/** 0 Bronze, 1 Prata, 2 Ouro, 3 Lenda; -1 = ainda sem selo. */
export type Nivel = -1 | 0 | 1 | 2 | 3;
export const NIVEIS = ['Bronze', 'Prata', 'Ouro', 'Lenda'] as const;
export const CHAVE_NIVEL = ['bronze', 'prata', 'ouro', 'lenda'] as const;

/** Número que cada nível exige, do Bronze à Lenda. */
export type Marcos = [number, number, number, number];
export type MarcosDosSelos = Record<Selo, Marcos>;

export interface InfoSelo {
  nome: string;
  /** O que o número conta, depois dele ("31 corridas"). */
  unidade: string;
  /** Uma só ("1 corrida"). */
  unidadeUm: string;
  descricao: string;
}

export const INFO_SELO: Record<Selo, InfoSelo> = {
  largada:   { nome: 'Largada', unidade: 'corridas', unidadeUm: 'corrida', descricao: 'Competitivas disputadas' },
  vencedor:  { nome: 'Vencedor', unidade: 'vitórias', unidadeUm: 'vitória', descricao: 'Vitórias em competitiva' },
  podio:     { nome: 'Pódio', unidade: 'pódios', unidadeUm: 'pódio', descricao: 'Chegadas entre os 3 primeiros' },
  sequencia: { nome: 'Sequência limpa', unidade: 'seguidas (recorde)', unidadeUm: 'seguida (recorde)', descricao: 'Competitivas seguidas sem DNF, DSQ nem falta' },
  volta:     { nome: 'Volta roxa', unidade: 'melhores voltas', unidadeUm: 'melhor volta', descricao: 'Melhor volta da corrida' },
  viajante:  { nome: 'Viajante', unidade: 'pistas', unidadeUm: 'pista', descricao: 'Pistas diferentes em competitiva' },
  anfitriao: { nome: 'Anfitrião', unidade: 'competitivas criadas', unidadeUm: 'competitiva criada', descricao: 'Competitivas criadas como host, com resultado' },
  presenca:  { nome: 'Presença', unidade: 'lobbies', unidadeUm: 'lobby', descricao: 'Lobbies em que confirmou e largou' },
  dupla:     { nome: 'Dupla', unidade: 'vitórias em time', unidadeUm: 'vitória em time', descricao: 'Vitórias em corrida em time' },
};

/** Marcos da seção 40.2, usados enquanto os parâmetros do banco não chegam. */
export const MARCOS_PADRAO: MarcosDosSelos = {
  largada: [5, 25, 75, 200],
  vencedor: [1, 5, 15, 40],
  podio: [3, 15, 40, 100],
  sequencia: [5, 15, 30, 60],
  volta: [1, 5, 15, 40],
  viajante: [5, 10, 15, 20],
  anfitriao: [3, 15, 40, 100],
  presenca: [10, 50, 150, 400],
  dupla: [1, 5, 15, 40],
};

/** Lê os marcos da tabela `parametros` (`selo_<selo>_<nivel>`); o que faltar fica com o padrão. */
export function marcosDosParametros(v: Record<string, number>): MarcosDosSelos {
  const marcos = {} as MarcosDosSelos;
  for (const selo of SELOS) {
    marcos[selo] = CHAVE_NIVEL.map((nivel, i) => {
      const valor = v[`selo_${selo}_${nivel}`];
      return Number.isFinite(valor) ? valor : MARCOS_PADRAO[selo][i];
    }) as Marcos;
  }
  return marcos;
}

export function nivelDe(valor: number, marcos: Marcos): Nivel {
  let nivel: Nivel = -1;
  marcos.forEach((marco, i) => { if (valor >= marco) nivel = i as Nivel; });
  return nivel;
}

export function nomeDoNivel(nivel: Nivel): string {
  return NIVEIS[nivel as number] ?? 'Sem insígnia';
}

export interface Indicador {
  selo: Selo;
  valor: number;
  nivel: Nivel;
  /** Número do próximo nível; null no nível máximo. */
  proximo: number | null;
  faltam: number | null;
  /** Caminho andado do nível atual até o próximo, de 0 a 100. */
  percentual: number;
}

export function indicadorDe(selo: Selo, valor: number, marcos: Marcos): Indicador {
  const nivel = nivelDe(valor, marcos);
  if (nivel === 3) return { selo, valor, nivel, proximo: null, faltam: null, percentual: 100 };
  const lista: number[] = marcos;
  const base = lista[nivel] ?? 0;
  const proximo = lista[nivel + 1];
  const percentual = proximo > base ? Math.round(((valor - base) / (proximo - base)) * 100) : 0;
  return { selo, valor, nivel, proximo, faltam: proximo - valor, percentual: Math.min(100, Math.max(0, percentual)) };
}

/** Os 9 indicadores, na ordem da seção 40.2. */
export function indicadoresDe(valores: Partial<Record<Selo, number>>, marcos: MarcosDosSelos): Indicador[] {
  return SELOS.map((selo) => indicadorDe(selo, valores[selo] ?? 0, marcos[selo]));
}

/** "Faltam 4 para Prata", "Falta 1 para Bronze" ou "Nível máximo". */
export function textoFalta(i: Indicador): string {
  if (i.faltam === null) return 'Nível máximo';
  return `${i.faltam === 1 ? 'Falta 1' : `Faltam ${i.faltam}`} para ${nomeDoNivel((i.nivel + 1) as Nivel)}`;
}

export function unidadeDe(i: Indicador): string {
  return i.valor === 1 ? INFO_SELO[i.selo].unidadeUm : INFO_SELO[i.selo].unidade;
}

/**
 * Selos em destaque: os 3 de maior nível, só entre os já conquistados. No empate de nível,
 * o mais perto do próximo; persistindo, a ordem da seção 40.2.
 */
export function selosEmDestaque(indicadores: Indicador[], quantos = 3): Indicador[] {
  return indicadores
    .map((i, ordem) => ({ i, ordem }))
    .filter(({ i }) => i.nivel >= 0)
    .sort((a, b) => b.i.nivel - a.i.nivel || b.i.percentual - a.i.percentual || a.ordem - b.ordem)
    .slice(0, quantos)
    .map(({ i }) => i);
}

/** "1 ouro · 2 prata · 3 bronze", do maior nível para o menor; vazio sem selo nenhum. */
export function resumoDosNiveis(indicadores: Indicador[]): string {
  return [3, 2, 1, 0]
    .map((n) => [n, indicadores.filter((i) => i.nivel === n).length] as const)
    .filter(([, quantos]) => quantos > 0)
    .map(([n, quantos]) => `${quantos} ${NIVEIS[n].toLowerCase()}`)
    .join(' · ');
}

/** Título de Campeão: um por campeonato vencido. */
export interface TituloCampeao {
  campeonato_id: string;
  nome: string;
  paddock_id: string;
  sigla: string;
  separacao: string | null;
  grupo: number;
  encerrado_em: string;
}

/** O que `perfil_indicadores` devolve. */
export interface IndicadoresDoPerfil {
  marcos: Record<Selo, number>;
  titulos: {
    campeao: TituloCampeao[];
    /** Números dos turnos fechados no top 10%. */
    ignicao: number[];
    zebra: number;
    /** Top 1 da divisão (seção 40.8): um contador por divisão, com os turnos. */
    top1?: { divisao: Divisao; turnos: number[] }[];
    /** Turnos em que teve a maior progressão no ranking. */
    progressao?: { turno: number; posicoes: number; de: number; para: number }[];
  };
}

/** Divisão do campeão no campeonato separado por PI (Ouro, Prata, Bronze ou Cobre); sem separação, nada. */
export function divisaoDoCampeao(t: TituloCampeao): string | null {
  if (t.separacao !== 'pi') return null;
  return `divisão ${['Ouro', 'Prata', 'Bronze', 'Cobre'][t.grupo - 1] ?? 'Ouro'}`;
}
