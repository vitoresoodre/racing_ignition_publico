import { describe, expect, it } from 'vitest';
import { ordemDoPiloto } from '../src/lib/pinturasRegras';

// Exposição das pinturas (seção 79): a ordem dos stories na votação é sorteada, mas fixa para cada piloto.
const lista = ['a', 'b', 'c', 'd', 'e', 'f'].map((piloto_id) => ({ piloto_id }));

describe('ordem dos stories na votação', () => {
  it('é a mesma a cada vez para o mesmo piloto', () => {
    expect(ordemDoPiloto(lista, 'p1:copa')).toEqual(ordemDoPiloto(lista, 'p1:copa'));
  });
  it('tem todas as pinturas, sem repetir', () => {
    const ids = ordemDoPiloto(lista, 'p1:copa').map((x) => x.piloto_id).sort();
    expect(ids).toEqual(['a', 'b', 'c', 'd', 'e', 'f']);
  });
  it('muda de um piloto para outro', () => {
    const ordens = new Set(['p1', 'p2', 'p3', 'p4', 'p5'].map((p) => ordemDoPiloto(lista, `${p}:copa`).map((x) => x.piloto_id).join('')));
    expect(ordens.size).toBeGreaterThan(1);
  });
  it('não mexe na lista original', () => {
    ordemDoPiloto(lista, 'p9:copa');
    expect(lista.map((x) => x.piloto_id).join('')).toBe('abcdef');
  });
});
