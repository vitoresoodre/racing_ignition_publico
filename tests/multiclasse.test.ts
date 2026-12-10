import { describe, expect, it } from 'vitest';
import {
  calcularCorrida,
  calcularPorClasse,
  PARAMETROS_PADRAO,
  type EstadoPiloto,
  type ParametrosPI,
  type Participante,
  type StatusResultado,
} from '../supabase/functions/_shared/pi.ts';

/** Modelo de hoje: 25 a 0 só entre quem terminou; DNF e DSQ −15 (cálculo 4.x). */
const P4: ParametrosPI = { ...PARAMETROS_PADRAO, modoDivisao: 1, modoPontos: 2 };

const estado: EstadoPiloto = { pi: 1300, corridasCompetitivas: 20, statusPi: 'estabelecido', divisao: 'chama', faltas: 0 };

function piloto(id: string, classe: string | null, status: StatusResultado, posicao: number | null, extra: Partial<Participante> = {}): Participante {
  return { pilotoId: id, status, posicao, estado, classe, ...extra };
}

function porId(participantes: Participante[]) {
  return Object.fromEntries(calcularPorClasse(participantes, P4).map((v) => [v.pilotoId, v]));
}

describe('lobby multiclasse (seção 55): cada classe é uma corrida à parte', () => {
  it('sem classe, é a corrida de sempre', () => {
    const lista = [piloto('a', null, 'FIN', 1), piloto('b', null, 'FIN', 2), piloto('c', null, 'FIN', 3)];
    expect(calcularPorClasse(lista, P4)).toEqual(calcularCorrida(lista, P4));
  });

  it('dois vencedores: o 1º de cada classe leva 25, o último de cada classe leva 0', () => {
    // Ordem geral do GT7: Gr.1 em 1º, 3º e 5º; Gr.3 em 2º, 4º e 6º.
    const v = porId([
      piloto('g1a', 'Gr.1', 'FIN', 1), piloto('g3a', 'Gr.3', 'FIN', 2),
      piloto('g1b', 'Gr.1', 'FIN', 3), piloto('g3b', 'Gr.3', 'FIN', 4),
      piloto('g1c', 'Gr.1', 'FIN', 5), piloto('g3c', 'Gr.3', 'FIN', 6),
    ]);
    expect([v.g1a.deltaTotal, v.g1b.deltaTotal, v.g1c.deltaTotal]).toEqual([25, 12.5, 0]);
    expect([v.g3a.deltaTotal, v.g3b.deltaTotal, v.g3c.deltaTotal]).toEqual([25, 12.5, 0]);
  });

  it('duas poles: quem larga em 1º na sua classe leva o bônus', () => {
    // O banco já converte a largada para a posição dentro da classe.
    const v = porId([
      piloto('g1a', 'Gr.1', 'FIN', 1, { posicaoLargada: 1 }), piloto('g1b', 'Gr.1', 'FIN', 2, { posicaoLargada: 2 }),
      piloto('g3a', 'Gr.3', 'FIN', 3, { posicaoLargada: 2 }), piloto('g3b', 'Gr.3', 'FIN', 4, { posicaoLargada: 1 }),
    ]);
    expect(v.g1a.bonusPole).toBe(P4.pontosPole);
    expect(v.g3b.bonusPole).toBe(P4.pontosPole);
    expect(v.g1b.bonusPole + v.g3a.bonusPole).toBe(0);
  });

  it('DNF e DNS ficam na sua classe', () => {
    const v = porId([
      piloto('g1a', 'Gr.1', 'FIN', 1), piloto('g1b', 'Gr.1', 'DNF', null), piloto('g1c', 'Gr.1', 'DNS', null),
      piloto('g3a', 'Gr.3', 'FIN', 2), piloto('g3b', 'Gr.3', 'FIN', 3),
    ]);
    expect(v.g1a.deltaTotal).toBe(25); // único que terminou na Gr.1
    expect(v.g1b.deltaTotal).toBe(P4.pontosDnf);
    expect(v.g1c.deltaTotal).toBe(P4.pontosDns);
    expect([v.g3a.deltaTotal, v.g3b.deltaTotal]).toEqual([25, 0]);
  });

  it('classe abaixo do mínimo: só os DNS dela contam; a outra vale normal', () => {
    const lista = [
      piloto('g1a', 'Gr.1', 'FIN', 1, { classeValePi: false }), piloto('g1b', 'Gr.1', 'DNS', null, { classeValePi: false }),
      piloto('g3a', 'Gr.3', 'FIN', 2, { classeValePi: true }), piloto('g3b', 'Gr.3', 'FIN', 3, { classeValePi: true }),
    ];
    const v = porId(lista);
    expect(v.g1a).toBeUndefined();
    expect(v.g1b.deltaTotal).toBe(P4.pontosDns);
    expect([v.g3a.deltaTotal, v.g3b.deltaTotal]).toEqual([25, 0]);
  });
});
