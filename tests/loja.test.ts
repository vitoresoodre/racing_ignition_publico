import { describe, expect, it, vi } from 'vitest';

// O cliente do Supabase precisa do navegador; aqui só entram as funções puras.
vi.mock('../src/lib/supabase', () => ({ dados: vi.fn(), rpc: vi.fn(), supabase: {} }));

// Loja da carta (seção 73).
describe('loja da carta', async () => {
  const { AMOSTRA_ITEM, ANIMACOES, LAYOUTS, categoriaDoItem, comVisual, itensComVisual, ordenarItens, textoPreco } = await import('../src/lib/loja');
  const { CORES_LAYOUT } = await import('../src/lib/imagemCartaLayout');
  const item = (id: string, tipo: 'layout' | 'animacao', ordem = 0) =>
    ({ id, tipo, nome: id, descricao: '', preco: 4.9, ativo: true, ordem });

  it('preço em reais', () => {
    expect(textoPreco(4.9).replace(/\s/g, ' ')).toBe('R$ 4,90');
  });

  it('só os itens com visual no código, layouts primeiro', () => {
    const lista = ordenarItens(itensComVisual([
      item('faiscas', 'animacao', 1), item('sem_visual', 'layout'), item('fibra_carbono', 'layout', 2), item('neon_noturno', 'layout', 1),
    ]));
    expect(lista.map((i) => i.id)).toEqual(['neon_noturno', 'fibra_carbono', 'faiscas']);
  });

  it('a carta só leva layout e animação conhecidos', () => {
    const carta = { material: 'piloto' } as Parameters<typeof comVisual>[0];
    expect(comVisual(carta, { layout: 'neon_noturno', animacao: 'faiscas' })).toMatchObject({ layout: 'neon_noturno', animacao: 'faiscas' });
    expect(comVisual(carta, { layout: 'faiscas', animacao: 'inventado' })).toMatchObject({ layout: null, animacao: null });
    expect(comVisual(carta, null)).toMatchObject({ layout: null, animacao: null });
  });

  it('todo layout tem as cores da imagem de compartilhar', async () => {
    const { LAYOUTS } = await import('../src/lib/loja');
    for (const l of LAYOUTS) expect(CORES_LAYOUT[l]).toBeTruthy();
  });
  it('separa os itens em Cores, Escudo e Animação', () => {
    expect(categoriaDoItem(item('neon_noturno', 'layout'))).toBe('cores');
    expect(categoriaDoItem(item('fibra_carbono', 'layout'))).toBe('cores');
    expect(categoriaDoItem(item('escudo_ouro', 'layout'))).toBe('escudo');
    expect(categoriaDoItem(item('faiscas', 'animacao'))).toBe('animacao');
  });

  it('todo item com visual tem amostra na grade', () => {
    for (const id of [...LAYOUTS, ...ANIMACOES]) expect(AMOSTRA_ITEM[id], id).toBeTruthy();
  });

});
