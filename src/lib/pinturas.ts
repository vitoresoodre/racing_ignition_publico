import { rpc, supabase } from './supabase';
export { ordemDoPiloto } from './pinturasRegras';

/**
 * Exposição das pinturas do campeonato (seção 79): o inscrito põe até 3 fotos da pintura do carro,
 * qualquer piloto vota uma vez (troca até fechar, nunca na própria) e o mais votado vence.
 * Placar escondido até fechar (o administrador vê). Fotos no espaço público "pinturas",
 * pasta <campeonato>/<piloto>/.
 */
const ESPACO = 'pinturas';
export const FOTOS_MAX = 3;
export const NOME_MAX = 40;
/** Lado maior da foto gravada (a do PS5 sai em 1920 × 1080 ou 4K). */
const LADO_MAX = 1600;

export interface Pintura {
  piloto_id: string; psn_id: string; avatar_caminho: string | null;
  fotos: string[]; nome: string | null; enviada_em: string;
  votos: number | null; posicao: number | null;
}

export interface DadosExposicao {
  campeonato_id: string; campeonato: string; paddock: { id: string; nome: string } | null;
  envio_ate: string; votacao_de: string; votacao_ate: string;
  envio_aberto: boolean; votacao_aberta: boolean; fechou: boolean; placar: boolean;
  total_votos: number | null; inscrito: boolean; meu_voto: string | null;
  pinturas: Pintura[];
}

export interface ExposicaoAberta {
  campeonato_id: string; campeonato: string; votacao_ate: string; votacao_aberta: boolean;
  pinturas: number; votei: boolean; inscrito: boolean;
  /** Primeira foto da pintura mais recente (o círculo do cartão), ou null sem pintura. */
  capa: string | null;
}

export const urlPintura = (caminho: string) => supabase.storage.from(ESPACO).getPublicUrl(caminho).data.publicUrl;

export const carregarExposicao = (campeonato: string) => rpc<DadosExposicao>('exposicao_pinturas', { p_campeonato: campeonato });
export const exposicoesAbertas = () => rpc<ExposicaoAberta[]>('exposicoes_pintura_abertas');
/** Pilotos já vistos nos stories (só neste aparelho, para o anel ficar cinza). */
const chaveVistos = (campeonato: string) => `pinturas_vistas_${campeonato}`;
export function lerVistos(campeonato: string): Set<string> {
  try { return new Set(JSON.parse(localStorage.getItem(chaveVistos(campeonato)) ?? '[]') as string[]); } catch { return new Set(); }
}
export function gravarVistos(campeonato: string, vistos: Set<string>): void {
  try { localStorage.setItem(chaveVistos(campeonato), JSON.stringify([...vistos])); } catch { /* sem armazenamento: só não lembra */ }
}

export const votarPintura = (campeonato: string, piloto: string | null) =>
  rpc('votar_pintura', { p_campeonato: campeonato, p_piloto: piloto });

/** Reduz a foto para no máximo 1600 px no lado maior, em WebP (ou JPEG). */
export async function prepararFotoPintura(arquivo: File): Promise<Blob> {
  const bitmap = await createImageBitmap(arquivo);
  const escala = Math.min(1, LADO_MAX / Math.max(bitmap.width, bitmap.height));
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(bitmap.width * escala);
  canvas.height = Math.round(bitmap.height * escala);
  const ctx = canvas.getContext('2d')!;
  ctx.imageSmoothingQuality = 'high';
  ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
  bitmap.close();
  const gerar = (tipo: string) => new Promise<Blob | null>((r) => canvas.toBlob(r, tipo, 0.85));
  const webp = await gerar('image/webp');
  if (webp && webp.type === 'image/webp') return webp;
  const jpeg = await gerar('image/jpeg');
  if (!jpeg) throw new Error('Não foi possível preparar a foto.');
  return jpeg;
}

/**
 * Grava a pintura: envia as fotos novas, salva a lista (as que ficaram + as novas, na ordem) e apaga
 * do Storage as que saíram.
 */
export async function salvarPintura(campeonato: string, pilotoId: string, manter: string[], novas: Blob[],
  nome: string, anteriores: string[]): Promise<void> {
  const enviadas: string[] = [];
  for (const [i, foto] of novas.entries()) {
    const caminho = `${campeonato}/${pilotoId}/${Date.now()}-${i}.${foto.type === 'image/webp' ? 'webp' : 'jpg'}`;
    const { error } = await supabase.storage.from(ESPACO).upload(caminho, foto, { contentType: foto.type, cacheControl: '31536000' });
    if (error) {
      if (enviadas.length) await supabase.storage.from(ESPACO).remove(enviadas);
      throw new Error(`Não foi possível enviar a foto: ${error.message}`);
    }
    enviadas.push(caminho);
  }
  try {
    await rpc('salvar_pintura', { p_campeonato: campeonato, p_fotos: [...manter, ...enviadas], p_nome: nome });
  } catch (e) {
    if (enviadas.length) await supabase.storage.from(ESPACO).remove(enviadas);
    throw e;
  }
  const sairam = anteriores.filter((c) => !manter.includes(c));
  if (sairam.length) await supabase.storage.from(ESPACO).remove(sairam);
}

/** Tira a pintura da exposição (o dono no envio aberto; o administrador, a de qualquer um). */
export async function apagarPintura(campeonato: string, piloto?: string): Promise<void> {
  const fotos = await rpc<string[]>('apagar_pintura', { p_campeonato: campeonato, p_piloto: piloto ?? null });
  if (fotos?.length) await supabase.storage.from(ESPACO).remove(fotos);
}
