import { describe, expect, it, vi } from 'vitest';

// O cliente do Supabase precisa do navegador; aqui só entram as funções puras.
vi.mock('../src/lib/supabase', () => ({ dados: vi.fn(), rpc: vi.fn(), supabase: {} }));

const { chaveInicio, listaDivisoes, lobbiesPorEtapa, nomeDoLobby } = await import('../src/lib/campeonato');

// Campeonato com até 64 pilotos (seção 38.12): um lobby a cada 16, até 4 por etapa.
describe('lobbies do campeonato', () => {
  it('um lobby a cada 16 pilotos', () => {
    expect([6, 16, 17, 32, 33, 48, 49, 64].map(lobbiesPorEtapa)).toEqual([1, 1, 2, 2, 3, 3, 4, 4]);
  });

  it('nomes: Ouro a Cobre por PI, Lobby 1 a 4 por inscrição', () => {
    expect([1, 2, 3, 4].map((n) => nomeDoLobby('pi', n))).toEqual(['Ouro', 'Prata', 'Bronze', 'Cobre']);
    expect(nomeDoLobby('inscricao', 3)).toBe('Lobby 3');
    expect(nomeDoLobby(null, 1)).toBeNull();
  });

  it('lista das divisões e chave do horário no calendário', () => {
    expect(listaDivisoes(2)).toBe('Ouro e Prata');
    expect(listaDivisoes(4)).toBe('Ouro, Prata, Bronze e Cobre');
    expect([1, 2, 3, 4].map(chaveInicio)).toEqual(['inicio', 'inicio2', 'inicio3', 'inicio4']);
  });
});

// Seção 38.13: rascunho, quem pode participar e o filtro por divisão.
describe('campeonato: rascunho e quem participa', async () => {
  const { bloqueioDaInscricao, situacaoCampeonato, textoDivisoes } = await import('../src/lib/campeonato');
  const eu = { souMembro: true, souApoiador: false, divisao: 'chama', xbox: false, admin: false };

  it('rascunho até publicar', () => {
    expect(situacaoCampeonato({ publicado_em: null, inscricoes_fechadas_em: null, encerrado_em: null })).toBe('rascunho');
    expect(situacaoCampeonato({ publicado_em: '2026-11-09', inscricoes_fechadas_em: null, encerrado_em: null })).toBe('inscricoes');
  });

  it('texto das divisões: nenhuma ou todas = sem filtro', () => {
    expect(textoDivisoes(null)).toBeNull();
    expect(textoDivisoes(['ignicao', 'combustao', 'chama', 'faisca', 'sem'])).toBeNull();
    expect(textoDivisoes(['chama', 'faisca', 'sem'])).toBe('Chama, Faísca e sem divisão');
    expect(textoDivisoes(['ignicao'])).toBe('Ignição');
  });

  it('bloqueio igual ao do banco', () => {
    expect(bloqueioDaInscricao({ acesso: 'membros', divisoes: null }, eu)).toBeNull();
    expect(bloqueioDaInscricao({ acesso: 'membros', divisoes: null }, { ...eu, souMembro: false })).toMatch(/membros/);
    expect(bloqueioDaInscricao({ acesso: 'aberto', divisoes: null }, { ...eu, souMembro: false })).toBeNull();
    expect(bloqueioDaInscricao({ acesso: 'apoiadores', divisoes: null }, eu)).toMatch(/apoiadores/);
    expect(bloqueioDaInscricao({ acesso: 'aberto', divisoes: ['faisca'] }, eu)).toMatch(/só para: Faísca/);
    expect(bloqueioDaInscricao({ acesso: 'aberto', divisoes: ['sem'] }, { ...eu, divisao: null })).toBeNull();
    expect(bloqueioDaInscricao({ acesso: 'aberto', divisoes: null }, { ...eu, xbox: true })).toMatch(/Xbox/);
    expect(bloqueioDaInscricao({ acesso: 'apoiadores', divisoes: ['faisca'] }, { ...eu, admin: true })).toBeNull();
  });

  it('filtro por plano', async () => {
    const { planoParaFiltro, textoPlanos } = await import('../src/lib/campeonato');
    expect(textoPlanos(null)).toBeNull();
    expect(textoPlanos(['piloto', 'plus', 'elite', 'lider'])).toBeNull();
    expect(textoPlanos(['plus', 'lider'])).toBe('Piloto Plus e Líder do Paddock');
    expect(planoParaFiltro({ plano: 'lider_plus', plano_ate: null })).toBe('lider');
    expect(planoParaFiltro({ plano: 'plus', plano_ate: '2020-01-01' })).toBe('piloto');
    expect(planoParaFiltro(null)).toBe('piloto');
    expect(bloqueioDaInscricao({ acesso: 'aberto', divisoes: null, planos: ['plus'] }, { ...eu, plano: 'plus' })).toBeNull();
    expect(bloqueioDaInscricao({ acesso: 'aberto', divisoes: null, planos: ['plus'] }, { ...eu, plano: 'piloto' })).toMatch(/só para o plano Piloto Plus/);
    expect(bloqueioDaInscricao({ acesso: 'aberto', divisoes: null, planos: ['plus'] }, { ...eu, admin: true })).toBeNull();
  });
});

describe('campeonato em dupla (seção 38.17)', async () => {
  const { vagasDoCampeonato, agruparDuplas, duplasAbertas } = await import('../src/lib/campeonato');

  it('vagas: par com um lobby, 14 por lobby com separação', () => {
    expect(vagasDoCampeonato({ pilotos: 15, separacao: null, dupla: 'pi' })).toBe(14);
    expect(vagasDoCampeonato({ pilotos: 16, separacao: null, dupla: 'lider' })).toBe(16);
    expect(vagasDoCampeonato({ pilotos: 32, separacao: 'pi', dupla: 'inscritos' })).toBe(28);
    expect(vagasDoCampeonato({ pilotos: 32, separacao: 'pi', dupla: null })).toBe(30);
  });

  it('agrupa as duplas pelo número e deixa a reserva de fora', () => {
    const i = (id: string, dupla: number | null, reserva = false) => ({ id, dupla, reserva });
    const { duplas, semPar } = agruparDuplas([i('a', 2), i('b', 1), i('c', null), i('d', 2), i('e', 1), i('f', null, true)]);
    expect(duplas.map((d) => d.map((x) => x.id))).toEqual([['b', 'e'], ['a', 'd']]);
    expect(semPar.map((x) => x.id)).toEqual(['c']);
  });

  it('duplas abertas só pelo líder ou pelos inscritos, publicado e antes de fecharem', () => {
    const base = { publicado_em: 'x', encerrado_em: null, duplas_fechadas_em: null };
    expect(duplasAbertas({ ...base, dupla: 'inscritos' })).toBe(true);
    expect(duplasAbertas({ ...base, dupla: 'pi' })).toBe(false);
    expect(duplasAbertas({ ...base, dupla: 'lider', duplas_fechadas_em: 'y' })).toBe(false);
    expect(duplasAbertas({ ...base, dupla: 'lider', publicado_em: null })).toBe(false);
  });
});
