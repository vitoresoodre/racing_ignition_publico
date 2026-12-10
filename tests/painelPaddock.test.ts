import { describe, expect, it } from 'vitest';
import {
  alertas, ativo, celulaEtapa, corteDoRitmo, etapasDoCampeonato, filtrar, pistasDoRitmo, resumoCampeonato, formatarVolta, numerosDe, ordenar, planilha, posicaoMedia, presenca, resumo,
  type LinhaCampeonatoPainel, type MembroPainel, type NumerosOrigem, type PainelPaddock, type RitmoPainel,
} from '../src/lib/painelPaddock';

const AGORA = new Date('2026-11-16T12:00:00Z').getTime();
const diasAtras = (d: number) => new Date(AGORA - d * 86_400_000).toISOString();
const num = (x: Partial<NumerosOrigem>): NumerosOrigem =>
  ({ corridas: 0, grid: 0, dns: 0, saiu: 0, dnf: 0, pos_soma: 0, pos_n: 0, vitorias: 0, podios: 0, ...x });

function membro(psn: string, x: Partial<MembroPainel> & { priv?: Partial<NumerosOrigem>; lid?: Partial<NumerosOrigem> }): MembroPainel {
  return {
    piloto_id: psn, psn_id: psn, avatar_caminho: null, papel: 'membro', apoiador: false, entrou_em: diasAtras(60),
    divisao: null, pi: 1300, equipamento: null, ultima_em: diasAtras(1), procedentes: 0, confirma_min: null,
    host: { priv: 0, lid: 0 }, ...x,
    origens: { priv: x.priv ? num(x.priv) : null, lid: x.lid ? num(x.lid) : null },
  };
}

const A = membro('Alfa', { papel: 'lider', priv: { corridas: 4, grid: 4, pos_soma: 6, pos_n: 3 }, lid: { corridas: 2, grid: 2, pos_soma: 2, pos_n: 2 } });
const B = membro('Bravo', { apoiador: true, priv: { corridas: 1, grid: 3, dns: 2 }, ultima_em: diasAtras(20), entrou_em: diasAtras(5) });
const C = membro('Charlie', { ultima_em: null });
const PAINEL: PainelPaddock = {
  inicio: diasAtras(30), lider_id: 'Alfa', lobbies: { priv: 5, lid: 2 }, lobbies_anterior: { priv: 4, lid: 1 },
  semanas: [], membros: [A, B, C],
};

describe('painel do paddock (seção 78)', () => {
  it('soma as origens', () => {
    expect(numerosDe(A, 'tudo').corridas).toBe(6);
    expect(numerosDe(A, 'lid').corridas).toBe(2);
    expect(numerosDe(C, 'tudo').grid).toBe(0);
  });

  it('presença e posição média', () => {
    expect(presenca(numerosDe(B, 'tudo'))).toBe(33);
    expect(presenca(numerosDe(C, 'tudo'))).toBeNull();
    expect(posicaoMedia(numerosDe(A, 'tudo'))).toBeCloseTo(8 / 5);
    expect(posicaoMedia(numerosDe(A, 'priv'))).toBe(2);
  });

  it('ativo em 14 dias', () => {
    expect(ativo(A, AGORA)).toBe(true);
    expect(ativo(B, AGORA)).toBe(false);
    expect(ativo(C, AGORA)).toBe(false);
  });

  it('ordena pela métrica, sem dado vai para o fim', () => {
    expect(ordenar([C, B, A], 'freq', 'tudo').map((m) => m.psn_id)).toEqual(['Alfa', 'Bravo', 'Charlie']);
    expect(ordenar([C, B, A], 'pres', 'tudo').map((m) => m.psn_id)).toEqual(['Alfa', 'Bravo', 'Charlie']);
    expect(ordenar([C, B, A], 'pos', 'tudo').map((m) => m.psn_id)).toEqual(['Alfa', 'Bravo', 'Charlie']);
  });

  it('filtra apoiadores e pilotos', () => {
    expect(filtrar([A, B, C], 'apo').map((m) => m.psn_id)).toEqual(['Bravo']);
    expect(filtrar([A, B, C], 'pil').map((m) => m.psn_id)).toEqual(['Alfa', 'Charlie']);
  });

  it('resumo com a variação', () => {
    const r = resumo(PAINEL, 'tudo', AGORA);
    expect(r.ativos).toBe(1);
    expect(r.lobbies).toBe(7);
    expect(r.variacao).toBe(40);
    expect(r.presenca).toBe(78);
    expect(resumo(PAINEL, 'priv', AGORA).lobbies).toBe(5);
    expect(resumo({ ...PAINEL, lobbies_anterior: null }, 'tudo', AGORA).variacao).toBeNull();
  });

  it('alertas', () => {
    const a = alertas(PAINEL, 'tudo', AGORA);
    expect(a.sumidos.map((m) => m.psn_id)).toEqual(['Bravo', 'Charlie']);
    expect(a.dnsAlto.map((m) => m.psn_id)).toEqual(['Bravo']);
    expect(a.novos.map((m) => m.psn_id)).toEqual(['Bravo']);
  });

  it('volta e planilha', () => {
    expect(formatarVolta(81210)).toBe('1:21,210');
    const csv = planilha([A], 'tudo', AGORA).split('\n');
    expect(csv).toHaveLength(2);
    expect(csv[1].split(';').slice(0, 7)).toEqual(['Alfa', 'lider', 'não', '', '1300', '', '6']);
  });
});

describe('painel do paddock: campeonatos e ritmo (78.5 e 78.6)', () => {
  const lob = (etapa: number, estado: string) => ({ etapa, lobby: { pista: 'Spa', horario_largada: `2026-11-0${etapa}T21:00:00Z`, estado, encerrado_em: null } });
  const etapas = etapasDoCampeonato(4, [lob(1, 'publicado'), lob(2, 'publicado'), lob(3, 'publicado'), lob(4, 'agendado')]);
  const linha = (id: string, grupo: number, posicao: number, pontos: number, e: LinhaCampeonatoPainel['etapas']): LinhaCampeonatoPainel =>
    ({ grupo, posicao, piloto_id: id, psn_id: id, pontos, etapas: e });
  const L = [
    linha('A', 1, 1, 65, { 1: { pos: 1, status: 'FIN', pts: 25 }, 2: { pos: 1, status: 'FIN', pts: 25 }, 3: { pos: 3, status: 'FIN', pts: 15 } }),
    linha('B', 1, 2, 40, { 1: { pos: 2, status: 'FIN', pts: 18 }, 2: { pos: null, status: 'DNS', pts: 0 }, 3: { pos: 2, status: 'FIN', pts: 18 } }),
    linha('C', 1, 3, 12, { 3: { pos: 4, status: 'FIN', pts: 12 } }),
  ];

  it('etapas feitas e células', () => {
    expect(etapas.map((e) => e.feita)).toEqual([true, true, true, false]);
    expect(celulaEtapa(L[1], etapas[1])).toBe('DNS');
    expect(celulaEtapa(L[2], etapas[0])).toBe('—');
    expect(celulaEtapa(L[0], etapas[3])).toBe('');
    expect(celulaEtapa(L[0], etapas[2])).toBe('3');
  });

  it('resumo do campeonato', () => {
    const tit = ['A', 'B', 'C', 'D'].map((x) => ({ piloto_id: x, psn_id: x }));
    const r = resumoCampeonato(L, etapas, 25, tit, [{ piloto_id: 'A', psn_id: 'A' }, { piloto_id: 'E', psn_id: 'E' }]);
    expect(r.feitas).toBe(3);
    expect(r.presenca).toBe(50); // 3 + 2 + 1 + 0 de 12
    expect(r.dns).toBe(1);
    expect(r.vantagem[0].pontos).toBe(25);
    expect(r.emJogo).toBe(25);
    expect(r.faltosos).toEqual(['C', 'D']);
    expect(r.foraDoCampeonato).toEqual(['E']);
  });

  it('ritmo por pista e corte', () => {
    const rt = (pista: string, id: string, ms: number): RitmoPainel =>
      ({ pista, categoria: 'Gr.3', piloto_id: id, psn_id: id, avatar_caminho: null, n: 1, media_ms: ms, melhor_ms: ms });
    const p = pistasDoRitmo([rt('Spa', 'A', 90), rt('Suzuka', 'A', 80), rt('Suzuka', 'B', 70)]);
    expect(p.map((x) => x.pista)).toEqual(['Suzuka', 'Spa']);
    expect(p[0].pilotos.map((x) => x.psn_id)).toEqual(['B', 'A']);
    expect(corteDoRitmo(9, 2)).toEqual([5, 4]);
    expect(corteDoRitmo(3, 4)).toEqual([1, 1, 1]);
  });
});
