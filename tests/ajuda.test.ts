import { describe, expect, it } from 'vitest';
import { buscar, normalizar, TOPICOS, topicosVisiveis } from '../src/lib/ajuda';

const todos = topicosVisiveis({ pi: true, paddock: true, incidente: true, agenda: true, estruturado: true, planos: true, f1: true });

describe('ajuda', () => {
  it('normaliza acento e maiúscula', () => {
    expect(normalizar('Código DA Sála')).toBe('codigo da sala');
  });

  it('acha pela palavra sem acento e põe primeiro quem bate na pergunta', () => {
    const r = buscar(todos, 'codigo sala');
    expect(r.length).toBeGreaterThan(0);
    expect(r[0].pergunta.p).toMatch(/código da sala/i);
  });

  it('todas as palavras precisam aparecer', () => {
    expect(buscar(todos, 'dns xyzabc')).toEqual([]);
    expect(buscar(todos, 'dns').length).toBeGreaterThan(0);
  });

  it('busca curta demais não acha nada', () => {
    expect(buscar(todos, 'a')).toEqual([]);
  });

  it('esconde o tópico que a pessoa não enxerga', () => {
    const sem = topicosVisiveis({ pi: false, paddock: false, incidente: false, agenda: false, estruturado: false, planos: false, f1: false }).map((t) => t.id);
    expect(sem).not.toContain('pi');
    expect(sem).not.toContain('paddock');
    expect(sem).not.toContain('conduta');
    expect(sem).not.toContain('agenda');
    expect(sem).not.toContain('estruturado');
    expect(sem).not.toContain('planos');
    expect(sem).not.toContain('f1');
    expect(buscar(topicosVisiveis({ pi: true, paddock: true, incidente: false, agenda: true, estruturado: true, planos: true, f1: true }), 'recurso')).toEqual([]);
  });

  it('os ids não repetem', () => {
    expect(new Set(TOPICOS.map((t) => t.id)).size).toBe(TOPICOS.length);
  });

  it('o tópico Planos responde assinar e cancelar', () => {
    const achados = buscar(todos, 'cancelar renovação').map((a) => a.topico.id);
    expect(achados).toContain('planos');
  });
});
