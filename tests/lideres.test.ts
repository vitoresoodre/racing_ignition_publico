import { describe, expect, it } from 'vitest';
import {
  agruparPorTurno, cartaoVisivel, periodoDoTurno, quemMaisLiderou, textoPosicoes, vezesProgressao, vezesTop1,
  type LinhaLider,
} from '../src/lib/lideres';
import type { Divisao } from '../supabase/functions/_shared/pi';

// Exemplo do esboço "Hall dos líderes" (seção 40.8): 3 turnos.
const turno = (n: number) => ({ inicio: '2026-10-06T03:00:00Z', fim: '2026-11-05T03:00:00Z', fechado_em: `2026-11-0${n}T03:10:00Z`, ranking_total: 58 });
const top1 = (n: number, divisao: Divisao, piloto: string): LinhaLider => ({
  turno_numero: n, tipo: 'top1', divisao, piloto_id: piloto, posicao_fim: 1, posicao_inicio: null, posicoes: null,
  pi_fechamento: 1500, corridas_turno: 10, piloto: { psn_id: piloto, avatar_caminho: null }, turno: turno(n),
});
const progressao = (n: number, piloto: string, de: number, para: number): LinhaLider => ({
  turno_numero: n, tipo: 'progressao', divisao: null, piloto_id: piloto, posicao_fim: para, posicao_inicio: de, posicoes: de - para,
  pi_fechamento: 1400, corridas_turno: 6, piloto: { psn_id: piloto, avatar_caminho: null }, turno: turno(n),
});

const linhas: LinhaLider[] = [
  top1(1, 'faisca', 'nina.gt'), top1(1, 'chama', 'GuiCurva'), top1(1, 'ignicao', 'VelozBR'), top1(1, 'combustao', 'kaio_gt'),
  progressao(1, 'Rookie_Rafa', 31, 17),
  top1(2, 'ignicao', 'VelozBR'), top1(2, 'combustao', 'kaio_gt'), top1(2, 'chama', 'GuiCurva'), top1(2, 'faisca', 'nina.gt'),
  progressao(2, 'BiaTurn1', 20, 11),
  top1(3, 'ignicao', 'VelozBR'), top1(3, 'combustao', 'GuiCurva'), top1(3, 'chama', 'BiaTurn1'), top1(3, 'faisca', 'Rookie_Rafa'),
  progressao(3, 'Rookie_Rafa', 12, 11),
];

describe('agruparPorTurno', () => {
  const turnos = agruparPorTurno(linhas);

  it('do turno mais novo para o mais antigo, com as divisões da Ignição à Faísca', () => {
    expect(turnos.map((t) => t.numero)).toEqual([3, 2, 1]);
    expect(turnos[2].top1.map((l) => l.divisao)).toEqual(['ignicao', 'combustao', 'chama', 'faisca']);
    expect(turnos[2].top1.map((l) => l.piloto_id)).toEqual(['VelozBR', 'kaio_gt', 'GuiCurva', 'nina.gt']);
  });

  it('guarda a progressão e os dados do turno', () => {
    expect(turnos[2].progressao?.piloto_id).toBe('Rookie_Rafa');
    expect(turnos[2].progressao?.posicoes).toBe(14);
    expect(turnos[0].rankingTotal).toBe(58);
  });

  it('turno sem progressão fica com null', () => {
    expect(agruparPorTurno([top1(4, 'chama', 'x')])[0].progressao).toBeNull();
    expect(agruparPorTurno([])).toEqual([]);
  });
});

describe('quemMaisLiderou', () => {
  const maiores = quemMaisLiderou(agruparPorTurno(linhas));

  it('ordena pelo total de Top 1; no empate, mais vezes na divisão mais alta', () => {
    // VelozBR 3 (Ignição ×3) e GuiCurva 3 (Combustão ×1, Chama ×2): a Ignição desempata
    expect(maiores.map((m) => [m.psnId, m.total])).toEqual([
      ['VelozBR', 3], ['GuiCurva', 3], ['kaio_gt', 2], ['nina.gt', 2], ['BiaTurn1', 1],
    ]);
  });

  it('conta por divisão, da mais alta para a mais baixa', () => {
    expect(maiores[1].porDivisao).toEqual([{ divisao: 'combustao', vezes: 1 }, { divisao: 'chama', vezes: 2 }]);
  });

  it('limita a quantidade', () => {
    expect(quemMaisLiderou(agruparPorTurno(linhas), 2)).toHaveLength(2);
  });
});

describe('contadores para a imagem', () => {
  const turnos = agruparPorTurno(linhas);

  it('conta só até o turno da imagem', () => {
    expect(vezesTop1(turnos, 'GuiCurva', 'chama', 1)).toBe(1);
    expect(vezesTop1(turnos, 'GuiCurva', 'chama', 3)).toBe(2);
    expect(vezesTop1(turnos, 'GuiCurva', 'combustao', 3)).toBe(1);
    expect(vezesProgressao(turnos, 'Rookie_Rafa', 1)).toBe(1);
    expect(vezesProgressao(turnos, 'Rookie_Rafa', 3)).toBe(2);
  });
});

describe('cartaoVisivel', () => {
  const fechado = '2026-11-05T03:00:00Z';

  it('aparece do fechamento até completar os dias', () => {
    expect(cartaoVisivel(fechado, 7, new Date('2026-11-05T03:00:01Z'))).toBe(true);
    expect(cartaoVisivel(fechado, 7, new Date('2026-11-12T02:59:59Z'))).toBe(true);
    expect(cartaoVisivel(fechado, 7, new Date('2026-11-12T03:00:00Z'))).toBe(false);
  });

  it('não aparece antes do fechamento nem com o turno aberto', () => {
    expect(cartaoVisivel(fechado, 7, new Date('2026-11-04T00:00:00Z'))).toBe(false);
    expect(cartaoVisivel(null, 7)).toBe(false);
  });
});

describe('textos', () => {
  it('período no horário de Brasília', () => {
    expect(periodoDoTurno('2026-10-06T03:00:00Z', '2026-11-05T03:00:00Z')).toBe('06/10 a 05/11');
    expect(periodoDoTurno('', '')).toBe('');
  });

  it('posições no singular e no plural', () => {
    expect(textoPosicoes(1)).toBe('+1 posição');
    expect(textoPosicoes(14)).toBe('+14 posições');
  });
});
