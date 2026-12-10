import { describe, expect, it } from 'vitest';
import { beneficiosDoPlano } from '../src/lib/planos';

// Parâmetros de 15/10/2026.
const p = {
  lobby_amistosa_dia_piloto: 1, lobby_competitiva_dia_piloto: 1, lobby_amistosa_dia_plus: 2, lobby_competitiva_dia_plus: 2,
  contestacao_cota_semana_piloto: 0, contestacao_cota_semana_plus: 1, contestacao_cota_semana_elite: 3, contestacao_cota_semana_lider: 9,
  incidente_cota_mes_piloto: 0, incidente_cota_mes_plus: 3, incidente_cota_mes_elite: 5, incidente_cota_mes_lider: 10,
  lobby_salvo_max_piloto: 0, lobby_salvo_max_plus: 1, lobby_salvo_max_elite: 5, lobby_salvo_max_lider: 10, lobby_salvo_teto: 10,
  historico_corridas_piloto: 30, historico_corridas_plus: 60,
  comparar_piloto: 0, comparar_plus: 0, comparar_elite: 1, comparar_lider: 1,
  paddock_apoiadores_max: 32, paddock_moderadores_max: 3,
};

describe('benefícios de cada plano pelos parâmetros', () => {
  it('Piloto (grátis)', () => {
    expect(beneficiosDoPlano('piloto', p, true)).toEqual([
      'Corre e entra em lobbies sem limite, com PI, ranking e insígnias',
      'Cria 1 amistosa e 1 competitiva pública por dia',
      'Histórico das últimas 30 corridas',
      'Carta do Piloto grafite',
    ]);
  });

  it('Plus, com e sem o incidente liberado', () => {
    expect(beneficiosDoPlano('plus', p, true)).toEqual([
      'Cria 2 amistosas e 2 competitivas públicas por dia',
      'Contesta 1 resultado por semana',
      'Abre 3 incidentes de corrida por mês',
      '1 lobby salvo, para criar de novo com 2 toques',
      'Histórico das últimas 60 corridas',
      'Carta laranja metálica e selo Plus',
    ]);
    expect(beneficiosDoPlano('plus', p, false)).not.toContain('Abre 3 incidentes de corrida por mês');
  });

  it('Elite e Líder', () => {
    expect(beneficiosDoPlano('elite', p, true)).toEqual([
      'Cria lobbies públicos sem limite',
      'Contesta 3 resultados por semana',
      'Abre 5 incidentes de corrida por mês',
      '5 lobbies salvos',
      'Todo o histórico de corridas',
      'Comparar com outros pilotos',
      'Prioridade na fila do comissário',
      'Carta holográfica, foto sem fundo e selo Elite',
    ]);
    const lider = beneficiosDoPlano('lider', p, true);
    expect(lider).toContain('Seu paddock: membros sem limite, 32 apoiadores e 3 moderadores');
    expect(lider).toContain('10 lobbies salvos, divididos com os moderadores');
    expect(lider).toContain('Contesta 9 resultados por semana');
  });

  it('Líder do Paddock Plus: o dobro de apoiadores, o resto igual ao Líder (seções 29.8 e 60.6)', () => {
    const q = { ...p, paddock_apoiadores_max_lider_plus: 64, contestacao_cota_semana_lider_plus: 9, incidente_cota_mes_lider_plus: 10,
      lobby_salvo_max_lider_plus: 10, comparar_lider_plus: 1 };
    const plus = beneficiosDoPlano('lider_plus', q, true);
    expect(plus).toContain('Seu paddock: membros sem limite, 64 apoiadores e 3 moderadores');
    const lider = beneficiosDoPlano('lider', q, true);
    const comum = (t: string) => !t.startsWith('Seu paddock') && !t.startsWith('Carta') && !t.startsWith('Campeonato');
    expect(plus.filter(comum)).toEqual(lider.filter(comum));
    expect(plus).toContain('Carta vinho com ouro e rubi, foto sem fundo e selo 👑 Líder Plus');
  });

  it('acompanha a mudança de um parâmetro', () => {
    expect(beneficiosDoPlano('plus', { ...p, lobby_amistosa_dia_plus: 3 }, false)[0]).toBe('Cria 3 amistosas e 2 competitivas públicas por dia');
  });

  it('lobby privado e competitivas por semana (seção 60.6, 22/10)', () => {
    const q: Record<string, number | undefined> = { ...p, lobby_amistosa_dia_plus: undefined, lobby_competitiva_dia_plus: undefined,
      lobby_competitiva_semana_plus: 2, lobby_paddock_piloto: 0 };
    const plus = beneficiosDoPlano('plus', q, false);
    expect(plus[0]).toBe('Cria amistosas sem limite e 2 competitivas por semana, públicas e privadas somadas');
    expect(plus).toContain('Cria lobbies privados nos paddocks de que é membro');
    expect(beneficiosDoPlano('piloto', q, false)).not.toContain('Cria lobbies privados nos paddocks de que é membro');
    expect(beneficiosDoPlano('elite', q, false)).toContain('Cria lobbies privados nos paddocks de que é membro');
  });

  it('Piloto sem competitiva pública e sem corrida em dupla (23/10)', () => {
    const q: Record<string, number | undefined> = { ...p, lobby_amistosa_dia_piloto: undefined, lobby_competitiva_dia_piloto: 0,
      corrida_time_piloto: 0, corrida_time_plus: 1, corrida_time_elite: 1 };
    const piloto = beneficiosDoPlano('piloto', q, false);
    expect(piloto[1]).toBe('Cria amistosas públicas sem limite');
    expect(piloto).not.toContain('Cria corrida em dupla (conta como amistosa ou competitiva)');
    expect(beneficiosDoPlano('plus', q, false)).toContain('Cria corrida em dupla (conta como amistosa ou competitiva)');
    expect(beneficiosDoPlano('elite', q, false)).toContain('Cria corrida em dupla (conta como amistosa ou competitiva)');
  });

  it('multiclasse, lobby exclusivo e campeonato (24/10)', () => {
    const q: Record<string, number | undefined> = { ...p, multiclasse_piloto: 0, multiclasse_plus: 0, multiclasse_elite: 1,
      multiclasse_lider: 1, multiclasse_lider_plus: 1, campeonato_pilotos_max: 32, campeonato_pilotos_max_lider_plus: 64 };
    const multi = 'Cria lobby multiclasse, Gr.3 + Gr.1 (conta como amistosa ou competitiva)';
    expect(beneficiosDoPlano('plus', q, false)).not.toContain(multi);
    expect(beneficiosDoPlano('elite', q, false)).toContain(multi);
    expect(beneficiosDoPlano('elite', q, false)).not.toContain('Cria lobby exclusivo, só para os apoiadores');
    const lider = beneficiosDoPlano('lider', q, false);
    expect(lider).toContain(multi);
    expect(lider).toContain('Cria lobby exclusivo, só para os apoiadores');
    expect(lider).toContain('Campeonato do paddock com até 32 pilotos');
    expect(beneficiosDoPlano('lider_plus', q, false)).toContain('Campeonato do paddock com até 64 pilotos');
  });

  it('lobby estruturado do Elite para cima (24/10)', () => {
    const q: Record<string, number | undefined> = { ...p, lobby_estruturado_piloto: 0, lobby_estruturado_plus: 0,
      lobby_estruturado_elite: 1, lobby_estruturado_lider: 1, lobby_estruturado_lider_plus: 1 };
    const linha = 'Cria lobby estruturado, 2 corridas em sequência (conta como 2 lobbies)';
    expect(beneficiosDoPlano('plus', q, false)).not.toContain(linha);
    expect(beneficiosDoPlano('elite', q, false)).toContain(linha);
    expect(beneficiosDoPlano('lider_plus', q, false)).toContain(linha);
  });
});
