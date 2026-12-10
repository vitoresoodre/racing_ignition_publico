import { NOME_DIVISAO } from './lideres';
import { pilaresDaCarta, textoNota, type CartaDoPiloto } from './carta';

/**
 * Carta em escudo (Loja da carta, seção 73.8): o formato próprio da Racing Ignition (topo com as
 * orelhas da raposa no meio, laterais retas e a base em ponta) e o desenho da frente e do verso
 * num canvas. O canvas vira a textura da carta 3D (`src/lib/carta3d.ts`) e, sem 3D, a imagem
 * parada. Os fundos de ouro e lava são desenhados por código; o Gojira (seção 73.10) usa duas
 * imagens do site (`public/loja/gojira/`): o fundo e o carro, que fica na frente da foto. O Vice City
 * (seção 73.11) usa a arte em duas camadas (`public/loja/vice_city/`): a moldura com a janela vazada e o
 * céu com as palmeiras, que desliza por trás no 3D (lenticular de tazo antigo), mais o brilho holográfico.
 */

export const LAYOUTS_ESCUDO = ['escudo_ouro', 'escudo_lava', 'escudo_gojira', 'escudo_vice_city'] as const;
export type LayoutEscudo = (typeof LAYOUTS_ESCUDO)[number];
export const ehEscudo = (id: string | null | undefined): id is LayoutEscudo =>
  !!id && (LAYOUTS_ESCUDO as readonly string[]).includes(id);

/** Tamanho do desenho (proporção da carta: 0,72). */
export const ESCUDO_L = 720;
export const ESCUDO_A = 1000;

/** Destino de um traçado: o canvas 2D e o THREE.Shape têm os mesmos métodos. */
export interface Tracado {
  moveTo(x: number, y: number): unknown;
  lineTo(x: number, y: number): unknown;
  quadraticCurveTo(cx: number, cy: number, x: number, y: number): unknown;
}

type Ponto = [number, number];
type Passo = ['M' | 'L', Ponto] | ['Q', Ponto, Ponto];

/** O contorno do escudo, de 0 a 1 (x para a direita, y para baixo). */
export const CONTORNO: Passo[] = [
  ['M', [0.03, 0.12]],
  ['Q', [0.03, 0.07], [0.09, 0.065]],
  ['Q', [0.2, 0.06], [0.26, 0.032]],
  ['Q', [0.31, 0.008], [0.36, 0.026]],
  ['L', [0.42, 0.0]],
  ['L', [0.5, 0.05]],
  ['L', [0.58, 0.0]],
  ['L', [0.64, 0.026]],
  ['Q', [0.69, 0.008], [0.74, 0.032]],
  ['Q', [0.8, 0.06], [0.91, 0.065]],
  ['Q', [0.97, 0.07], [0.97, 0.12]],
  ['L', [0.97, 0.86]],
  ['Q', [0.97, 0.9], [0.9, 0.918]],
  ['Q', [0.7, 0.948], [0.56, 0.975]],
  ['L', [0.5, 1.0]],
  ['L', [0.44, 0.975]],
  ['Q', [0.3, 0.948], [0.1, 0.918]],
  ['Q', [0.03, 0.9], [0.03, 0.86]],
];

/** Traça o contorno em `alvo`, convertendo cada ponto por `mapa`. */
export function tracarEscudo(alvo: Tracado, mapa: (x: number, y: number) => Ponto): void {
  for (const p of CONTORNO) {
    if (p[0] === 'Q') {
      const [cx, cy] = mapa(...p[1]);
      const [x, y] = mapa(...p[2]);
      alvo.quadraticCurveTo(cx, cy, x, y);
    } else {
      const [x, y] = mapa(...p[1]);
      if (p[0] === 'M') alvo.moveTo(x, y); else alvo.lineTo(x, y);
    }
  }
}

/** Cores de cada fundo: metal da borda, texto, destaque e a cor da raposa do verso. */
export const TEMA_ESCUDO: Record<LayoutEscudo, { metal: string; texto: string; destaque: string; apagado: string; marca: string }> = {
  escudo_ouro: { metal: '#E2B84A', texto: '#3A2508', destaque: '#7A4E0C', apagado: '#6B4A16', marca: '#E2B84A' },
  escudo_lava: { metal: '#D9731A', texto: '#FFE7C2', destaque: '#FF8A1E', apagado: '#E0A478', marca: '#D9731A' },
  escudo_gojira: { metal: '#8A9096', texto: '#F6EEE3', destaque: '#39FF6A', apagado: '#9AA3A0', marca: '#39FF6A' },
  escudo_vice_city: { metal: '#D69A8C', texto: '#2B1C3F', destaque: '#C2367A', apagado: '#6A5585', marca: '#F08AB8' },
};

/** Layouts que usam imagens (fundo e carro) em vez do fundo por código. */
export const ARTE_ESCUDO: Partial<Record<LayoutEscudo, { fundo: string; carro?: string; ceu?: string }>> = {
  escudo_gojira: { fundo: '/loja/gojira/fundo.webp', carro: '/loja/gojira/carro.webp' },
  escudo_vice_city: { fundo: '/loja/vice_city/moldura.webp', ceu: '/loja/vice_city/ceu.webp' },
};

/** Layouts com o brilho holográfico de tazo antigo no 3D (arco-íris que corre conforme o giro). */
export const ESCUDO_HOLOGRAFICO: readonly LayoutEscudo[] = ['escudo_vice_city'];

interface ArteEscudo { fundo: HTMLImageElement; carro: HTMLImageElement | null; ceu: HTMLImageElement | null }

/** Layouts que sempre recortam a foto (a pessoa fica atrás do carro; com fundo, não funciona). */
export const ESCUDO_RECORTA_FOTO: readonly LayoutEscudo[] = ['escudo_gojira'];

/** Números sorteados sempre iguais (o mesmo fundo em toda carta). */
function sorteio(semente: number) {
  let s = semente >>> 0;
  return () => { s = (s * 1664525 + 1013904223) >>> 0; return s / 4294967296; };
}

function fundoOuro(ctx: CanvasRenderingContext2D, L: number, A: number) {
  const g = ctx.createLinearGradient(0, 0, L, A);
  g.addColorStop(0, '#8A6118'); g.addColorStop(0.35, '#E9BE52'); g.addColorStop(0.55, '#FFE7A0');
  g.addColorStop(0.75, '#D9A63A'); g.addColorStop(1, '#7A5212');
  ctx.fillStyle = g; ctx.fillRect(0, 0, L, A);
  // Leque de linhas finas saindo do canto de baixo, como metal escovado em espiral.
  ctx.save();
  ctx.translate(-L * 0.15, A * 1.02);
  for (let i = 0; i < 140; i++) {
    const ang = -Math.PI / 2 + (i / 140) * (Math.PI / 2.1);
    ctx.beginPath();
    ctx.moveTo(0, 0);
    const r = A * 1.5;
    ctx.quadraticCurveTo(Math.cos(ang - 0.35) * r * 0.5, Math.sin(ang - 0.35) * r * 0.5, Math.cos(ang) * r, Math.sin(ang) * r);
    ctx.strokeStyle = i % 2 ? 'rgba(255,245,210,.16)' : 'rgba(110,70,10,.14)';
    ctx.lineWidth = i % 5 === 0 ? 3 : 1.2;
    ctx.stroke();
  }
  ctx.restore();
  // Duas faixas de luz em diagonal.
  for (const [y0, l] of [[0.32, 70], [0.5, 34]] as const) {
    const f = ctx.createLinearGradient(0, A * y0 - l, 0, A * y0 + l);
    f.addColorStop(0, 'rgba(255,250,225,0)'); f.addColorStop(0.5, 'rgba(255,250,225,.55)'); f.addColorStop(1, 'rgba(255,250,225,0)');
    ctx.save(); ctx.translate(L / 2, A * y0); ctx.rotate(-0.42); ctx.translate(-L / 2, -A * y0);
    ctx.fillStyle = f; ctx.fillRect(-L, A * y0 - l, L * 3, l * 2);
    ctx.restore();
  }
}

function fundoLava(ctx: CanvasRenderingContext2D, L: number, A: number) {
  const r = sorteio(7);
  const g = ctx.createRadialGradient(L * 0.55, A * 0.38, 20, L * 0.55, A * 0.4, A * 0.75);
  g.addColorStop(0, '#5A1E08'); g.addColorStop(0.45, '#2A0F06'); g.addColorStop(1, '#0E0503');
  ctx.fillStyle = g; ctx.fillRect(0, 0, L, A);
  // A rocha: um bloco facetado no meio, mais claro em cima.
  const cx = L * 0.56, cy = A * 0.4;
  const pontas: Ponto[] = Array.from({ length: 14 }, (_, i) => {
    const a = (i / 14) * Math.PI * 2;
    const raio = (0.75 + r() * 0.35) * L * 0.36;
    return [cx + Math.cos(a) * raio, cy + Math.sin(a) * raio * 0.82];
  });
  ctx.beginPath(); pontas.forEach(([x, y], i) => (i ? ctx.lineTo(x, y) : ctx.moveTo(x, y))); ctx.closePath();
  const rg = ctx.createLinearGradient(0, cy - L * 0.4, 0, cy + L * 0.35);
  rg.addColorStop(0, '#5B4A42'); rg.addColorStop(0.5, '#2E2420'); rg.addColorStop(1, '#140D0A');
  ctx.fillStyle = rg; ctx.fill();
  ctx.save(); ctx.clip();
  // Facetas
  for (let i = 0; i < 26; i++) {
    const [x, y] = [cx + (r() - 0.5) * L * 0.7, cy + (r() - 0.5) * L * 0.6];
    ctx.beginPath(); ctx.moveTo(x, y); ctx.lineTo(x + (r() - 0.5) * 120, y + (r() - 0.5) * 120); ctx.lineTo(x + (r() - 0.5) * 120, y + (r() - 0.5) * 120); ctx.closePath();
    ctx.fillStyle = `rgba(${r() > 0.5 ? '255,220,190' : '0,0,0'},${0.05 + r() * 0.08})`; ctx.fill();
  }
  // Rachaduras com lava, com brilho.
  ctx.shadowColor = '#FF7A12'; ctx.shadowBlur = 18; ctx.lineCap = 'round'; ctx.lineJoin = 'round';
  for (let i = 0; i < 9; i++) {
    let [x, y] = [cx + (r() - 0.5) * L * 0.5, cy + (r() - 0.5) * L * 0.45];
    ctx.beginPath(); ctx.moveTo(x, y);
    for (let k = 0; k < 6; k++) { x += (r() - 0.5) * 90; y += (r() - 0.3) * 60; ctx.lineTo(x, y); }
    ctx.strokeStyle = r() > 0.4 ? '#FF9A2E' : '#FFD27A'; ctx.lineWidth = 2 + r() * 4; ctx.stroke();
  }
  ctx.restore();
  // Brilho por baixo da rocha e brasas subindo.
  const brilho = ctx.createRadialGradient(cx, cy + L * 0.32, 10, cx, cy + L * 0.32, L * 0.55);
  brilho.addColorStop(0, 'rgba(255,140,30,.55)'); brilho.addColorStop(1, 'rgba(255,140,30,0)');
  ctx.fillStyle = brilho; ctx.fillRect(0, 0, L, A);
  ctx.shadowColor = '#FF8A1E'; ctx.shadowBlur = 10;
  for (let i = 0; i < 40; i++) {
    ctx.beginPath(); ctx.arc(r() * L, r() * A * 0.7, 1 + r() * 2.5, 0, Math.PI * 2);
    ctx.fillStyle = r() > 0.5 ? '#FFB347' : '#FF6A00'; ctx.fill();
  }
  ctx.shadowBlur = 0;
}

/** Raposa do logo (os polígonos de `CartaPiloto.tsx`) na caixa dada. */
function desenharRaposa(ctx: CanvasRenderingContext2D, x: number, y: number, l: number, cor: string, cor2: string, fundo: string) {
  const e = l / 184;
  const pol = (pts: number[], c: string) => {
    ctx.beginPath();
    for (let i = 0; i < pts.length; i += 2) {
      const px = x + (pts[i] - 36) * e, py = y + (pts[i + 1] - 34) * e;
      if (i) ctx.lineTo(px, py); else ctx.moveTo(px, py);
    }
    ctx.closePath(); ctx.fillStyle = c; ctx.fill();
  };
  pol([60, 40, 100, 92, 156, 92, 196, 40, 214, 130, 170, 168, 128, 220, 86, 168, 42, 130], cor);
  pol([42, 130, 100, 138, 128, 178, 156, 138, 214, 130, 170, 168, 128, 220, 86, 168], cor2);
  pol([66, 60, 94, 92, 56, 112], fundo); pol([190, 60, 162, 92, 200, 112], fundo);
  pol([80, 118, 110, 126, 92, 132], fundo); pol([176, 118, 146, 126, 164, 132], fundo);
  pol([114, 202, 142, 202, 128, 220], fundo);
}

export interface DadosEscudo {
  layout: LayoutEscudo;
  psnId: string;
  carta: CartaDoPiloto;
  /** A foto já carregada (sem CORS sujo), ou null para a raposa. */
  foto: HTMLImageElement | null;
  /** A foto não tem fundo (seção 48.1a): fica inteira, sem esfumar. */
  semFundo: boolean;
  emAvaliacao: boolean;
  /** As imagens do layout, já carregadas (só os de `ARTE_ESCUDO`). */
  arte?: ArteEscudo | null;
}

const FONTE = (peso: number, px: number) => `${peso} ${px}px Saira, system-ui, sans-serif`;

function caber(ctx: CanvasRenderingContext2D, texto: string, peso: number, px: number, largura: number, minimo: number): void {
  ctx.font = FONTE(peso, px);
  while (px > minimo && ctx.measureText(texto).width > largura) { px -= 1; ctx.font = FONTE(peso, px); }
}

/** Caixa da pessoa numa foto recortada (onde o alfa passa de metade), para ela preencher o espaço. */
function caixaDaPessoa(foto: HTMLImageElement): [number, number, number, number] {
  const k = Math.min(1, 200 / Math.max(foto.naturalWidth, foto.naturalHeight));
  const w = Math.max(1, Math.round(foto.naturalWidth * k)), h = Math.max(1, Math.round(foto.naturalHeight * k));
  const c = document.createElement('canvas'); c.width = w; c.height = h;
  const cc = c.getContext('2d')!; cc.drawImage(foto, 0, 0, w, h);
  const a = cc.getImageData(0, 0, w, h).data;
  let x0 = w, y0 = h, x1 = -1, y1 = -1;
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    if (a[(y * w + x) * 4 + 3] > 128) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
  }
  if (x1 < 0) return [0, 0, foto.naturalWidth, foto.naturalHeight];
  return [x0 / k, y0 / k, (x1 - x0 + 1) / k, (y1 - y0 + 1) / k];
}

/**
 * Frente do Gojira (seção 73.10): o fundo da imagem, o carro apoiado no painel, a foto recortada
 * na frente do carro (pedido do Vitor em 09/11) e o texto. A foto com fundo (o recorte falhou)
 * esfuma nos lados e no alto; sem foto, a raposa fica atrás do carro.
 */
function frenteGojira(ctx: CanvasRenderingContext2D, d: DadosEscudo, arte: { fundo: HTMLImageElement; carro: HTMLImageElement }): void {
  const L = ESCUDO_L, A = ESCUDO_A;
  const tema = TEMA_ESCUDO.escudo_gojira;
  const PAINEL = 0.578;
  ctx.drawImage(arte.fundo, 0, 0, L, arte.fundo.naturalHeight * L / arte.fundo.naturalWidth);
  if (!d.foto) desenharRaposa(ctx, L * 0.4, A * 0.07, L * 0.42, tema.destaque, tema.texto, '#0E0F11');

  // Brilho verde atrás do carro e o carro apoiado no painel.
  const g = ctx.createRadialGradient(L / 2, A * 0.52, 20, L / 2, A * 0.52, L * 0.5);
  g.addColorStop(0, 'rgba(57,255,106,.3)'); g.addColorStop(1, 'rgba(57,255,106,0)');
  ctx.fillStyle = g; ctx.fillRect(0, A * 0.28, L, A * (PAINEL - 0.28));
  const cl = L * 0.92, ca = arte.carro.naturalHeight * cl / arte.carro.naturalWidth;
  ctx.drawImage(arte.carro, (L - cl) / 2, A * PAINEL - ca, cl, ca);

  // A foto na frente do carro, descendo até o painel.
  const fx = L * 0.24, fy = A * 0.04, fl = L * 0.7, fa = A * (PAINEL - 0.04);
  if (d.foto) {
    const c = document.createElement('canvas'); c.width = L; c.height = A;
    const cc = c.getContext('2d')!;
    const [bx, by, bw, bh] = d.semFundo ? caixaDaPessoa(d.foto) : [0, 0, d.foto.naturalWidth, d.foto.naturalHeight];
    const e = Math.max(fl / bw, fa / bh);
    const lw = bw * e, ah = bh * e;
    cc.drawImage(d.foto, bx, by, bw, bh, fx + (fl - lw) / 2, fy + (fa - ah) * 0.25, lw, ah);
    // Tom da cena: um pouco mais escura e puxada para o verde.
    cc.globalCompositeOperation = 'source-atop';
    cc.fillStyle = d.semFundo ? 'rgba(10,30,15,.15)' : 'rgba(10,30,15,.35)'; cc.fillRect(0, 0, L, A);
    cc.globalCompositeOperation = 'destination-in';
    const v = cc.createLinearGradient(0, fy, 0, fy + fa);
    v.addColorStop(0, d.semFundo ? '#000' : 'rgba(0,0,0,0)'); v.addColorStop(d.semFundo ? 0 : 0.12, '#000');
    v.addColorStop(d.semFundo ? 0.9 : 0.6, '#000'); v.addColorStop(d.semFundo ? 1 : 0.85, 'rgba(0,0,0,0)');
    cc.fillStyle = v; cc.fillRect(0, 0, L, A);
    if (!d.semFundo) {
      const h = cc.createLinearGradient(fx, 0, fx + fl, 0);
      h.addColorStop(0, 'rgba(0,0,0,0)'); h.addColorStop(0.28, '#000'); h.addColorStop(0.72, '#000'); h.addColorStop(1, 'rgba(0,0,0,0)');
      cc.fillStyle = h; cc.fillRect(0, 0, L, A);
    }
    // Sombra por trás da pessoa, para ela descolar do carro.
    ctx.save();
    if (d.semFundo) { ctx.shadowColor = 'rgba(0,0,0,.65)'; ctx.shadowBlur = 22; }
    ctx.drawImage(c, 0, 0);
    ctx.restore();
  }
  ctx.fillStyle = 'rgba(57,255,106,.8)'; ctx.fillRect(L * 0.04, A * PAINEL - 1, L * 0.92, 2);

  // Nota e divisão na faixa de metal da esquerda.
  ctx.textAlign = 'center'; ctx.textBaseline = 'alphabetic'; ctx.fillStyle = tema.texto;
  ctx.shadowColor = 'rgba(0,0,0,.6)'; ctx.shadowBlur = 10;
  const nota = d.carta.ve_nota ? textoNota(d.carta.nota) : String(d.carta.numeros.corridas);
  ctx.font = FONTE(900, 112); ctx.fillText(nota, L * 0.15, A * 0.2);
  const divisao = d.emAvaliacao ? 'AVALIAÇÃO' : d.carta.divisao ? NOME_DIVISAO[d.carta.divisao].toUpperCase() : 'SEM DIV.';
  ctx.fillStyle = tema.destaque; caber(ctx, divisao, 800, 30, L * 0.24, 18); ctx.fillText(divisao, L * 0.15, A * 0.243);
  ctx.font = FONTE(700, 20); ctx.fillStyle = tema.apagado;
  ctx.fillText(d.carta.ve_nota ? 'NOTA' : 'CORRIDAS', L * 0.15, A * 0.273);
  ctx.shadowBlur = 0;

  // Nome, linha e pilares (ou os seis números).
  ctx.fillStyle = tema.texto;
  caber(ctx, d.psnId, 800, 60, L * 0.8, 30); ctx.fillText(d.psnId, L / 2, A * 0.67);
  ctx.fillStyle = 'rgba(57,255,106,.5)'; ctx.fillRect(L * 0.22, A * 0.695, L * 0.56, 2);
  colunasDaCarta(ctx, d, tema, A * 0.76, A * 0.825);
  ctx.fillStyle = tema.apagado; ctx.font = FONTE(800, 18);
  ctx.fillText('RACING IGNITION', L / 2, A * 0.9);
}

/**
 * Frente do Vice City (seção 73.11): a moldura da arte (a placa prateada no canto e o painel
 * prateado embaixo) com a janela vazada, a foto na janela e o texto escuro sobre o prateado. O céu
 * com as palmeiras é outra camada (`camadaViceCity`), atrás. A foto com fundo esfuma nos lados e
 * embaixo; sem foto, a raposa.
 */
function frenteViceCity(ctx: CanvasRenderingContext2D, d: DadosEscudo, fundo: HTMLImageElement): void {
  const L = ESCUDO_L, A = ESCUDO_A;
  const tema = TEMA_ESCUDO.escudo_vice_city;
  const PAINEL = 0.68;
  ctx.drawImage(fundo, 0, 0, L, A);

  const fx = L * 0.27, fy = A * 0.05, fl = L * 0.68, fa = A * (PAINEL - 0.05);
  if (d.foto) {
    const c = document.createElement('canvas'); c.width = L; c.height = A;
    const cc = c.getContext('2d')!;
    const [bx, by, bw, bh] = d.semFundo ? caixaDaPessoa(d.foto) : [0, 0, d.foto.naturalWidth, d.foto.naturalHeight];
    const e = Math.max(fl / bw, fa / bh);
    const lw = bw * e, ah = bh * e;
    cc.drawImage(d.foto, bx, by, bw, bh, fx + (fl - lw) / 2, fy + (fa - ah) * 0.25, lw, ah);
    // Tom do pôr do sol: roxo em cima, laranja embaixo, bem de leve.
    cc.globalCompositeOperation = 'source-atop';
    const tom = cc.createLinearGradient(fx, fy, fx + fl, fy + fa);
    tom.addColorStop(0, 'rgba(120,70,170,.22)'); tom.addColorStop(1, 'rgba(240,130,90,.18)');
    cc.fillStyle = tom; cc.fillRect(0, 0, L, A);
    cc.globalCompositeOperation = 'destination-in';
    const v = cc.createLinearGradient(0, fy, 0, fy + fa);
    v.addColorStop(0, d.semFundo ? '#000' : 'rgba(0,0,0,0)'); v.addColorStop(d.semFundo ? 0 : 0.12, '#000');
    v.addColorStop(d.semFundo ? 0.94 : 0.62, '#000'); v.addColorStop(1, 'rgba(0,0,0,0)');
    cc.fillStyle = v; cc.fillRect(0, 0, L, A);
    if (!d.semFundo) {
      const h = cc.createLinearGradient(fx, 0, fx + fl, 0);
      h.addColorStop(0, 'rgba(0,0,0,0)'); h.addColorStop(0.22, '#000'); h.addColorStop(0.85, '#000'); h.addColorStop(1, 'rgba(0,0,0,0)');
      cc.fillStyle = h; cc.fillRect(0, 0, L, A);
    }
    ctx.save();
    if (d.semFundo) { ctx.shadowColor = 'rgba(60,20,80,.55)'; ctx.shadowBlur = 24; }
    ctx.drawImage(c, 0, 0);
    ctx.restore();
  } else {
    desenharRaposa(ctx, L * 0.36, A * 0.14, L * 0.48, tema.marca, '#FFF4F8', '#4A2E6E');
  }
  // A linha de luz em cima do painel (a da arte fica por baixo da foto).
  const linha = ctx.createLinearGradient(L * 0.06, 0, L * 0.94, 0);
  linha.addColorStop(0, 'rgba(255,255,255,0)'); linha.addColorStop(0.5, 'rgba(255,255,255,.95)'); linha.addColorStop(1, 'rgba(255,255,255,0)');
  ctx.fillStyle = linha; ctx.fillRect(L * 0.06, A * PAINEL - 1.5, L * 0.88, 3);

  // Nota e divisão na placa prateada do canto.
  ctx.textAlign = 'center'; ctx.textBaseline = 'alphabetic'; ctx.fillStyle = tema.texto;
  const nota = d.carta.ve_nota ? textoNota(d.carta.nota) : String(d.carta.numeros.corridas);
  ctx.font = FONTE(900, 108); ctx.fillText(nota, L * 0.165, A * 0.19);
  const divisao = d.emAvaliacao ? 'AVALIAÇÃO' : d.carta.divisao ? NOME_DIVISAO[d.carta.divisao].toUpperCase() : 'SEM DIV.';
  ctx.fillStyle = tema.destaque; caber(ctx, divisao, 800, 30, L * 0.2, 16); ctx.fillText(divisao, L * 0.165, A * 0.232);
  ctx.font = FONTE(700, 19); ctx.fillStyle = tema.apagado;
  ctx.fillText(d.carta.ve_nota ? 'NOTA' : 'CORRIDAS', L * 0.165, A * 0.262);

  // Nome, linha e pilares no painel prateado.
  ctx.fillStyle = tema.texto;
  caber(ctx, d.psnId, 800, 60, L * 0.8, 30); ctx.fillText(d.psnId, L / 2, A * 0.755);
  const sub = ctx.createLinearGradient(L * 0.22, 0, L * 0.78, 0);
  sub.addColorStop(0, '#7A5CC8'); sub.addColorStop(0.5, '#E0457B'); sub.addColorStop(1, '#F29A5C');
  ctx.fillStyle = sub; ctx.fillRect(L * 0.22, A * 0.778, L * 0.56, 3);
  colunasDaCarta(ctx, d, tema, A * 0.83, A * 0.888);
  ctx.fillStyle = tema.apagado; ctx.font = FONTE(800, 16);
  ctx.fillText('VICE CITY · RACING IGNITION', L / 2, A * 0.928);
}

/** Camada de trás do Vice City: o céu com as palmeiras, no recorte do escudo. */
function camadaViceCity(ctx: CanvasRenderingContext2D, ceu: HTMLImageElement): void {
  const L = ESCUDO_L, A = ESCUDO_A;
  ctx.clearRect(0, 0, L, A);
  ctx.save();
  ctx.beginPath(); tracarEscudo(ctx, (x, y) => [x * L, y * A]); ctx.closePath(); ctx.clip();
  ctx.drawImage(ceu, 0, 0, L, A);
  ctx.restore();
}

/** Pilares da nota (ou os seis números) em colunas: rótulo em cima, valor embaixo. */
function colunasDaCarta(ctx: CanvasRenderingContext2D, d: DadosEscudo, tema: { texto: string; apagado: string }, yRotulo: number, yValor: number): void {
  const L = ESCUDO_L;
  const colunas = d.carta.ve_nota
    ? pilaresDaCarta(d.carta.nota).map((p) => ({ rotulo: p.sigla, valor: p.valor }))
    : [
      { rotulo: 'COR', valor: String(d.carta.numeros.corridas) }, { rotulo: 'VIT', valor: String(d.carta.numeros.vitorias) },
      { rotulo: 'PÓD', valor: String(d.carta.numeros.podios) }, { rotulo: 'POL', valor: String(d.carta.numeros.poles) },
    ];
  const larg = L * 0.76 / colunas.length;
  colunas.forEach((c, i) => {
    const x = L * 0.12 + larg * (i + 0.5);
    ctx.fillStyle = tema.apagado; ctx.font = FONTE(800, 26); ctx.fillText(c.rotulo, x, yRotulo);
    ctx.fillStyle = tema.texto; ctx.font = FONTE(900, 58); ctx.fillText(c.valor, x, yValor);
  });
}

/** Frente da carta: fundo, foto, nota, divisão, nome e os pilares (ou os seis números). */
export function desenharFrente(ctx: CanvasRenderingContext2D, d: DadosEscudo): void {
  const L = ESCUDO_L, A = ESCUDO_A;
  const tema = TEMA_ESCUDO[d.layout];
  const mapa = (x: number, y: number): Ponto => [x * L, y * A];
  ctx.clearRect(0, 0, L, A);
  ctx.save();
  ctx.beginPath(); tracarEscudo(ctx, mapa); ctx.closePath(); ctx.clip();

  if (d.layout === 'escudo_vice_city' && d.arte) {
    // A borda é a da própria arte (a sobra em volta já vem no metal rosé).
    frenteViceCity(ctx, d, d.arte.fundo);
    ctx.restore();
    return;
  }
  if (d.layout === 'escudo_gojira' && d.arte?.carro) {
    frenteGojira(ctx, d, { fundo: d.arte.fundo, carro: d.arte.carro });
    ctx.restore();
    bordaDaFrente(ctx, d.layout);
    return;
  }
  if (d.layout === 'escudo_ouro') fundoOuro(ctx, L, A); else fundoLava(ctx, L, A);

  // Foto no alto, à direita, esfumando para baixo.
  const fx = L * 0.28, fy = A * 0.06, fl = L * 0.66, fa = A * 0.58;
  if (d.foto) {
    const c = document.createElement('canvas');
    c.width = Math.round(fl); c.height = Math.round(fa);
    const cc = c.getContext('2d')!;
    const e = Math.max(fl / d.foto.naturalWidth, fa / d.foto.naturalHeight);
    const lw = d.foto.naturalWidth * e, ah = d.foto.naturalHeight * e;
    cc.drawImage(d.foto, (fl - lw) / 2, (fa - ah) * 0.3, lw, ah);
    cc.globalCompositeOperation = 'destination-in';
    const m = cc.createLinearGradient(0, 0, 0, fa);
    m.addColorStop(d.semFundo ? 0.85 : 0.7, '#000'); m.addColorStop(1, 'rgba(0,0,0,0)');
    cc.fillStyle = m; cc.fillRect(0, 0, fl, fa);
    if (!d.semFundo) {
      const lado = cc.createLinearGradient(0, 0, fl, 0);
      lado.addColorStop(0, 'rgba(0,0,0,0)'); lado.addColorStop(0.18, '#000'); lado.addColorStop(0.92, '#000'); lado.addColorStop(1, 'rgba(0,0,0,0)');
      cc.fillStyle = lado; cc.fillRect(0, 0, fl, fa);
    }
    ctx.drawImage(c, fx, fy);
  } else {
    desenharRaposa(ctx, L * 0.36, A * 0.1, L * 0.5, tema.destaque, tema.texto, d.layout === 'escudo_ouro' ? '#E9BE52' : '#2A0F06');
  }

  // Painel de baixo, mais claro (como vidro), onde ficam o nome e os números.
  const painel = ctx.createLinearGradient(0, A * 0.63, 0, A);
  const claro = d.layout === 'escudo_ouro' ? '255,240,200' : '255,150,60';
  painel.addColorStop(0, `rgba(${claro},0)`); painel.addColorStop(0.08, `rgba(${claro},.22)`); painel.addColorStop(1, `rgba(${claro},.1)`);
  ctx.fillStyle = painel; ctx.fillRect(0, A * 0.63, L, A * 0.37);
  ctx.fillStyle = `rgba(${claro},.5)`; ctx.fillRect(L * 0.06, A * 0.64, L * 0.88, 2);

  // Nota e divisão no canto.
  ctx.fillStyle = tema.texto; ctx.textAlign = 'center'; ctx.textBaseline = 'alphabetic';
  const nota = d.carta.ve_nota ? textoNota(d.carta.nota) : String(d.carta.numeros.corridas);
  ctx.font = FONTE(900, 132); ctx.fillText(nota, L * 0.18, A * 0.215);
  const divisao = d.emAvaliacao ? 'AVALIAÇÃO' : d.carta.divisao ? NOME_DIVISAO[d.carta.divisao].toUpperCase() : 'SEM DIV.';
  caber(ctx, divisao, 800, 34, L * 0.24, 20); ctx.fillText(divisao, L * 0.18, A * 0.262);
  ctx.font = FONTE(700, 22); ctx.fillStyle = tema.apagado;
  ctx.fillText(d.carta.ve_nota ? 'NOTA' : 'CORRIDAS', L * 0.18, A * 0.295);

  // Nome
  ctx.fillStyle = tema.texto;
  caber(ctx, d.psnId, 800, 64, L * 0.8, 30); ctx.fillText(d.psnId, L / 2, A * 0.72);

  // Pilares (ou os seis números)
  colunasDaCarta(ctx, d, tema, A * 0.785, A * 0.85);
  ctx.fillStyle = tema.apagado; ctx.font = FONTE(800, 18);
  ctx.fillText('RACING IGNITION', L / 2, A * 0.925);
  ctx.restore();
  bordaDaFrente(ctx, d.layout);
}

/** Borda de metal acompanhando o recorte, um pouco para dentro (no Gojira, com a linha verde por dentro). */
function bordaDaFrente(ctx: CanvasRenderingContext2D, layout: LayoutEscudo): void {
  const L = ESCUDO_L, A = ESCUDO_A;
  const tema = TEMA_ESCUDO[layout];
  const linha = (fx: number, fy: number, cor: string, largura: number) => {
    ctx.beginPath(); tracarEscudo(ctx, (x, y) => [(0.5 + (x - 0.5) * fx) * L, (0.5 + (y - 0.5) * fy) * A]); ctx.closePath();
    ctx.strokeStyle = cor; ctx.lineWidth = largura; ctx.stroke();
  };
  ctx.save();
  ctx.globalAlpha = 0.9;
  linha(0.955, 0.968, tema.metal, 5);
  if (layout === 'escudo_gojira') {
    ctx.globalAlpha = 1; ctx.shadowColor = '#39FF6A'; ctx.shadowBlur = 8;
    linha(0.935, 0.953, '#39FF6A', 2.5);
  }
  ctx.restore();
}

/** Verso: a raposa grande sobre o metal escuro, com o nome do site. */
export function desenharVerso(ctx: CanvasRenderingContext2D, layout: LayoutEscudo): void {
  const L = ESCUDO_L, A = ESCUDO_A;
  const tema = TEMA_ESCUDO[layout];
  ctx.clearRect(0, 0, L, A);
  ctx.save();
  ctx.beginPath(); tracarEscudo(ctx, (x, y) => [x * L, y * A]); ctx.closePath(); ctx.clip();
  const g = ctx.createLinearGradient(0, 0, L, A);
  g.addColorStop(0, '#221A14'); g.addColorStop(0.5, '#120D0A'); g.addColorStop(1, '#221A14');
  ctx.fillStyle = g; ctx.fillRect(0, 0, L, A);
  for (let i = -A; i < L + A; i += 26) {
    ctx.beginPath(); ctx.moveTo(i, 0); ctx.lineTo(i - A * 0.6, A);
    ctx.strokeStyle = 'rgba(255,255,255,.035)'; ctx.lineWidth = 10; ctx.stroke();
  }
  desenharRaposa(ctx, L * 0.2, A * 0.24, L * 0.6, tema.marca, '#F6EEE3', '#120D0A');
  ctx.fillStyle = tema.marca; ctx.textAlign = 'center'; ctx.font = FONTE(900, 44);
  ctx.fillText('RACING IGNITION', L / 2, A * 0.8);
  ctx.restore();
  ctx.save();
  ctx.beginPath(); tracarEscudo(ctx, (x, y) => [(0.5 + (x - 0.5) * 0.955) * L, (0.5 + (y - 0.5) * 0.968) * A]); ctx.closePath();
  ctx.strokeStyle = tema.metal; ctx.lineWidth = 5; ctx.stroke();
  ctx.restore();
}

/**
 * Endereço próprio para ler a foto no canvas: o service worker guarda a foto do <img> (resposta
 * opaca, sem CORS) com o endereço normal; com `cors=1`, ela vem da rede, legível.
 */
export function comCors(url: string): string {
  return url + (url.includes('?') ? '&' : '?') + 'cors=1';
}

/** Baixa a foto do Storage sem "sujar" o canvas (o mesmo cuidado da imagem de compartilhar). */
export async function carregarFotoEscudo(url: string | null): Promise<HTMLImageElement | null> {
  if (!url) return null;
  try {
    const resposta = await fetch(comCors(url), { mode: 'cors', cache: 'no-store' });
    if (!resposta.ok) return null;
    const local = URL.createObjectURL(await resposta.blob());
    const img = new Image();
    img.src = local;
    await img.decode();
    setTimeout(() => URL.revokeObjectURL(local), 1000);
    return img;
  } catch {
    return null;
  }
}

async function carregarArte(url: string): Promise<HTMLImageElement> {
  const img = new Image();
  img.src = url;
  await img.decode();
  return img;
}

/**
 * Nos layouts de `ESCUDO_RECORTA_FOTO`, tira o fundo da foto no aparelho (o mesmo recorte do
 * Editar perfil, `tirarFundo.ts`). Só quando a foto ainda tem fundo; se falhar, fica a original.
 */
async function recortarParaEscudo(foto: HTMLImageElement): Promise<HTMLImageElement | null> {
  try {
    const { tirarFundo } = await import('./tirarFundo');
    // A foto vai como arquivo: o endereço local dela é apagado logo depois de carregar.
    const c = document.createElement('canvas');
    c.width = foto.naturalWidth; c.height = foto.naturalHeight;
    c.getContext('2d')!.drawImage(foto, 0, 0);
    const original = await new Promise<Blob | null>((r) => c.toBlob(r, 'image/jpeg', 0.92));
    if (!original) return null;
    const blob = await tirarFundo(original);
    const local = URL.createObjectURL(blob);
    const img = new Image();
    img.src = local;
    await img.decode();
    setTimeout(() => URL.revokeObjectURL(local), 1000);
    return img;
  } catch {
    return null;
  }
}

/**
 * Frente e verso prontos (espera a fonte do site para o texto sair certo). Com `camada` (o céu do
 * Vice City), a frente tem a janela vazada: o 3D põe a camada atrás, e `plana` é as duas juntas,
 * para a carta parada.
 */
export async function desenharEscudo(d: Omit<DadosEscudo, 'foto' | 'arte'> & { fotoUrl: string | null }): Promise<{
  frente: HTMLCanvasElement; verso: HTMLCanvasElement; camada: HTMLCanvasElement | null; plana: HTMLCanvasElement;
}> {
  await Promise.all([document.fonts?.load(FONTE(900, 100)), document.fonts?.load(FONTE(800, 40))]).catch(() => undefined);
  const urls = ARTE_ESCUDO[d.layout];
  const [fotoOriginal, arte] = await Promise.all([
    carregarFotoEscudo(d.fotoUrl),
    urls ? Promise.all([carregarArte(urls.fundo), urls.carro ? carregarArte(urls.carro) : null, urls.ceu ? carregarArte(urls.ceu) : null])
      .then(([fundo, carro, ceu]) => ({ fundo, carro, ceu })).catch(() => null) : null,
  ]);
  let foto = fotoOriginal, semFundo = d.semFundo;
  if (foto && !semFundo && ESCUDO_RECORTA_FOTO.includes(d.layout)) {
    const recortada = await recortarParaEscudo(foto);
    if (recortada) { foto = recortada; semFundo = true; }
  }
  const novo = () => { const c = document.createElement('canvas'); c.width = ESCUDO_L; c.height = ESCUDO_A; return c; };
  const frente = novo(), verso = novo();
  desenharFrente(frente.getContext('2d')!, { ...d, foto, semFundo, arte });
  desenharVerso(verso.getContext('2d')!, d.layout);
  if (!arte?.ceu) return { frente, verso, camada: null, plana: frente };
  const camada = novo(), plana = novo();
  camadaViceCity(camada.getContext('2d')!, arte.ceu);
  const pc = plana.getContext('2d')!;
  pc.drawImage(camada, 0, 0); pc.drawImage(frente, 0, 0);
  return { frente, verso, camada, plana };
}
