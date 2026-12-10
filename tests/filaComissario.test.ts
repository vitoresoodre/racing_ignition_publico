import { describe, expect, it } from 'vitest';
import { ordenarFilaComissario, type Plano } from '../src/lib/planos';

const c = (id: string, criada_em: string, plano: Plano, plano_ate: string | null = null) =>
  ({ id, criada_em, piloto: { plano, plano_ate } });

describe('fila do comissário', () => {
  const lista = [
    c('a', '2026-10-15T10:00:00Z', 'piloto'),
    c('b', '2026-10-15T11:00:00Z', 'elite'),
    c('c', '2026-10-15T09:00:00Z', 'plus'),
    c('d', '2026-10-15T12:00:00Z', 'lider'),
    c('e', '2026-10-15T08:00:00Z', 'elite', '2026-01-01T00:00:00Z'),
  ];

  it('Elite e Líder primeiro, depois a mais antiga; plano vencido conta como Piloto', () => {
    expect(ordenarFilaComissario(lista, true).map((x) => x.id)).toEqual(['b', 'd', 'e', 'c', 'a']);
  });

  it('sem prioridade, só pela data', () => {
    expect(ordenarFilaComissario(lista, false).map((x) => x.id)).toEqual(['e', 'c', 'a', 'b', 'd']);
  });
});
