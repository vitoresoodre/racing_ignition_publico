import { describe, expect, it } from 'vitest';
import {
  alteracoesDaCorrida, casaBusca, ordenarFila, textoAlteracao, textoDoPrazo, venceEm, type EdicaoResultado, type ItemFila, type TipoItemFila,
} from '../src/lib/painelComissario';

const P = { contestacaoPrazoHoras: 48, cancelamentoAutoDias: 7 };
const AGORA = new Date('2026-10-15T12:00:00Z').getTime();
const H = 3600_000;

const item = (id: string, tipo: TipoItemFila, referencia: string, prioritario = false): ItemFila<null> => ({
  tipo, id, vence: venceEm(tipo, referencia, P), desde: new Date(referencia).getTime(), prioritario, dado: null,
});

describe('quando vence', () => {
  it('contestação e incidente: 48 h depois da referência; sem resultado: 7 dias depois da largada', () => {
    expect(venceEm('contestacao', '2026-10-15T00:00:00Z', P)).toBe(new Date('2026-10-17T00:00:00Z').getTime());
    expect(venceEm('incidente', '2026-10-15T00:00:00Z', P)).toBe(new Date('2026-10-17T00:00:00Z').getTime());
    expect(venceEm('sem_resultado', '2026-10-13T00:00:00Z', P)).toBe(new Date('2026-10-20T00:00:00Z').getTime());
  });
});

describe('ordem da fila', () => {
  // c1 publicada há 42 h (fecha em 6 h); i1 aberto há 3 h (vence em 45 h); s1 largou há 52 h (vence em 116 h);
  // c2 publicada há 18 h (fecha em 30 h); c3 de Elite, publicada há 10 h (fecha em 38 h).
  const fila = [
    item('s1', 'sem_resultado', '2026-10-13T08:00:00Z'),
    item('c2', 'contestacao', '2026-10-14T18:00:00Z'),
    item('i1', 'incidente', '2026-10-15T09:00:00Z'),
    item('c1', 'contestacao', '2026-10-13T18:00:00Z'),
    item('c3', 'contestacao', '2026-10-15T02:00:00Z', true),
  ];

  it('a que vence antes primeiro', () => {
    expect(ordenarFila(fila, false).map((x) => x.id)).toEqual(['c1', 'c2', 'c3', 'i1', 's1']);
  });

  it('com prioridade, Elite e Líder passam na frente só dentro do próprio tipo', () => {
    expect(ordenarFila(fila, true).map((x) => x.id)).toEqual(['c3', 'c1', 'c2', 'i1', 's1']);
  });

  it('a prioridade de um tipo não passa à frente de outro tipo', () => {
    const f = [item('i1', 'incidente', '2026-10-14T00:00:00Z'), item('c9', 'contestacao', '2026-10-15T11:00:00Z', true)];
    expect(ordenarFila(f, true).map((x) => x.id)).toEqual(['i1', 'c9']);
  });
});

describe('texto do prazo', () => {
  it('contestação dentro do prazo: "fecha em", vermelho com menos de 12 h', () => {
    expect(textoDoPrazo({ tipo: 'contestacao', vence: AGORA + 6 * H, desde: AGORA - 10 * H }, AGORA)).toEqual({ texto: 'fecha em 6 h', urgente: true });
    expect(textoDoPrazo({ tipo: 'contestacao', vence: AGORA + 30 * H, desde: AGORA - 10 * H }, AGORA)).toEqual({ texto: 'fecha em 30 h', urgente: false });
  });

  it('contestação depois do prazo, incidente e sem resultado: há quanto tempo espera', () => {
    expect(textoDoPrazo({ tipo: 'contestacao', vence: AGORA - H, desde: AGORA - 20 * H }, AGORA)).toEqual({ texto: 'há 20 h', urgente: true });
    expect(textoDoPrazo({ tipo: 'incidente', vence: AGORA + 45 * H, desde: AGORA - 3 * H }, AGORA)).toEqual({ texto: 'há 3 h', urgente: false });
    expect(textoDoPrazo({ tipo: 'sem_resultado', vence: AGORA + 116 * H, desde: AGORA - 30 * H }, AGORA)).toEqual({ texto: 'há 30 h', urgente: true });
  });
});

describe('busca das publicadas', () => {
  it('lobby, pista ou host, sem maiúsculas nem acentos', () => {
    expect(casaBusca('suzuka', 'Gr.3 quinta', 'Suzuka Circuit', 'Ren_Live')).toBe(true);
    expect(casaBusca('ren', 'Gr.3 quinta', 'Suzuka', 'Ren_Live')).toBe(true);
    expect(casaBusca('ignicao', 'Liga Ignição', 'Monza', null)).toBe(true);
    expect(casaBusca('spa', 'Gr.3 quinta', 'Suzuka', 'Ren_Live')).toBe(false);
    expect(casaBusca('  ', 'qualquer')).toBe(true);
  });
});

describe('alterações na aba Publicadas', () => {
  const log: EdicaoResultado[] = [
    { acao: 'publicacao', feitoEm: '2026-11-01T22:00:00Z', usuarioId: 'host', usuario: 'Hostinho' },
    { acao: 'correcao', feitoEm: '2026-11-02T10:00:00Z', usuarioId: 'com1', usuario: 'Comissa' },
    { acao: 'correcao', feitoEm: '2026-11-01T23:00:00Z', usuarioId: 'host', usuario: 'Hostinho' },
    { acao: 'mudanca_tipo', feitoEm: '2026-11-02T12:00:00Z', usuarioId: 'com2', usuario: 'Outro' },
  ];

  it('tira a publicação do host e põe a mais recente primeiro', () => {
    expect(alteracoesDaCorrida(log, 'host').map((e) => e.usuarioId)).toEqual(['com2', 'com1', 'host']);
  });

  it('publicação feita por quem não é o host conta como alteração', () => {
    const r = alteracoesDaCorrida([{ ...log[0], usuarioId: 'com1', usuario: 'Comissa' }], 'host');
    expect(r).toHaveLength(1);
    expect(textoAlteracao(r[0], 'host')).toBe('Publicada por Comissa');
  });

  it('texto de cada ação, com (host) quando foi ele', () => {
    expect(textoAlteracao(log[1], 'host')).toBe('Corrigida por Comissa');
    expect(textoAlteracao(log[2], 'host')).toBe('Corrigida por Hostinho (host)');
    expect(textoAlteracao(log[3], 'host')).toBe('Mudada para amistosa por Outro');
  });
});
