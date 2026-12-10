import { describe, expect, it } from 'vitest';
import { avisoCotaContestacao, avisoCotaIncidente, avisoCotaLobby, type MinhasCotas } from '../src/lib/cotas';

const base = (m: Partial<MinhasCotas>): MinhasCotas => ({
  valendo: true,
  plano: 'piloto',
  amistosa: { cota: 1, usadas: 0 },
  competitiva: { cota: 1, usadas: 0 },
  contestacao: { cota: 0, usadas: 0 },
  ...m,
});

describe('aviso da cota do lobby', () => {
  it('mostra quanto resta', () => {
    expect(avisoCotaLobby(base({ plano: 'plus', competitiva: { cota: 2, usadas: 1 } }), 'competitiva'))
      .toEqual({ texto: 'Hoje você ainda pode criar 1 de 2 competitivas públicas (plano Piloto Plus).', esgotada: false });
    expect(avisoCotaLobby(base({}), 'amistosa')?.texto).toBe('Hoje você ainda pode criar 1 de 1 amistosa pública (plano Piloto).');
  });

  it('avisa quando acabou', () => {
    expect(avisoCotaLobby(base({ amistosa: { cota: 1, usadas: 1 } }), 'amistosa'))
      .toEqual({ texto: 'Você já criou a amistosa pública de hoje do plano Piloto. Amanhã libera de novo.', esgotada: true });
    expect(avisoCotaLobby(base({ plano: 'plus', competitiva: { cota: 2, usadas: 3 } }), 'competitiva')?.texto)
      .toBe('Você já criou as 2 competitivas públicas de hoje do plano Piloto Plus. Amanhã libera de novo.');
  });

  it('cota zero e sem limite', () => {
    expect(avisoCotaLobby(base({ competitiva: { cota: 0, usadas: 0 } }), 'competitiva')?.esgotada).toBe(true);
    expect(avisoCotaLobby(base({ plano: 'elite', competitiva: { cota: null, usadas: 5 } }), 'competitiva')).toBeNull();
  });
});

describe('aviso da cota do lobby privado e da semana (seção 60.6)', () => {
  it('Piloto não cria no paddock; no público, a cota do dia continua', () => {
    const piloto = base({ paddock: { cota: 0, usadas: 0 } });
    expect(avisoCotaLobby(piloto, 'amistosa', true))
      .toEqual({ texto: 'Criar lobby no paddock é do plano Piloto Plus em diante.', esgotada: true, subirPlano: true });
    expect(avisoCotaLobby(piloto, 'amistosa')?.texto).toBe('Hoje você ainda pode criar 1 de 1 amistosa pública (plano Piloto).');
  });

  it('Plus: 2 competitivas por semana somando público e privado; amistosa sem limite', () => {
    const plus = (usadas: number) => base({
      plano: 'plus', amistosa: { cota: null, usadas: 0 }, competitiva: { cota: null, usadas: 0 },
      competitiva_semana: { cota: 2, usadas }, paddock: { cota: null, usadas: 0 },
    });
    expect(avisoCotaLobby(plus(1), 'competitiva', true))
      .toEqual({ texto: 'Nesta semana você ainda pode criar 1 de 2 competitivas, públicas e privadas somadas (plano Piloto Plus).', esgotada: false });
    expect(avisoCotaLobby(plus(2), 'competitiva')?.texto)
      .toBe('Você já criou as 2 competitivas desta semana do plano Piloto Plus (públicas e privadas). Na segunda-feira libera de novo.');
    expect(avisoCotaLobby(plus(2), 'amistosa', true)).toBeNull();
  });

  it('a esgotada vem primeiro: dia acabou com saldo na semana', () => {
    const c = base({ competitiva: { cota: 1, usadas: 1 }, competitiva_semana: { cota: 2, usadas: 1 } });
    expect(avisoCotaLobby(c, 'competitiva')?.esgotada).toBe(true);
    expect(avisoCotaLobby(c, 'competitiva', true)?.esgotada).toBe(false);
  });
});

describe('aviso da cota de contestação', () => {
  it('Piloto não contesta; Elite mostra o saldo; acabou', () => {
    expect(avisoCotaContestacao(base({}))?.texto).toBe('Contestar resultado é do plano Piloto Plus em diante.');
    expect(avisoCotaContestacao(base({ plano: 'elite', contestacao: { cota: 3, usadas: 1 } }))?.texto)
      .toBe('Você ainda tem 2 de 3 contestações nesta semana (plano Piloto Elite).');
    expect(avisoCotaContestacao(base({ plano: 'plus', contestacao: { cota: 1, usadas: 1 } })))
      .toEqual({ texto: 'Você já usou a contestação desta semana do plano Piloto Plus. Na segunda-feira libera de novo.', esgotada: true });
    expect(avisoCotaContestacao(base({ contestacao: { cota: null, usadas: 0 } }))).toBeNull();
  });
});

describe('aviso da cota de incidente', () => {
  it('saldo do mês, esgotada e sem a informação', () => {
    expect(avisoCotaIncidente(base({ incidente: { cota: 3, usadas: 1 }, plano: 'plus' }))?.texto)
      .toBe('Você ainda pode abrir 2 de 3 incidentes neste mês (plano Piloto Plus). Incidente com culpa do outro piloto não conta.');
    expect(avisoCotaIncidente(base({ incidente: { cota: 1, usadas: 1 } })))
      .toEqual({ texto: 'Você já abriu o incidente deste mês do plano Piloto. No dia 1º libera de novo.', esgotada: true });
    expect(avisoCotaIncidente(base({}))).toBeNull();
    expect(avisoCotaIncidente(base({ incidente: { cota: 0, usadas: 0 } })))
      .toEqual({ texto: 'Abrir incidente é do plano Piloto Plus em diante.', esgotada: true, subirPlano: true });
  });
});
