/**
 * "Problemas na corrida" na página do lobby (seção 26.8b, redesenho de 31/10): os prazos do cartão de
 * chamada e o estado de cada relato (incidente ou contestação) nos cartões de "Meus relatos" e "Sobre
 * você". Parte pura, testada em `tests/relatos.test.ts`; as regras de quem pode relatar continuam em
 * `problemaCorrida.ts` e no banco.
 */
import type { EstadoIncidente } from './incidentesRegras';

/** Um prazo do cartão de chamada: "Na pista: até hoje 21:30" (riscado quando venceu). */
export type PrazoRelato = { rotulo: string; ate: number; vencido: boolean };

/**
 * Os prazos que valem para a pessoa: o do incidente (24 h do início) para quem estava no grid de uma
 * competitiva ou etapa, e o da contestação (48 h da publicação) para quem está no resultado de uma
 * competitiva publicada (menos o host). null = não vale para ela.
 */
export function prazosDoRelato(c: { pista: number | null; resultado: number | null; agora: number }): PrazoRelato[] {
  const lista: PrazoRelato[] = [];
  if (c.pista !== null) lista.push({ rotulo: 'Na pista', ate: c.pista, vencido: c.agora > c.pista });
  if (c.resultado !== null) lista.push({ rotulo: 'No resultado', ate: c.resultado, vencido: c.agora > c.resultado });
  return lista;
}

/** O cartão de chamada some quando todos os prazos que valiam venceram. */
export const algumPrazoAberto = (prazos: PrazoRelato[]) => prazos.some((p) => !p.vencido);

const DIA = new Intl.DateTimeFormat('pt-BR', { timeZone: 'America/Sao_Paulo', year: 'numeric', month: '2-digit', day: '2-digit' });
const HORA = new Intl.DateTimeFormat('pt-BR', { timeZone: 'America/Sao_Paulo', hour: '2-digit', minute: '2-digit' });
const DIA_MES = new Intl.DateTimeFormat('pt-BR', { timeZone: 'America/Sao_Paulo', day: '2-digit', month: '2-digit' });

/** "hoje 21:30", "amanhã 22:10", "ontem 09:00" ou "02/11 21:30" (horário de Brasília). */
export function quandoCurto(ms: number, agora: number): string {
  const dia = (t: number) => DIA.format(new Date(t));
  const hora = HORA.format(new Date(ms));
  if (dia(ms) === dia(agora)) return `hoje ${hora}`;
  if (dia(ms) === dia(agora + 86_400_000)) return `amanhã ${hora}`;
  if (dia(ms) === dia(agora - 86_400_000)) return `ontem ${hora}`;
  return `${DIA_MES.format(new Date(ms))} ${hora}`;
}

/** Cor e etiqueta do cartão; `etapa` é a barra Enviado → Com os comissários → Decidido (0, 1 ou 2). */
export type EstadoRelato = {
  chave: 'aguardando' | 'votacao' | 'procedente' | 'nao';
  etiqueta: string;
  etapa: 1 | 2;
  etapas: [string, string, string];
};

const ETAPAS: [string, string, string] = ['Enviado', 'Com os comissários', 'Decidido'];
const ETAPAS_VOTO: [string, string, string] = ['Enviado', 'Em votação', 'Decidido'];

/**
 * Estado do incidente para quem abriu ou foi apontado. Aberto com a votação ligada é "Em votação"
 * (o placar só aparece depois da decisão, seção 26.13); sem a votação, "Aguardando o comissário".
 */
export function estadoDoIncidente(estado: EstadoIncidente, votacaoLigada: boolean, origemVotacao: boolean): EstadoRelato {
  if (estado === 'aberto') {
    return votacaoLigada
      ? { chave: 'votacao', etiqueta: 'Em votação', etapa: 1, etapas: ETAPAS_VOTO }
      : { chave: 'aguardando', etiqueta: 'Aguardando o comissário', etapa: 1, etapas: ETAPAS };
  }
  const etapas = origemVotacao ? ETAPAS_VOTO : ETAPAS;
  return estado === 'incidente_corrida'
    ? { chave: 'nao', etiqueta: 'Não procedente', etapa: 2, etapas }
    : { chave: 'procedente', etiqueta: 'Procedente', etapa: 2, etapas };
}

/** Estado da contestação: aberta, resultado corrigido (procede) ou mantido (não procede). */
export function estadoDaContestacao(estado: 'aberta' | 'mantida' | 'corrigida'): EstadoRelato {
  if (estado === 'aberta') return { chave: 'aguardando', etiqueta: 'Aguardando o comissário', etapa: 1, etapas: ETAPAS };
  return estado === 'corrigida'
    ? { chave: 'procedente', etiqueta: 'Resultado corrigido', etapa: 2, etapas: ETAPAS }
    : { chave: 'nao', etiqueta: 'Resultado mantido', etapa: 2, etapas: ETAPAS };
}
