import { describe, expect, it } from 'vitest';
import { idsParaCartas, tituloMicroCarta } from '../src/lib/carta';
import { fichasDePneus } from '../src/lib/formato';

describe('micro carta (seção 52)', () => {
  it('texto ao segurar o dedo: nome, divisão e nota', () => {
    expect(tituloMicroCarta('Ren_Live', { divisao: 'combustao', ve_nota: true, nota: 93 })).toBe('Ren_Live · Combustão · nota 93');
    expect(tituloMicroCarta('Novo', { divisao: null, ve_nota: true, nota: null })).toBe('Novo · Sem divisão · nota —');
    // Quem não enxerga a nota não vê o número nem no texto.
    expect(tituloMicroCarta('Bia', { divisao: 'chama', ve_nota: false, nota: null })).toBe('Bia · Chama');
  });

  it('ids para a função em lote: sem repetir, sem nulos, até 100', () => {
    expect(idsParaCartas(['a', null, 'b', 'a', undefined, 'c'])).toEqual(['a', 'b', 'c']);
    const muitos = Array.from({ length: 130 }, (_, i) => `p${i}`);
    expect(idsParaCartas(muitos)).toHaveLength(100);
    expect(idsParaCartas(muitos)[0]).toBe('p0');
  });
});

describe('fichas dos pneus na aba Configuração', () => {
  it('competitiva: só o tipo, na ordem do GT7, com o obrigatório marcado', () => {
    expect(fichasDePneus(['Corrida|Macio', 'Corrida|Médio'], ['Corrida|Macio'], true)).toEqual([
      { chave: 'Corrida|Médio', texto: 'Médio', obrigatorio: false },
      { chave: 'Corrida|Macio', texto: 'Macio', obrigatorio: true },
    ]);
  });

  it('amistosa ou grupos misturados: tipo e grupo', () => {
    expect(fichasDePneus(['Conforto|Macio', 'Corrida|Duro'], [], false).map((f) => f.texto)).toEqual(['Macio · Conforto', 'Duro · Corrida']);
    expect(fichasDePneus(['Corrida|Duro'], [], false).map((f) => f.texto)).toEqual(['Duro · Corrida']);
  });

  it('obrigatório fora da lista de permitidos também aparece; sem pneus, nada', () => {
    expect(fichasDePneus([], ['Corrida|Duro'], true)).toEqual([{ chave: 'Corrida|Duro', texto: 'Duro', obrigatorio: true }]);
    expect(fichasDePneus([], [], true)).toEqual([]);
  });
});
