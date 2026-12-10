/**
 * Saldo das cotas do plano na tela (seção 29.2b; item 3 da fila dos planos): avisa quanto resta
 * antes de o piloto tentar criar um lobby ou contestar. Quem barra é o banco
 * (`exigir_cota_lobby`, `exigir_cota_contestacao`); aqui só o texto. Parte pura, testada em
 * `tests/cotas.test.ts`; os dados vêm de `minhas_cotas()`.
 */
import { NOME_PLANO, type Plano } from './planos';

/** Uma cota: null = sem limite no plano. */
export type Cota = { cota: number | null; usadas: number };

export type MinhasCotas = {
  /** As cotas valem para este piloto (`modulo_planos` = 1 e não é administrador). */
  valendo: boolean;
  plano: Plano;
  amistosa: Cota;
  competitiva: Cota;
  /** Competitivas por semana, públicas e privadas somadas (seção 60.6); antes da migration, não vem. */
  competitiva_semana?: Cota;
  /** Lobby privado (no paddock): cota 0 = o plano não cria; antes da migration, não vem. */
  paddock?: Cota;
  contestacao: Cota;
  /** Incidentes abertos no mês (seção 26.1); antes da migration do incidente, não vem. */
  incidente?: Cota;
};

/** `subirPlano`: o plano não inclui (cota 0); a tela convida a passar para o Piloto Plus. */
export type AvisoCota = { texto: string; esgotada: boolean; subirPlano?: boolean };

const plural = (n: number, um: string, varios: string) => (n === 1 ? um : varios);

/** Aviso da cota semanal de competitivas (públicas e privadas somadas); null = sem limite. */
function avisoCotaSemana(c: MinhasCotas): AvisoCota | null {
  if (!c.competitiva_semana || c.competitiva_semana.cota === null) return null;
  const { cota, usadas } = c.competitiva_semana;
  const resta = Math.max(cota - usadas, 0);
  if (resta === 0) {
    return {
      texto: `Você já criou ${plural(cota, 'a competitiva', `as ${cota} competitivas`)} desta semana do plano ${NOME_PLANO[c.plano]} (públicas e privadas). Na segunda-feira libera de novo.`,
      esgotada: true,
    };
  }
  return {
    texto: `Nesta semana você ainda pode criar ${resta} de ${cota} ${plural(cota, 'competitiva', 'competitivas')}, públicas e privadas somadas (plano ${NOME_PLANO[c.plano]}).`,
    esgotada: false,
  };
}

/**
 * Aviso do Criar lobby (seções 29.2b e 60.6): no lobby privado (no paddock), se o plano cria e a
 * cota semanal de competitivas; no público, também a cota do dia. A esgotada vem primeiro; null = sem limite.
 */
export function avisoCotaLobby(c: MinhasCotas, tipo: 'amistosa' | 'competitiva', privado = false): AvisoCota | null {
  if (privado && c.paddock && c.paddock.cota !== null && c.paddock.cota <= 0) {
    return { texto: 'Criar lobby no paddock é do plano Piloto Plus em diante.', esgotada: true, subirPlano: true };
  }
  const semana = tipo === 'competitiva' ? avisoCotaSemana(c) : null;
  const dia = privado ? null : avisoCotaDia(c, tipo);
  if (semana?.esgotada) return semana;
  if (dia?.esgotada) return dia;
  return semana ?? dia;
}

/** Aviso da cota do dia para um lobby público do tipo escolhido; null = sem limite. */
function avisoCotaDia(c: MinhasCotas, tipo: 'amistosa' | 'competitiva'): AvisoCota | null {
  const { cota, usadas } = c[tipo];
  if (cota === null) return null;
  const nome = (n: number) => plural(n, tipo, tipo === 'competitiva' ? 'competitivas' : 'amistosas');
  if (cota <= 0) {
    return { texto: `Criar ${tipo} pública é do plano Piloto Plus em diante.`, esgotada: true, subirPlano: true };
  }
  const resta = Math.max(cota - usadas, 0);
  if (resta === 0) {
    return {
      texto: `Você já criou ${plural(cota, `a ${nome(1)} pública`, `as ${cota} ${nome(cota)} públicas`)} de hoje do plano ${NOME_PLANO[c.plano]}. Amanhã libera de novo.`,
      esgotada: true,
    };
  }
  return {
    texto: `Hoje você ainda pode criar ${resta} de ${cota} ${nome(cota)} ${plural(cota, 'pública', 'públicas')} (plano ${NOME_PLANO[c.plano]}).`,
    esgotada: false,
  };
}

/** Aviso ao lado do "Contestar resultado"; null = sem limite. */
export function avisoCotaContestacao(c: MinhasCotas): AvisoCota | null {
  const { cota, usadas } = c.contestacao;
  if (cota === null) return null;
  if (cota <= 0) return { texto: 'Contestar resultado é do plano Piloto Plus em diante.', esgotada: true, subirPlano: true };
  const resta = Math.max(cota - usadas, 0);
  if (resta === 0) {
    return {
      texto: `Você já usou ${plural(cota, 'a contestação', `as ${cota} contestações`)} desta semana do plano ${NOME_PLANO[c.plano]}. Na segunda-feira libera de novo.`,
      esgotada: true,
    };
  }
  return {
    texto: `Você ainda tem ${resta} de ${cota} ${plural(cota, 'contestação', 'contestações')} nesta semana (plano ${NOME_PLANO[c.plano]}).`,
    esgotada: false,
  };
}

/** Aviso no "Abrir incidente"; null = sem limite (ou antes da migration). */
export function avisoCotaIncidente(c: MinhasCotas): AvisoCota | null {
  if (!c.incidente || c.incidente.cota === null) return null;
  const { cota, usadas } = c.incidente;
  if (cota <= 0) return { texto: 'Abrir incidente é do plano Piloto Plus em diante.', esgotada: true, subirPlano: true };
  const resta = Math.max(cota - usadas, 0);
  if (resta === 0) {
    return {
      texto: `Você já abriu ${plural(cota, 'o incidente', `os ${cota} incidentes`)} deste mês do plano ${NOME_PLANO[c.plano]}. No dia 1º libera de novo.`,
      esgotada: true,
    };
  }
  return {
    texto: `Você ainda pode abrir ${resta} de ${cota} ${plural(cota, 'incidente', 'incidentes')} neste mês (plano ${NOME_PLANO[c.plano]}). Incidente com culpa do outro piloto não conta.`,
    esgotada: false,
  };
}
