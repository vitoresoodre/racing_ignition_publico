import { comCors } from './cartaEscudo';
import { SeloRaposa } from '../componentes/SeloRaposa';
import { DEGRADE_FAIXA, divisaoDaCarta, materialDeLider, metalDaFaixa, numerosDaCarta, pilaresDaCarta, textoFaixa, textoNota, type CartaDoPiloto, type SemFotoCarta } from './carta';
import type { Indicador } from './selos';
import {
  CARTA_ALTURA, CARTA_LARGURA, CORES_LAYOUT, CORES_MATERIAL, corDivisaoCarta, layoutImagemCarta, pontasDegrade,
  type CoresMaterial, type FormatoCarta, type Paradas,
} from './imagemCartaLayout';

/**
 * Imagem para compartilhar a Carta do Piloto (seção 49), desenhada no navegador (canvas),
 * como a dos líderes do turno (`imagemLider.tsx`). Nada vai para servidor nenhum.
 * A carta é redesenhada aqui peça por peça, nas medidas do perfil (260 × 380) e em escala:
 * o canvas não sabe desenhar o HTML da carta, e a foto por SVG some no Safari.
 */

export interface DadosImagemCarta {
  psnId: string;
  carta: CartaDoPiloto;
  insignias: Indicador[];
  /** Foto da carta (a recortada, quando vale); null = sem foto. */
  fotoUrl: string | null;
  /** A foto é a recortada, sem fundo. */
  semFundo: boolean;
  escudoUrl: string | null;
}

export interface ImagemCarta {
  blob: Blob;
  /** Avisos para mostrar discretamente (ex.: a foto não carregou e foi a raposa). */
  avisos: string[];
}

const BREU = '#17110C';
const CREME = '#F6EEE3';
const CREME_2 = '#C2B3A1';
const LARANJA = '#EE8A2C';

type Ctx = CanvasRenderingContext2D & { letterSpacing?: string; fontStretch?: string };

function espacamento(ctx: Ctx, px: number) {
  try { ctx.letterSpacing = `${px}px`; } catch { /* navegador sem espaçamento no canvas */ }
}

function estreita(ctx: Ctx, sim: boolean) {
  try { ctx.fontStretch = sim ? 'condensed' : 'normal'; } catch { /* idem */ }
}

/** Degradê do CSS (ângulo em graus) numa caixa, ou a cor única. */
function pintura(ctx: Ctx, cor: string | Paradas, angulo: number, x: number, y: number, l: number, a: number): string | CanvasGradient {
  if (typeof cor === 'string') return cor;
  const g = ctx.createLinearGradient(...pontasDegrade(angulo, x, y, l, a));
  cor.forEach(([p, c]) => g.addColorStop(p, c));
  return g;
}

function svgParaImagem(svg: string): Promise<HTMLImageElement> {
  const img = new Image();
  img.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg.includes('xmlns=') ? svg : svg.replace('<svg ', '<svg xmlns="http://www.w3.org/2000/svg" '))}`;
  return img.decode().then(() => img);
}

/**
 * Imagem de outro endereço (Storage) sem "sujar" o canvas: baixa com CORS e sem o cache
 * (a mesma foto já pode estar guardada sem o cabeçalho de CORS, do <img> do perfil).
 */
async function imagemExterna(url: string): Promise<HTMLImageElement> {
  const resposta = await fetch(comCors(url), { mode: 'cors', cache: 'no-store' });
  if (!resposta.ok) throw new Error(`HTTP ${resposta.status}`);
  const local = URL.createObjectURL(await resposta.blob());
  try {
    const img = new Image();
    img.src = local;
    await img.decode();
    return img;
  } finally {
    setTimeout(() => URL.revokeObjectURL(local), 1000);
  }
}

/** Raposa e capacete da carta sem foto, nas cores do material (os mesmos de `CartaPiloto.tsx`). */
function svgSemFoto(tipo: SemFotoCarta, c: CoresMaterial): string {
  if (tipo === 'capacete') {
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="20 30 220 190">
      <path d="M40 150C40 82 88 40 146 40c54 0 86 42 86 96v40c0 16-10 26-26 26H74c-20 0-34-14-34-34z" fill="${c.figura}"/>
      <path d="M118 98h112l2 44-104 6c-14 1-24-10-22-24z" fill="${c.fundoSolido}"/>
      <path d="M126 106h98v10h-96z" fill="${c.figura2}" opacity=".5"/>
      <path d="M44 168h188v8c0 14-10 26-26 26H74c-16 0-28-10-30-24z" fill="${c.figura2}"/>
      <path d="M70 70c18-18 44-26 70-24" stroke="${c.figura2}" stroke-width="10" stroke-linecap="round" fill="none"/></svg>`;
  }
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="36 34 184 192">
    <polygon points="60,40 100,92 156,92 196,40 214,130 170,168 128,220 86,168 42,130" fill="${c.figura}"/>
    <polygon points="42,130 100,138 128,178 156,138 214,130 170,168 128,220 86,168" fill="${c.figura2}"/>
    <polygon points="66,60 94,92 56,112" fill="${c.fundoSolido}"/><polygon points="190,60 162,92 200,112" fill="${c.fundoSolido}"/>
    <polygon points="80,118 110,126 92,132" fill="${c.fundoSolido}"/><polygon points="176,118 146,126 164,132" fill="${c.fundoSolido}"/>
    <polygon points="114,202 142,202 128,220" fill="${c.fundoSolido}"/></svg>`;
}

/** Desenha `img` cobrindo a caixa (object-fit: cover), com o ponto de foco em (fx, fy) de 0 a 1. */
function cobrir(ctx: CanvasRenderingContext2D, img: HTMLImageElement, x: number, y: number, l: number, a: number, fx: number, fy: number) {
  const e = Math.max(l / img.naturalWidth, a / img.naturalHeight);
  const lw = img.naturalWidth * e;
  const ah = img.naturalHeight * e;
  ctx.drawImage(img, x + (l - lw) * fx, y + (a - ah) * fy, lw, ah);
}

/** Desenha `img` inteira dentro da caixa, centralizada (preserveAspectRatio do SVG). */
function caber(ctx: Ctx, img: HTMLImageElement, x: number, y: number, l: number, a: number) {
  const e = Math.min(l / img.naturalWidth, a / img.naturalHeight);
  const lw = img.naturalWidth * e;
  const ah = img.naturalHeight * e;
  ctx.drawImage(img, x + (l - lw) / 2, y + (a - ah) / 2, lw, ah);
}

/**
 * A foto da carta numa camada à parte (para esfumar as bordas como no perfil): elipse
 * (75% × 72% em 58% / 40%) na original; só a base esfumada na recortada.
 */
function camadaFoto(img: HTMLImageElement, l: number, a: number, semFundo: boolean): HTMLCanvasElement {
  const c = document.createElement('canvas');
  c.width = Math.round(l);
  c.height = Math.round(a);
  const ctx = c.getContext('2d')!;
  ctx.imageSmoothingQuality = 'high';
  cobrir(ctx, img, 0, 0, c.width, c.height, 0.5, 0.3);
  ctx.globalCompositeOperation = 'destination-in';
  if (semFundo) {
    const g = ctx.createLinearGradient(0, 0, 0, c.height);
    g.addColorStop(0.8, '#000');
    g.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, c.width, c.height);
  } else {
    const rx = 0.75 * c.width;
    const ry = 0.72 * c.height;
    ctx.save();
    ctx.translate(0.58 * c.width, 0.4 * c.height);
    ctx.scale(1, ry / rx);
    const g = ctx.createRadialGradient(0, 0, 0, 0, 0, rx);
    g.addColorStop(0.45, '#000');
    g.addColorStop(0.88, 'rgba(0,0,0,0)');
    ctx.fillStyle = g;
    ctx.fillRect(-c.width * 2, -c.height * 4, c.width * 4, c.height * 8);
    ctx.restore();
  }
  return c;
}

/** Texto do tamanho que couber na largura, a partir de `px`, sem passar de `minimo`. */
function caberTexto(ctx: Ctx, texto: string, fonte: (px: number) => string, px: number, largura: number, minimo: number): number {
  ctx.font = fonte(px);
  while (px > minimo && ctx.measureText(texto).width > largura) { px -= 0.5; ctx.font = fonte(px); }
  return px;
}

/** Corta o texto com reticências para caber na largura. */
function cortar(ctx: Ctx, texto: string, largura: number): string {
  if (ctx.measureText(texto).width <= largura) return texto;
  let t = texto;
  while (t.length > 1 && ctx.measureText(`${t}…`).width > largura) t = t.slice(0, -1);
  return `${t.trimEnd()}…`;
}

/**
 * Desenha a carta com o canto em (0, 0), nas medidas do perfil (o chamador escala).
 * `foto` já carregada (ou null para a raposa/capacete).
 */
async function desenharCarta(ctx: Ctx, d: DadosImagemCarta, foto: HTMLImageElement | null, escudo: HTMLImageElement | null,
  fonte: (peso: number, px: number, italico?: boolean) => string, resolucao: number) {
  const m = d.carta.material;
  // Loja da carta (seção 73): o layout troca as cores do material.
  const c = (d.carta.layout && CORES_LAYOUT[d.carta.layout]) || CORES_MATERIAL[m];
  const b = c.borda;
  const L = CARTA_LARGURA;
  const A = CARTA_ALTURA;
  const li = L - 2 * b;
  const ai = A - 2 * b;

  // Moldura com a sombra do material
  ctx.save();
  ctx.shadowColor = c.sombra;
  ctx.shadowBlur = 30;
  ctx.shadowOffsetY = 14;
  ctx.beginPath();
  ctx.roundRect(0, 0, L, A, 20);
  ctx.fillStyle = pintura(ctx, c.moldura, 135, 0, 0, L, A);
  ctx.fill();
  ctx.restore();

  // Miolo: tudo daqui em diante fica dentro dele
  ctx.save();
  ctx.translate(b, b);
  ctx.beginPath();
  ctx.roundRect(0, 0, li, ai, 16);
  ctx.clip();
  ctx.fillStyle = pintura(ctx, c.fundo, 165, 0, 0, li, ai);
  ctx.fillRect(0, 0, li, ai);

  // Plus: as três caudas no fundo
  if (m === 'plus' && !d.carta.layout) {
    const s = Math.min(210 / 116, 290 / 160);
    ctx.save();
    ctx.globalAlpha = 0.16;
    ctx.translate(li - 210 + 40 + (210 - 116 * s) / 2, 20 + (290 - 160 * s) / 2);
    ctx.scale(s, s);
    ctx.translate(-140, -50);
    const caudas: [string, string][] = [
      ['M150,150 C205,142 232,104 230,54 C218,90 192,114 156,124 Z', '#EE8A2C'],
      ['M156,170 C212,172 246,138 252,94 C236,128 206,146 162,148 Z', '#F6EEE3'],
      ['M150,192 C198,204 234,184 248,150 C230,168 200,178 158,170 Z', '#EE8A2C'],
    ];
    caudas.forEach(([p, cor]) => { ctx.fillStyle = cor; ctx.fill(new Path2D(p)); });
    ctx.restore();
  }

  // Foto (ou raposa/capacete)
  if (foto) {
    const camada = camadaFoto(foto, 196 * resolucao, 246 * resolucao, d.semFundo);
    if (d.semFundo) {
      ctx.save();
      ctx.shadowColor = 'rgba(0,0,0,.45)';
      ctx.shadowBlur = 10;
      ctx.shadowOffsetY = 4;
      ctx.drawImage(camada, li - 196, 0, 196, 246);
      ctx.restore();
    } else {
      ctx.drawImage(camada, li - 196, 0, 196, 246);
    }
  } else {
    const figura = await svgParaImagem(svgSemFoto(d.carta.sem_foto, c));
    caber(ctx, figura, li - 180 + 4, 34, 180, 176);
  }

  // Base da foto se fundindo com o nome
  const esm = ctx.createLinearGradient(0, 168, 0, 244);
  esm.addColorStop(0, 'rgba(0,0,0,0)');
  esm.addColorStop(1, c.fade);
  ctx.fillStyle = esm;
  ctx.fillRect(0, 168, li, 76);

  ctx.textBaseline = 'alphabetic';
  ctx.textAlign = 'left';

  // Coluna da esquerda: divisão, escudo e insígnias
  const div = divisaoDaCarta(d.carta.divisao);
  const corDiv = corDivisaoCarta(d.carta.divisao, c.apagado);
  ctx.fillStyle = c.apagado;
  ctx.font = fonte(800, 9);
  espacamento(ctx, 9 * 0.16);
  ctx.fillText('DIVISÃO', 16, 18 + 10);
  espacamento(ctx, 0);
  estreita(ctx, true);
  const pxDiv = caberTexto(ctx, div.nome.toUpperCase(), (px) => fonte(800, px, true), corDiv.px, 86, 10);
  ctx.save();
  ctx.shadowColor = 'rgba(0,0,0,.5)';
  ctx.shadowBlur = 4;
  ctx.shadowOffsetY = 1;
  ctx.fillStyle = corDiv.cor;
  ctx.font = fonte(800, pxDiv, true);
  ctx.fillText(div.nome.toUpperCase(), 16, 18 + 13.5 + 3 + pxDiv * 0.82);
  ctx.restore();
  estreita(ctx, false);
  ctx.fillStyle = corDiv.cor;
  ctx.fillRect(16, 18 + 13.5 + 3 + 21 + 5, 26, 3);
  let y = 18 + 45.5 + 12;

  if (d.carta.paddock) {
    const lado = materialDeLider(m) ? 48 : 30;
    ctx.save();
    ctx.beginPath();
    ctx.roundRect(16, y, lado, lado, lado * 0.22);
    ctx.fillStyle = '#2C2017';
    ctx.fill();
    if (escudo) {
      ctx.save();
      ctx.clip();
      cobrir(ctx, escudo, 16, y, lado, lado, 0.5, 0.5);
      ctx.restore();
    } else {
      const sigla = d.carta.paddock.sigla || '?';
      ctx.fillStyle = LARANJA;
      ctx.textAlign = 'center';
      estreita(ctx, true);
      caberTexto(ctx, sigla, (px) => fonte(800, px, true), lado * (sigla.length > 2 ? 0.3 : 0.38), lado - 6, 5);
      ctx.fillText(sigla, 16 + lado / 2, y + lado / 2 + lado * 0.11);
      estreita(ctx, false);
      ctx.textAlign = 'left';
    }
    // borda do escudo + o anel do destaque
    ctx.lineWidth = 2;
    ctx.strokeStyle = c.destaque;
    ctx.beginPath();
    ctx.roundRect(15, y - 1, lado + 2, lado + 2, lado * 0.22 + 1);
    ctx.stroke();
    ctx.restore();
    y += lado + 12;
  }

  if (d.insignias.length > 0) {
    const { renderToStaticMarkup } = await import('react-dom/server');
    const tam = materialDeLider(m) ? 26 : 28;
    const imgs = await Promise.all(d.insignias.slice(0, 3).map((i) =>
      svgParaImagem(renderToStaticMarkup(<SeloRaposa simbolo={i.selo} nivel={i.nivel} tamanho={tam * resolucao} />))));
    imgs.forEach((img, n) => {
      const alt = (tam * 240) / 256;
      const x = materialDeLider(m) ? 16 + n * (tam + 3) : 16;
      const yy = materialDeLider(m) ? y : y + n * (alt + 4);
      ctx.save();
      ctx.shadowColor = 'rgba(0,0,0,.5)';
      ctx.shadowBlur = 2;
      ctx.shadowOffsetY = 1;
      ctx.drawImage(img, x, yy, tam, alt);
      ctx.restore();
    });
  }

  // Selo do material no canto (Plus, Elite, Líder, Líder Plus)
  const chip = ({ plus: 'PLUS', elite: 'ELITE', lider: 'LÍDER', lider_plus: 'LÍDER PLUS' } as Partial<Record<string, string>>)[m];
  if (chip && c.chip) {
    ctx.font = fonte(800, 9);
    espacamento(ctx, 9 * 0.16);
    const lw = ctx.measureText(chip).width + 16;
    const x = li - 12 - lw;
    ctx.beginPath();
    ctx.roundRect(x, 14, lw, 17.5, 9);
    ctx.fillStyle = pintura(ctx, c.chip, 90, x, 14, lw, 17.5);
    ctx.fill();
    ctx.fillStyle = BREU;
    ctx.fillText(chip, x + 8, 14 + 12.4);
    espacamento(ctx, 0);
  }

  // Faixa de conquista: dourada; prateada no Top 2 e bronze no Top 3
  if (d.carta.faixa) {
    const g = ctx.createLinearGradient(0, 0, li, 0);
    DEGRADE_FAIXA[metalDaFaixa(d.carta.faixa)].forEach(([p, cor]) => g.addColorStop(p, cor));
    ctx.fillStyle = g;
    ctx.fillRect(0, 208, li, 26);
    ctx.font = fonte(800, 11);
    espacamento(ctx, 1.1);
    const texto = cortar(ctx, textoFaixa(d.carta.faixa).toUpperCase(), li - 20 - 21);
    const lt = ctx.measureText(texto).width + 21;
    const x0 = (li - lt) / 2;
    ctx.fillStyle = BREU;
    ctx.save();
    ctx.translate(x0, 208 + 7);
    ctx.scale(15 / 84, 12 / 68);
    ctx.translate(-86, -26);
    ctx.fill(new Path2D('M98,90 L90,44 L112,64 L128,30 L144,64 L166,44 L158,90 Z'));
    ctx.restore();
    ctx.fillText(texto, x0 + 21, 208 + 17);
    espacamento(ctx, 0);
  }

  // Nome e o traço embaixo
  const nome = d.psnId.toUpperCase();
  ctx.textAlign = 'center';
  ctx.fillStyle = CREME;
  estreita(ctx, true);
  espacamento(ctx, 0.5);
  const pxNome = caberTexto(ctx, nome, (px) => fonte(800, px, true), d.psnId.length > 12 ? 19 : 25, li - 20, 12);
  ctx.fillText(nome, li / 2, 238 + pxNome * 0.92);
  espacamento(ctx, 0);
  estreita(ctx, false);
  ctx.fillStyle = c.destaque;
  ctx.fillRect(li / 2 - 75, 238 + 26.25 + 5, 150, 2);

  if (d.carta.ve_nota) {
    // Nota da carta (seção 51.2), nas medidas de .carta-nota: a nota grande à esquerda, traço, e os 4 pilares em 2 × 2.
    ctx.font = fonte(900, 44);
    ctx.fillStyle = c.valor;
    ctx.fillText(textoNota(d.carta.nota), 18 + 33, 284 + 38);
    ctx.font = fonte(800, 9);
    espacamento(ctx, 9 * 0.16);
    ctx.fillStyle = c.apagado;
    ctx.fillText('NOTA', 18 + 33, 284 + 44 + 3 + 9);
    espacamento(ctx, 0);
    ctx.fillStyle = c.destaque;
    ctx.fillRect(18 + 76 - 2, 284, 2, 58);
    const x0 = 18 + 76 + 10;
    const col = (li - 18 - x0 - 6) / 2;
    pilaresDaCarta(d.carta.nota).forEach((p, i) => {
      const cx = x0 + (i % 2) * (col + 6) + col / 2;
      const base = 286 + Math.floor(i / 2) * (23 + 8) + 18;
      ctx.font = fonte(800, 10);
      espacamento(ctx, 10 * 0.12);
      const ls = ctx.measureText(p.sigla).width;
      espacamento(ctx, 0);
      ctx.font = fonte(800, 21);
      const lv = Math.max(ctx.measureText(p.valor).width, ctx.measureText('00').width);
      const xi = cx - (ls + 6 + lv) / 2;
      ctx.textAlign = 'left';
      ctx.font = fonte(800, 10);
      espacamento(ctx, 10 * 0.12);
      ctx.fillStyle = c.apagado;
      ctx.fillText(p.sigla, xi, base);
      espacamento(ctx, 0);
      ctx.textAlign = 'right';
      ctx.font = fonte(800, 21);
      ctx.fillStyle = c.valor;
      ctx.fillText(p.valor, xi + ls + 6 + lv, base);
    });
    ctx.textAlign = 'center';
  } else {
    // Os seis números
    const largura = (li - 36 - 16) / 3;
    numerosDaCarta(d.carta.numeros).forEach((n, i) => {
      const x = 18 + (i % 3) * (largura + 8) + largura / 2;
      const yy = 286 + Math.floor(i / 3) * (34.4 + 8);
      ctx.font = fonte(800, 19);
      ctx.fillStyle = c.valor;
      ctx.fillText(n.valor, x, yy + 17);
      ctx.font = fonte(800, 9);
      espacamento(ctx, 9 * 0.14);
      ctx.fillStyle = c.apagado;
      ctx.fillText(n.rotulo.toUpperCase(), x, yy + 20.9 + 10);
      espacamento(ctx, 0);
    });
  }

  // Elite: o brilho que passa, parado no meio
  if (m === 'elite' && !d.carta.layout) {
    const g = ctx.createLinearGradient(...pontasDegrade(115, 0, 0, li, ai));
    g.addColorStop(0.36, 'rgba(255,255,255,0)');
    g.addColorStop(0.47, 'rgba(255,255,255,.2)');
    g.addColorStop(0.53, 'rgba(122,215,255,.18)');
    g.addColorStop(0.64, 'rgba(255,255,255,0)');
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, li, ai);
  }
  ctx.restore();
  ctx.textAlign = 'left';
}

/** Gera a imagem da carta no formato escolhido (PNG). */
export async function gerarImagemCarta(d: DadosImagemCarta, formato: FormatoCarta): Promise<ImagemCarta> {
  const avisos: string[] = [];
  const familia = getComputedStyle(document.body).fontFamily || 'sans-serif';
  const fonte = (peso: number, px: number, italico = false) => `${italico ? 'italic ' : ''}${peso} ${px}px ${familia}`;
  // As fontes precisam estar carregadas antes de desenhar (senão o canvas usa outra).
  await Promise.all([fonte(800, 25, true), fonte(800, 19), fonte(500, 28), fonte(800, 11)]
    .map((f) => document.fonts.load(f).catch(() => undefined)));

  const [foto, escudo] = await Promise.all([
    d.fotoUrl ? imagemExterna(d.fotoUrl).catch(() => { avisos.push('A foto não carregou: a imagem saiu com a raposa.'); return null; }) : null,
    d.escudoUrl ? imagemExterna(d.escudoUrl).catch(() => null) : null,
  ]);

  const lay = layoutImagemCarta(formato);
  const tela = document.createElement('canvas');
  tela.width = lay.largura;
  tela.height = lay.altura;
  const ctx = tela.getContext('2d') as Ctx | null;
  if (!ctx) throw new Error('Este navegador não consegue gerar a imagem.');
  ctx.imageSmoothingQuality = 'high';

  // Fundo escuro com o brilho laranja atrás da carta
  ctx.fillStyle = BREU;
  ctx.fillRect(0, 0, lay.largura, lay.altura);
  const cx = lay.carta.x + lay.carta.largura / 2;
  const cy = lay.carta.y + lay.carta.altura * 0.45;
  const brilho = ctx.createRadialGradient(cx, cy, 0, cx, cy, lay.carta.altura * 0.85);
  brilho.addColorStop(0, 'rgba(238,138,44,.42)');
  brilho.addColorStop(0.45, 'rgba(179,84,26,.16)');
  brilho.addColorStop(1, 'rgba(23,17,12,0)');
  ctx.fillStyle = brilho;
  ctx.fillRect(0, 0, lay.largura, lay.altura);

  // RACING IGNITION no topo
  ctx.textBaseline = 'middle';
  ctx.font = fonte(800, lay.marcaPx, true);
  espacamento(ctx, 2);
  const racing = 'RACING ';
  const lr = ctx.measureText(racing).width;
  const lt = lr + ctx.measureText('IGNITION').width;
  ctx.fillStyle = CREME;
  ctx.fillText(racing, (lay.largura - lt) / 2, lay.marcaY);
  ctx.fillStyle = LARANJA;
  ctx.fillText('IGNITION', (lay.largura - lt) / 2 + lr, lay.marcaY);
  espacamento(ctx, 0);

  // A carta, em escala
  ctx.save();
  ctx.translate(lay.carta.x, lay.carta.y);
  ctx.scale(lay.carta.escala, lay.carta.escala);
  await desenharCarta(ctx, foto ? d : { ...d, semFundo: false }, foto, escudo, fonte, lay.carta.escala);
  ctx.restore();

  // Endereço do site embaixo
  ctx.textBaseline = 'middle';
  ctx.textAlign = 'center';
  ctx.font = fonte(500, lay.sitePx);
  ctx.fillStyle = CREME_2;
  ctx.fillText('racingignition.com.br', lay.largura / 2, lay.siteY);

  const blob = await new Promise<Blob>((resolver, rejeitar) => {
    tela.toBlob((b) => (b ? resolver(b) : rejeitar(new Error('Não deu para gerar a imagem.'))), 'image/png');
  });
  return { blob, avisos };
}
