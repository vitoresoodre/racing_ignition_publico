import type { Divisao } from './tipos';
import type { MaterialCarta } from './carta';

/**
 * Imagem para compartilhar a Carta do Piloto (seção 49): a parte pura, sem canvas.
 * Tamanhos por formato, onde a carta fica, nome do arquivo e as cores de cada material
 * (as mesmas de `src/estilo.css`, porque o canvas não lê as variáveis do CSS).
 */

export type FormatoCarta = 'stories' | 'feed';

export const FORMATOS_CARTA: Record<FormatoCarta, { largura: number; altura: number; nome: string; legenda: string }> = {
  stories: { largura: 1080, altura: 1920, nome: 'Stories', legenda: 'Vertical · 1080 × 1920' },
  feed: { largura: 1080, altura: 1350, nome: 'Feed e WhatsApp', legenda: '4:5 · 1080 × 1350' },
};

/** A carta no perfil: 260 × 380 px (`.carta` em `src/estilo.css`). */
export const CARTA_LARGURA = 260;
export const CARTA_ALTURA = 380;

export interface LayoutImagemCarta {
  largura: number;
  altura: number;
  /** Canto da carta e a escala sobre os 260 × 380 do perfil. */
  carta: { x: number; y: number; escala: number; largura: number; altura: number };
  /** Linha de base (meio) do "RACING IGNITION" e do endereço do site. */
  marcaY: number;
  siteY: number;
  /** Tamanho da letra da marca e do site. */
  marcaPx: number;
  sitePx: number;
}

/**
 * Onde cada peça fica. No Stories, a carta fica longe do topo e da base, que o Instagram
 * cobre com o nome e a caixa de resposta; no Feed, ocupa quase toda a altura.
 */
export function layoutImagemCarta(formato: FormatoCarta): LayoutImagemCarta {
  const { largura, altura } = FORMATOS_CARTA[formato];
  const escala = formato === 'stories' ? 2.8 : 2.6;
  const l = Math.round(CARTA_LARGURA * escala);
  const a = Math.round(CARTA_ALTURA * escala);
  const x = Math.round((largura - l) / 2);
  const y = formato === 'stories' ? Math.round((altura - a) / 2) : 190;
  return {
    largura, altura,
    carta: { x, y, escala, largura: l, altura: a },
    marcaY: formato === 'stories' ? y - 110 : 105,
    siteY: formato === 'stories' ? y + a + 100 : altura - 80,
    marcaPx: 54,
    sitePx: 30,
  };
}

/** "carta-vitorsoodre-stories.png": o ID da PSN em minúsculas, só letras, números, - e _. */
export function nomeArquivoCarta(psnId: string, formato: FormatoCarta): string {
  const nome = psnId.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '')
    .replace(/[^a-z0-9_-]+/g, '-').replace(/^-+|-+$/g, '') || 'piloto';
  return `carta-${nome}-${formato}.png`;
}

/** Texto que vai junto da imagem no compartilhar. */
export const TEXTO_COMPARTILHAR_CARTA = 'Minha carta no Racing Ignition https://racingignition.com.br';

/** Paradas de um degradê: [posição de 0 a 1, cor]. */
export type Paradas = [number, string][];

export interface CoresMaterial {
  /** Moldura (borda): cor única ou degradê a 135°. */
  moldura: string | Paradas;
  borda: number;
  sombra: string;
  /** Fundo do miolo, degradê a 165°. */
  fundo: Paradas;
  fade: string;
  fundoSolido: string;
  destaque: string;
  figura: string;
  figura2: string;
  apagado: string;
  valor: string;
  chip: string | Paradas | null;
}

export const CORES_MATERIAL: Record<MaterialCarta, CoresMaterial> = {
  piloto: {
    moldura: '#4D463E', borda: 2, sombra: 'rgba(0,0,0,.45)',
    fundo: [[0, '#36312B'], [0.55, '#221E1A'], [1, '#171411']], fade: '#1C1916', fundoSolido: '#1C1916',
    destaque: '#A39888', figura: '#5A524A', figura2: '#6E655B', apagado: '#8F7F6D', valor: '#F6EEE3', chip: null,
  },
  plus: {
    moldura: [[0, '#FFD29A'], [0.3, '#B85F14'], [0.55, '#EE8A2C'], [0.72, '#FFE1B8'], [1, '#B85F14']], borda: 3,
    sombra: 'rgba(238,138,44,.28)',
    fundo: [[0, '#4A2C12'], [0.5, '#2A190C'], [1, '#170F08']], fade: '#1B120A', fundoSolido: '#1B120A',
    destaque: '#EE8A2C', figura: '#EE8A2C', figura2: '#F6EEE3', apagado: '#B98A5E', valor: '#F6EEE3', chip: '#EE8A2C',
  },
  elite: {
    moldura: [[0, '#FF7AB6'], [0.25, '#7AD7FF'], [0.5, '#E2B84A'], [0.75, '#9B7BFF'], [1, '#FF7AB6']], borda: 4,
    sombra: 'rgba(122,215,255,.25)',
    fundo: [[0, '#3A1636'], [0.45, '#1F1430'], [1, '#0E1A24']], fade: '#101822', fundoSolido: '#101822',
    destaque: '#9FD8FF', figura: '#9FD8FF', figura2: '#F6EEE3', apagado: '#9C9AC0', valor: '#FFFFFF',
    chip: [[0, '#FF7AB6'], [1, '#7AD7FF']],
  },
  lider: {
    moldura: [[0, '#FFE7A0'], [0.3, '#9C7420'], [0.55, '#E2B84A'], [0.72, '#FFF2C4'], [1, '#9C7420']], borda: 5,
    sombra: 'rgba(226,184,74,.32)',
    fundo: [[0, '#241A0A'], [0.55, '#0D0904'], [1, '#050302']], fade: '#080603', fundoSolido: '#080603',
    destaque: '#E2B84A', figura: '#E2B84A', figura2: '#FFE7A0', apagado: '#B89A5A', valor: '#FFE7A0', chip: '#E2B84A',
  },
  // Líder do Paddock Plus (seção 29.8): ouro e rubi, fundo vinho.
  lider_plus: {
    moldura: [[0, '#FFE7A0'], [0.28, '#9C7420'], [0.5, '#E2B84A'], [0.72, '#C2223F'], [1, '#9C7420']], borda: 5,
    sombra: 'rgba(194,34,63,.36)',
    fundo: [[0, '#3A0A14'], [0.55, '#17040A'], [1, '#070103']], fade: '#100307', fundoSolido: '#100307',
    destaque: '#E2B84A', figura: '#E2B84A', figura2: '#FFB3C0', apagado: '#C08A8F', valor: '#FFE7A0',
    chip: [[0, '#E2B84A'], [1, '#C2223F']],
  },
};

/**
 * Cores de cada layout na imagem de compartilhar (o canvas não lê o CSS; as mesmas de
 * `.carta.lay-<id>` no `src/estilo.css`; seção 73). A trama do carbono vira um degradê escuro.
 */
export const CORES_LAYOUT: Record<string, CoresMaterial> = {
  // Escudo 3D (seção 73.8): na imagem de compartilhar, por enquanto, a carta de sempre nas cores do fundo.
  escudo_ouro: {
    moldura: [[0, '#8A6118'], [0.5, '#FFE7A0'], [1, '#7A5212']], borda: 4, sombra: 'rgba(226,184,74,.35)',
    fundo: [[0, '#E9BE52'], [0.55, '#C9962F'], [1, '#8A6118']], fade: '#B8862B', fundoSolido: '#B8862B',
    destaque: '#7A4E0C', figura: '#7A4E0C', figura2: '#3A2508', apagado: '#5A3A0C', valor: '#2A1A05', chip: '#3A2508',
  },
  escudo_lava: {
    moldura: [[0, '#5A1E08'], [0.5, '#FF8A1E'], [1, '#5A1E08']], borda: 4, sombra: 'rgba(255,138,30,.35)',
    fundo: [[0, '#5A1E08'], [0.5, '#2A0F06'], [1, '#0E0503']], fade: '#1A0905', fundoSolido: '#1A0905',
    destaque: '#FF8A1E', figura: '#FF8A1E', figura2: '#FFE7C2', apagado: '#E0A478', valor: '#FFE7C2', chip: '#FF8A1E',
  },
  escudo_gojira: {
    moldura: [[0, '#2B2D30'], [0.5, '#39FF6A'], [1, '#2B2D30']], borda: 4, sombra: 'rgba(57,255,106,.35)',
    fundo: [[0, '#2B2D30'], [0.55, '#16181A'], [1, '#0E0F11']], fade: '#121416', fundoSolido: '#121416',
    destaque: '#39FF6A', figura: '#39FF6A', figura2: '#F6EEE3', apagado: '#9AA3A0', valor: '#F6EEE3', chip: '#39FF6A',
  },
  escudo_vice_city: {
    moldura: [[0, '#7A5CC8'], [0.5, '#F08AB8'], [1, '#F29A5C']], borda: 4, sombra: 'rgba(224,69,123,.35)',
    fundo: [[0, '#5B4A9A'], [0.55, '#A45C9E'], [1, '#E08A6A']], fade: '#8A5A90', fundoSolido: '#8A5A90',
    destaque: '#FFE3F0', figura: '#F08AB8', figura2: '#FFF4F8', apagado: '#F3D6E6', valor: '#FFFFFF', chip: [[0, '#7A5CC8'], [1, '#F29A5C']],
  },
  neon_noturno: {
    moldura: [[0, '#00E5FF'], [0.5, '#7A3CFF'], [1, '#FF2BD6']], borda: 3, sombra: 'rgba(0,229,255,.35)',
    fundo: [[0, '#0B1640'], [0.55, '#070C26'], [1, '#04061A']], fade: '#060A22', fundoSolido: '#060A22',
    destaque: '#00E5FF', figura: '#00E5FF', figura2: '#FF2BD6', apagado: '#7F8FC8', valor: '#E9F6FF', chip: [[0, '#00E5FF'], [1, '#FF2BD6']],
  },
  fibra_carbono: {
    moldura: [[0, '#3A3A3A'], [0.5, '#D21F2B'], [1, '#3A3A3A']], borda: 3, sombra: 'rgba(210,31,43,.3)',
    fundo: [[0, '#2A2A2A'], [0.55, '#171717'], [1, '#0C0C0C']], fade: '#121212', fundoSolido: '#121212',
    destaque: '#D21F2B', figura: '#D21F2B', figura2: '#E8E8E8', apagado: '#9A9A9A', valor: '#F4F4F4', chip: '#D21F2B',
  },
};

/** Cor e tamanho do nome da divisão na carta (os de `.carta-divisao`). */
export function corDivisaoCarta(divisao: Divisao | null, apagado: string): { cor: string; px: number } {
  switch (divisao) {
    case 'ignicao': return { cor: '#FFF4E4', px: 19 };
    case 'combustao': return { cor: '#E0452B', px: 15 };
    case 'chama': return { cor: '#EE8A2C', px: 21 };
    case 'faisca': return { cor: '#C9A227', px: 21 };
    default: return { cor: apagado, px: 13 };
  }
}

/**
 * Pontas de um degradê linear do CSS (0° = para cima, sentido horário) numa caixa,
 * como o navegador calcula: a linha passa pelo centro e alcança os cantos.
 */
export function pontasDegrade(anguloGraus: number, x: number, y: number, l: number, a: number): [number, number, number, number] {
  const r = (anguloGraus * Math.PI) / 180;
  const dx = Math.sin(r);
  const dy = -Math.cos(r);
  const meio = (Math.abs(l * dx) + Math.abs(a * dy)) / 2;
  const cx = x + l / 2;
  const cy = y + a / 2;
  return [cx - dx * meio, cy - dy * meio, cx + dx * meio, cy + dy * meio];
}
