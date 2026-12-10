import { describe, expect, it } from 'vitest';
import { comparacaoDosPlanos, type PaginaComparacao } from '../src/lib/planos';

// Parâmetros da produção em 03/11/2026.
const p = {
  campeonato_pilotos_max: 32, campeonato_pilotos_max_lider_plus: 64,
  comparar_elite: 1, comparar_lider: 1, comparar_lider_plus: 1, comparar_piloto: 0, comparar_plus: 0,
  contestacao_cota_semana_elite: 3, contestacao_cota_semana_lider: 9, contestacao_cota_semana_lider_plus: 9,
  contestacao_cota_semana_piloto: 0, contestacao_cota_semana_plus: 1,
  corrida_time_elite: 1, corrida_time_lider: 1, corrida_time_lider_plus: 1, corrida_time_piloto: 0, corrida_time_plus: 1,
  historico_corridas_piloto: 30, historico_corridas_plus: 60,
  incidente_cota_mes_elite: 5, incidente_cota_mes_lider: 10, incidente_cota_mes_lider_plus: 10, incidente_cota_mes_piloto: 0, incidente_cota_mes_plus: 3,
  lobby_competitiva_dia_piloto: 0, lobby_competitiva_semana_plus: 2,
  lobby_estruturado_elite: 1, lobby_estruturado_lider: 1, lobby_estruturado_lider_plus: 1, lobby_estruturado_piloto: 0, lobby_estruturado_plus: 0,
  lobby_paddock_piloto: 0,
  lobby_salvo_max_elite: 5, lobby_salvo_max_lider: 10, lobby_salvo_max_lider_plus: 10, lobby_salvo_max_piloto: 0, lobby_salvo_max_plus: 1,
  lobby_salvo_teto: 10,
  multiclasse_elite: 1, multiclasse_lider: 1, multiclasse_lider_plus: 1, multiclasse_piloto: 0, multiclasse_plus: 0,
  paddock_apoiadores_max: 32, paddock_apoiadores_max_lider_plus: 64,
};

const linha = (paginas: PaginaComparacao[], rotulo: string) => {
  const l = paginas.flatMap((pg) => pg.linhas).find((x) => x.rotulo === rotulo);
  if (!l) throw new Error(`sem a linha ${rotulo}`);
  return [l.valores.piloto, l.valores.plus, l.valores.elite, l.valores.lider, l.valores.lider_plus];
};

describe('carrossel Compare os planos', () => {
  const c = comparacaoDosPlanos(p, true);

  it('quatro páginas na ordem', () => {
    expect(c.map((x) => x.titulo)).toEqual(['Criar lobbies', 'Resultado e conduta', 'Paddock', 'Perfil e carta']);
  });

  it('criar lobbies', () => {
    expect(linha(c, 'Amistosa pública')).toEqual(['∞', '∞', '∞', '∞', '∞']);
    expect(linha(c, 'Competitiva')).toEqual([false, '2/sem', '∞', '∞', '∞']);
    expect(linha(c, 'Corrida em dupla')).toEqual([false, true, true, true, true]);
    expect(linha(c, 'Multiclasse')).toEqual([false, false, true, true, true]);
    expect(linha(c, 'Lobbies salvos')).toEqual([false, '1', '5', '10', '10']);
  });

  it('conduta: contestação, incidente e prioridade', () => {
    expect(linha(c, 'Contestar resultado')).toEqual([false, '1/sem', '3/sem', '9/sem', '9/sem']);
    expect(linha(c, 'Abrir incidente')).toEqual([false, '3/mês', '5/mês', '10/mês', '10/mês']);
    expect(linha(c, 'Prioridade com o comissário')).toEqual([false, false, true, true, true]);
  });

  it('sem o incidente liberado, a linha some', () => {
    expect(comparacaoDosPlanos(p, false)[1].linhas.map((l) => l.rotulo)).not.toContain('Abrir incidente');
  });

  it('paddock e perfil', () => {
    expect(linha(c, 'Lobby privado no paddock')).toEqual([false, true, true, true, true]);
    expect(linha(c, 'Apoiadores')).toEqual([false, false, false, '32', '64']);
    expect(linha(c, 'Campeonato (pilotos)')).toEqual([false, false, false, '32', '64']);
    expect(linha(c, 'Histórico (corridas)')).toEqual(['30', '60', 'Todo', 'Todo', 'Todo']);
    expect(linha(c, 'Comparar pilotos')).toEqual([false, false, true, true, true]);
  });
});
