import { describe, expect, it } from 'vitest';
import { conflitoNoGrid, cruza, type Compromisso } from '../src/lib/agendaRegras';

const h = (hhmm: string) => `2026-10-21T${hhmm}:00-03:00`;

const prova = (id: string, inicio: string, fim: string, situacao: 'grid' | 'fila' = 'grid'): Compromisso => ({
  lobby_id: id, nome: id, pista: 'Spa', tipo: 'competitiva', horario_largada: h(inicio), fim_estimado: h(fim), situacao,
});

describe('Agenda: janelas que cruzam (seção 59)', () => {
  it('cruza quando uma começa antes de a outra acabar', () => {
    expect(cruza({ inicio: h('21:00'), fim: h('21:58') }, { inicio: h('21:40'), fim: h('22:40') })).toBe(true);
    expect(cruza({ inicio: h('21:40'), fim: h('22:40') }, { inicio: h('21:00'), fim: h('21:58') })).toBe(true);
    expect(cruza({ inicio: h('21:00'), fim: h('23:00') }, { inicio: h('21:30'), fim: h('22:00') })).toBe(true);
  });

  it('encostar não cruza', () => {
    expect(cruza({ inicio: h('21:00'), fim: h('21:58') }, { inicio: h('21:58'), fim: h('22:50') })).toBe(false);
    expect(cruza({ inicio: h('21:00'), fim: h('21:58') }, { inicio: h('22:10'), fim: h('23:00') })).toBe(false);
  });
});

describe('Agenda: conflito com as minhas provas', () => {
  const minhas = [prova('C', '23:00', '23:55'), prova('A', '21:00', '21:58'), prova('F', '21:30', '22:30', 'fila')];

  it('acha o primeiro lobby do grid que cruza', () => {
    expect(conflitoNoGrid('B', { inicio: h('21:40'), fim: h('23:10') }, minhas)?.lobby_id).toBe('A');
  });

  it('a fila não conta', () => {
    expect(conflitoNoGrid('B', { inicio: h('22:00'), fim: h('22:50') }, minhas)).toBeNull();
  });

  it('o próprio lobby fica de fora', () => {
    expect(conflitoNoGrid('A', { inicio: h('21:00'), fim: h('21:58') }, minhas)).toBeNull();
  });
});
