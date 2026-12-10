import type { ImageSegmenter } from '@mediapipe/tasks-vision';
import { alfaDoRecorte, PESSOA_MINIMA } from './carta';

/**
 * Tirar o fundo da foto da carta (seção 48.1a), no próprio aparelho do piloto (custo zero).
 * Modelo de recorte de selfie do MediaPipe (Google, Apache 2.0). A biblioteca entra no site só
 * quando o piloto pede; o motor (WASM, ~12 MB) e o modelo (~250 KB) vêm da internet nessa hora,
 * fora do cache do app.
 */
const WASM = 'https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@1.0.1/wasm';
const MODELO = 'https://storage.googleapis.com/mediapipe-models/image_segmenter/selfie_segmenter/float16/latest/selfie_segmenter.tflite';
/** Limite do espaço `avatares` no Storage. */
const MAXIMO_BYTES = 1024 * 1024;

let segmentador: Promise<ImageSegmenter> | null = null;

function obterSegmentador(): Promise<ImageSegmenter> {
  segmentador ??= (async () => {
    const { FilesetResolver, ImageSegmenter } = await import('@mediapipe/tasks-vision');
    const arquivos = await FilesetResolver.forVisionTasks(WASM);
    return ImageSegmenter.createFromOptions(arquivos, {
      baseOptions: { modelAssetPath: MODELO, delegate: 'CPU' },
      runningMode: 'IMAGE',
      outputConfidenceMasks: true,
      outputCategoryMask: false,
    });
  })().catch((e) => {
    segmentador = null;
    throw e;
  });
  return segmentador;
}

function carregarImagem(foto: Blob | string): Promise<HTMLImageElement> {
  return new Promise((resolver, rejeitar) => {
    const img = new Image();
    const url = typeof foto === 'string' ? foto : URL.createObjectURL(foto);
    // A foto já salva vem do Storage (outro endereço): sem isto, o navegador não deixa ler os pontos.
    if (typeof foto === 'string') img.crossOrigin = 'anonymous';
    img.onload = () => { if (typeof foto !== 'string') URL.revokeObjectURL(url); resolver(img); };
    img.onerror = () => rejeitar(new Error('Não foi possível abrir a foto.'));
    img.src = url;
  });
}

function paraBlob(canvas: HTMLCanvasElement, tipo: string, qualidade?: number): Promise<Blob | null> {
  return new Promise((resolver) => canvas.toBlob(resolver, tipo, qualidade));
}

/** Recorta a pessoa da foto e devolve a imagem com o fundo transparente (WebP, ou PNG onde não houver WebP). */
export async function tirarFundo(foto: Blob | string): Promise<Blob> {
  let img: HTMLImageElement;
  let seg: ImageSegmenter;
  try {
    [img, seg] = await Promise.all([carregarImagem(foto), obterSegmentador()]);
  } catch (e) {
    if (e instanceof Error && e.message.startsWith('Não foi')) throw e;
    throw new Error('Não foi possível preparar o recorte. Confira a internet e tente de novo.');
  }
  const resultado = seg.segment(img);
  try {
    const mascaras = resultado.confidenceMasks ?? [];
    // Modelo de selfie: uma máscara só, a da pessoa (se vierem duas, a segunda é a pessoa).
    const pessoa = mascaras.length > 1 ? mascaras[1] : mascaras[0];
    if (!pessoa) throw new Error('Não foi possível recortar a foto.');
    const confianca = pessoa.getAsFloat32Array();
    const mascara = document.createElement('canvas');
    mascara.width = pessoa.width;
    mascara.height = pessoa.height;
    const ctxM = mascara.getContext('2d')!;
    const pontos = ctxM.createImageData(pessoa.width, pessoa.height);
    let naPessoa = 0;
    for (let i = 0; i < confianca.length; i++) {
      if (confianca[i] > 0.5) naPessoa++;
      pontos.data[i * 4 + 3] = alfaDoRecorte(confianca[i]);
    }
    if (naPessoa < confianca.length * PESSOA_MINIMA) {
      throw new Error('Não encontramos uma pessoa na foto. Use uma foto sua, de frente.');
    }
    ctxM.putImageData(pontos, 0, 0);

    const final = document.createElement('canvas');
    final.width = img.naturalWidth;
    final.height = img.naturalHeight;
    const ctx = final.getContext('2d')!;
    ctx.imageSmoothingQuality = 'high';
    ctx.drawImage(img, 0, 0);
    ctx.globalCompositeOperation = 'destination-in';
    ctx.drawImage(mascara, 0, 0, final.width, final.height);

    const webp = await paraBlob(final, 'image/webp', 0.9);
    if (webp && webp.type === 'image/webp' && webp.size <= MAXIMO_BYTES) return webp;
    let png = await paraBlob(final, 'image/png');
    if (png && png.size > MAXIMO_BYTES) {
      // PNG grande demais para o Storage: reduz para 3/4 do tamanho.
      const menor = document.createElement('canvas');
      menor.width = Math.round(final.width * 0.75);
      menor.height = Math.round(final.height * 0.75);
      const c2 = menor.getContext('2d')!;
      c2.imageSmoothingQuality = 'high';
      c2.drawImage(final, 0, 0, menor.width, menor.height);
      png = await paraBlob(menor, 'image/png');
    }
    if (!png || png.size > MAXIMO_BYTES) throw new Error('A foto recortada ficou grande demais. Tente outra foto.');
    return png;
  } finally {
    resultado.close();
  }
}
