import { describe, expect, it } from 'vitest';
import { alfaDoRecorte, divisaoDaCarta, metalDaFaixa, numerosDaCarta, percentualTerminadas, textoFaixa } from '../src/lib/carta';

const zeros = { corridas: 0, vitorias: 0, podios: 0, poles: 0, terminadas: 0, posicoes: 0 };

describe('Carta do Piloto (seção 48.2)', () => {
  it('% de corridas terminadas, arredondada', () => {
    expect(percentualTerminadas({ corridas: 5, terminadas: 3 })).toBe(60);
    expect(percentualTerminadas({ corridas: 3, terminadas: 2 })).toBe(67);
    expect(percentualTerminadas({ corridas: 4, terminadas: 4 })).toBe(100);
  });

  it('sem corridas, a % fica vazia', () => {
    expect(percentualTerminadas({ corridas: 0, terminadas: 0 })).toBeNull();
    expect(numerosDaCarta(zeros)[4]).toEqual({ valor: '—', rotulo: 'Terminou' });
  });

  it('os seis números na ordem da carta', () => {
    const n = numerosDaCarta({ corridas: 5, vitorias: 1, podios: 2, poles: 1, terminadas: 3, posicoes: 3 });
    expect(n.map((x) => x.rotulo)).toEqual(['Corridas', 'Vitória', 'Pódios', 'Pole', 'Terminou', 'Posições']);
    expect(n.map((x) => x.valor)).toEqual(['5', '1', '2', '1', '60%', '+3']);
  });

  it('posições ganhas: sinal de mais só quando há subida', () => {
    expect(numerosDaCarta(zeros)[5].valor).toBe('0');
    expect(numerosDaCarta({ ...zeros, posicoes: 38 })[5].valor).toBe('+38');
  });

  it('divisão no lugar do número; fora do ranking, "Sem divisão"', () => {
    expect(divisaoDaCarta('combustao')).toEqual({ nome: 'Combustão', classe: 'combustao' });
    expect(divisaoDaCarta(null)).toEqual({ nome: 'Sem divisão', classe: 'nenhuma' });
  });

  it('texto da faixa de conquista (seção 48.5)', () => {
    const em = '2026-10-14T12:00:00Z';
    expect(textoFaixa({ tipo: 'top1', divisao: 'chama', turno: 2, nome: null, em })).toBe('Top 1 · Chama · Turno 2');
    expect(textoFaixa({ tipo: 'top2', divisao: 'ignicao', turno: 1, nome: null, em })).toBe('Top 2 · Ignição · Turno 1');
    expect(textoFaixa({ tipo: 'top3', divisao: 'faisca', turno: 1, nome: null, em })).toBe('Top 3 · Faísca · Turno 1');
    expect([metalDaFaixa({ tipo: 'top1' }), metalDaFaixa({ tipo: 'top2' }), metalDaFaixa({ tipo: 'top3' }), metalDaFaixa({ tipo: 'evento' })])
      .toEqual(['ouro', 'prata', 'bronze', 'ouro']);
    expect(textoFaixa({ tipo: 'progressao', divisao: null, turno: 2, nome: null, em })).toBe('Maior progressão · Turno 2');
    expect(textoFaixa({ tipo: 'evento', divisao: null, turno: null, nome: 'Copa Interlagos', em })).toBe('Campeão · Copa Interlagos');
    expect(textoFaixa({ tipo: 'campeonato', divisao: null, turno: null, nome: 'Liga RIG', em })).toBe('Campeão · Liga RIG');
  });

  it('tirar o fundo: transparência pela confiança do modelo (seção 48.1a)', () => {
    expect(alfaDoRecorte(0)).toBe(0);
    expect(alfaDoRecorte(0.35)).toBe(0);
    expect(alfaDoRecorte(0.5)).toBe(128);
    expect(alfaDoRecorte(0.65)).toBe(255);
    expect(alfaDoRecorte(1)).toBe(255);
    // A transição só sobe
    const valores = [0.4, 0.45, 0.5, 0.55, 0.6].map(alfaDoRecorte);
    expect([...valores].sort((a, b) => a - b)).toEqual(valores);
  });
});

import { materialPermitido } from '../src/lib/planos';

describe('Material fixado da carta (seção 48.3a)', () => {
  it('só até o nível do plano: Piloto < Plus < Elite < Líder', () => {
    expect(materialPermitido('elite', 'piloto')).toBe(false);
    expect(materialPermitido('elite', 'plus')).toBe(false);
    expect(materialPermitido('elite', 'elite')).toBe(true);
    expect(materialPermitido('elite', 'lider')).toBe(true);
    expect(materialPermitido('lider', 'elite')).toBe(false);
    expect(materialPermitido('piloto', 'piloto')).toBe(true);
  });
});
