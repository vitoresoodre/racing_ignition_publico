import type { Piloto } from './tipos';

/**
 * Telas de novidade genéricas (seção 6.2): cada uma tem uma chave (gravada em
 * `piloto.novidades_vistas` por `marcar_novidade_vista`) e a data de publicação. Conta criada
 * depois dela não vê a tela (a novidade já é o normal para quem chegou depois).
 */
export interface Novidade {
  chave: string;
  desde: string;
}

/** Escolher pista com o traçado e os traçados novos (seção 66). */
export const NOVIDADE_TRACADOS: Novidade = { chave: 'tracados_2026_11', desde: '2026-11-02T12:00:00-03:00' };

/** O piloto ainda não fechou a tela desta novidade e já tinha conta quando ela saiu. */
export function precisaNovidade(piloto: Pick<Piloto, 'criado_em' | 'novidades_vistas'> | null, n: Novidade): boolean {
  if (!piloto) return false;
  if (piloto.novidades_vistas?.[n.chave]) return false;
  return new Date(piloto.criado_em).getTime() < new Date(n.desde).getTime();
}

/** Fim do Turno 1 (05/11): parabéns a todos, os números do turno e os troféus. */
export const NOVIDADE_FIM_TURNO_1: Novidade = { chave: 'fim_turno_1', desde: '2026-11-05T00:00:00-03:00' };

/** A retrospectiva do Turno 1 (seção 69.3), para quem correu: aberta a todos os planos. */
export const NOVIDADE_RETROSPECTIVA_1: Novidade = { chave: 'retrospectiva_turno_1', desde: '2026-11-05T00:00:00-03:00' };

/** Números do Turno 1, conferidos no banco no fechamento (competitivas publicadas, largadas sem DNS, ranking). */
export const NUMEROS_TURNO_1 = { competitivas: 79, largadas: 943, pilotos: 86 } as const;

/** Chamada para a Copa GOJIRA (campeonato do Judite racing team): todos do GT7, até as inscrições fecharem. */
export const NOVIDADE_COPA_GOJIRA: Novidade = { chave: 'copa_gojira', desde: '2026-11-09T12:00:00-03:00' };

/** Copa GOJIRA com o novo horário das 20:00 (seção 38.16): a mesma chamada de novo, para todos, até as inscrições fecharem. */
export const NOVIDADE_COPA_GOJIRA_HORARIO: Novidade = { chave: 'copa_gojira_horario', desde: '2026-11-10T08:00:00-03:00' };

/**
 * Copa GOJIRA, "ainda tem vaga" (11/11): a chamada com a Carta Gojira, para quem não se inscreveu.
 * Autorizada pelo Vitor em 11/11 depois da prévia (/admin/previa-copa-gojira) e do aviso de teste.
 */
export const NOVIDADE_COPA_GOJIRA_VAGAS: Novidade = { chave: 'copa_gojira_vagas', desde: '2026-11-11T00:00:00-03:00' };

/** Copa GOJIRA, o grid de cada titular (Ouro 21h ou Prata 20h) e as 4 etapas, depois do fechamento (14/11). */
export const NOVIDADE_COPA_GOJIRA_GRID: Novidade = { chave: 'copa_gojira_grid', desde: '2026-11-14T00:00:00-03:00' };

/** Exposição das pinturas da Copa GOJIRA (seção 79): todos, uma vez, enquanto a votação estiver aberta. */
export const NOVIDADE_PINTURAS: Novidade = { chave: 'pinturas_copa_gojira', desde: '2026-11-16T00:00:00-03:00' };
/** O campeonato da exposição do aviso (Copa GOJIRA). */
export const PINTURAS_CAMPEONATO = '785d7e23-ba86-427a-a094-e99d9ebcb3e3';

/** Micro tutorial do puxar para atualizar (seção 77, v2.71.0): todos, uma vez. */
export const TUTORIAL_PUXAR: Novidade = { chave: 'puxar_atualizar', desde: '2026-11-14T00:00:00-03:00' };

/** Chamada do evento VICE CITY BABY (seções 42.8 e 42.9): todos, da publicação até o fim do evento. */
export const NOVIDADE_VICE_CITY: Novidade = { chave: 'vice_city_baby', desde: '2026-11-10T00:00:00-03:00' };
/** Fim do evento (largada até 19/11, 23:59 de Brasília): depois disso a tela some. */
export const VICE_CITY_ATE = '2026-11-20T02:59:59Z';
