import { describe, expect, it } from 'vitest';
import { formatarPontosTime, pontosDaPosicao, pontuarTimes, type ChegadaPiloto } from '../src/lib/times';

// Exemplo da seção 35.5: 7 terminaram; dupla 1º e 6º, trio 2º, 4º e 7º.
const fin = (pilotoId: string, posicao: number): ChegadaPiloto => ({ pilotoId, posicao, status: 'FIN' });

describe('pontosDaPosicao', () => {
  it('vai de 25 (1º) a 0 (último) entre os que terminaram', () => {
    expect(pontosDaPosicao(1, 7)).toBe(25);
    expect(pontosDaPosicao(7, 7)).toBe(0);
    expect(pontosDaPosicao(4, 7)).toBeCloseTo(12.5, 5);
  });
  it('com um só que terminou, 25', () => {
    expect(pontosDaPosicao(1, 1)).toBe(25);
  });
});

describe('pontuarTimes', () => {
  const resultado = ['a', 'b', 'c', 'd', 'e', 'f', 'g'].map((id, i) => fin(id, i + 1));

  it('exemplo da especificação: dupla 29,17 e trio 22,22', () => {
    const times = pontuarTimes(resultado, [
      { pilotoId: 'a', time: 1 }, { pilotoId: 'f', time: 1 },
      { pilotoId: 'b', time: 2 }, { pilotoId: 'd', time: 2 }, { pilotoId: 'g', time: 2 },
      { pilotoId: 'c', time: 3 }, { pilotoId: 'e', time: 3 },
    ]);
    expect(times.map((t) => t.time)).toEqual([1, 3, 2]);
    expect(formatarPontosTime(times[0].pontos)).toBe('29,17');
    // c (3º) + e (5º) = 16,67 + 8,33 = 25
    expect(times[1].pontos).toBeCloseTo(25, 5);
    expect(formatarPontosTime(times[2].pontos)).toBe('22,22');
  });

  it('DNF, DSQ e quem não aparece no resultado valem 0', () => {
    const r: ChegadaPiloto[] = [fin('a', 1), fin('b', 2), fin('c', 3),
      { pilotoId: 'd', posicao: null, status: 'DNF' }, { pilotoId: 'e', posicao: null, status: 'DSQ' }];
    const times = pontuarTimes(r, [
      { pilotoId: 'a', time: 1 }, { pilotoId: 'd', time: 1 },
      { pilotoId: 'b', time: 2 }, { pilotoId: 'e', time: 2 },
      { pilotoId: 'c', time: 3 }, { pilotoId: 'x', time: 3 },
    ]);
    expect(times.map((t) => [t.time, t.pontos])).toEqual([[1, 25], [2, 12.5], [3, 0]]);
    expect(times[2].pilotos.find((p) => p.pilotoId === 'x')).toEqual({ pilotoId: 'x', posicao: null, pontos: 0 });
  });

  it('trio: quem caiu vale 0 na média', () => {
    const times = pontuarTimes([fin('a', 1), fin('b', 2), fin('c', 3)], [
      { pilotoId: 'a', time: 1 }, { pilotoId: 'b', time: 1 }, { pilotoId: 'z', time: 1 },
    ]);
    // (25 + 12,5 + 0) ÷ 3 × 2 = 25
    expect(times[0].pontos).toBeCloseTo(25, 5);
  });

  it('desempate pelo melhor piloto', () => {
    // 5 terminaram: a 25, b 18,75, c 12,5, d 6,25, e 0. Times (a, e) = 25 e (b, d) = 25.
    const r = ['a', 'b', 'c', 'd', 'e'].map((id, i) => fin(id, i + 1));
    const times = pontuarTimes(r, [
      { pilotoId: 'b', time: 1 }, { pilotoId: 'd', time: 1 },
      { pilotoId: 'a', time: 2 }, { pilotoId: 'e', time: 2 },
    ]);
    expect(times.map((t) => t.time)).toEqual([2, 1]);
    expect(times[0].melhorPosicao).toBe(1);
  });

  it('pilotos sem conta e sem time contam no N', () => {
    const r: ChegadaPiloto[] = [{ pilotoId: null, posicao: 1, status: 'FIN' }, fin('a', 2), fin('b', 3)];
    const times = pontuarTimes(r, [{ pilotoId: 'a', time: 1 }, { pilotoId: 'b', time: 1 }]);
    expect(times[0].pontos).toBeCloseTo(12.5, 5);
  });
});
