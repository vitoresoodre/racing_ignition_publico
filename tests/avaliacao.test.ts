import { describe, expect, it } from 'vitest';
import {
  CHAVE_TELA_AVALIACAO, emAvaliacao, fraseAvaliacao, precisaTelaAvaliacao, resumoAvaliacao, textoAvaliacao,
  type CorridaDaAvaliacao, type ResultadoAvaliacao,
} from '../src/lib/avaliacao';
import { divisaoDaCarta } from '../src/lib/carta';

const corrida = (status: CorridaDaAvaliacao['status'], total: number, piDepois: number, extra: Partial<CorridaDaAvaliacao> = {}): CorridaDaAvaliacao => ({
  lobby_id: `l${piDepois}`, nome: 'Lobby', pista: 'Daytona', largada: '2026-11-10T22:00:00Z', status, posicao: status === 'FIN' ? 3 : null,
  pontos: total, fator_grid: 1, superacao: 0, pole: 0, posicoes: 0, penalidade: status === 'FIN' ? 0 : total, total, pi_depois: piDepois, ...extra,
});

describe('fase de avaliação (seção 68.4)', () => {
  it('texto do progresso', () => {
    expect(textoAvaliacao(2, 5)).toBe('Em avaliação · 2 de 5');
    expect(textoAvaliacao(0, 5)).toBe('Em avaliação · 0 de 5');
    expect(textoAvaliacao(7, 5)).toBe('Em avaliação · 5 de 5');
  });

  it('quem está em avaliação', () => {
    expect(emAvaliacao({ em_avaliacao: true })).toBe(true);
    expect(emAvaliacao({ em_avaliacao: false })).toBe(false);
    expect(emAvaliacao(null)).toBe(false);
    expect(emAvaliacao({})).toBe(false);
  });

  it('a tela aparece uma vez, depois da avaliação e com a divisão', () => {
    const base = { em_avaliacao: false, avaliacao_concluida_em: '2026-11-10T22:00:00Z', divisao: 'chama' as const, novidades_vistas: {} };
    expect(precisaTelaAvaliacao(base)).toBe(true);
    expect(precisaTelaAvaliacao({ ...base, divisao: null })).toBe(false);
    expect(precisaTelaAvaliacao({ ...base, em_avaliacao: true })).toBe(false);
    expect(precisaTelaAvaliacao({ ...base, avaliacao_concluida_em: null })).toBe(false);
    expect(precisaTelaAvaliacao({ ...base, novidades_vistas: { [CHAVE_TELA_AVALIACAO]: '2026-11-11T07:00:00Z' } })).toBe(false);
    expect(precisaTelaAvaliacao(null)).toBe(false);
  });

  it('a conta: entrada + corridas + DNS + outros = PI final', () => {
    const r: ResultadoAvaliacao = {
      em_avaliacao: false, corridas: 5, meta: 5, pi_entrada: 1200, pi: 1290, divisao: 'chama', percentual: 45,
      corridas_lista: [
        corrida('FIN', 31.44, 1231.44, { superacao: 12 }),
        corrida('DNS', -25, 1206.44),
        corrida('FIN', 20, 1226.44),
        corrida('DNF', -15, 1211.44),
        corrida('FIN', 25, 1236.44),
        corrida('FIN', 10, 1236.44 - 5 + 10), // 5 de punição de conduta antes desta
      ],
    };
    const s = resumoAvaliacao(r);
    expect(s.corridas).toHaveLength(5);
    expect(s.dns).toHaveLength(1);
    expect(s.somaCorridas).toBe(71.44);
    expect(s.somaDns).toBe(-25);
    expect(s.piFinal).toBe(1241.44);
    expect(s.outros).toBe(-5);
  });

  it('frase do resultado', () => {
    expect(fraseAvaliacao('Chama', 45)).toBe('Foram levados em conta estes resultados e por isso você entrou na Chama (Top 45%).');
    expect(fraseAvaliacao('Faísca', null)).toBe('Foram levados em conta estes resultados e por isso você entrou na Faísca.');
    expect(fraseAvaliacao(null, null)).toContain('próxima atualização');
  });

  it('a carta mostra "Em avaliação" no lugar da divisão', () => {
    expect(divisaoDaCarta(null, true).nome).toBe('Em avaliação');
    expect(divisaoDaCarta(null).nome).toBe('Sem divisão');
    expect(divisaoDaCarta('chama').nome).toBe('Chama');
  });
});
