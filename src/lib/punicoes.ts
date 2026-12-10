/**
 * Tabela padrão de punições (seção 26.14, 11/11): a mesma da página /regras (public/regras/index.html,
 * seção 10 do documento). A consulta no painel usa o texto daqui; a punição de cada nível o banco
 * calcula (`punicao_da_tabela`, etapa 2).
 */
export interface NivelPunicao { nivel: string; infracao: string; punicao: string }

export const TABELA_PUNICOES: NivelPunicao[] = [
  { nivel: '0 · Sem culpa', infracao: 'Toque leve numa disputa justa, cada um na sua faixa', punicao: 'Improcedente' },
  { nivel: '1 · Leve', infracao: 'Atrapalhou sem tirar o outro da pista; zigue-zague ou mudança de linha na frenagem sem contato', punicao: 'Advertência' },
  { nivel: '2 · Ganho indevido', infracao: 'Ganhou posição no contato ou cortando a pista e não devolveu até a bandeirada', punicao: 'Perde 2 posições' },
  { nivel: '3 · Médio', infracao: 'Fez o outro rodar ou sair da pista (mergulho tardio, traseira, fechar a porta, espremer, perder aderência por dentro, voltar atravessando)', punicao: '−5 PI' },
  { nivel: '4 · Grave', infracao: 'Como o 3, e o outro abandonou (DNF) ou perdeu 3 posições ou mais', punicao: '−10 PI' },
  { nivel: '5 · Intencional', infracao: 'Batida intencional, freada de propósito', punicao: 'DSQ' },
  { nivel: 'Conduta', infracao: 'Ofensa no chat ou na sala', punicao: 'Advertência; grave (preconceito, ameaça): suspensão de 7 dias' },
];

export const AJUSTES_PUNICAO = [
  'Devolveu a posição (em qualquer volta, antes da bandeirada): desce um nível.',
  'Reincidência na mesma corrida: o 2º lance sobe um nível; o 3º é DSQ.',
  'Caso fora da curva: suba ou desça um nível, com o motivo escrito.',
  'Etapa de campeonato ou competitiva sem PI: nível 3 = perde 2 posições; nível 4 = perde 4.',
];

/** Endereço da página das regras (estática, fora do app: link comum, não do roteador). */
export const LINK_REGRAS = '/regras/';
export const LINK_PUNICOES = '/regras/#punicoes';

/** Os níveis que o comissário escolhe (o valor vai para o banco, que calcula a punição). */
export type NivelTabela = '0' | '1' | '2' | '3' | '4' | '5' | 'conduta' | 'conduta_grave';

export const NIVEIS_TABELA: { id: NivelTabela; nome: string; resumo: string }[] = [
  { id: '0', nome: '0 · Sem culpa', resumo: 'Improcedente' },
  { id: '1', nome: '1 · Leve', resumo: 'Advertência' },
  { id: '2', nome: '2 · Ganho indevido', resumo: 'Perde 2 posições' },
  { id: '3', nome: '3 · Médio', resumo: '−5 PI' },
  { id: '4', nome: '4 · Grave', resumo: '−10 PI' },
  { id: '5', nome: '5 · Intencional', resumo: 'DSQ' },
  { id: 'conduta', nome: 'Conduta', resumo: 'Advertência' },
  { id: 'conduta_grave', nome: 'Conduta grave', resumo: 'Advertência e 7 dias de suspensão' },
];

/** Devolveu a posição e o ajuste só valem nos lances de pista (níveis 1 a 5). */
export function nivelDePista(n: NivelTabela | null): boolean {
  return !!n && /^[1-5]$/.test(n);
}

/** O que `previa_punicao` devolve. */
export interface PreviaPunicao {
  decisao: 'incidente_corrida' | 'advertencia' | 'penalidade' | 'dsq';
  posicoes?: number | null;
  pontos?: number | null;
  nivel_final?: number | null;
  explicacao: string;
}
