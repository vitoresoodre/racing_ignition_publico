import { describe, expect, it } from 'vitest';
import { apelidoDoHorario, arquetipoDoPiloto, formatarTempoPista, indiceDoMaior, numeroBr, pontosDaCurva, type RetrospectivaDados } from '../src/lib/retrospectiva';

const base: RetrospectivaDados = {
  bloqueado: false, turno: 1, psn: 'teste', corridas: 20, poles: 0, voltas: 100, dnf: 1, dsq: 0, coruja: 0,
  posicoes_ganhas: 0, pct_ganhas: 0, host: { n: 0, pos: 10, top: [] },
  pct: { corridas: 50, voltas: 50, poles: 50, pos_corridas: 10, pos_poles: 10, pos_pi: 10 },
};

describe('retrospectiva', () => {
  it('arquétipo segue a ordem das regras', () => {
    expect(arquetipoDoPiloto({ ...base, poles: 3, pct: { ...base.pct!, poles: 91 } }).nome).toBe('Caçador de pole');
    expect(arquetipoDoPiloto({ ...base, posicoes_ganhas: 16, pct_ganhas: 87 }).nome).toBe('Escalador');
    expect(arquetipoDoPiloto({ ...base, host: { n: 9 } }).nome).toBe('Anfitrião');
    expect(arquetipoDoPiloto({ ...base, coruja: 9 }).nome).toBe('Coruja');
    expect(arquetipoDoPiloto({ ...base, pct: { ...base.pct!, voltas: 90 } }).nome).toBe('Maratonista');
    expect(arquetipoDoPiloto({ ...base, dnf: 0 }).nome).toBe('Regular');
    expect(arquetipoDoPiloto({ ...base, corridas: 3 }).nome).toBe('Estreante');
    expect(arquetipoDoPiloto(base).nome).toBe('Piloto de corrida');
    expect(arquetipoDoPiloto({ ...base, vitorias: 5, pct: { ...base.pct!, vitorias: 92 } }).nome).toBe('Vencedor');
    expect(arquetipoDoPiloto({ ...base, voltas_mais_rapidas: 4, pct: { ...base.pct!, vmr: 90 } }).nome).toBe('Relâmpago');
    expect(arquetipoDoPiloto({ ...base, pista: { pista: 'Interlagos', n: 10 } }).texto)
      .toBe('10 das suas 20 corridas em Interlagos. Você conhece cada zebra.');
    expect(arquetipoDoPiloto({ ...base, semana: [1, 1, 1, 1, 2, 7, 7] }).nome).toBe('Piloto de fim de semana');
    // Limites: 3 vitórias, 4 de 10 na mesma pista e metade no fim de semana não bastam.
    expect(arquetipoDoPiloto({ ...base, vitorias: 3, pct: { ...base.pct!, vitorias: 95 } }).nome).toBe('Piloto de corrida');
    expect(arquetipoDoPiloto({ ...base, corridas: 10, pista: { pista: 'Spa', n: 4 } }).nome).toBe('Piloto de corrida');
    expect(arquetipoDoPiloto({ ...base, semana: [2, 2, 2, 2, 2, 5, 5] }).nome).toBe('Piloto de corrida');
    // Vitória conta antes da pole; pole antes da volta mais rápida; anfitrião antes do especialista.
    expect(arquetipoDoPiloto({ ...base, vitorias: 5, poles: 3, pct: { ...base.pct!, vitorias: 92, poles: 91 } }).nome).toBe('Vencedor');
    expect(arquetipoDoPiloto({ ...base, poles: 3, voltas_mais_rapidas: 4, pct: { ...base.pct!, poles: 91, vmr: 90 } }).nome).toBe('Caçador de pole');
    expect(arquetipoDoPiloto({ ...base, host: { n: 9 }, pista: { pista: 'Spa', n: 15 } }).nome).toBe('Anfitrião');
    expect(arquetipoDoPiloto({ ...base, coruja: 9, semana: [0, 0, 0, 0, 0, 10, 10] }).nome).toBe('Coruja');
    // Pole conta antes do escalador.
    expect(arquetipoDoPiloto({ ...base, poles: 3, pct: { ...base.pct!, poles: 91 }, posicoes_ganhas: 16, pct_ganhas: 87 }).nome).toBe('Caçador de pole');
  });

  it('horário, tempo e números', () => {
    expect(apelidoDoHorario(20)).toBe('Piloto da noite');
    expect(apelidoDoHorario(0)).toBe('Piloto da madrugada');
    expect(apelidoDoHorario(10)).toBe('Piloto da manhã');
    expect(formatarTempoPista(911)).toEqual({ horas: 15, minutos: 11 });
    expect(indiceDoMaior([6, 4, 1, 3, 2, 7, 6])).toBe(5);
    expect(indiceDoMaior([0, 0])).toBe(-1);
    expect(numeroBr(260.56, 2, true)).toBe('+260,56');
    expect(numeroBr(11247)).toBe('11.247');
  });

  it('curva do PI cabe no quadro', () => {
    const { pontos, lo, hi } = pontosDaCurva([1372.5, 1322.5, 1680.2, 1633.06], 300, 150);
    expect(lo).toBe(1300);
    expect(hi).toBe(1800);
    expect(pontos[0].x).toBe(4);
    expect(pontos[3].x).toBe(260);
    for (const p of pontos) { expect(p.y).toBeGreaterThanOrEqual(22); expect(p.y).toBeLessThanOrEqual(140); }
  });
});
