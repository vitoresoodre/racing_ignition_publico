/**
 * Abertura de incidente de corrida (seção 26): quem estava no grid de uma competitiva (ou etapa de
 * campeonato) aponta um lance de outro piloto, com o vídeo do lance; o comissário decide.
 * O banco confere tudo de novo (`abrir_incidente`, `decidir_incidente`); a duração do vídeo só o
 * aparelho confere. Partes puras em `incidentesRegras.ts`.
 */
import { rpc, supabase } from './supabase';
import { comprimirPrint } from './prints';
import { extensaoDoVideo, mp4Inteiro, type CaixaMp4, type TipoIncidente } from './incidentesRegras';

export * from './incidentesRegras';

const ESPACO = 'incidentes';
const TIPO_DA_EXTENSAO = { mp4: 'video/mp4', webm: 'video/webm', mov: 'video/quicktime' } as const;

/** Duração do vídeo em segundos, lida no aparelho; null se não der para ler. */
export function duracaoDoVideo(arquivo: File): Promise<number | null> {
  return new Promise((resolver) => {
    const url = URL.createObjectURL(arquivo);
    const video = document.createElement('video');
    const fim = (d: number | null) => { URL.revokeObjectURL(url); resolver(d); };
    const espera = setTimeout(() => fim(null), 8000);
    video.preload = 'metadata';
    video.onloadedmetadata = () => { clearTimeout(espera); fim(Number.isFinite(video.duration) ? video.duration : null); };
    video.onerror = () => { clearTimeout(espera); fim(null); };
    video.src = url;
  });
}

/**
 * Lê só os cabeçalhos das caixas do primeiro nível do MP4/MOV (8 ou 16 bytes cada, pulando o
 * conteúdo) e diz se o arquivo está inteiro (`mp4Inteiro`). WebM não é conferido: true.
 */
export async function videoInteiro(arquivo: File, ext: 'mp4' | 'webm' | 'mov'): Promise<boolean> {
  if (ext === 'webm') return true;
  const caixas: CaixaMp4[] = [];
  let pos = 0;
  while (pos + 8 <= arquivo.size && caixas.length < 500) {
    const b = new DataView(await arquivo.slice(pos, pos + 16).arrayBuffer());
    let tamanho = b.getUint32(0);
    const tipo = String.fromCharCode(b.getUint8(4), b.getUint8(5), b.getUint8(6), b.getUint8(7));
    if (tamanho === 1) {
      if (b.byteLength < 16) return false;
      tamanho = Number(b.getBigUint64(8));
    }
    caixas.push({ tipo, tamanho });
    if (tamanho < 8) break;
    pos += tamanho;
  }
  return mp4Inteiro(caixas, arquivo.size);
}

/**
 * Envia a prova (vídeo; ou print, que é comprimido em JPEG) para a pasta do lobby e do piloto e
 * abre o incidente. Se o registro falhar, apaga o arquivo.
 */
export async function abrirIncidente(dados: {
  lobbyId: string; meuId: string; apontadoId: string; tipo: TipoIncidente; descricao: string; volta: string;
  arquivo: File; ehPrint: boolean;
}): Promise<void> {
  let corpo: Blob = dados.arquivo;
  let ext: string;
  let contentType: string;
  if (dados.ehPrint) {
    corpo = await comprimirPrint(dados.arquivo);
    ext = 'jpg';
    contentType = 'image/jpeg';
  } else {
    const e = extensaoDoVideo(dados.arquivo.type, dados.arquivo.name);
    if (!e) throw new Error('Envie o vídeo em MP4, WebM ou MOV.');
    ext = e;
    contentType = TIPO_DA_EXTENSAO[e];
  }
  const caminho = `${dados.lobbyId}/${dados.meuId}/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.${ext}`;
  const { error } = await supabase.storage.from(ESPACO).upload(caminho, corpo, { contentType });
  if (error) throw new Error(`Não foi possível enviar o arquivo: ${error.message}`);
  try {
    await rpc('abrir_incidente', {
      p_lobby: dados.lobbyId, p_apontado: dados.apontadoId, p_tipo: dados.tipo,
      p_descricao: dados.descricao, p_caminho: caminho, p_volta: dados.volta || null,
    });
  } catch (e) {
    await supabase.storage.from(ESPACO).remove([caminho]);
    throw e;
  }
}

/** Link assinado (1 h) para ver a prova; o espaço é privado. */
export async function linkDaProva(caminho: string): Promise<string | null> {
  const { data } = await supabase.storage.from(ESPACO).createSignedUrl(caminho, 3600);
  return data?.signedUrl ?? null;
}

export const ehPrintDaProva = (caminho: string) => caminho.toLowerCase().endsWith('.jpg');

/** Fim do prazo para abrir (ms), a partir do início do lobby. */
export const prazoDoIncidente = (horarioLargada: string, prazoHoras: number) =>
  new Date(horarioLargada).getTime() + prazoHoras * 3600_000;
