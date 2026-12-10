import { describe, expect, it } from 'vitest';
import { textoDaFicha } from '../src/lib/conduta';

const base = { completo: true as const, corridas: 12, com_culpa: 1, indice: 8.3, janela_dias: 60, min_corridas: 5, piloto_limpo: false };

describe('ficha de conduta', () => {
  it('descreve a faixa', () => {
    expect(textoDaFicha({ ...base, faixa: 'atencao' })).toBe('1 incidente procedente em 12 corridas nos últimos 60 dias (8,3%).');
    expect(textoDaFicha({ ...base, faixa: 'limpo', com_culpa: 0, indice: 0, piloto_limpo: true }))
      .toBe('0 incidentes procedentes em 12 corridas nos últimos 60 dias.');
    expect(textoDaFicha({ ...base, faixa: 'poucas', corridas: 1, com_culpa: 0 }))
      .toBe('1 corrida nos últimos 60 dias; a faixa aparece a partir de 5.');
  });
});
