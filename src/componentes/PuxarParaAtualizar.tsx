import { useEffect, useRef, useState } from 'react';
import { RaposaCorrendo } from './RaposaCorrendo';

/** Quanto puxar (px, já com a resistência) para soltar e atualizar. */
const LIMIAR = 70;
const MAXIMO = 110;
/** Puxar de novo antes disso só anima: não pede ao banco (seção 77). */
const INTERVALO_MIN_MS = 5000;
/** Voltar ao app depois de tanto tempo fora atualiza sozinho, uma vez. */
const FORA_MIN_MS = 60000;

/**
 * Puxar para atualizar (seção 77, v2.71.0): no lugar da recarga automática das telas mais usadas
 * (o banco travou no pico de 11/11 e de 13/11), o piloto puxa a tela para baixo, a partir do topo,
 * e a raposa aparece enquanto busca. Também atualiza ao voltar ao app depois de 1 min fora.
 * Não vale com uma janela por cima (corpo travado) nem começando num campo de texto ou em
 * algo marcado com `data-sem-puxar` (carrossel, 3D).
 */
export function PuxarParaAtualizar({ aoAtualizar }: { aoAtualizar: () => unknown }) {
  const [distancia, setDistancia] = useState(0);
  const [atualizando, setAtualizando] = useState(false);
  const atualizarRef = useRef(aoAtualizar);
  atualizarRef.current = aoAtualizar;
  const ultima = useRef(Date.now());

  useEffect(() => {
    let inicio: { x: number; y: number } | null = null;
    let puxando = false;
    let atual = 0;
    let ocupado = false;

    const atualizar = async () => {
      if (ocupado) return;
      ocupado = true;
      setAtualizando(true);
      const comeco = Date.now();
      try {
        if (comeco - ultima.current >= INTERVALO_MIN_MS) {
          ultima.current = comeco;
          await atualizarRef.current();
        }
      } catch { /* a tela mostra o erro dela */ }
      const falta = 700 - (Date.now() - comeco);
      if (falta > 0) await new Promise((r) => setTimeout(r, falta));
      setAtualizando(false);
      setDistancia(0);
      ocupado = false;
    };

    const aoTocar = (e: TouchEvent) => {
      inicio = null;
      puxando = false;
      if (ocupado || e.touches.length !== 1 || window.scrollY > 0) return;
      if (document.body.style.overflow === 'hidden') return;
      const alvo = e.target as HTMLElement | null;
      if (alvo?.closest('input, textarea, select, [contenteditable], [data-sem-puxar], [role="dialog"]')) return;
      inicio = { x: e.touches[0].clientX, y: e.touches[0].clientY };
    };
    const aoMover = (e: TouchEvent) => {
      if (!inicio) return;
      const dy = e.touches[0].clientY - inicio.y;
      const dx = e.touches[0].clientX - inicio.x;
      if (!puxando) {
        if (Math.abs(dx) > Math.abs(dy) || dy <= 0 || window.scrollY > 0) { if (Math.abs(dx) > 8 || dy < -8) inicio = null; return; }
        if (dy < 8) return;
        puxando = true;
      }
      atual = Math.min(MAXIMO, Math.max(0, (dy - 8) * 0.5));
      if (e.cancelable) e.preventDefault();
      setDistancia(atual);
    };
    const aoSoltar = () => {
      if (!puxando) { inicio = null; return; }
      inicio = null;
      puxando = false;
      if (atual >= LIMIAR) { setDistancia(LIMIAR); void atualizar(); } else setDistancia(0);
      atual = 0;
    };

    let saiuEm: number | null = null;
    const aoMudarVisibilidade = () => {
      if (document.hidden) { saiuEm = Date.now(); return; }
      if (saiuEm && Date.now() - saiuEm >= FORA_MIN_MS) void atualizar();
      saiuEm = null;
    };

    window.addEventListener('touchstart', aoTocar, { passive: true });
    window.addEventListener('touchmove', aoMover, { passive: false });
    window.addEventListener('touchend', aoSoltar);
    window.addEventListener('touchcancel', aoSoltar);
    document.addEventListener('visibilitychange', aoMudarVisibilidade);
    return () => {
      window.removeEventListener('touchstart', aoTocar);
      window.removeEventListener('touchmove', aoMover);
      window.removeEventListener('touchend', aoSoltar);
      window.removeEventListener('touchcancel', aoSoltar);
      document.removeEventListener('visibilitychange', aoMudarVisibilidade);
    };
  }, []);

  if (!distancia && !atualizando) return null;
  const pronto = distancia >= LIMIAR;
  return (
    <div className={`pa${atualizando ? ' atualizando' : ''}${pronto ? ' pronto' : ''}`}
      style={{ transform: `translate(-50%, ${distancia - 56}px)`, opacity: Math.min(1, distancia / 40) }}
      role="status" aria-label={atualizando ? 'Atualizando' : 'Solte para atualizar'}>
      <RaposaCorrendo tamanho={44} />
    </div>
  );
}
