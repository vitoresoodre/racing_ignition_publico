/**
 * Destaques da corrida (seção 80 da especificação, decidido com o Vitor em 24/11): saem do
 * resultado publicado, na leitura, sem nada guardado e sem mexer no PI.
 *
 * Piloto do dia (automático, sem votação):
 *   1. quem largou na pole e venceu;
 *   2. se ninguém fez isso, quem mais ganhou posições (largada − chegada), empate para quem
 *      terminou na frente;
 * (Quem vence sem largar na pole sempre ganhou posição, então sempre há um Piloto do dia.)
 * Sem o grid de largada (bloco "Classificação", seção 46), não há Piloto do dia nem os destaques
 * que dependem da largada; fica só a volta mais rápida. Só conta quem terminou (FIN).
 * No multiclasse, chamar uma vez por classe (posição e largada já são dentro da classe).
 */
import type { StatusResultado } from './tipos';

export interface LinhaDestaque {
  pilotoId: string | null;
  nome: string;
  posicao: number | null;
  /** Posição de largada (dentro da classe, no multiclasse); null sem o grid. */
  largada: number | null;
  status: StatusResultado;
  melhorVoltaMs: number | null;
}

export type MotivoPilotoDoDia = 'pole_vitoria' | 'posicoes';

export interface PilotoDoDia {
  pilotoId: string | null;
  nome: string;
  motivo: MotivoPilotoDoDia;
  largada: number;
  chegada: number;
  ganhou: number;
}

export type TipoDestaque = 'hat_trick' | 'ponta_a_ponta' | 'rei_ultrapassagens' | 'fundo_ao_podio' | 'volta_mais_rapida';

export interface Destaque {
  tipo: TipoDestaque;
  pilotoId: string | null;
  nome: string;
  largada?: number;
  chegada?: number;
  ganhou?: number;
  voltaMs?: number;
}

export interface DestaquesDaCorrida {
  pilotoDoDia: PilotoDoDia | null;
  destaques: Destaque[];
}

export interface OpcoesDestaques {
  /** Mínimo de posições ganhas para o Rei das ultrapassagens (parâmetro `destaque_rei_minimo`). */
  reiMinimo?: number;
}

interface Terminou extends LinhaDestaque { posicao: number; largada: number; ganhou: number }

const mesmo = (a: { pilotoId: string | null; nome: string }, b: { pilotoId: string | null; nome: string }) =>
  a.pilotoId ? a.pilotoId === b.pilotoId : a.nome === b.nome;

/** Quem mais ganhou posições; empate para quem terminou na frente. */
function maisGanhou(lista: Terminou[]): Terminou | null {
  let melhor: Terminou | null = null;
  for (const l of lista) {
    if (!melhor || l.ganhou > melhor.ganhou || (l.ganhou === melhor.ganhou && l.posicao < melhor.posicao)) melhor = l;
  }
  return melhor;
}

export function destaquesDaCorrida(linhas: LinhaDestaque[], opcoes: OpcoesDestaques = {}): DestaquesDaCorrida {
  const reiMinimo = opcoes.reiMinimo ?? 3;
  const destaques: Destaque[] = [];

  // Volta mais rápida: a menor entre quem não foi desclassificado; empate, ninguém leva.
  const comVolta = linhas.filter((l) => l.status !== 'DSQ' && l.melhorVoltaMs && l.melhorVoltaMs > 0);
  const menorVolta = Math.min(...comVolta.map((l) => l.melhorVoltaMs!));
  const donosVolta = comVolta.filter((l) => l.melhorVoltaMs === menorVolta);
  const voltaRapida = donosVolta.length === 1 ? donosVolta[0] : null;

  const tamanhoGrid = linhas.filter((l) => l.largada && l.largada > 0).length;
  const terminaram: Terminou[] = linhas
    .filter((l) => l.status === 'FIN' && l.posicao && l.largada && l.largada > 0)
    .map((l) => ({ ...l, posicao: l.posicao!, largada: l.largada!, ganhou: l.largada! - l.posicao! }));
  const vencedor = terminaram.find((l) => l.posicao === 1) ?? null;

  let pilotoDoDia: PilotoDoDia | null = null;
  if (tamanhoGrid > 0 && terminaram.length > 0) {
    const rei = maisGanhou(terminaram)!;
    const pontaAPonta = vencedor?.largada === 1;
    const hatTrick = !!vencedor && pontaAPonta && !!voltaRapida && mesmo(voltaRapida, vencedor);
    if (vencedor && pontaAPonta) {
      destaques.push({ tipo: hatTrick ? 'hat_trick' : 'ponta_a_ponta', pilotoId: vencedor.pilotoId, nome: vencedor.nome, largada: 1, chegada: 1 });
    }

    // Sem a largada do vencedor (grid incompleto) e ninguém subindo, fica sem Piloto do dia.
    const escolhido = vencedor && pontaAPonta ? vencedor : rei.ganhou > 0 ? rei : null;
    if (escolhido) {
      pilotoDoDia = {
        pilotoId: escolhido.pilotoId, nome: escolhido.nome,
        motivo: escolhido === vencedor && pontaAPonta ? 'pole_vitoria' : 'posicoes',
        largada: escolhido.largada, chegada: escolhido.posicao, ganhou: escolhido.ganhou,
      };
    }

    // O Rei das ultrapassagens só aparece à parte quando não é o próprio Piloto do dia.
    if (rei.ganhou >= reiMinimo && !(escolhido && mesmo(rei, escolhido))) {
      destaques.push({ tipo: 'rei_ultrapassagens', pilotoId: rei.pilotoId, nome: rei.nome, largada: rei.largada, chegada: rei.posicao, ganhou: rei.ganhou });
    }

    // Do fundo ao pódio: largou na metade de trás e fez top 3 (o que largou mais atrás). Só com
    // 6 ou mais no grid, senão o pódio já é metade da corrida.
    const metade = Math.ceil(tamanhoGrid / 2);
    const fundo = tamanhoGrid < 6 ? undefined : terminaram
      .filter((l) => l.posicao <= 3 && l.largada > metade && l.ganhou > 0).sort((a, b) => b.largada - a.largada)[0];
    if (fundo) {
      destaques.push({ tipo: 'fundo_ao_podio', pilotoId: fundo.pilotoId, nome: fundo.nome, largada: fundo.largada, chegada: fundo.posicao, ganhou: fundo.ganhou });
    }
  }

  // No hat-trick a volta mais rápida já está dentro dele.
  if (voltaRapida && !destaques.some((d) => d.tipo === 'hat_trick')) {
    destaques.push({ tipo: 'volta_mais_rapida', pilotoId: voltaRapida.pilotoId, nome: voltaRapida.nome, voltaMs: voltaRapida.melhorVoltaMs! });
  }

  return { pilotoDoDia, destaques };
}

/** Um cartão por piloto: os outros destaques do mesmo piloto viram etiquetas dele (`tambem`). */
export interface CartaoDestaque extends Destaque { tambem: TipoDestaque[] }

export interface CartoesDaCorrida {
  pilotoDoDia: (PilotoDoDia & { tambem: TipoDestaque[] }) | null;
  cartoes: CartaoDestaque[];
}

/**
 * Junta os destaques por piloto (teste de usabilidade de 24/11: em 56 de 90 corridas reais o mesmo
 * piloto aparecia em dois ou três cartões). O Piloto do dia fica com os destaques dele como
 * etiquetas; o Ponta a ponta some quando ele já é "Pole e vitória". Nos outros, o primeiro cartão
 * do piloto (na ordem hat-trick, ponta a ponta, rei, fundo ao pódio, volta) recebe os seguintes.
 */
export function cartoesDaCorrida({ pilotoDoDia, destaques }: DestaquesDaCorrida): CartoesDaCorrida {
  const pd = pilotoDoDia ? { ...pilotoDoDia, tambem: [] as TipoDestaque[] } : null;
  const cartoes: CartaoDestaque[] = [];
  for (const d of destaques) {
    if (pd && mesmo(d, pd)) {
      if (!(d.tipo === 'ponta_a_ponta' && pd.motivo === 'pole_vitoria')) pd.tambem.push(d.tipo);
      continue;
    }
    const dono = cartoes.find((c) => mesmo(c, d));
    if (dono) dono.tambem.push(d.tipo);
    else cartoes.push({ ...d, tambem: [] });
  }
  return { pilotoDoDia: pd, cartoes };
}
