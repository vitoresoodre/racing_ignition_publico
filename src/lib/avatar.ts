import { rpc, supabase } from './supabase';
import { FOTO_CARTA } from './carta';

const ESPACO = 'avatares';
const ESPACO_BANNER = 'banners-pilotos';
/** Foto de perfil gravada em 512 × 512 (seção 19; antes, 256). */
const LADO = 512;

export const LIMITE_FRASE = 80;

/** Endereço público da foto a partir do caminho gravado no piloto. */
export function urlAvatar(caminho: string | null | undefined): string | null {
  return caminho ? supabase.storage.from(ESPACO).getPublicUrl(caminho).data.publicUrl : null;
}

/** Endereço público do banner do perfil. */
export function urlBannerPiloto(caminho: string | null | undefined): string | null {
  return caminho ? supabase.storage.from(ESPACO_BANNER).getPublicUrl(caminho).data.publicUrl : null;
}

function paraBlob(canvas: HTMLCanvasElement, tipo: string, qualidade: number): Promise<Blob | null> {
  return new Promise((resolver) => canvas.toBlob(resolver, tipo, qualidade));
}

/** Trecho quadrado da imagem original escolhido pelo piloto, em pixels da imagem. */
export interface Recorte { x: number; y: number; lado: number }

/**
 * Recorta o trecho escolhido e reduz para 512×512, em WebP (ou JPEG se o
 * navegador não gerar WebP). É esse arquivo que vai para o Storage.
 */
export async function recortarFoto(imagem: HTMLImageElement, recorte: Recorte): Promise<Blob> {
  return gerarFoto(imagem, { x: recorte.x, y: recorte.y, largura: recorte.lado, altura: recorte.lado }, LADO, LADO);
}

/** Foto da carta (seção 48.1): o trecho em pé (3 × 4) reduzido para 600 × 800. */
export async function recortarFotoEmPe(imagem: HTMLImageElement, area: { x: number; y: number; largura: number; altura: number }): Promise<Blob> {
  return gerarFoto(imagem, area, FOTO_CARTA.largura, FOTO_CARTA.altura);
}

async function gerarFoto(imagem: HTMLImageElement, a: { x: number; y: number; largura: number; altura: number },
  largura: number, altura: number): Promise<Blob> {
  const canvas = document.createElement('canvas');
  canvas.width = largura;
  canvas.height = altura;
  const ctx = canvas.getContext('2d')!;
  ctx.imageSmoothingQuality = 'high';
  ctx.drawImage(imagem, a.x, a.y, a.largura, a.altura, 0, 0, largura, altura);
  const webp = await paraBlob(canvas, 'image/webp', 0.85);
  if (webp && webp.type === 'image/webp') return webp;
  const jpeg = await paraBlob(canvas, 'image/jpeg', 0.85);
  if (!jpeg) throw new Error('Não foi possível preparar a foto.');
  return jpeg;
}

/**
 * Envia a nova foto (já recortada) para a pasta do piloto, grava no perfil e apaga a anterior.
 * Vale para o próprio piloto e, para o administrador, para qualquer um.
 */
export async function trocarFoto(foto: Blob, pilotoId: string, anterior: string | null): Promise<string> {
  // Nome novo a cada troca: evita que o navegador mostre a foto antiga guardada.
  const caminho = `${pilotoId}/${Date.now()}.${foto.type === 'image/webp' ? 'webp' : 'jpg'}`;
  const { error } = await supabase.storage.from(ESPACO).upload(caminho, foto, { contentType: foto.type, cacheControl: '31536000' });
  if (error) throw new Error(`Não foi possível enviar a foto: ${error.message}`);
  await rpc('definir_foto_piloto', { p_piloto: pilotoId, p_caminho: caminho });
  if (anterior) await supabase.storage.from(ESPACO).remove([anterior]);
  return caminho;
}

/**
 * Envia a foto sem fundo da carta (seção 48.1a) para a pasta do piloto, grava no perfil e apaga a
 * anterior. A original continua: é a do círculo e a que volta se o plano cair.
 */
export async function trocarFotoSemFundo(foto: Blob, pilotoId: string, anterior: string | null | undefined): Promise<void> {
  const caminho = `${pilotoId}/sem-fundo-${Date.now()}.${foto.type === 'image/webp' ? 'webp' : 'png'}`;
  const { error } = await supabase.storage.from(ESPACO).upload(caminho, foto, { contentType: foto.type, cacheControl: '31536000' });
  if (error) throw new Error(`Não foi possível enviar a foto sem fundo: ${error.message}`);
  await rpc('definir_foto_sem_fundo', { p_piloto: pilotoId, p_caminho: caminho });
  if (anterior) await supabase.storage.from(ESPACO).remove([anterior]);
}

/** Apaga a foto sem fundo (a original mudou ou saiu). */
export async function removerFotoSemFundo(pilotoId: string, anterior: string | null | undefined): Promise<void> {
  if (!anterior) return;
  await rpc('definir_foto_sem_fundo', { p_piloto: pilotoId, p_caminho: null });
  await supabase.storage.from(ESPACO).remove([anterior]);
}

/** Tira a foto do perfil. */
export async function removerFoto(pilotoId: string, anterior: string | null): Promise<void> {
  await rpc('definir_foto_piloto', { p_piloto: pilotoId, p_caminho: null });
  if (anterior) await supabase.storage.from(ESPACO).remove([anterior]);
}

/** Envia o banner (já recortado em 1200 × 360, JPEG), grava no perfil e apaga o anterior. */
export async function trocarBannerPiloto(foto: Blob, pilotoId: string, anterior: string | null): Promise<void> {
  const caminho = `${pilotoId}/${Date.now()}.jpg`;
  const { error } = await supabase.storage.from(ESPACO_BANNER).upload(caminho, foto, { contentType: 'image/jpeg', cacheControl: '31536000' });
  if (error) throw new Error(`Não foi possível enviar o banner: ${error.message}`);
  await rpc('definir_banner_piloto', { p_piloto: pilotoId, p_caminho: caminho });
  if (anterior) await supabase.storage.from(ESPACO_BANNER).remove([anterior]);
}

/** Tira o banner enviado (fica valendo o fundo pronto). */
export async function removerBannerPiloto(pilotoId: string, anterior: string | null): Promise<void> {
  await rpc('definir_banner_piloto', { p_piloto: pilotoId, p_caminho: null });
  if (anterior) await supabase.storage.from(ESPACO_BANNER).remove([anterior]);
}
