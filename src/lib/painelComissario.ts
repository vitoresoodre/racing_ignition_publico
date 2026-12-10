import { tempoRelativo } from './formato';

/**
 * Fila única do Painel do comissário (seção 50): contestações abertas, incidentes abertos e corridas
 * sem resultado há mais que o prazo (prazo_resultado_horas, 24 h), a mais urgente primeiro. Testada em `tests/painelComissario.test.ts`.
 */

export type TipoItemFila = 'contestacao' | 'incidente' | 'sem_resultado';

export const NOME_TIPO_ITEM: Record<TipoItemFila, string> = {
  contestacao: 'Contestação',
  incidente: 'Incidente',
  sem_resultado: 'Sem resultado',
};

export interface ItemFila<T = unknown> {
  tipo: TipoItemFila;
  id: string;
  /** Quando o item vence (ms): a fila vai do que vence antes para o que vence depois. */
  vence: number;
  /** Desde quando o item espera (ms): abertura da contestação ou do incidente, largada do sem resultado. */
  desde: number;
  /** Elite ou Líder com o plano em dia (seção 29.2c). */
  prioritario: boolean;
  dado: T;
}

/** Prazos que definem quando cada tipo vence. */
export interface PrazosFila {
  contestacaoPrazoHoras: number;
  cancelamentoAutoDias: number;
}

const HORA = 3600_000;

/**
 * Quando cada item vence. Contestação: pelo prazo dela (publicação + `contestacao_prazo_horas`).
 * Sem resultado: pela largada (largada + `cancelamento_auto_dias`, quando a corrida cai sozinha).
 * Incidente: pela abertura, com a mesma janela da contestação (não tem prazo próprio para o comissário).
 */
export function venceEm(tipo: TipoItemFila, referencia: string, p: PrazosFila): number {
  const t = new Date(referencia).getTime();
  if (tipo === 'sem_resultado') return t + p.cancelamentoAutoDias * 24 * HORA;
  return t + p.contestacaoPrazoHoras * HORA;
}

/**
 * Ordem da fila: a que vence antes primeiro. Com a prioridade valendo (cotas ligadas, ou o
 * administrador), Elite e Líder passam na frente **dentro do próprio tipo**: cada tipo continua nos
 * mesmos lugares da fila, só que com os prioritários primeiro (a regra de hoje, `ordenarFilaComissario`).
 */
export function ordenarFila<T>(itens: ItemFila<T>[], comPrioridade: boolean): ItemFila<T>[] {
  const porUrgencia = [...itens].sort((a, b) => a.vence - b.vence || a.desde - b.desde || a.id.localeCompare(b.id));
  if (!comPrioridade) return porUrgencia;
  const porTipo = new Map<TipoItemFila, ItemFila<T>[]>();
  for (const i of porUrgencia) porTipo.set(i.tipo, [...(porTipo.get(i.tipo) ?? []), i]);
  for (const [tipo, lista] of porTipo) {
    porTipo.set(tipo, [...lista.filter((i) => i.prioritario), ...lista.filter((i) => !i.prioritario)]);
  }
  return porUrgencia.map((i) => porTipo.get(i.tipo)!.shift()!);
}

/** Abaixo disto até vencer, o prazo fica em vermelho. */
export const HORAS_URGENTE = 12;

/**
 * O prazo à direita do cartão. Contestação: "fecha em 6 h" (depois do prazo, "há 52 h" desde a
 * abertura). Incidente: "há 3 h" desde a abertura. Sem resultado: "há 52 h" desde a largada, sempre
 * em vermelho (já passou do prazo do host). Vermelho quando faltam menos de 12 h para vencer.
 */
export function textoDoPrazo(item: Pick<ItemFila, 'tipo' | 'vence' | 'desde'>, agora: number): { texto: string; urgente: boolean } {
  const urgente = item.tipo === 'sem_resultado' || item.vence - agora < HORAS_URGENTE * HORA;
  if (item.tipo === 'contestacao' && item.vence > agora) {
    return { texto: `fecha ${tempoRelativo(new Date(item.vence).toISOString(), agora)}`, urgente };
  }
  return { texto: tempoRelativo(new Date(item.desde).toISOString(), agora), urgente };
}

/** Busca da aba Publicadas: lobby, pista ou host, sem diferenciar maiúsculas nem acentos. */
export function casaBusca(busca: string, ...campos: (string | null | undefined)[]): boolean {
  const n = (s: string) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().trim();
  const b = n(busca);
  return !b || campos.some((c) => !!c && n(c).includes(b));
}

/** Uma linha do registro de edições do resultado (`log_edicao_resultado`). */
export interface EdicaoResultado {
  acao: 'publicacao' | 'correcao' | 'mudanca_tipo';
  feitoEm: string;
  usuarioId: string;
  usuario: string;
}

/**
 * Alterações que a aba Publicadas mostra (seção 50.3a): toda correção e mudança para amistosa, e a
 * publicação feita por quem não é o host (o comissário publicou no lugar dele). A publicação do
 * próprio host não entra. Mais recente primeiro.
 */
export function alteracoesDaCorrida(log: EdicaoResultado[], hostId: string | null): EdicaoResultado[] {
  return log
    .filter((e) => e.acao !== 'publicacao' || e.usuarioId !== hostId)
    .sort((a, b) => b.feitoEm.localeCompare(a.feitoEm));
}

/** "Corrigida por Fulano", "Publicada por Fulano", "Mudada para amistosa por Fulano"; "(host)" quando foi ele. */
export function textoAlteracao(e: EdicaoResultado, hostId: string | null): string {
  const verbo = e.acao === 'publicacao' ? 'Publicada' : e.acao === 'correcao' ? 'Corrigida' : 'Mudada para amistosa';
  return `${verbo} por ${e.usuario}${e.usuarioId === hostId ? ' (host)' : ''}`;
}
