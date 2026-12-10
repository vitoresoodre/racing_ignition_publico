import { describe, expect, it } from 'vitest';
import { climaCurto, linhasDePneus, nivelMultiplicador, posicoesDasParadas } from '../src/lib/configuracaoVisual';

describe('aba Configuração visual (seção 52.1a)', () => {
  it('competitiva só com Corrida: uma linha, sem grupo, com os três tipos', () => {
    const l = linhasDePneus(['Corrida|Médio'], ['Corrida|Macio'], true);
    expect(l).toHaveLength(1);
    expect(l[0].grupo).toBeNull();
    expect(l[0].pneus.map((p) => `${p.tipo}:${p.estado}`)).toEqual(['Duro:fora', 'Médio:permitido', 'Macio:obrigatorio']);
  });
  it('amistosa: uma linha por grupo marcado, na ordem do GT7', () => {
    const l = linhasDePneus(['Corrida|Duro', 'Esportivo|Macio'], [], false);
    expect(l.map((x) => x.grupo)).toEqual(['Esportivo', 'Corrida']);
  });
  it('sem pneus: nenhuma linha', () => {
    expect(linhasDePneus([], [], true)).toEqual([]);
  });
  it('multiplicador', () => {
    expect(nivelMultiplicador('4x')).toBe(4);
    expect(nivelMultiplicador('Desligado')).toBe(0);
    expect(nivelMultiplicador('alto')).toBeNull();
    expect(nivelMultiplicador(undefined)).toBeNull();
  });
  it('paradas espalhadas por igual', () => {
    expect(posicoesDasParadas(1)).toEqual([0.5]);
    expect(posicoesDasParadas(0)).toEqual([]);
    expect(posicoesDasParadas(3)).toEqual([0.25, 0.5, 0.75]);
  });
  it('clima curto', () => {
    expect(climaCurto('Fixo (seco)')).toBe('Seco');
    expect(climaCurto('Chuva')).toBe('Chuva');
  });
});
