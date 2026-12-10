/**
 * Revelação do Piloto do dia (seção 80.7): a energia gira, vira uma esfera, explode e revela a
 * Carta do Piloto de quem foi o Piloto do dia; depois a energia fica correndo pela borda da carta.
 * Por cima da tela toda; tocar pula direto para a carta; com "reduzir movimento", a carta parada.
 * Esboço aprovado pelo Vitor em 28/11 (artefato https://claude.ai/artifact/2aRLbiqaDYX9wrVcQTfa2i).
 */
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { createPortal } from 'react-dom';
import { supabase } from '../lib/supabase';
import type { CartaDoPiloto } from '../lib/carta';
import { useDados } from '../lib/usarDados';
import { CartaPiloto } from './CartaPiloto';

const CORES = ['#ee8a2c', '#d9731a', '#f2c230', '#fff4e4', '#e0452b'];
/** Segundos da carga até a explosão. */
const CARGA = 1.3;

/** Carta do Piloto do dia; null se não der para ler (a revelação mostra só o nome). */
function useCarta(pilotoId: string) {
  const { dados } = useDados(async () => {
    const [carta, pil] = await Promise.all([
      supabase.rpc('carta_piloto', { p_piloto: pilotoId }),
      supabase.from('piloto').select('psn_id, avatar_caminho, em_avaliacao').eq('id', pilotoId).maybeSingle(),
    ]);
    if (carta.error || !carta.data || !pil.data) return null;
    return { carta: carta.data as CartaDoPiloto, piloto: pil.data as { psn_id: string; avatar_caminho: string | null; em_avaliacao: boolean | null } };
  }, [pilotoId]);
  return dados;
}

const aleat = (a: number, b: number) => a + Math.random() * (b - a);
const cor = () => CORES[(Math.random() * CORES.length) | 0];

/** Ponto no contorno de um retângulo (s de 0 a 1), com uma folga para fora. */
function noContorno(s: number, r: DOMRect, folga: number): [number, number] {
  const x0 = r.left - folga, y0 = r.top - folga, w = r.width + folga * 2, h = r.height + folga * 2;
  let d = ((((s % 1) + 1) % 1) * 2 * (w + h));
  if (d < w) return [x0 + d, y0]; d -= w;
  if (d < h) return [x0 + w, y0 + d]; d -= h;
  if (d < w) return [x0 + w - d, y0 + h]; d -= w;
  return [x0, y0 + h - d];
}

/** Desenha a animação no canvas até `parar()`; chama `aoEstourar` na explosão. */
function animar(cv: HTMLCanvasElement, alvo: () => HTMLElement | null, aoEstourar: () => void) {
  const ctx = cv.getContext('2d');
  if (!ctx) { aoEstourar(); return { parar() {}, pular() {} }; }
  let W = 0, H = 0, raf = 0, t0 = performance.now(), estourou = false;
  const medir = () => {
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    W = window.innerWidth; H = window.innerHeight;
    cv.width = W * dpr; cv.height = H * dpr;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  };
  medir();
  window.addEventListener('resize', medir);
  const longe = Math.max(W, H) * 0.7;
  const faiscas = Array.from({ length: 200 }, () => ({ a: aleat(0, Math.PI * 2), r: aleat(120, longe), v: aleat(3, 7), atraso: aleat(0, 0.7), c: cor(), w: aleat(1, 2.4) }));
  let estilhacos: { x: number; y: number; vx: number; vy: number; vida: number; c: string; w: number }[] = [];
  let orbita: { s: number; v: number; c: string; w: number }[] = [];

  const estourar = () => {
    estourou = true;
    const cx = W / 2, cy = H / 2;
    estilhacos = Array.from({ length: 170 }, () => {
      const a = aleat(0, Math.PI * 2), v = aleat(4, 16);
      return { x: cx, y: cy, vx: Math.cos(a) * v, vy: Math.sin(a) * v, vida: 1, c: cor(), w: aleat(1, 3) };
    });
    orbita = Array.from({ length: 26 }, (_, i) => ({ s: i / 26, v: aleat(0.08, 0.16) * (i % 2 ? 1 : -1), c: cor(), w: aleat(1.2, 2.6) }));
    aoEstourar();
  };

  const quadro = (agora: number) => {
    const t = (agora - t0) / 1000;
    const cx = W / 2, cy = H / 2;
    ctx.clearRect(0, 0, W, H);
    ctx.globalCompositeOperation = 'lighter';
    if (t < CARGA) {
      const k = t / CARGA;
      const raio = 8 + 44 * k * k;
      for (const f of faiscas) {
        if (t < f.atraso * CARGA) continue;
        const ax = f.a, rx = f.r;
        f.a += f.v * 0.016 * (1 + 3 * k);
        f.r = Math.max(raio * 0.8, f.r * (0.955 - 0.02 * k));
        ctx.strokeStyle = f.c; ctx.lineWidth = f.w; ctx.globalAlpha = 0.8;
        ctx.beginPath();
        ctx.moveTo(cx + Math.cos(ax) * rx, cy + Math.sin(ax) * rx);
        ctx.lineTo(cx + Math.cos(f.a) * f.r, cy + Math.sin(f.a) * f.r);
        ctx.stroke();
        if (f.r <= raio * 0.82) { f.r = aleat(140, longe * 0.85); f.a = aleat(0, Math.PI * 2); }
      }
      ctx.globalAlpha = 1;
      let g = ctx.createRadialGradient(cx, cy, 0, cx, cy, raio * 2.6);
      g.addColorStop(0, 'rgba(238,138,44,.55)'); g.addColorStop(1, 'rgba(238,138,44,0)');
      ctx.fillStyle = g; ctx.beginPath(); ctx.arc(cx, cy, raio * 2.6, 0, Math.PI * 2); ctx.fill();
      g = ctx.createRadialGradient(cx, cy, 0, cx, cy, raio);
      g.addColorStop(0, '#ffffff'); g.addColorStop(0.35, '#fff4e4'); g.addColorStop(0.7, '#ee8a2c'); g.addColorStop(1, 'rgba(217,115,26,0)');
      ctx.fillStyle = g; ctx.beginPath(); ctx.arc(cx, cy, raio, 0, Math.PI * 2); ctx.fill();
      for (let i = 0; i < 4; i++) {
        ctx.save();
        ctx.translate(cx, cy);
        ctx.rotate(t * (9 + i * 3) * (i % 2 ? -1 : 1) + i);
        ctx.scale(1, 0.35 + i * 0.14);
        ctx.strokeStyle = i % 2 ? '#fff4e4' : '#f2c230';
        ctx.globalAlpha = 0.55; ctx.lineWidth = 2.2;
        ctx.beginPath(); ctx.arc(0, 0, raio * (1.05 + i * 0.12), 0, Math.PI * 1.3); ctx.stroke();
        ctx.restore();
      }
    } else {
      if (!estourou) estourar();
      const te = t - CARGA;
      if (te < 0.4) {
        ctx.globalCompositeOperation = 'source-over';
        ctx.globalAlpha = 1 - te / 0.4; ctx.fillStyle = '#fff4e4'; ctx.fillRect(0, 0, W, H);
        ctx.globalCompositeOperation = 'lighter';
      }
      if (te < 0.7) {
        ctx.globalAlpha = 1 - te / 0.7; ctx.strokeStyle = '#ee8a2c'; ctx.lineWidth = 10 * (1 - te / 0.7) + 1;
        ctx.beginPath(); ctx.arc(cx, cy, 20 + (te / 0.7) * Math.max(W, H), 0, Math.PI * 2); ctx.stroke();
      }
      for (const e of estilhacos) {
        if (e.vida <= 0) continue;
        const px = e.x, py = e.y;
        e.x += e.vx; e.y += e.vy; e.vx *= 0.94; e.vy *= 0.94; e.vy += 0.05; e.vida -= 0.014;
        ctx.globalAlpha = Math.max(0, e.vida); ctx.strokeStyle = e.c; ctx.lineWidth = e.w;
        ctx.beginPath(); ctx.moveTo(px, py); ctx.lineTo(e.x, e.y); ctx.stroke();
      }
      const el = alvo();
      if (el) {
        const r = el.getBoundingClientRect();
        for (const o of orbita) {
          const s0 = o.s; o.s += o.v * 0.016;
          const [x1, y1] = noContorno(s0, r, 6), [x2, y2] = noContorno(o.s, r, 6);
          ctx.globalAlpha = Math.min(1, te * 2) * 0.9; ctx.strokeStyle = o.c; ctx.lineWidth = o.w;
          ctx.beginPath(); ctx.moveTo(x1, y1); ctx.lineTo(x2, y2); ctx.stroke();
          const g = ctx.createRadialGradient(x2, y2, 0, x2, y2, 7);
          g.addColorStop(0, 'rgba(255,244,228,.9)'); g.addColorStop(1, 'rgba(238,138,44,0)');
          ctx.fillStyle = g; ctx.beginPath(); ctx.arc(x2, y2, 7, 0, Math.PI * 2); ctx.fill();
        }
      }
    }
    ctx.globalAlpha = 1; ctx.globalCompositeOperation = 'source-over';
    raf = requestAnimationFrame(quadro);
  };
  raf = requestAnimationFrame(quadro);
  return {
    parar() { cancelAnimationFrame(raf); window.removeEventListener('resize', medir); },
    /** Tocar durante a carga pula para a explosão. */
    pular() { if (!estourou) t0 = performance.now() - CARGA * 1000; },
  };
}

export function RevelacaoPilotoDoDia({ pilotoId, nome, motivo, etiquetas, aoFechar }: {
  pilotoId: string;
  nome: string;
  motivo: string;
  etiquetas?: ReactNode;
  aoFechar: () => void;
}) {
  const dados = useCarta(pilotoId);
  const cvRef = useRef<HTMLCanvasElement>(null);
  const bordaRef = useRef<HTMLDivElement>(null);
  const fecharRef = useRef<HTMLButtonElement>(null);
  const animRef = useRef<{ parar(): void; pular(): void } | null>(null);
  const reduz = typeof window !== 'undefined' && window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
  const [revelou, setRevelou] = useState(!!reduz);

  useEffect(() => {
    if (reduz || !cvRef.current) return;
    animRef.current = animar(cvRef.current, () => bordaRef.current, () => setRevelou(true));
    return () => animRef.current?.parar();
  }, [reduz]);

  useEffect(() => {
    if (revelou) fecharRef.current?.focus();
    const tecla = (e: KeyboardEvent) => { if (e.key === 'Escape') aoFechar(); };
    window.addEventListener('keydown', tecla);
    return () => window.removeEventListener('keydown', tecla);
  }, [revelou, aoFechar]);

  return createPortal(
    <div className={`pdd${revelou ? ' revela' : ''}`} role="dialog" aria-modal="true" aria-label={`Piloto do dia: ${nome}`}
      onClick={() => animRef.current?.pular()}>
      <canvas ref={cvRef} aria-hidden="true" />
      <div className="pdd-palco">
        <div className="pdd-borda" ref={bordaRef}>
          {dados ? (
            <CartaPiloto psnId={dados.piloto.psn_id} avatarCaminho={dados.piloto.avatar_caminho} carta={dados.carta} emAvaliacao={!!dados.piloto.em_avaliacao} />
          ) : <div className="pdd-sem-carta" aria-hidden="true">★</div>}
        </div>
        <div className="pdd-txt">
          <span className="pdd-rot">★ Piloto do dia</span>
          <b>{nome}</b>
          <small>{motivo}</small>
          {etiquetas}
          <button type="button" className="botao" ref={fecharRef} onClick={(e) => { e.stopPropagation(); aoFechar(); }}>Ver resultado</button>
        </div>
      </div>
    </div>,
    document.body,
  );
}
