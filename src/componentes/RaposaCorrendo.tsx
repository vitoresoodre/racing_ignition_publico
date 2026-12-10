import { useEffect, useRef } from 'react';

/**
 * Raposa acelerando no carro, telas de carregamento (seção 76): animação Lottie vetorial
 * (`public/carregando/raposa.json`, feita no LottieFiles), em loop de 2 s. O player é
 * carregado só quando a tela aparece (import dinâmico), para não pesar no pacote inicial.
 * Com "reduzir movimento", mostra o primeiro quadro parado.
 */
export function RaposaCorrendo({ tamanho = 160 }: { tamanho?: number }) {
  const caixa = useRef<HTMLDivElement>(null);

  useEffect(() => {
    let anim: { destroy: () => void; goToAndStop: (f: number, b?: boolean) => void } | undefined;
    let vivo = true;
    const reduz = window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
    (async () => {
      try {
        const lottie = (await import('lottie-web/build/player/lottie_light')).default;
        const dados = await (await fetch('/carregando/raposa.json')).json();
        if (!vivo || !caixa.current) return;
        anim = lottie.loadAnimation({
          container: caixa.current, renderer: 'svg', loop: !reduz, autoplay: !reduz, animationData: dados,
        });
        if (reduz) anim.goToAndStop(0, true);
      } catch { /* sem a animação, fica só o texto do Carregando */ }
    })();
    return () => { vivo = false; anim?.destroy(); };
  }, []);

  return <div className="rc" ref={caixa} style={{ width: tamanho, height: tamanho }} aria-hidden />;
}
