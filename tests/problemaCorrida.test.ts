import { describe, expect, it } from 'vitest';
import { opcaoPista, opcaoResultado } from '../src/lib/problemaCorrida';

const res = { competitiva: true, publicado: true, souHost: false, noResultado: true, temAberta: false, agora: 100, prazo: 200 };
const pista = { noGrid: true, agora: 100, largada: 50, prazo: 200, meus: 0, max: 2 };

describe('relatar um problema: no lançamento do resultado', () => {
  it('vale para quem está no resultado, dentro do prazo', () => {
    expect(opcaoResultado(res)).toEqual({ pode: true, motivo: null });
  });
  it('explica por que não vale', () => {
    expect(opcaoResultado({ ...res, competitiva: false }).motivo).toMatch(/competitiva/);
    expect(opcaoResultado({ ...res, publicado: false, prazo: null }).motivo).toBe('O resultado ainda não foi publicado.');
    expect(opcaoResultado({ ...res, souHost: true }).motivo).toMatch(/host/);
    expect(opcaoResultado({ ...res, noResultado: false }).motivo).toMatch(/não está no resultado/);
    expect(opcaoResultado({ ...res, agora: 300 }).motivo).toMatch(/prazo/);
    expect(opcaoResultado({ ...res, temAberta: true }).motivo).toMatch(/já tem/);
  });
});

describe('relatar um problema: com um piloto na pista', () => {
  it('vale para quem estava no grid, depois do início e dentro do prazo', () => {
    expect(opcaoPista(pista)).toEqual({ pode: true, motivo: null });
  });
  it('explica por que não vale', () => {
    expect(opcaoPista({ ...pista, noGrid: false }).motivo).toMatch(/grid/);
    expect(opcaoPista({ ...pista, agora: 10 }).motivo).toMatch(/depois do início/);
    expect(opcaoPista({ ...pista, agora: 300 }).motivo).toMatch(/prazo/);
    expect(opcaoPista({ ...pista, meus: 2 }).motivo).toBe('Você já abriu os 2 incidentes desta corrida.');
  });
});
