/**
 * Corte do vídeo do incidente no aparelho (seção 26.8c), com a Mediabunny. Este arquivo é importado
 * só na hora de cortar (chunk `cortarVideo-*`, fora da pré-carga do PWA). Primeiro copia o trecho sem recodificar (rápido e sem perder qualidade);
 * se o trecho ainda passar de 20 MB (4K, por exemplo), recodifica em até 1280 px de largura com a
 * taxa que cabe. Sai sempre um MP4.
 */
import * as mb from 'mediabunny';
import { VIDEO_TAMANHO_MAX, taxaParaCaber } from './incidentesRegras';

type Progresso = (fracao: number) => void;

type Recodificar = { taxa: number; largura: number } | null;

async function converter(arquivo: File, inicio: number, fim: number, recodificar: Recodificar, onProgresso: Progresso,
                         toleranciaInicio: number): Promise<Blob> {
  const input = new mb.Input({ formats: mb.ALL_FORMATS, source: new mb.BlobSource(arquivo) });
  const target = new mb.BufferTarget();
  const output = new mb.Output({ format: new mb.Mp4OutputFormat({ fastStart: 'in-memory' }), target });
  const conversao = await mb.Conversion.init({
    input, output,
    tracks: 'primary',
    trim: { start: inicio, end: fim },
    video: recodificar
      ? { forceTranscode: true, width: recodificar.largura,
          quality: new mb.Quality({ bitrate: recodificar.taxa, bitrateMode: 'constant' }) }
      : undefined,
    // Sem recodificar, o começo vai para o próximo quadro-chave dentro do trecho (nunca passa do máximo).
    copy: { boundaryPolicy: 'shrink', boundaryTolerance: toleranciaInicio },
  });
  if (!conversao.isValid || !conversao.utilizedTracks.some((t) => t.type === 'video')) {
    input.dispose?.();
    throw new Error('Este aparelho não conseguiu cortar este vídeo. Corte no PS5 ou no app de fotos e escolha de novo.');
  }
  conversao.onProgress = (p) => onProgresso(p);
  await conversao.execute();
  input.dispose?.();
  if (!target.buffer) throw new Error('Não deu para cortar o vídeo.');
  return new Blob([target.buffer], { type: 'video/mp4' });
}

/** Corta o trecho [inicio, fim] (em segundos) e devolve o vídeo pronto para enviar. */
export async function cortarVideo(arquivo: File, inicio: number, fim: number, onProgresso: Progresso): Promise<File> {
  let blob: Blob;
  try {
    // Até 1 s perdido no começo para copiar; mais que isso, o vídeo é recodificado para o corte exato.
    blob = await converter(arquivo, inicio, fim, null, (p) => onProgresso(p * 0.5), 1);
  } catch {
    // Aparelho sem recodificação: copia mesmo que perca mais do começo.
    blob = await converter(arquivo, inicio, fim, null, (p) => onProgresso(p * 0.5), Infinity);
  }
  // Ainda pesado: recodifica em 1280 px; se o codificador passar da taxa, tenta com a metade em 960 px.
  const taxa = taxaParaCaber(fim - inicio);
  if (blob.size > VIDEO_TAMANHO_MAX) {
    blob = await converter(arquivo, inicio, fim, { taxa, largura: 1280 }, (p) => onProgresso(0.5 + p * 0.3), Infinity);
  }
  if (blob.size > VIDEO_TAMANHO_MAX) {
    blob = await converter(arquivo, inicio, fim, { taxa: Math.round(taxa / 2), largura: 960 }, (p) => onProgresso(0.8 + p * 0.2), Infinity);
  }
  if (blob.size > VIDEO_TAMANHO_MAX) {
    throw new Error('Mesmo cortado, o vídeo passou de 20 MB. Grave ou baixe em qualidade menor e tente de novo.');
  }
  onProgresso(1);
  const nome = arquivo.name.replace(/\.[^.]+$/, '') || 'lance';
  return new File([blob], `${nome}-cortado.mp4`, { type: 'video/mp4' });
}
