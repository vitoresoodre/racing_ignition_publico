import { describe, expect, it } from 'vitest';
import { pilaresDaCarta, textoNota } from '../src/lib/carta';
import {
  PARAMETROS_NOTA, distanciaDaVolta, notaPonderada, percentil, pilarDaFracao, pilarExperiencia, pilarSeguranca,
  pilarVelocidade,
} from '../src/lib/notaCarta';

// Os mesmos pilotos de supabase/tests/nota_carta.sql.
describe('Nota da carta (seção 51.2)', () => {
  it('percentil: outros abaixo mais metade dos empatados', () => {
    expect(percentil(1500, [1400, 1300, 1200])).toBe(1);
    expect(percentil(1400, [1500, 1300, 1200])).toBeCloseTo(2 / 3);
    expect(percentil(1200, [1500, 1400, 1300])).toBe(0);
    expect(percentil(1300, [1300, 1200])).toBe(0.75);
    expect(percentil(1300, [])).toBe(0.5);
  });

  it('distância da volta: menor é melhor e tem teto de 15%', () => {
    expect(distanciaDaVolta(101000, 100000)).toBeCloseTo(1);
    expect(distanciaDaVolta(130000, 100000)).toBe(15);
    expect(percentil(0, [1, 2, 15], false)).toBe(1);
    expect(percentil(15, [0, 1, 2], false)).toBe(0);
  });

  it('pilar de 40 a 99', () => {
    expect(pilarDaFracao(0)).toBe(40);
    expect(pilarDaFracao(1)).toBe(99);
    expect(Math.round(pilarDaFracao(2 / 3))).toBe(79);
  });

  it('velocidade neutra com menos de 3 corridas com volta', () => {
    expect(pilarVelocidade(0.5, 2, [1, 2, 3])).toBe(70);
    expect(pilarVelocidade(null, 0, [1])).toBe(70);
    expect(pilarVelocidade(0, 3, [1, 2, 15])).toBe(99);
  });

  it('segurança: escala fixa, com piso de 10 corridas no divisor e mínimo de 40', () => {
    expect(pilarSeguranca(3, 0, 0)).toBe(99);
    expect(pilarSeguranca(3, 1, 1)).toBe(59);
    expect(pilarSeguranca(20, 1, 0)).toBe(91.5);
    expect(pilarSeguranca(3, 1, 1, { ...PARAMETROS_NOTA, segurancaCorridasMin: 1 })).toBe(40);
  });

  it('experiência: corridas, categorias e pistas com teto', () => {
    expect(Math.round(pilarExperiencia(3, 2, 3))).toBe(52);
    expect(Math.round(pilarExperiencia(1, 1, 1))).toBe(45);
    expect(pilarExperiencia(200, 10, 40)).toBe(99);
  });

  it('nota ponderada 40/30/20/10', () => {
    const exp = pilarExperiencia(3, 2, 3);
    expect(notaPonderada({ posicao: 99, velocidade: 99, seguranca: 99, experiencia: exp })).toBe(94);
    expect(notaPonderada({ posicao: pilarDaFracao(2 / 3), velocidade: pilarDaFracao(2 / 3), seguranca: 99, experiencia: exp })).toBe(81);
    expect(notaPonderada({ posicao: 40, velocidade: 40, seguranca: 59, experiencia: exp })).toBe(45);
    expect(notaPonderada({ posicao: 40, velocidade: 40, seguranca: 40, experiencia: 40 })).toBe(40);
    expect(notaPonderada({ posicao: 99, velocidade: 99, seguranca: 99, experiencia: 99 })).toBe(99);
  });

  it('na carta: siglas na ordem e "—" sem nota', () => {
    const n = { nota: 94, posicao: 99, velocidade: 70, seguranca: 99, experiencia: 52, velocidade_neutra: true };
    expect(textoNota(n)).toBe('94');
    expect(pilaresDaCarta(n).map((p) => `${p.sigla} ${p.valor}`)).toEqual(['POS 99', 'VEL 70', 'SEG 99', 'EXP 52']);
    expect(pilaresDaCarta(n)[1].nome).toContain('poucas voltas');
    expect(textoNota(null)).toBe('—');
    expect(pilaresDaCarta(null).every((p) => p.valor === '—')).toBe(true);
  });
});
