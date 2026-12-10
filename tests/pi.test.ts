import { describe, expect, it } from 'vitest';
import {
  arredondar2,
  bonusDasPosicoes,
  bonusDeSuperacao,
  calcularCorrida,
  calcularSoDns,
  cortesDecil,
  divisaoComMargem,
  divisaoPorFaixa,
  divisaoPorPosicao,
  divisoesPorDecil,
  expectativa,
  fatorDoGrid,
  parametrosDoBanco,
  pontosPorPosicao,
  PARAMETROS_CALCULO_5,
  PARAMETROS_PADRAO,
  reinicioSuave,
  type EstadoPiloto,
  type ParametrosPI,
  type Participante,
  type PilotoNoFechamento,
  type StatusResultado,
} from '../supabase/functions/_shared/pi.ts';

/** Modelo antigo (Elo em pares, divisão por faixa com margem): os testes de antes de 05/10 rodam nele. */
const P: ParametrosPI = { ...PARAMETROS_PADRAO, modoDivisao: 0, modoPontos: 0 };
/** Elo com a divisão por turno (seção 30). */
const P1: ParametrosPI = { ...PARAMETROS_PADRAO, modoDivisao: 1, modoPontos: 0 };
/** Pontos de 25 a 0 com DNF e DSQ na ordem (seção 31, cálculo 3.x). */
const PP: ParametrosPI = { ...PARAMETROS_PADRAO, modoDivisao: 1, modoPontos: 1 };
/** Modelo de hoje: 25 a 0 só entre quem terminou; DNF e DSQ −15 (seção 32, cálculo 4.0). */
const P4: ParametrosPI = { ...PARAMETROS_PADRAO, modoDivisao: 1, modoPontos: 2 };

function estabelecido(pi: number): EstadoPiloto {
  return { pi, corridasCompetitivas: 20, statusPi: 'estabelecido', divisao: divisaoPorFaixa(pi, P), faltas: 0 };
}

function provisorio(pi: number, corridas = 0): EstadoPiloto {
  return { pi, corridasCompetitivas: corridas, statusPi: 'provisorio', divisao: null, faltas: 0 };
}

function piloto(id: string, status: StatusResultado, posicao: number | null, estado: EstadoPiloto): Participante {
  return { pilotoId: id, status, posicao, estado };
}

function porId(participantes: Participante[], p: ParametrosPI = P) {
  return Object.fromEntries(calcularCorrida(participantes, p).map((v) => [v.pilotoId, v]));
}

describe('expectativa', () => {
  it('1600 × 1400 ≈ 0,76 (seção 10.3)', () => {
    expect(expectativa(1600, 1400)).toBeCloseTo(0.76, 2);
  });
});

describe('exemplo 11.1 — zebra, 4 estabelecidos, K = 32', () => {
  const r = porId([
    piloto('Lucas', 'FIN', 1, estabelecido(1200)),
    piloto('Pedro', 'FIN', 2, estabelecido(1400)),
    piloto('Carlos', 'FIN', 3, estabelecido(1600)),
    piloto('Joao', 'FIN', 4, estabelecido(1800)),
  ]);

  it('médias', () => {
    expect(r.Lucas.mediaConfrontos).toBeCloseTo(0.879, 3);
    expect(r.Pedro.mediaConfrontos).toBeCloseTo(0.303, 3);
    expect(r.Carlos.mediaConfrontos).toBeCloseTo(-0.303, 3);
    expect(r.Joao.mediaConfrontos).toBeCloseTo(-0.879, 3);
  });

  it('variações e PI depois', () => {
    expect(r.Lucas.deltaTotal).toBe(28.14);
    expect(r.Pedro.deltaTotal).toBe(9.7);
    expect(r.Carlos.deltaTotal).toBe(-9.7);
    expect(r.Joao.deltaTotal).toBe(-28.14);
    expect(r.Lucas.estadoDepois.pi).toBe(1228.14);
    expect(r.Pedro.estadoDepois.pi).toBe(1409.7);
    expect(r.Carlos.estadoDepois.pi).toBe(1590.3);
    expect(r.Joao.estadoDepois.pi).toBe(1771.86);
  });
});

describe('exemplo 11.2 — DNF, DSQ e DNS, todos 1500 estabelecidos', () => {
  const r = porId([
    piloto('A', 'FIN', 1, estabelecido(1500)),
    piloto('B', 'FIN', 2, estabelecido(1500)),
    piloto('C', 'FIN', 3, estabelecido(1500)),
    piloto('D', 'FIN', 4, estabelecido(1500)),
    piloto('E', 'DNF', null, estabelecido(1500)),
    piloto('F', 'DSQ', null, estabelecido(1500)),
    piloto('G', 'DNS', null, estabelecido(1500)),
  ]);

  it.each([
    ['A', 0.5, 16, 0, 16],
    ['B', 0.3, 9.6, 0, 9.6],
    ['C', 0.1, 3.2, 0, 3.2],
    ['D', -0.1, -3.2, 0, -3.2],
    ['E', -0.3, -9.6, -3, -12.6],
    ['F', -0.5, -16, -10, -26],
  ])('%s: média %s, confrontos %s, penalidade %s, total %s', (id, media, confrontos, penalidade, total) => {
    expect(r[id].mediaConfrontos).toBeCloseTo(media, 10);
    expect(r[id].deltaConfrontos).toBe(confrontos);
    expect(r[id].penalidade).toBe(penalidade);
    expect(r[id].deltaTotal).toBe(total);
  });

  it('DNS: só −2, fora dos confrontos, conta falta e não conta corrida', () => {
    expect(r.G.kUsado).toBeNull();
    expect(r.G.mediaConfrontos).toBeNull();
    expect(r.G.deltaTotal).toBe(-2);
    expect(r.G.estadoDepois.faltas).toBe(1);
    expect(r.G.estadoDepois.corridasCompetitivas).toBe(20);
  });

  it('quem correu soma uma corrida', () => {
    expect(r.A.estadoDepois.corridasCompetitivas).toBe(21);
    expect(r.F.estadoDepois.corridasCompetitivas).toBe(21);
  });
});

describe('empates e pesos', () => {
  it('dois DNF com o mesmo PI se anulam', () => {
    const r = porId([
      piloto('X', 'DNF', null, estabelecido(1500)),
      piloto('Y', 'DNF', null, estabelecido(1500)),
    ]);
    expect(r.X.deltaConfrontos).toBe(0);
    expect(r.X.deltaTotal).toBe(-3);
  });

  it('estabelecido pesa 0,5 contra provisório; provisório usa K 64', () => {
    // Chegada: C, A, B — todos 1500. A e C estabelecidos, B provisório.
    const r = porId([
      piloto('C', 'FIN', 1, estabelecido(1500)),
      piloto('A', 'FIN', 2, estabelecido(1500)),
      piloto('B', 'FIN', 3, provisorio(1500)),
    ]);
    // A: (1 × −0,5 + 0,5 × +0,5) / 1,5 = −0,1667 → × 32
    expect(r.A.mediaConfrontos).toBeCloseTo(-1 / 6, 10);
    expect(r.A.deltaTotal).toBe(-5.33);
    // B: provisório, peso 1 contra todos: −0,5 × 64
    expect(r.B.kUsado).toBe(64);
    expect(r.B.deltaTotal).toBe(-32);
    // C: (0,5 + 0,5 × 0,5) / 1,5 = 0,5 → × 32
    expect(r.C.deltaTotal).toBe(16);
  });
});

describe('provisório → estabelecido', () => {
  it('na 8ª competitiva vira estabelecido, com K 64 nessa corrida e divisão pela faixa', () => {
    const r = porId([
      piloto('Novo', 'FIN', 1, provisorio(1500, 7)),
      piloto('Outro', 'FIN', 2, provisorio(1500, 0)),
    ]);
    expect(r.Novo.kUsado).toBe(64);
    expect(r.Novo.deltaTotal).toBe(32);
    expect(r.Novo.estadoDepois).toMatchObject({ corridasCompetitivas: 8, statusPi: 'estabelecido', divisao: 'chama', pi: 1532 });
    expect(r.Outro.estadoDepois).toMatchObject({ corridasCompetitivas: 1, statusPi: 'provisorio', divisao: null });
  });

  it('DNS não conta para virar estabelecido', () => {
    const [v] = calcularSoDns([piloto('Faltou', 'DNS', null, provisorio(1500, 7))], P);
    expect(v.estadoDepois).toMatchObject({ corridasCompetitivas: 7, statusPi: 'provisorio', faltas: 1, pi: 1498 });
  });
});

describe('divisões (modelo por faixa, modo_divisao = 0)', () => {
  it('faixas sem buracos para PI decimal', () => {
    expect(divisaoPorFaixa(1399.99, P)).toBe('faisca');
    expect(divisaoPorFaixa(1400, P)).toBe('chama');
    expect(divisaoPorFaixa(1599.99, P)).toBe('chama');
    expect(divisaoPorFaixa(1600, P)).toBe('combustao');
    expect(divisaoPorFaixa(1800, P)).toBe('ignicao');
  });

  it('sobe ao atingir o limite', () => {
    expect(divisaoComMargem(1600, 'chama', P)).toBe('combustao');
  });

  it('só desce 20 abaixo do limite (Combustão volta a Chama abaixo de 1580)', () => {
    expect(divisaoComMargem(1590, 'combustao', P)).toBe('combustao');
    expect(divisaoComMargem(1580, 'combustao', P)).toBe('combustao');
    expect(divisaoComMargem(1579.99, 'combustao', P)).toBe('chama');
  });

  it('queda grande desce respeitando a margem da divisão de destino', () => {
    expect(divisaoComMargem(1390, 'combustao', P)).toBe('chama');
    expect(divisaoComMargem(1379, 'combustao', P)).toBe('faisca');
  });
});

describe('só DNS (competitiva que virou amistosa)', () => {
  it('retorna apenas os DNS', () => {
    const r = calcularSoDns([
      piloto('A', 'FIN', 1, estabelecido(1500)),
      piloto('B', 'DNS', null, estabelecido(1500)),
    ], P);
    expect(r.map((v) => v.pilotoId)).toEqual(['B']);
    expect(r[0].deltaTotal).toBe(-2);
  });
});

describe('validação', () => {
  it('FIN sem posição é erro', () => {
    expect(() => calcularCorrida([piloto('A', 'FIN', null, estabelecido(1500))])).toThrow();
  });

  it('piloto repetido é erro', () => {
    expect(() =>
      calcularCorrida([piloto('A', 'FIN', 1, estabelecido(1500)), piloto('A', 'FIN', 2, estabelecido(1500))]),
    ).toThrow();
  });
});

describe('arredondamento', () => {
  it('2 casas, metade para longe do zero, sem −0', () => {
    expect(arredondar2(9.7037)).toBe(9.7);
    expect(arredondar2(-5.3333)).toBe(-5.33);
    expect(arredondar2(0.005)).toBe(0.01);
    expect(arredondar2(-0.005)).toBe(-0.01);
    expect(Object.is(arredondar2(-0.001), 0)).toBe(true);
  });
});

describe('modo_divisao = 1: a corrida não mexe na divisão (seção 30)', () => {
  it('estabelecido mantém a divisão mesmo passando do limite da faixa', () => {
    const r = porId([
      piloto('A', 'FIN', 1, { ...estabelecido(1795), divisao: 'chama' }),
      piloto('B', 'FIN', 2, estabelecido(1795)),
    ], P1);
    expect(r.A.estadoDepois.pi).toBe(1811);
    expect(r.A.estadoDepois.divisao).toBe('chama');
  });

  it('ao virar estabelecido não ganha divisão; o K 64 vale na 8ª', () => {
    const r = porId([
      piloto('Novo', 'FIN', 1, provisorio(1500, 7)),
      piloto('Outro', 'FIN', 2, provisorio(1500, 0)),
    ], P1);
    expect(r.Novo.kUsado).toBe(64);
    expect(r.Novo.estadoDepois).toMatchObject({ corridasCompetitivas: 8, statusPi: 'estabelecido', divisao: null, pi: 1532 });
    expect(r.Outro.estadoDepois).toMatchObject({ corridasCompetitivas: 1, statusPi: 'provisorio', divisao: null });
  });

  it('provisório que já ganhou divisão num fechamento continua com ela', () => {
    const r = porId([
      piloto('A', 'FIN', 2, { ...provisorio(1300, 2), divisao: 'ignicao' }),
      piloto('B', 'FIN', 1, provisorio(1300, 2)),
    ], P1);
    expect(r.A.estadoDepois).toMatchObject({ statusPi: 'provisorio', divisao: 'ignicao', pi: 1268 });
  });

  it('exemplos da seção 11 não mudam com o modo', () => {
    const r = porId([
      piloto('Lucas', 'FIN', 1, estabelecido(1200)),
      piloto('Pedro', 'FIN', 2, estabelecido(1400)),
      piloto('Carlos', 'FIN', 3, estabelecido(1600)),
      piloto('Joao', 'FIN', 4, estabelecido(1800)),
    ], P1);
    expect(r.Lucas.deltaTotal).toBe(28.14);
    expect(r.Joao.deltaTotal).toBe(-28.14);
  });
});

describe('reinício suave (seção 30)', () => {
  it.each([
    [1700, 1500], [1500, 1400], [1350, 1325], [1300, 1300], [1250, 1275], [1555.07, 1427.54], [1233.33, 1266.67],
  ])('%s → %s (PI inicial 1300, compressão 0,5)', (antes, depois) => {
    expect(reinicioSuave(antes, P1)).toBe(depois);
  });

  it('mantém a ordem', () => {
    const pis = [1812.4, 1700, 1655.55, 1500, 1300.01, 1300, 1299.99, 1100];
    const depois = pis.map((x) => reinicioSuave(x, P1));
    expect([...depois].sort((a, b) => b - a)).toEqual(depois);
  });

  it('compressão 1 desliga; 0 zera todos no PI inicial', () => {
    expect(reinicioSuave(1712.34, { ...P1, turnoCompressao: 1 })).toBe(1712.34);
    expect(reinicioSuave(1712.34, { ...P1, turnoCompressao: 0 })).toBe(1300);
    expect(reinicioSuave(1100, { ...P1, turnoCompressao: 0 })).toBe(1300);
  });
});

describe('fechamento do turno: divisões por decil (seção 30)', () => {
  const contar = (total: number) => {
    const n = { ignicao: 0, combustao: 0, chama: 0, faisca: 0 };
    for (let i = 1; i <= total; i++) n[divisaoPorPosicao(i, total, P1)]++;
    return n;
  };

  it('10 pilotos: 1 / 2 / 3 / 4', () => {
    expect(cortesDecil(10, P1)).toEqual([1, 3, 6]);
    expect(contar(10)).toEqual({ ignicao: 1, combustao: 2, chama: 3, faisca: 4 });
  });

  it('100 pilotos: 10 / 20 / 30 / 40', () => {
    expect(contar(100)).toEqual({ ignicao: 10, combustao: 20, chama: 30, faisca: 40 });
  });

  it('29 pilotos: arredonda para o mais próximo', () => {
    // 2,9 → 3 · 8,7 → 9 · 17,4 → 17
    expect(cortesDecil(29, P1)).toEqual([3, 9, 17]);
    expect(contar(29)).toEqual({ ignicao: 3, combustao: 6, chama: 8, faisca: 12 });
  });

  it('5 pilotos: metade arredonda para cima (0,5 → 1; 1,5 → 2)', () => {
    expect(cortesDecil(5, P1)).toEqual([1, 2, 3]);
  });

  it('4 pilotos: pelo menos 1 em cada divisão', () => {
    expect(contar(4)).toEqual({ ignicao: 1, combustao: 1, chama: 1, faisca: 1 });
  });

  it.each([[6], [7], [8], [9], [11], [15]])('%s pilotos: todas as divisões com alguém', (total) => {
    const n = contar(total);
    expect(Math.min(...Object.values(n))).toBeGreaterThanOrEqual(1);
    expect(n.ignicao + n.combustao + n.chama + n.faisca).toBe(total);
  });

  it('1, 2 e 3 pilotos: sem garantia, vale o arredondamento', () => {
    expect([1].map((i) => divisaoPorPosicao(i, 1, P1))).toEqual(['chama']);
    expect([1, 2].map((i) => divisaoPorPosicao(i, 2, P1))).toEqual(['combustao', 'faisca']);
    expect([1, 2, 3].map((i) => divisaoPorPosicao(i, 3, P1))).toEqual(['combustao', 'chama', 'faisca']);
  });

  it('ninguém no ranking: lista vazia', () => {
    expect(divisoesPorDecil([], P1)).toEqual([]);
  });

  const x = (pilotoId: string, pi: number, corridasNoTurno = 1, resultadoMedio: number | null = 0.5, piDesde = 0): PilotoNoFechamento =>
    ({ pilotoId, pi, corridasNoTurno, resultadoMedio, piDesde });

  it('ordem pelo PI, com posição, decil e Top X%', () => {
    const r = divisoesPorDecil([x('c', 1400), x('a', 1600), x('d', 1300), x('b', 1500)], P1);
    expect(r.map((c) => [c.pilotoId, c.posicao, c.decil, c.percentual, c.divisao])).toEqual([
      ['a', 1, 3, 25, 'ignicao'],
      ['b', 2, 5, 50, 'combustao'],
      ['c', 3, 8, 75, 'chama'],
      ['d', 4, 10, 100, 'faisca'],
    ]);
  });

  it('desempate a: mais corridas no turno', () => {
    const r = divisoesPorDecil([x('a', 1500, 2), x('b', 1500, 5)], P1);
    expect(r.map((c) => c.pilotoId)).toEqual(['b', 'a']);
  });

  it('desempate b: melhor resultado médio (menor); sem corrida no turno fica atrás', () => {
    const r = divisoesPorDecil([x('a', 1500, 2, 0.6), x('b', 1500, 2, 0.25), x('c', 1500, 2, null)], P1);
    expect(r.map((c) => c.pilotoId)).toEqual(['b', 'a', 'c']);
  });

  it('desempate c: quem chegou antes ao PI', () => {
    const r = divisoesPorDecil([x('a', 1500, 2, 0.5, 2000), x('b', 1500, 2, 0.5, 1000)], P1);
    expect(r.map((c) => c.pilotoId)).toEqual(['b', 'a']);
  });

  it('empate no corte: o desempate decide quem sobe', () => {
    // 10 pilotos, os dois primeiros com o mesmo PI: só 1 vai para a Ignição.
    const lista = [x('a', 1600, 3), x('b', 1600, 4), ...Array.from({ length: 8 }, (_, i) => x('z' + i, 1500 - i))];
    const r = divisoesPorDecil(lista, P1);
    expect(r[0]).toMatchObject({ pilotoId: 'b', divisao: 'ignicao' });
    expect(r[1]).toMatchObject({ pilotoId: 'a', divisao: 'combustao' });
  });
});

describe('pontos de 25 a 0 por posição (seção 31, modo 1)', () => {
  const porIdPP = (participantes: Participante[]) => porId(participantes, PP);

  it('exemplo 31.1: 9 terminaram, de 25 a 0 de 3,125 em 3,125', () => {
    const ids = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I'];
    const r = porIdPP(ids.map((id, i) => piloto(id, 'FIN', i + 1, estabelecido(1300))));
    expect(ids.map((id) => r[id].deltaTotal)).toEqual([25, 21.88, 18.75, 15.63, 12.5, 9.38, 6.25, 3.13, 0]);
    expect(r.A.estadoDepois.pi).toBe(1325);
    expect(r.I.estadoDepois.pi).toBe(1300);
    expect(r.A.kUsado).toBeNull();
    expect(r.A.penalidade).toBe(0);
  });

  it('exemplo 31.2: DNF e DSQ sem negativo; empatados dividem as posições; DNS −25', () => {
    const r = porIdPP([
      piloto('A', 'FIN', 1, estabelecido(1300)),
      piloto('B', 'FIN', 2, estabelecido(1300)),
      piloto('C', 'FIN', 3, estabelecido(1300)),
      piloto('D', 'FIN', 4, estabelecido(1300)),
      piloto('E', 'DNF', 5, estabelecido(1300)),
      piloto('F', 'DNF', 6, estabelecido(1300)),
      piloto('G', 'DSQ', null, estabelecido(1300)),
      piloto('H', 'DNS', null, estabelecido(1300)),
    ]);
    // 7 correram: 25 × (7 − posição) ÷ 6
    expect(r.A.deltaTotal).toBe(25);
    expect(r.D.deltaTotal).toBe(12.5);
    expect(r.E.deltaTotal).toBe(6.25); // DNFs nas posições 5 e 6: média 5,5 → 25 × 1,5 ÷ 6
    expect(r.F.deltaTotal).toBe(6.25);
    expect(r.G.deltaTotal).toBe(0);    // DSQ em último
    expect(r.H.deltaTotal).toBe(-25);
    expect(r.H.estadoDepois).toMatchObject({ pi: 1275, faltas: 1, corridasCompetitivas: 20 });
    expect(Math.min(r.E.deltaTotal, r.F.deltaTotal, r.G.deltaTotal)).toBeGreaterThanOrEqual(0);
  });

  it('DNS que correu fora da lista do lobby: 0 e sem falta', () => {
    const r = porIdPP([
      piloto('A', 'FIN', 1, estabelecido(1300)),
      piloto('B', 'FIN', 2, estabelecido(1300)),
      { ...piloto('C', 'DNS', null, estabelecido(1300)), correuForaDaLista: true },
    ]);
    expect(r.C.deltaTotal).toBe(0);
    expect(r.C.estadoDepois).toMatchObject({ pi: 1300, faltas: 0, corridasCompetitivas: 20 });
  });

  it('o PI de cada um não muda os pontos (sem confrontos)', () => {
    const r = porIdPP([piloto('A', 'FIN', 1, estabelecido(1800)), piloto('B', 'FIN', 2, provisorio(1300))]);
    expect(r.A.deltaTotal).toBe(25);
    expect(r.B.deltaTotal).toBe(0);
  });

  it('provisório conta corridas e vira estabelecido na 8ª, sem ganhar divisão (turno)', () => {
    const r = porIdPP([piloto('Novo', 'FIN', 1, provisorio(1300, 7)), piloto('Outro', 'FIN', 2, provisorio(1300))]);
    expect(r.Novo.estadoDepois).toMatchObject({ pi: 1325, corridasCompetitivas: 8, statusPi: 'estabelecido', divisao: null });
  });

  it('só DNS (competitiva que virou amistosa): −25 e falta', () => {
    const [v] = calcularSoDns([piloto('Faltou', 'DNS', null, estabelecido(1300))], PP);
    expect(v.deltaTotal).toBe(-25);
    expect(v.estadoDepois.faltas).toBe(1);
  });

  it('fórmula: 1º 25, último 0; um só piloto leva 25', () => {
    expect(pontosPorPosicao(1, 16, PP)).toBe(25);
    expect(pontosPorPosicao(16, 16, PP)).toBe(0);
    expect(pontosPorPosicao(2, 16, PP)).toBe(23.33);
    expect(pontosPorPosicao(1, 1, PP)).toBe(25);
  });
});

describe('cálculo 4.0: DNF e DSQ −15, pontos só entre quem terminou (seção 32)', () => {
  it('padrão é o modo 2 com −15', () => {
    expect(PARAMETROS_PADRAO.modoPontos).toBe(2);
    expect(PARAMETROS_PADRAO.pontosDnf).toBe(-15);
    expect(PARAMETROS_PADRAO.pontosDsq).toBe(-15);
  });

  it('exemplo 32.1: 5 terminaram, 2 DNF, 1 DSQ, 1 DNS', () => {
    const r = porId([
      piloto('A', 'FIN', 1, estabelecido(1300)),
      piloto('B', 'FIN', 2, estabelecido(1300)),
      piloto('C', 'FIN', 3, estabelecido(1300)),
      piloto('D', 'FIN', 4, estabelecido(1300)),
      piloto('E', 'FIN', 5, estabelecido(1300)),
      piloto('F', 'DNF', 6, estabelecido(1300)),
      piloto('G', 'DNF', null, estabelecido(1300)),
      piloto('H', 'DSQ', null, estabelecido(1300)),
      piloto('I', 'DNS', null, estabelecido(1300)),
    ], P4);
    // 25 × (5 − posição) ÷ 4 entre os 5 que terminaram
    expect(['A', 'B', 'C', 'D', 'E'].map((id) => r[id].deltaTotal)).toEqual([25, 18.75, 12.5, 6.25, 0]);
    expect(r.F.deltaTotal).toBe(-15);
    expect(r.G.deltaTotal).toBe(-15);
    expect(r.H.deltaTotal).toBe(-15);
    expect(r.I.deltaTotal).toBe(-25);
    expect(r.F.penalidade).toBe(-15);
    // DNF e DSQ contam como corrida (largaram); DNS conta falta
    expect(r.F.estadoDepois).toMatchObject({ pi: 1285, corridasCompetitivas: 21, faltas: 0 });
    expect(r.I.estadoDepois).toMatchObject({ pi: 1275, corridasCompetitivas: 20, faltas: 1 });
  });

  it('quem termina nunca perde; o último que terminou leva 0', () => {
    const r = porId([piloto('A', 'FIN', 1, estabelecido(1300)), piloto('B', 'FIN', 2, estabelecido(1300)), piloto('C', 'DNF', null, estabelecido(1300))], P4);
    expect(r.B.deltaTotal).toBe(0);
    expect(r.C.deltaTotal).toBe(-15);
  });

  it('DNS que correu fora da lista continua 0', () => {
    const r = porId([piloto('A', 'FIN', 1, estabelecido(1300)), { ...piloto('B', 'DNS', null, estabelecido(1300)), correuForaDaLista: true }], P4);
    expect(r.B.deltaTotal).toBe(0);
  });

  it('banco sem o parâmetro modo_pontos 2 continua no modo anterior', () => {
    const base = { k_provisorio: 64, k_estabelecido: 32, peso_estabelecido_vs_provisorio: 0.5, penalidade_dnf: -3, penalidade_dsq: -10,
      penalidade_dns: -2, corridas_ate_estabelecido: 8, limite_chama: 1400, limite_combustao: 1600, limite_ignicao: 1800, margem_descida: 20 };
    expect(parametrosDoBanco({ ...base, modo_pontos: 1 }).modoPontos).toBe(1);
    expect(parametrosDoBanco({ ...base, modo_pontos: 2 }).modoPontos).toBe(2);
    expect(parametrosDoBanco(base).modoPontos).toBe(0);
  });
});

describe('corrida de evento: pontos da posição multiplicados (seção 42, cálculo 4.1)', () => {
  // A fila do PI entrega pontos_maximo já multiplicado (2× = 50); o resto dos parâmetros não muda.
  const EVENTO = { ...P4, pontosMaximo: P4.pontosMaximo * 2 };

  it('2×: de 50 (1º) a 0 (último); DNF, DSQ e DNS continuam iguais', () => {
    const r = porId([
      piloto('A', 'FIN', 1, estabelecido(1300)), piloto('B', 'FIN', 2, estabelecido(1300)), piloto('C', 'FIN', 3, estabelecido(1300)),
      piloto('D', 'DNF', null, estabelecido(1300)), piloto('E', 'DSQ', null, estabelecido(1300)), piloto('F', 'DNS', null, estabelecido(1300)),
    ], EVENTO);
    expect(['A', 'B', 'C'].map((id) => r[id].deltaTotal)).toEqual([50, 25, 0]);
    expect(r.D.deltaTotal).toBe(-15);
    expect(r.E.deltaTotal).toBe(-15);
    expect(r.F.deltaTotal).toBe(-25);
  });
});

describe('classificação: pole e posições ganhas (seção 46, cálculo 4.3)', () => {
  const largando = (id: string, status: 'FIN' | 'DNF' | 'DSQ' | 'DNS', posicao: number | null, largada: number | null) =>
    ({ ...piloto(id, status, posicao, estabelecido(1300)), posicaoLargada: largada });

  // Exemplo 46.3: largada A B C D E F; chegada D A F B; C não terminou; E desclassificado.
  const exemplo = () => porId([
    largando('D', 'FIN', 1, 4), largando('A', 'FIN', 2, 1), largando('F', 'FIN', 3, 6), largando('B', 'FIN', 4, 2),
    largando('C', 'DNF', null, 3), largando('E', 'DSQ', null, 5),
  ], P4);

  it('exemplo 46.3: pole +2 e +0,5 por posição ganha', () => {
    const r = exemplo();
    expect(r.D).toMatchObject({ deltaConfrontos: 25, bonusPole: 0, bonusPosicoes: 1.5, deltaTotal: 26.5 });
    expect(r.A).toMatchObject({ deltaConfrontos: 16.67, bonusPole: 2, bonusPosicoes: 0, deltaTotal: 18.67 });
    expect(r.F).toMatchObject({ deltaConfrontos: 8.33, bonusPole: 0, bonusPosicoes: 1.5, deltaTotal: 9.83 });
    // perdeu posições: não ganha nem perde por isso
    expect(r.B).toMatchObject({ deltaConfrontos: 0, bonusPosicoes: 0, deltaTotal: 0 });
    expect(r.C.deltaTotal).toBe(-15);
    expect(r.E.deltaTotal).toBe(-15);
    expect(r.D.estadoDepois.pi).toBe(1326.5);
  });

  it('teto das posições ganhas: +3', () => {
    expect(bonusDasPosicoes(10, 1, P4)).toBe(3);
    expect(bonusDasPosicoes(7, 1, P4)).toBe(3);
    expect(bonusDasPosicoes(6, 1, P4)).toBe(2.5);
    expect(bonusDasPosicoes(3, 3, P4)).toBe(0);
    expect(bonusDasPosicoes(null, 1, P4)).toBe(0);
  });

  it('pole que não terminou leva o bônus (−15 + 2); pole desclassificado não', () => {
    const r = porId([largando('A', 'DNF', null, 1), largando('B', 'FIN', 1, 2), largando('C', 'FIN', 2, 3)], P4);
    expect(r.A).toMatchObject({ penalidade: -15, bonusPole: 2, deltaTotal: -13 });
    const d = porId([largando('A', 'DSQ', null, 1), largando('B', 'FIN', 1, 2), largando('C', 'FIN', 2, 3)], P4);
    expect(d.A).toMatchObject({ bonusPole: 0, deltaTotal: -15 });
  });

  it('sem classificação a corrida vale como antes', () => {
    const r = porId([piloto('A', 'FIN', 1, estabelecido(1300)), piloto('B', 'FIN', 2, estabelecido(1300)), piloto('C', 'FIN', 3, estabelecido(1300))], P4);
    expect(['A', 'B', 'C'].map((id) => r[id].deltaTotal)).toEqual([25, 12.5, 0]);
    expect(r.A.bonusPole + r.A.bonusPosicoes).toBe(0);
  });

  it('evento multiplica só os pontos da posição, não os bônus', () => {
    const r = porId([largando('A', 'FIN', 1, 2), largando('B', 'FIN', 2, 1)], { ...P4, pontosMaximo: P4.pontosMaximo * 2 });
    expect(r.A).toMatchObject({ deltaConfrontos: 50, bonusPosicoes: 0.5, deltaTotal: 50.5 });
    expect(r.B).toMatchObject({ deltaConfrontos: 0, bonusPole: 2, deltaTotal: 2 });
  });

  it('banco sem os parâmetros da classificação não dá bônus', () => {
    const base = { k_provisorio: 64, k_estabelecido: 32, peso_estabelecido_vs_provisorio: 0.5, penalidade_dnf: -3, penalidade_dsq: -10,
      penalidade_dns: -2, corridas_ate_estabelecido: 8, limite_chama: 1400, limite_combustao: 1600, limite_ignicao: 1800, margem_descida: 20 };
    expect(parametrosDoBanco(base)).toMatchObject({ pontosPole: 0, pontosPosicaoGanha: 0, pontosPosicoesTeto: 0 });
    expect(parametrosDoBanco({ ...base, pontos_pole: 2, pontos_posicao_ganha: 0.5, pontos_posicoes_teto: 3 }))
      .toMatchObject({ pontosPole: 2, pontosPosicaoGanha: 0.5, pontosPosicoesTeto: 3 });
  });
});

describe('cálculo 5.0: fator do grid e bônus de superação (seção 68)', () => {
  const P5: ParametrosPI = { ...P4, ...PARAMETROS_CALCULO_5 };
  const em = (pi: number, divisao: EstadoPiloto['divisao'], corridas = 20): EstadoPiloto =>
    ({ pi, corridasCompetitivas: corridas, statusPi: 'estabelecido', divisao, faltas: 0 });
  /** 10 que terminaram; `quem` define a posição, a divisão e o PI dos que importam; o resto é Faísca 1200. */
  const grid = (quem: Record<number, EstadoPiloto>) =>
    Array.from({ length: 10 }, (_, i) => piloto(`P${i + 1}`, 'FIN', i + 1, quem[i + 1] ?? em(1200, 'faisca')));

  it('desligado (modelo 4.x): nada muda', () => {
    const r = porId(grid({ 1: em(1900, 'ignicao') }), P4);
    expect(r.P1.deltaTotal).toBe(25);
    expect(r.P1.fatorGrid).toBe(1);
    expect(r.P1.bonusSuperacao).toBe(0);
  });

  it('sem os parâmetros no banco, fica desligado', () => {
    const p = parametrosDoBanco({
      k_provisorio: 64, k_estabelecido: 32, peso_estabelecido_vs_provisorio: 0.5, penalidade_dnf: -3, penalidade_dsq: -10,
      penalidade_dns: -2, corridas_ate_estabelecido: 8, limite_chama: 1400, limite_combustao: 1600, limite_ignicao: 1800, margem_descida: 20,
    });
    expect([p.fatorGridPor100, p.superacaoFaisca, p.superacaoTeto]).toEqual([0, 0, 0]);
  });

  it('exemplo: Faísca em 3º com 2 da Ignição e 1 da Combustão atrás leva o teto de +6', () => {
    const r = porId(grid({ 3: em(1150, 'faisca'), 4: em(1800, 'ignicao'), 5: em(1850, 'ignicao'), 6: em(1500, 'combustao') }), P5);
    expect(r.P3.bonusSuperacao).toBe(6);
    expect(r.P3.fatorGrid).toBe(1);
    expect(r.P3.deltaTotal).toBe(25.44);
  });

  it('exemplo: Chama em 5º com 1 da Combustão atrás leva +1,5', () => {
    const r = porId(grid({ 5: em(1300, 'chama'), 7: em(1500, 'combustao') }), P5);
    expect(r.P5.bonusSuperacao).toBe(1.5);
    expect(r.P5.deltaTotal).toBe(arredondar2(13.89 * r.P5.fatorGrid + 1.5));
  });

  it('valor por degrau conforme a divisão de quem ganha; Ignição não recebe', () => {
    expect(bonusDeSuperacao('faisca', ['ignicao'], P5)).toBe(6);
    expect(bonusDeSuperacao('chama', ['ignicao'], P5)).toBe(3);
    expect(bonusDeSuperacao('combustao', ['ignicao'], P5)).toBe(1);
    expect(bonusDeSuperacao('ignicao', ['ignicao', 'combustao'], P5)).toBe(0);
    expect(bonusDeSuperacao('chama', ['faisca', 'chama', null], P5)).toBe(0);
    // Sem divisão (ou em avaliação) conta como Faísca.
    expect(bonusDeSuperacao(null, ['chama'], P5)).toBe(2);
  });

  it('exemplo: Ignição 1900 vence com média de 1700 atrás leva 22,5', () => {
    expect(fatorDoGrid(1900, [1700], P5)).toBe(0.9);
    const r = porId([piloto('A', 'FIN', 1, em(1900, 'ignicao')), piloto('B', 'FIN', 2, em(1700, 'ignicao'))], P5);
    expect(r.A.deltaTotal).toBe(22.5);
    expect(r.B.fatorGrid).toBe(1);
  });

  it('fator: só reduz, com piso de 0,85; sem ninguém atrás, 1', () => {
    expect(fatorDoGrid(1300, [1900], P5)).toBe(1);
    expect(fatorDoGrid(2100, [1200], P5)).toBe(0.85);
    expect(fatorDoGrid(1900, [], P5)).toBe(1);
  });

  it('novato atrás conta como pelo menos 1300 na média', () => {
    const r = porId([
      piloto('A', 'FIN', 1, em(1400, 'combustao')),
      piloto('B', 'FIN', 2, em(1200, null, 2)),
      piloto('C', 'FIN', 3, em(1300, 'chama')),
    ], P5);
    expect(r.A.fatorGrid).toBe(0.95);
    expect(r.A.deltaTotal).toBe(23.75);
  });

  it('DNF e DSQ contam como atrás; eles mesmos ficam sem fator e sem bônus', () => {
    const r = porId([
      piloto('A', 'FIN', 1, em(1200, 'faisca')),
      piloto('B', 'FIN', 2, em(1250, 'faisca')),
      piloto('C', 'DNF', null, em(1900, 'ignicao')),
      piloto('D', 'DSQ', null, em(1500, 'combustao')),
      piloto('E', 'DNS', null, em(1900, 'ignicao')),
    ], P5);
    expect(r.A.bonusSuperacao).toBe(6); // 3 + 2 degraus × 2, teto 6; o DNS não conta
    expect(r.C.deltaTotal).toBe(-15);
    expect([r.C.fatorGrid, r.C.bonusSuperacao, r.D.bonusSuperacao, r.E.bonusSuperacao]).toEqual([1, 0, 0, 0]);
    expect(r.D.deltaTotal).toBe(-15);
    expect(r.E.deltaTotal).toBe(-25);
  });

  it('quem termina nunca perde PI', () => {
    const r = porId(grid({ 1: em(2500, 'ignicao') }), P5);
    expect(Object.values(r).every((v) => v.deltaTotal >= 0)).toBe(true);
    expect(r.P1.fatorGrid).toBe(0.85);
  });

  it('no evento, o fator vale sobre os pontos multiplicados e a superação não é multiplicada', () => {
    const EVENTO5 = { ...P5, pontosMaximo: P5.pontosMaximo * 2 };
    const r = porId([
      piloto('A', 'FIN', 1, em(1200, 'faisca')),
      piloto('B', 'FIN', 2, em(1900, 'ignicao')),
    ], EVENTO5);
    expect(r.A.deltaTotal).toBe(50 + 6);
  });
});
