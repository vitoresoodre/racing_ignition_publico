import { dados, rpc, supabase } from './supabase';
import type { CartaDoPiloto } from './carta';

/**
 * Loja da carta (seção 73): layouts (o visual da carta, no lugar do material do plano) e animações
 * (um efeito por cima). O banco guarda o catálogo (nome, preço, ligado); o visual de cada item
 * está aqui e no `src/estilo.css` (`.carta.lay-<id>` e `.carta-anim.<id>`).
 */

export type TipoItem = 'layout' | 'animacao';

/** Itens com visual no código. Item novo: entra aqui, no CSS e numa migration do catálogo. */
/** Os de escudo (`escudo_*`) são a carta em 3D de verdade (`src/lib/cartaEscudo.ts`, seção 73.8). */
export const LAYOUTS = ['neon_noturno', 'fibra_carbono', 'escudo_ouro', 'escudo_lava', 'escudo_gojira', 'escudo_vice_city'] as const;
export const ANIMACOES = ['faiscas', 'pulso_ignicao'] as const;
export type LayoutCarta = (typeof LAYOUTS)[number];
export type AnimacaoCarta = (typeof ANIMACOES)[number];

export const ehLayout = (id: string | null | undefined): id is LayoutCarta => !!id && (LAYOUTS as readonly string[]).includes(id);
export const ehAnimacao = (id: string | null | undefined): id is AnimacaoCarta => !!id && (ANIMACOES as readonly string[]).includes(id);

export interface ItemLoja {
  id: string;
  tipo: TipoItem;
  nome: string;
  descricao: string;
  preco: number;
  ativo: boolean;
  ordem: number;
}

export interface PosseLoja { item_id: string; origem: 'compra' | 'presente'; obtido_em: string }

export interface CompraLoja {
  id: string;
  item_id: string;
  meio: 'pix' | 'cartao';
  valor: number;
  status: 'pendente' | 'paga' | 'expirada' | 'recusada' | 'estornada';
  criada_em: string;
  paga_em: string | null;
}

/** O que a carta usa (`carta_visual`); a carta só mostra os itens que o piloto ainda tem. */
export interface VisualDaCarta { layout: string | null; animacao: string | null }

/** As três prateleiras da tela: Cores e Escudo são layouts (um substitui o outro na carta), Animação vai por cima. */
export type CategoriaLoja = 'cores' | 'escudo' | 'animacao';
export const CATEGORIAS_LOJA: CategoriaLoja[] = ['cores', 'escudo', 'animacao'];
export const NOME_CATEGORIA: Record<CategoriaLoja, string> = { cores: 'Cores', escudo: 'Escudo', animacao: 'Animação' };
export function categoriaDoItem(i: Pick<ItemLoja, 'id' | 'tipo'>): CategoriaLoja {
  if (i.tipo === 'animacao') return 'animacao';
  return i.id.startsWith('escudo_') ? 'escudo' : 'cores';
}

/** Amostra de cada item no quadradinho da grade (as cores vêm do visual de cada um no estilo.css). */
export const AMOSTRA_ITEM: Record<string, string> = {
  neon_noturno: 'linear-gradient(135deg, #00E5FF, #7A3CFF 50%, #FF2BD6)',
  fibra_carbono: 'linear-gradient(135deg, transparent 42%, #D21F2B 42% 58%, transparent 58%), repeating-linear-gradient(45deg, #1E1E1E 0 4px, #141414 4px 8px)',
  escudo_ouro: 'linear-gradient(135deg, #FFE7A0, #E2B84A 45%, #7A4E0C)',
  escudo_lava: 'radial-gradient(circle at 30% 70%, #FFB347, #D9731A 45%, #5A1A08)',
  escudo_gojira: 'linear-gradient(135deg, transparent 40%, #39FF6A 40% 46%, transparent 46%), radial-gradient(circle at 50% 75%, #1E8F4A, #2B2D30 55%, #0E0F11)',
  escudo_vice_city: 'linear-gradient(115deg, transparent 40%, rgb(255 255 255 / .5) 50%, transparent 60%), linear-gradient(135deg, #7A5CC8, #C46AB0 45%, #F29A5C)',
  faiscas: 'radial-gradient(circle at 30% 70%, #FFE7A0 0 3px, transparent 4px), radial-gradient(circle at 65% 40%, #FFC46B 0 4px, transparent 5px), radial-gradient(circle at 50% 80%, #EE8A2C 0 2px, transparent 3px), #1B120A',
  pulso_ignicao: 'radial-gradient(circle, #EE8A2C 0 22%, rgb(238 138 44 / .35) 38%, transparent 60%), #1B120A',
};

/** R$ 4,90 */
export function textoPreco(valor: number): string {
  return valor.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
}

/** Catálogo em ordem: layouts primeiro, depois as animações, cada um pela ordem do administrador. */
export function ordenarItens(itens: ItemLoja[]): ItemLoja[] {
  return [...itens].sort((a, b) => (a.tipo === b.tipo ? a.ordem - b.ordem || a.nome.localeCompare(b.nome) : a.tipo === 'layout' ? -1 : 1));
}

/** Itens do catálogo que o site sabe desenhar (um id sem visual no código fica fora da tela). */
export function itensComVisual(itens: ItemLoja[]): ItemLoja[] {
  return itens.filter((i) => (i.tipo === 'layout' ? ehLayout(i.id) : ehAnimacao(i.id)));
}

/** A carta com o layout e a animação escolhidos (sem eles, como sempre foi). */
export function comVisual(carta: CartaDoPiloto, v: VisualDaCarta | null | undefined): CartaDoPiloto {
  return { ...carta, layout: ehLayout(v?.layout) ? v!.layout : null, animacao: ehAnimacao(v?.animacao) ? v!.animacao : null };
}

/** `carta_piloto` + `carta_visual` numa resposta só (perfil e Editar perfil). */
export async function cartaComVisual(pilotoId: string): Promise<{ data: CartaDoPiloto | null; error: unknown }> {
  const [carta, visual] = await Promise.all([
    supabase.rpc('carta_piloto', { p_piloto: pilotoId }),
    supabase.rpc('carta_visual', { p_piloto: pilotoId }),
  ]);
  if (carta.error || !carta.data) return { data: null, error: carta.error };
  return { data: comVisual(carta.data as CartaDoPiloto, visual.error ? null : (visual.data as VisualDaCarta | null)), error: null };
}

export interface DadosLoja {
  itens: ItemLoja[];
  posses: PosseLoja[];
  compras: CompraLoja[];
  visual: VisualDaCarta;
}

export async function carregarLoja(meuId: string): Promise<DadosLoja> {
  const [itens, posses, compras, visual] = await Promise.all([
    supabase.from('loja_item').select('*'),
    supabase.from('loja_posse').select('item_id, origem, obtido_em').eq('piloto_id', meuId),
    supabase.from('loja_compra').select('id, item_id, meio, valor, status, criada_em, paga_em').eq('piloto_id', meuId)
      .order('criada_em', { ascending: false }).limit(20),
    rpc<VisualDaCarta>('carta_visual', { p_piloto: meuId }),
  ]);
  return {
    itens: ordenarItens(itensComVisual(dados(itens) as ItemLoja[])),
    posses: dados(posses) as PosseLoja[],
    compras: dados(compras) as CompraLoja[],
    visual: visual ?? { layout: null, animacao: null },
  };
}

export const usarItemCarta = (tipo: TipoItem, item: string | null) => rpc('usar_item_carta', { p_tipo: tipo, p_item: item });

/**
 * Minhas cartas (seção 73.12): os layouts que o piloto tem (comprados ou ganhos), para escolher no
 * Editar perfil. Vale com a loja aberta ou fechada; o catálogo mostra ao dono os itens dele.
 */
export async function minhasCartas(pilotoId: string): Promise<Pick<ItemLoja, 'id' | 'nome'>[]> {
  const posses = dados(await supabase.from('loja_posse').select('item_id').eq('piloto_id', pilotoId)) as { item_id: string }[];
  const ids = posses.map((x) => x.item_id).filter(ehLayout);
  if (!ids.length) return [];
  const itens = dados(await supabase.from('loja_item').select('id, nome, tipo, ordem').in('id', ids)) as ItemLoja[];
  return itens.filter((i) => i.tipo === 'layout').sort((a, b) => a.ordem - b.ordem).map(({ id, nome }) => ({ id, nome }));
}

export interface PixLoja { compra_id: string; qr_code: string; qr_code_base64: string; ticket_url?: string }

async function chamarLoja<T>(corpo: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.functions.invoke('loja', { body: corpo });
  if (error) throw new Error('Não foi possível falar com o pagamento. Tente de novo.');
  const r = data as { erro?: string } & T;
  if (r.erro) throw new Error(r.erro);
  return r;
}

export const comprarNoPix = (item: string) => chamarLoja<PixLoja>({ acao: 'comprar', item, meio: 'pix' });
export const comprarNoCartao = (item: string) => chamarLoja<{ compra_id: string; url: string }>({ acao: 'comprar', item, meio: 'cartao' });
export const atualizarCompra = (compraId: string) => chamarLoja<{ compra: CompraLoja }>({ acao: 'atualizar', compra_id: compraId });
export const cancelarPedidoLoja = (compraId: string) => chamarLoja<{ ok: true }>({ acao: 'cancelar_pedido', compra_id: compraId });

// Administrador (/admin/loja)
export const salvarItemLoja = (i: Pick<ItemLoja, 'id' | 'nome' | 'descricao' | 'preco' | 'ativo' | 'ordem'>) =>
  rpc('loja_salvar_item', { p_item: i.id, p_nome: i.nome, p_descricao: i.descricao, p_preco: i.preco, p_ativo: i.ativo, p_ordem: i.ordem });
export const darItemLoja = (piloto: string, item: string) => rpc('loja_dar_item', { p_piloto: piloto, p_item: item });
export const tirarItemLoja = (piloto: string, item: string) => rpc('loja_tirar_item', { p_piloto: piloto, p_item: item });
