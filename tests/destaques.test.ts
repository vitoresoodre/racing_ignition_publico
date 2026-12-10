import { describe, expect, it } from 'vitest';
import { cartoesDaCorrida, destaquesDaCorrida, type LinhaDestaque } from '../src/lib/destaques';

const l = (nome: string, posicao: number | null, largada: number | null, volta: number | null = null,
  status: LinhaDestaque['status'] = 'FIN'): LinhaDestaque =>
  ({ pilotoId: nome, nome, posicao, largada, status, melhorVoltaMs: volta });

const tipos = (r: ReturnType<typeof destaquesDaCorrida>) => r.destaques.map((d) => `${d.tipo}:${d.nome}`);

describe('Piloto do dia', () => {
  it('caso A (Interlagos): pole e vitória ganha, mesmo com outro subindo mais', () => {
    const r = destaquesDaCorrida([
      l('Raposa', 1, 1, 88914), l('Ventania', 2, 3, 89102), l('Kaio', 3, 9, 89230),
      l('Lu', 4, 2, 89377), l('Dudu', 5, 7, 89540), l('Mari', 6, 4, 89611),
      l('A', 7, 5), l('B', 8, 6), l('C', 9, 8),
    ]);
    expect(r.pilotoDoDia).toMatchObject({ nome: 'Raposa', motivo: 'pole_vitoria', ganhou: 0 });
    // Volta mais rápida do vencedor da pole: hat-trick, sem ponta a ponta nem volta à parte.
    expect(tipos(r)).toEqual(['hat_trick:Raposa', 'rei_ultrapassagens:Kaio', 'fundo_ao_podio:Kaio']);
  });

  it('caso B (Spa): sem pole e vitória, quem mais ganhou; empate para quem terminou na frente', () => {
    const r = destaquesDaCorrida([
      l('Lu', 1, 2, 137488), l('Dudu', 2, 5), l('Ventania', 3, 1), l('Kaio', 4, 11),
      l('Mari', 5, 12), l('Raposa', 6, 3), l('A', 7, 4), l('B', 8, 6), l('C', 9, 7),
      l('D', 10, 8), l('E', 11, 9), l('F', 12, 10),
    ]);
    expect(r.pilotoDoDia).toMatchObject({ nome: 'Kaio', motivo: 'posicoes', ganhou: 7, largada: 11, chegada: 4 });
    // O rei é o próprio Piloto do dia: não aparece de novo.
    expect(tipos(r)).toEqual(['volta_mais_rapida:Lu']);
  });

  it('quem vence sem largar na pole sempre ganhou posição', () => {
    const r = destaquesDaCorrida([l('A', 1, 2), l('B', 2, 1), l('C', 3, 3)]);
    expect(r.pilotoDoDia).toMatchObject({ nome: 'A', motivo: 'posicoes', ganhou: 1 });
    const parado = destaquesDaCorrida([l('A', 1, 1), l('B', 2, 2), l('C', null, 3, null, 'DSQ')]);
    expect(parado.pilotoDoDia).toMatchObject({ nome: 'A', motivo: 'pole_vitoria' });
  });

  it('grid incompleto: sem a largada do vencedor, quem mais subiu; ninguém subindo, sem Piloto do dia', () => {
    const r = destaquesDaCorrida([l('A', 1, null), l('B', 2, 4), l('C', 3, 2), l('D', 4, 3)]);
    expect(r.pilotoDoDia).toMatchObject({ nome: 'B', motivo: 'posicoes', ganhou: 2 });
    const nada = destaquesDaCorrida([l('A', 1, null), l('B', 2, 2), l('C', 3, 3)]);
    expect(nada.pilotoDoDia).toBeNull();
  });

  it('só conta quem terminou: DNF e DSQ ficam de fora mesmo largando atrás', () => {
    const r = destaquesDaCorrida([
      l('A', 1, 2), l('B', 2, 1), l('C', 3, 3), l('X', 4, 10, null, 'DSQ'),
    ]);
    expect(r.pilotoDoDia?.nome).toBe('A');
  });

  it('sem o grid de largada: sem Piloto do dia, só a volta mais rápida', () => {
    const r = destaquesDaCorrida([l('A', 1, null, 90000), l('B', 2, null, 89000), l('C', 3, null, 91000)]);
    expect(r.pilotoDoDia).toBeNull();
    expect(tipos(r)).toEqual(['volta_mais_rapida:B']);
  });
});

describe('outros destaques', () => {
  it('ponta a ponta sem a volta mais rápida aparece com a volta à parte', () => {
    const r = destaquesDaCorrida([l('A', 1, 1, 90000), l('B', 2, 2, 89000), l('C', 3, 3, 91000)]);
    expect(tipos(r)).toEqual(['ponta_a_ponta:A', 'volta_mais_rapida:B']);
  });

  it('rei das ultrapassagens precisa do mínimo (padrão +3, parâmetro)', () => {
    const linhas = [l('A', 1, 1), l('B', 2, 4), l('C', 3, 2), l('D', 4, 3)];
    expect(tipos(destaquesDaCorrida(linhas))).toEqual(['ponta_a_ponta:A']);
    expect(tipos(destaquesDaCorrida(linhas, { reiMinimo: 2 }))).toEqual(['ponta_a_ponta:A', 'rei_ultrapassagens:B']);
  });

  it('volta mais rápida: DSQ não leva e empate ninguém leva', () => {
    expect(tipos(destaquesDaCorrida([l('A', 1, null, 90000), l('B', null, null, 80000, 'DSQ')]))).toEqual(['volta_mais_rapida:A']);
    expect(tipos(destaquesDaCorrida([l('A', 1, null, 90000), l('B', 2, null, 90000)]))).toEqual([]);
  });

  it('do fundo ao pódio: o que largou mais atrás entre o top 3 da metade de trás', () => {
    const r = destaquesDaCorrida([
      l('A', 1, 1), l('B', 2, 5), l('C', 3, 6), l('D', 4, 2), l('E', 5, 3), l('F', 6, 4),
    ]);
    expect(tipos(r)).toContain('fundo_ao_podio:C');
  });
});

describe('cartões (um por piloto)', () => {
  it('pole e vitória: o hat-trick vira etiqueta do Piloto do dia e o ponta a ponta some', () => {
    const c = cartoesDaCorrida(destaquesDaCorrida([
      l('A', 1, 1, 80000), l('B', 2, 6), l('C', 3, 2), l('D', 4, 3), l('E', 5, 4), l('F', 6, 5),
    ]));
    expect(c.pilotoDoDia).toMatchObject({ nome: 'A', tambem: ['hat_trick'] });
    expect(c.cartoes.map((x) => `${x.tipo}:${x.nome}:${x.tambem.join(',')}`)).toEqual(['rei_ultrapassagens:B:fundo_ao_podio']);
    const so = cartoesDaCorrida(destaquesDaCorrida([l('A', 1, 1), l('B', 2, 2, 80000), l('C', 3, 3)]));
    expect(so.pilotoDoDia?.tambem).toEqual([]);
    expect(so.cartoes.map((x) => x.tipo)).toEqual(['volta_mais_rapida']);
  });

  it('Piloto do dia por posições leva o fundo ao pódio e a volta como etiquetas', () => {
    const c = cartoesDaCorrida(destaquesDaCorrida([
      l('B', 1, 6, 80000), l('A', 2, 1), l('C', 3, 2), l('D', 4, 3), l('E', 5, 4), l('F', 6, 5),
    ]));
    expect(c.pilotoDoDia).toMatchObject({ nome: 'B', motivo: 'posicoes', tambem: ['fundo_ao_podio', 'volta_mais_rapida'] });
    expect(c.cartoes).toEqual([]);
  });
});
