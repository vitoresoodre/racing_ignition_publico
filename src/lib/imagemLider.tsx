import type { Divisao } from '@shared/pi.ts';
import { SeloRaposa } from '../componentes/SeloRaposa';
import { NOME_DIVISAO } from './lideres';

/**
 * Imagem para compartilhar do líder do turno (seção 40.8): 1080 × 1350, desenhada no
 * navegador (canvas), com a raposa do selo. Nada é enviado a servidor nenhum.
 */

export interface DadosImagemLider {
  tipo: 'top1' | 'progressao';
  divisao: Divisao | null;
  psnId: string;
  /** "Turno 1 · 06/10 a 05/11" */
  turno: string;
  /** Três números do rodapé: valor grande e legenda. */
  numeros: [string, string][];
}

const L = 1080;
const A = 1350;
const BREU = '#17110C';
const CREME = '#F6EEE3';
const CREME_2 = '#C2B3A1';
const LARANJA = '#EE8A2C';
const COR: Record<Divisao, { base: string; claro: string }> = {
  ignicao: { base: '#FFF4E4', claro: '#FFFFFF' },
  combustao: { base: '#E0452B', claro: '#FFC2B3' },
  chama: { base: '#EE8A2C', claro: '#FFD9A8' },
  faisca: { base: '#C9A227', claro: '#F5E08A' },
};

/** A raposa do selo como imagem. O número 1 sai do SVG e é escrito no canvas, com a fonte do site. */
async function raposa(d: DadosImagemLider): Promise<HTMLImageElement> {
  const { renderToStaticMarkup } = await import('react-dom/server');
  const svg = renderToStaticMarkup(d.tipo === 'top1' && d.divisao
    ? <SeloRaposa top1={d.divisao} tamanho={560} />
    : <SeloRaposa simbolo="progressao" titulo tamanho={560} />)
    .replace('<svg ', '<svg xmlns="http://www.w3.org/2000/svg" ')
    .replace(/<text[^>]*>.*?<\/text>/, '');
  const img = new Image();
  img.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
  await img.decode();
  return img;
}

function caixa(ctx: CanvasRenderingContext2D, x: number, y: number, l: number, a: number, raio: number) {
  ctx.beginPath();
  ctx.roundRect(x, y, l, a, raio);
}

/** Escreve o texto no maior tamanho que couber na largura, até `maximo`. */
function textoQueCabe(ctx: CanvasRenderingContext2D, texto: string, fonte: (px: number) => string, maximo: number, largura: number): number {
  let px = maximo;
  ctx.font = fonte(px);
  while (px > 40 && ctx.measureText(texto).width > largura) { px -= 4; ctx.font = fonte(px); }
  return px;
}

export async function gerarImagemLider(d: DadosImagemLider): Promise<Blob> {
  const familia = getComputedStyle(document.body).fontFamily || 'sans-serif';
  const fonte = (peso: number, px: number, italico = false) => `${italico ? 'italic ' : ''}${peso} ${px}px ${familia}`;
  await Promise.all([fonte(800, 128, true), fonte(800, 62), fonte(700, 26)].map((f) => document.fonts.load(f).catch(() => undefined)));

  const tela = document.createElement('canvas');
  tela.width = L;
  tela.height = A;
  const ctx = tela.getContext('2d');
  if (!ctx) throw new Error('Este navegador não consegue gerar a imagem.');
  const cor = d.tipo === 'top1' && d.divisao ? COR[d.divisao] : { base: LARANJA, claro: CREME };

  // Fundo e as duas faixas inclinadas na cor da divisão
  ctx.fillStyle = BREU;
  ctx.fillRect(0, 0, L, A);
  ctx.save();
  ctx.translate(L / 2, 0);
  ctx.rotate((-12 * Math.PI) / 180);
  ctx.fillStyle = cor.base;
  ctx.globalAlpha = 0.1;
  ctx.fillRect(-760, 480, 1520, 220);
  ctx.globalAlpha = 0.16;
  ctx.fillRect(-760, 740, 1520, 70);
  ctx.restore();

  // Topo: marca à esquerda e o turno numa pílula à direita
  ctx.textBaseline = 'middle';
  ctx.font = fonte(800, 44, true);
  ctx.fillStyle = CREME;
  ctx.fillText('RACING ', 72, 100);
  const larguraRacing = ctx.measureText('RACING ').width;
  ctx.fillStyle = LARANJA;
  ctx.fillText('IGNITION', 72 + larguraRacing, 100);
  ctx.font = fonte(700, 26);
  const larguraTurno = ctx.measureText(d.turno).width + 44;
  caixa(ctx, L - 72 - larguraTurno, 72, larguraTurno, 56, 28);
  ctx.strokeStyle = '#3A2B1F';
  ctx.lineWidth = 2;
  ctx.stroke();
  ctx.fillStyle = CREME_2;
  ctx.textAlign = 'center';
  ctx.fillText(d.turno, L - 72 - larguraTurno / 2, 101);

  // Raposa, título e nome
  const img = await raposa(d);
  const x0 = (L - 560) / 2;
  const y0 = 190;
  ctx.drawImage(img, x0, y0, 560, 525);
  if (d.tipo === 'top1') {
    // o "1" no rosto: mesma posição do SVG (x 102, y 176 de 256 × 240), em escala
    const escala = 560 / 256;
    ctx.font = fonte(800, Math.round(82 * escala));
    ctx.fillStyle = cor.claro;
    ctx.textBaseline = 'alphabetic';
    ctx.fillText('1', x0 + 102 * escala, y0 + 176 * escala);
    ctx.textBaseline = 'middle';
  }
  const titulo = d.tipo === 'top1' && d.divisao ? `TOP 1 DA ${NOME_DIVISAO[d.divisao].toUpperCase()}` : 'MAIOR PROGRESSÃO';
  ctx.font = fonte(800, 40);
  ctx.fillStyle = cor.base;
  try { (ctx as CanvasRenderingContext2D & { letterSpacing: string }).letterSpacing = '8px'; } catch { /* navegador sem espaçamento no canvas */ }
  ctx.fillText(titulo, L / 2, 770);
  try { (ctx as CanvasRenderingContext2D & { letterSpacing: string }).letterSpacing = '0px'; } catch { /* idem */ }
  const nome = d.psnId.toUpperCase();
  textoQueCabe(ctx, nome, (px) => fonte(800, px, true), 128, L - 144);
  ctx.fillStyle = CREME;
  ctx.fillText(nome, L / 2, 880);

  // Três números
  const largura = (L - 144 - 40) / 3;
  d.numeros.slice(0, 3).forEach(([valor, legenda], i) => {
    const x = 72 + i * (largura + 20);
    caixa(ctx, x, 1020, largura, 170, 24);
    ctx.fillStyle = '#201710';
    ctx.fill();
    ctx.strokeStyle = '#3A2B1F';
    ctx.lineWidth = 2;
    ctx.stroke();
    textoQueCabe(ctx, valor, (px) => fonte(800, px), 62, largura - 32);
    ctx.fillStyle = CREME;
    ctx.fillText(valor, x + largura / 2, 1082);
    ctx.font = fonte(500, 26);
    ctx.fillStyle = CREME_2;
    ctx.fillText(legenda, x + largura / 2, 1142);
  });

  ctx.font = fonte(500, 28);
  ctx.fillStyle = CREME_2;
  ctx.fillText('racingignition.com.br', L / 2, 1270);

  return new Promise((resolver, rejeitar) => {
    tela.toBlob((blob) => (blob ? resolver(blob) : rejeitar(new Error('Não deu para gerar a imagem.'))), 'image/png');
  });
}

/** Abre o compartilhar do aparelho com a imagem; onde não existe, baixa o arquivo. */
export async function compartilharImagem(blob: Blob, nomeArquivo: string, texto: string): Promise<void> {
  const arquivo = new File([blob], nomeArquivo, { type: 'image/png' });
  if (navigator.canShare?.({ files: [arquivo] })) {
    try {
      await navigator.share({ files: [arquivo], text: texto });
      return;
    } catch (e) {
      if ((e as Error).name === 'AbortError') return; // o piloto fechou o compartilhar
    }
  }
  baixarImagem(blob, nomeArquivo);
}

/** Baixa a imagem no aparelho (no iPhone, abre a imagem para salvar). */
export function baixarImagem(blob: Blob, nomeArquivo: string): void {
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = nomeArquivo;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 5000);
}
