import { useEffect, useRef, useState, type PointerEvent } from 'react';
import { recortarFoto } from '../lib/avatar';
import { Erro } from './comuns';

/** Visor do recorte em px (cabe na tela do celular com as margens). */
export interface FormatoRecorte { largura: number; altura: number; zoomMax: number; redondo: boolean }

/** Foto de perfil e escudo: quadrado de 260 px, com máscara redonda. */
const FOTO: FormatoRecorte = { largura: 260, altura: 260, zoomMax: 4, redondo: true };

/** Foto da Carta do Piloto (seção 48.1): em pé, 3 × 4, como o arquivo gravado (600 × 800). */
export const FORMATO_CARTA: FormatoRecorte = { largura: 210, altura: 280, zoomMax: 4, redondo: false };

/** Banner (paddock e perfil): 10:3, como o arquivo gravado (1200 × 360), zoom de 1× a 3×. */
export const FORMATO_BANNER: FormatoRecorte = { largura: 320, altura: 96, zoomMax: 3, redondo: false };

/** Trecho escolhido, em pixels da imagem original. */
export interface AreaRecorte { x: number; y: number; largura: number; altura: number }

interface Posicao { zoom: number; x: number; y: number }
interface Ponto { x: number; y: number }

const recortarQuadrado = (img: HTMLImageElement, a: AreaRecorte) => recortarFoto(img, { x: a.x, y: a.y, lado: a.largura });

/**
 * Escolha do trecho da foto antes de enviar: o piloto arrasta a imagem dentro
 * do visor e aproxima (controle, dois dedos ou rodinha do mouse). A imagem
 * sempre cobre o visor, então o recorte nunca tem borda vazia.
 * `formato` e `gerar` trocam o visor e o arquivo gerado (ex.: banner 10:3).
 */
export function RecorteFoto({
  arquivo, onConfirmar, onCancelar, formato = FOTO, gerar = recortarQuadrado, larguraMinima,
  rotulo = 'Ajuste a foto', textoConfirmar = 'Usar este recorte',
}: {
  arquivo: File;
  onConfirmar: (foto: Blob) => void;
  onCancelar: () => void;
  formato?: FormatoRecorte;
  gerar?: (imagem: HTMLImageElement, area: AreaRecorte) => Promise<Blob>;
  /** Abaixo desta largura (px da imagem), avisa que pode ficar borrada. */
  larguraMinima?: number;
  rotulo?: string;
  textoConfirmar?: string;
}) {
  const { largura: L, altura: A, zoomMax } = formato;
  const [url] = useState(() => URL.createObjectURL(arquivo));
  const [imagem, setImagem] = useState<HTMLImageElement | null>(null);
  const [erro, setErro] = useState<string | null>(null);
  const [preparando, setPreparando] = useState(false);
  const [pos, setPos] = useState<Posicao>({ zoom: 1, x: 0, y: 0 });
  const visor = useRef<HTMLDivElement>(null);
  const tela = useRef<HTMLCanvasElement>(null);
  const ponteiros = useRef(new Map<number, Ponto>());
  const pinca = useRef<{ distancia: number; zoom: number } | null>(null);

  useEffect(() => () => URL.revokeObjectURL(url), [url]);

  useEffect(() => {
    const img = new Image();
    img.onload = () => {
      setImagem(img);
      const base = Math.max(L / img.naturalWidth, A / img.naturalHeight);
      setPos({ zoom: 1, x: (L - img.naturalWidth * base) / 2, y: (A - img.naturalHeight * base) / 2 });
    };
    img.onerror = () => setErro('Não foi possível ler essa imagem. Tente uma foto em JPG ou PNG.');
    img.src = url;
  }, [url, L, A]);

  // Escala em que a imagem cobre o visor com zoom 1.
  const base = imagem ? Math.max(L / imagem.naturalWidth, A / imagem.naturalHeight) : 1;

  /** Mantém a imagem cobrindo o visor inteiro. */
  const limitar = (p: Posicao): Posicao => {
    if (!imagem) return p;
    const escala = base * p.zoom;
    const minX = L - imagem.naturalWidth * escala;
    const minY = A - imagem.naturalHeight * escala;
    return { zoom: p.zoom, x: Math.min(0, Math.max(minX, p.x)), y: Math.min(0, Math.max(minY, p.y)) };
  };

  /** Muda o zoom mantendo parado o ponto sob `centro` (meio do visor, dedos ou mouse). */
  const aplicarZoom = (p: Posicao, zoom: number, centro: Ponto = { x: L / 2, y: A / 2 }): Posicao => {
    const novo = Math.min(zoomMax, Math.max(1, zoom));
    const fator = novo / p.zoom;
    return limitar({ zoom: novo, x: centro.x - (centro.x - p.x) * fator, y: centro.y - (centro.y - p.y) * fator });
  };

  const noVisor = (e: { clientX: number; clientY: number }): Ponto => {
    const r = visor.current!.getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  };

  // Rodinha do mouse: precisa de listener não passivo para não rolar a página.
  useEffect(() => {
    const el = visor.current;
    if (!el) return;
    const rodinha = (e: WheelEvent) => {
      e.preventDefault();
      const centro = noVisor(e);
      setPos((p) => aplicarZoom(p, p.zoom * (e.deltaY < 0 ? 1.1 : 1 / 1.1), centro));
    };
    el.addEventListener('wheel', rodinha, { passive: false });
    return () => el.removeEventListener('wheel', rodinha);
  });

  const distancia = () => {
    const [a, b] = [...ponteiros.current.values()];
    return Math.hypot(a.x - b.x, a.y - b.y);
  };

  const apertar = (e: PointerEvent<HTMLDivElement>) => {
    e.currentTarget.setPointerCapture(e.pointerId);
    ponteiros.current.set(e.pointerId, noVisor(e));
    if (ponteiros.current.size === 2) pinca.current = { distancia: distancia(), zoom: pos.zoom };
  };

  const mover = (e: PointerEvent<HTMLDivElement>) => {
    const antes = ponteiros.current.get(e.pointerId);
    if (!antes) return;
    const agora = noVisor(e);
    ponteiros.current.set(e.pointerId, agora);
    if (ponteiros.current.size === 1) {
      setPos((p) => limitar({ ...p, x: p.x + agora.x - antes.x, y: p.y + agora.y - antes.y }));
    } else if (ponteiros.current.size === 2 && pinca.current) {
      const [a, b] = [...ponteiros.current.values()];
      const inicial = pinca.current;
      setPos((p) => aplicarZoom(p, inicial.zoom * (distancia() / inicial.distancia), { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }));
    }
  };

  const soltar = (e: PointerEvent<HTMLDivElement>) => {
    ponteiros.current.delete(e.pointerId);
    if (ponteiros.current.size < 2) pinca.current = null;
  };

  const confirmar = async () => {
    if (!imagem) return;
    const escala = base * pos.zoom;
    setPreparando(true);
    try {
      onConfirmar(await gerar(imagem, { x: -pos.x / escala, y: -pos.y / escala, largura: L / escala, altura: A / escala }));
    } catch (e) {
      setErro(e instanceof Error ? e.message : 'Não foi possível preparar a foto.');
      setPreparando(false);
    }
  };

  const escala = base * pos.zoom;

  // Desenha só o trecho visível, do tamanho do visor. Antes a foto inteira era aumentada na tela e,
  // no iPhone, uma foto grande com zoom alto passava do tamanho que o Safari desenha e sumia.
  useEffect(() => {
    const c = tela.current;
    if (!c || !imagem) return;
    const dpr = Math.min(window.devicePixelRatio || 1, 3);
    const w = Math.round(L * dpr);
    const h = Math.round(A * dpr);
    if (c.width !== w) c.width = w;
    if (c.height !== h) c.height = h;
    const ctx = c.getContext('2d');
    if (!ctx) return;
    ctx.imageSmoothingQuality = 'high';
    ctx.clearRect(0, 0, w, h);
    ctx.drawImage(imagem, -pos.x / escala, -pos.y / escala, L / escala, A / escala, 0, 0, w, h);
  }, [imagem, pos, escala, L, A]);

  return (
    <div className="recorte pilha">
      <span className="rotulo-campo">{rotulo}</span>
      {erro ? <Erro>{erro}</Erro> : (
        <>
          <div ref={visor} className="recorte-visor" style={{ width: L, height: A }}
            onPointerDown={apertar} onPointerMove={mover} onPointerUp={soltar} onPointerCancel={soltar}
            role="img" aria-label="Arraste para escolher o trecho da foto">
            {imagem && <canvas ref={tela} style={{ width: L, height: A }} />}
            <div className={formato.redondo ? 'recorte-mascara' : 'recorte-mascara retangulo'} aria-hidden />
          </div>
          <label className="campo recorte-zoom" style={{ maxWidth: L }}>
            <span>Zoom</span>
            <input type="range" min={1} max={zoomMax} step={0.01} value={pos.zoom} disabled={!imagem}
              onChange={(e) => setPos((p) => aplicarZoom(p, Number(e.target.value)))} />
          </label>
          {imagem && larguraMinima && imagem.naturalWidth < larguraMinima && (
            <p className="aviso atencao pequeno">
              A imagem tem {imagem.naturalWidth} px de largura: pode ficar borrada. Se tiver uma maior, prefira.
            </p>
          )}
          <small className="muito-fraco">Arraste a foto para posicionar. Aproxime com o controle, com dois dedos ou com a rodinha do mouse.</small>
        </>
      )}
      <div className="linha-acoes">
        <button type="button" className="botao pequeno" disabled={!imagem || !!erro || preparando} onClick={confirmar}>
          {preparando ? 'Preparando…' : textoConfirmar}
        </button>
        <button type="button" className="botao secundario pequeno" disabled={preparando} onClick={onCancelar}>Cancelar</button>
      </div>
    </div>
  );
}
