import { describe, expect, it } from 'vitest';
import { algumPrazoAberto, estadoDaContestacao, estadoDoIncidente, prazosDoRelato, quandoCurto } from '../src/lib/relatos';

// 31/10/2026 15:00 em Brasília (18:00 UTC)
const AGORA = Date.UTC(2026, 9, 31, 18, 0);
const H = 3_600_000;

describe('prazos do cartão de chamada', () => {
  it('mostra só os prazos que valem para a pessoa, riscando o vencido', () => {
    expect(prazosDoRelato({ pista: AGORA + H, resultado: null, agora: AGORA })).toEqual([{ rotulo: 'Na pista', ate: AGORA + H, vencido: false }]);
    const dois = prazosDoRelato({ pista: AGORA - H, resultado: AGORA + 30 * H, agora: AGORA });
    expect(dois.map((p) => [p.rotulo, p.vencido])).toEqual([['Na pista', true], ['No resultado', false]]);
    expect(algumPrazoAberto(dois)).toBe(true);
  });
  it('some quando todos venceram', () => {
    expect(algumPrazoAberto(prazosDoRelato({ pista: AGORA - H, resultado: AGORA - 1, agora: AGORA }))).toBe(false);
    expect(algumPrazoAberto(prazosDoRelato({ pista: null, resultado: null, agora: AGORA }))).toBe(false);
  });
});

describe('quando, em poucas palavras', () => {
  it('hoje, amanhã, ontem ou a data', () => {
    expect(quandoCurto(AGORA + 6.5 * H, AGORA)).toBe('hoje 21:30');
    expect(quandoCurto(AGORA + 31 * H, AGORA)).toBe('amanhã 22:00');
    expect(quandoCurto(AGORA - 24 * H, AGORA)).toBe('ontem 15:00');
    expect(quandoCurto(AGORA + 72 * H, AGORA)).toBe('03/11 15:00');
  });
});

describe('estado do relato', () => {
  it('incidente aberto: em votação (com a votação) ou aguardando', () => {
    expect(estadoDoIncidente('aberto', true, false)).toMatchObject({ chave: 'votacao', etiqueta: 'Em votação', etapa: 1 });
    expect(estadoDoIncidente('aberto', false, false)).toMatchObject({ chave: 'aguardando', etapa: 1, etapas: ['Enviado', 'Com os comissários', 'Decidido'] });
  });
  it('incidente decidido: procedente ou não', () => {
    expect(estadoDoIncidente('penalidade', true, true)).toMatchObject({ chave: 'procedente', etapa: 2, etapas: ['Enviado', 'Em votação', 'Decidido'] });
    expect(estadoDoIncidente('advertencia', true, false)).toMatchObject({ chave: 'procedente', etapas: ['Enviado', 'Com os comissários', 'Decidido'] });
    expect(estadoDoIncidente('incidente_corrida', true, true)).toMatchObject({ chave: 'nao', etiqueta: 'Não procedente' });
  });
  it('contestação', () => {
    expect(estadoDaContestacao('aberta')).toMatchObject({ chave: 'aguardando', etapa: 1 });
    expect(estadoDaContestacao('corrigida')).toMatchObject({ chave: 'procedente', etiqueta: 'Resultado corrigido' });
    expect(estadoDaContestacao('mantida')).toMatchObject({ chave: 'nao', etiqueta: 'Resultado mantido' });
  });
});
