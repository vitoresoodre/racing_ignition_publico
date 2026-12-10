import { useEffect, useRef, useState } from 'react';
import { urlAvatar } from '../lib/avatar';
import type { CartaDoPiloto } from '../lib/carta';
import { ESCUDO_HOLOGRAFICO, TEMA_ESCUDO, desenharEscudo, type LayoutEscudo } from '../lib/cartaEscudo';

/** Tem WebGL? (sem ele, a carta fica parada, em imagem) */
function temWebGL(): boolean {
  try {
    const c = document.createElement('canvas');
    return !!(c.getContext('webgl2') || c.getContext('webgl'));
  } catch {
    return false;
  }
}

/**
 * Carta em escudo, em 3D de verdade (Loja da carta, seção 73.8). Desenha a frente e o verso
 * num canvas e, com WebGL, monta a carta 3D (`src/lib/carta3d.ts`, import dinâmico); sem WebGL
 * ou se o 3D falhar, mostra a frente parada. Com "reduzir movimento", não balança sozinha.
 */
export function CartaEscudo({ layout, psnId, avatarCaminho, carta, previa, semFundo, emAvaliacao = false }: {
  layout: LayoutEscudo;
  psnId: string;
  avatarCaminho: string | null | undefined;
  carta: CartaDoPiloto;
  previa?: string | null;
  semFundo?: boolean;
  emAvaliacao?: boolean;
}) {
  const palco = useRef<HTMLDivElement>(null);
  const [parada, setParada] = useState<string | null>(null);
  const [com3d, setCom3d] = useState(false);

  const recortada = semFundo === undefined && !previa ? urlAvatar(carta.foto_sem_fundo) : null;
  const fotoUrl = previa ?? recortada ?? urlAvatar(avatarCaminho) ?? null;
  const fotoSemFundo = semFundo ?? !!recortada;
  // O que muda o desenho (a carta inteira vem como objeto novo a cada carga).
  const chave = JSON.stringify([layout, psnId, fotoUrl, fotoSemFundo, emAvaliacao, carta.divisao, carta.ve_nota, carta.nota, carta.numeros]);

  useEffect(() => {
    let vivo = true;
    let destruir: (() => void) | null = null;
    const calmo = window.matchMedia?.('(prefers-reduced-motion: reduce)').matches ?? false;
    desenharEscudo({ layout, psnId, carta, fotoUrl, semFundo: fotoSemFundo, emAvaliacao })
      .then(async ({ frente, verso, camada, plana }) => {
        if (!vivo) return;
        setParada(plana.toDataURL('image/png'));
        if (!temWebGL() || !palco.current) return;
        const { montarCarta3D } = await import('../lib/carta3d');
        if (!vivo || !palco.current) return;
        destruir = montarCarta3D(palco.current, { frente, verso, metal: TEMA_ESCUDO[layout].metal, parada: calmo, holo: ESCUDO_HOLOGRAFICO.includes(layout), camada }).destruir;
        setCom3d(true);
      })
      .catch(() => { if (vivo) setCom3d(false); });
    return () => { vivo = false; destruir?.(); };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [chave]);

  return (
    <div className="carta-escudo" role="img" aria-label={`Carta de ${psnId}`}>
      <div className="carta-escudo-palco" ref={palco} />
      {!com3d && parada && <img className="carta-escudo-parada" src={parada} alt="" />}
      {com3d && <small className="carta-escudo-dica" aria-hidden>Arraste para girar</small>}
    </div>
  );
}
