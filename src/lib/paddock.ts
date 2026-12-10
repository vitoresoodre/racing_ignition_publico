import type { CSSProperties } from 'react';
import { rpc, supabase } from './supabase';
import type { CorPaddock, FundoBanner, LinkPaddock, ModoEntrada, Paddock, PapelPaddock, PermissaoPaddock } from './tipos';

const ESPACO = 'escudos';
const ESPACO_BANNER = 'banners';

/** Modos de entrada do paddock, na ordem da tela (seção 18.2; "aberto" desde 22/10, seção 60.6). */
export const MODOS_ENTRADA: ModoEntrada[] = ['convite', 'pedidos', 'aberto'];

export const NOME_MODO_ENTRADA: Record<ModoEntrada, string> = {
  convite: 'Só convite',
  pedidos: 'Aceita pedidos',
  aberto: 'Aberto',
};

/** O que cada modo quer dizer, para quem escolhe (líder). */
export const EXPLICA_MODO_ENTRADA: Record<ModoEntrada, string> = {
  convite: 'Entra quem recebe o convite ou o link.',
  pedidos: 'O líder ou um moderador aprova.',
  aberto: 'Entra na hora, sem aprovação.',
};

/** Link de convite aberto sem login: guardado para abrir depois de entrar (o Início redireciona). */
export const CHAVE_CONVITE_PENDENTE = 'convite-paddock-pendente';

export const NOME_PAPEL_PADDOCK: Record<PapelPaddock, string> = {
  lider: 'Líder',
  moderador: 'Moderador',
  membro: 'Membro',
};

/** Motivos de suspensão oferecidos ao administrador (seção 18.3); "Outro" pede o texto. */
export const MOTIVOS_SUSPENSAO = ['Licença não paga', 'Mensagens de ódio ou ofensivas'];

/** Endereço público do escudo a partir do caminho gravado no paddock. */
export function urlEscudo(caminho: string | null | undefined): string | null {
  return caminho ? supabase.storage.from(ESPACO).getPublicUrl(caminho).data.publicUrl : null;
}

/** Envia o novo escudo (já recortado), grava no paddock e apaga o anterior. */
export async function trocarEscudo(foto: Blob, paddockId: string, anterior: string | null): Promise<void> {
  const caminho = `${paddockId}/${Date.now()}.${foto.type === 'image/webp' ? 'webp' : 'jpg'}`;
  const { error } = await supabase.storage.from(ESPACO).upload(caminho, foto, { contentType: foto.type, cacheControl: '31536000' });
  if (error) throw new Error(`Não foi possível enviar o escudo: ${error.message}`);
  await rpc('definir_escudo_paddock', { p_paddock: paddockId, p_caminho: caminho });
  if (anterior) await supabase.storage.from(ESPACO).remove([anterior]);
}

export async function removerEscudo(paddockId: string, anterior: string | null): Promise<void> {
  await rpc('definir_escudo_paddock', { p_paddock: paddockId, p_caminho: null });
  if (anterior) await supabase.storage.from(ESPACO).remove([anterior]);
}

/** Endereço do link de convite (entra direto, já logado). */
export function urlConvite(token: string): string {
  return `${window.location.origin}/convite/${token}`;
}

/** Siglas dos paddocks, para o selo 🔒 SIGLA nas listas de lobbies. */
export async function siglasDosPaddocks(ids: (string | null)[]): Promise<Record<string, string>> {
  const unicos = [...new Set(ids.filter(Boolean) as string[])];
  if (!unicos.length) return {};
  const { data } = await supabase.from('paddock').select('id, sigla').in('id', unicos);
  const siglas: Record<string, string> = Object.fromEntries(((data ?? []) as { id: string; sigla: string }[]).map((p) => [p.id, p.sigla]));
  // Paddock que o usuário não enxerga mais (ex.: suspenso) continua com o cadeado.
  for (const id of unicos) siglas[id] ??= '';
  return siglas;
}

// ---------------------------------------------------------------------------
// Permissões dos moderadores (seção 18.14)
// ---------------------------------------------------------------------------

/**
 * As 8 permissões, na ordem da tela. Quem vira moderador começa com todas. "criar_lobby" saiu da
 * lista em 22/10 (seção 60.6): qualquer membro cria lobby privado pelo próprio plano; "apoiador"
 * entrou no mesmo dia (seção 60, parte 3); "painel" em 16/11 (seção 78).
 */
export const PERMISSOES_PADDOCK: { id: PermissaoPaddock; nome: string }[] = [
  { id: 'gerenciar_lobby', nome: 'Cancelar e adiar lobbies do paddock' },
  { id: 'sala', nome: 'Informar o código da sala e confirmar presença' },
  { id: 'convidar', nome: 'Convidar pilotos apoiadores (ID da PSN e link)' },
  { id: 'pedidos', nome: 'Aprovar e recusar pedidos de entrada' },
  { id: 'remover', nome: 'Remover membros comuns' },
  { id: 'recado', nome: 'Publicar o recado do paddock' },
  { id: 'apoiador', nome: 'Marcar e tirar pilotos apoiadores' },
  { id: 'painel', nome: 'Ver o painel dos membros' },
];

/** Nome curto de cada permissão, para as pílulas do Personalizar (revisão de 15/11). */
export const PERMISSAO_CURTA: Record<PermissaoPaddock, string> = {
  criar_lobby: 'criar lobby', gerenciar_lobby: 'lobbies', sala: 'sala', convidar: 'convidar', pedidos: 'pedidos',
  remover: 'remover', recado: 'recado', apoiador: 'apoiadores', painel: 'painel',
};

export const TODAS_PERMISSOES: PermissaoPaddock[] = PERMISSOES_PADDOCK.map((p) => p.id);

// ---------------------------------------------------------------------------
// Banner (cabeçalho) e cor de destaque
// ---------------------------------------------------------------------------

/** Banner gravado em 10:3, 1200 × 360 px (JPEG). Envio de até 10 MB; abaixo de 600 px de largura avisa. */
export const BANNER = { largura: 1200, altura: 360, minimo: 600, maxEnvioMB: 10 };

/** Fundos prontos do banner, quando o líder não envia imagem; `cor` é a cor automática de cada um. */
export const FUNDOS_BANNER: Record<FundoBanner, { nome: string; css: string; cor: string }> = {
  asfalto: { nome: 'Asfalto', css: 'repeating-linear-gradient(115deg,#241a13 0 14px,#2b2018 14px 15px),linear-gradient(180deg,#3a2b1f,#17110c)', cor: '#9a7a5c' },
  bandeira: { nome: 'Bandeira', css: 'conic-gradient(#f6eee3 25%,#17110c 0 50%,#f6eee3 0 75%,#17110c 0) 0 0/28px 28px', cor: '#6b625b' },
  ignicao: { nome: 'Ignição', css: 'radial-gradient(120% 90% at 20% 110%,#ee8a2c,#a33a12 45%,#17110c 80%)', cor: '#ee8a2c' },
  noite: { nome: 'Noite', css: 'radial-gradient(80% 120% at 80% 0%,#2e3a5c,#101522 60%,#17110c)', cor: '#3a5fae' },
  zebra: { nome: 'Zebra', css: 'repeating-linear-gradient(90deg,#e0452b 0 22px,#f6eee3 22px 44px)', cor: '#e0452b' },
};

export const CORES_PADDOCK: Record<CorPaddock, { nome: string; hex: string }> = {
  vermelho: { nome: 'Vermelho', hex: '#e0452b' },
  laranja: { nome: 'Laranja', hex: '#ee8a2c' },
  amarelo: { nome: 'Amarelo', hex: '#f2c230' },
  verde: { nome: 'Verde', hex: '#3fae5a' },
  azul: { nome: 'Azul', hex: '#3a7bd5' },
  roxo: { nome: 'Roxo', hex: '#8a5cf5' },
  branco: { nome: 'Branco', hex: '#f6eee3' },
  grafite: { nome: 'Grafite', hex: '#6b625b' },
};

export type VisualPaddock = Pick<Paddock, 'banner_caminho' | 'banner_fundo' | 'banner_escurecer' | 'cor_destaque' | 'banner_cor'>;

/** Endereço público do banner enviado. */
export function urlBanner(caminho: string | null | undefined): string | null {
  return caminho ? supabase.storage.from(ESPACO_BANNER).getPublicUrl(caminho).data.publicUrl : null;
}

/** Fundo do banner: a imagem enviada (ou `previa`, ainda não salva) ou o fundo pronto. */
export function estiloBanner(v: VisualPaddock, previa?: string | null): CSSProperties {
  return estiloFundoBanner(v.banner_fundo, v.banner_escurecer, previa ?? urlBanner(v.banner_caminho));
}

/** Banner com a imagem `url` ou, sem ela, o fundo pronto (vale para paddock e perfil do piloto). */
export function estiloFundoBanner(fundo: FundoBanner, escurecer: number, url: string | null): CSSProperties {
  return {
    background: url ? `center / cover no-repeat url("${url}")` : (FUNDOS_BANNER[fundo] ?? FUNDOS_BANNER.ignicao).css,
    ['--escuro' as string]: escurecer / 100,
  };
}

// Conversões de cor simples, sem biblioteca.
type Trio = [number, number, number];
const hexRgb = (h: string): Trio => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16)) as Trio;
const rgbHex = (c: Trio) => '#' + c.map((v) => Math.round(Math.max(0, Math.min(255, v))).toString(16).padStart(2, '0')).join('');

function rgbHsl([r, g, b]: Trio): Trio {
  r /= 255; g /= 255; b /= 255;
  const mx = Math.max(r, g, b), mn = Math.min(r, g, b), l = (mx + mn) / 2;
  let h = 0, s = 0;
  if (mx !== mn) {
    const d = mx - mn;
    s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn);
    h = (mx === r ? (g - b) / d + (g < b ? 6 : 0) : mx === g ? (b - r) / d + 2 : (r - g) / d + 4) / 6;
  }
  return [h, s, l];
}

function hslRgb([h, s, l]: Trio): Trio {
  if (!s) return [l * 255, l * 255, l * 255];
  const f = (p: number, q: number, t: number) => {
    t = (t + 1) % 1;
    return t < 1 / 6 ? p + (q - p) * 6 * t : t < 0.5 ? q : t < 2 / 3 ? p + (q - p) * (2 / 3 - t) * 6 : p;
  };
  const q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q;
  return [f(p, q, h + 1 / 3) * 255, f(p, q, h) * 255, f(p, q, h - 1 / 3) * 255];
}

function luminancia(c: Trio): number {
  const [r, g, b] = c.map((v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/** A cor base: a escolhida pelo líder ou, na automática, a do banner (ou a do fundo pronto). */
export function corBase(v: VisualPaddock): string {
  if (v.cor_destaque !== 'auto') return (CORES_PADDOCK[v.cor_destaque] ?? CORES_PADDOCK.laranja).hex;
  if (v.banner_caminho) return v.banner_cor ?? CORES_PADDOCK.laranja.hex;
  return (FUNDOS_BANNER[v.banner_fundo] ?? FUNDOS_BANNER.ignicao).cor;
}

/**
 * Variáveis da cor de destaque para a página do paddock: --acc (detalhes), --acc-txt
 * (texto sobre ela) e --brilho (brilho escuro do topo). O brilho da cor é ajustado para
 * nada ficar apagado nem estourado sobre o fundo escuro, e o texto por cima fica legível.
 */
export function estiloDestaque(v: VisualPaddock, base: string = corBase(v)): CSSProperties {
  const [h, s, l] = rgbHsl(hexRgb(base));
  const acc = hslRgb([h, Math.min(s, 0.85), Math.min(0.68, Math.max(0.5, l))]);
  return {
    ['--acc' as string]: rgbHex(acc),
    ['--acc-txt' as string]: luminancia(acc) > 0.33 ? '#17110c' : '#f6eee3',
    ['--brilho' as string]: rgbHex(hslRgb([h, Math.min(s, 0.7) * 0.8, 0.17])),
  };
}

/**
 * Cor que mais aparece na imagem, ignorando o muito escuro, o muito claro e o sem cor.
 * Vira a cor automática do paddock. Null se a imagem não tiver cor nenhuma.
 */
export function corDaImagem(imagem: CanvasImageSource): string | null {
  const canvas = document.createElement('canvas');
  canvas.width = 80;
  canvas.height = 24;
  const ctx = canvas.getContext('2d', { willReadFrequently: true })!;
  ctx.drawImage(imagem, 0, 0, 80, 24);
  const px = ctx.getImageData(0, 0, 80, 24).data;
  const baldes = Array.from({ length: 12 }, () => ({ peso: 0, r: 0, g: 0, b: 0 }));
  for (let i = 0; i < px.length; i += 4) {
    const [h, s, l] = rgbHsl([px[i], px[i + 1], px[i + 2]]);
    if (l < 0.12 || l > 0.92 || s < 0.18) continue;
    const k = baldes[Math.floor(h * 12) % 12];
    const peso = s * (1 - Math.abs(l - 0.5));
    k.peso += peso; k.r += px[i] * peso; k.g += px[i + 1] * peso; k.b += px[i + 2] * peso;
  }
  const m = baldes.reduce((a, b) => (b.peso > a.peso ? b : a));
  return m.peso > 3 ? rgbHex([m.r / m.peso, m.g / m.peso, m.b / m.peso]) : null;
}

/** Cor automática de um arquivo (o banner recortado). */
export async function corDoArquivo(foto: Blob): Promise<string | null> {
  try {
    return corDaImagem(await createImageBitmap(foto));
  } catch {
    return null;
  }
}

/** Endereço https:// completo (o banco confere a mesma regra). */
export function linkValido(url: string): boolean {
  const u = url.trim();
  return u.length <= 300 && /^https:\/\/[^\s/]+\.\S+$/.test(u);
}

/** Texto do botão do link: o nome ou, sem nome, o endereço sem o https://. */
export function rotuloLink(l: LinkPaddock): string {
  return l.nome || l.url.replace(/^https:\/\//, '').replace(/\/$/, '');
}

/** Recorta o trecho escolhido e grava em 1200 × 360 (JPEG). */
export async function recortarBanner(imagem: HTMLImageElement, area: { x: number; y: number; largura: number; altura: number }): Promise<Blob> {
  const canvas = document.createElement('canvas');
  canvas.width = BANNER.largura;
  canvas.height = BANNER.altura;
  const ctx = canvas.getContext('2d')!;
  ctx.imageSmoothingQuality = 'high';
  ctx.drawImage(imagem, area.x, area.y, area.largura, area.altura, 0, 0, BANNER.largura, BANNER.altura);
  const blob = await new Promise<Blob | null>((resolver) => canvas.toBlob(resolver, 'image/jpeg', 0.85));
  if (!blob) throw new Error('Não foi possível preparar a imagem.');
  return blob;
}

/** Envia o novo banner (já recortado), grava no paddock e apaga o anterior. */
export async function trocarBanner(foto: Blob, paddockId: string, anterior: string | null, cor: string | null): Promise<void> {
  const caminho = `${paddockId}/${Date.now()}.jpg`;
  const { error } = await supabase.storage.from(ESPACO_BANNER).upload(caminho, foto, { contentType: 'image/jpeg', cacheControl: '31536000' });
  if (error) throw new Error(`Não foi possível enviar a imagem de fundo: ${error.message}`);
  await rpc('definir_banner_paddock', { p_paddock: paddockId, p_caminho: caminho, p_cor: cor });
  if (anterior) await supabase.storage.from(ESPACO_BANNER).remove([anterior]);
}

export async function removerBanner(paddockId: string, anterior: string | null): Promise<void> {
  await rpc('definir_banner_paddock', { p_paddock: paddockId, p_caminho: null });
  if (anterior) await supabase.storage.from(ESPACO_BANNER).remove([anterior]);
}
