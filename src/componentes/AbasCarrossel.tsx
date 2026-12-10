import { useEffect, useRef, type KeyboardEvent, type ReactNode } from 'react';

export interface Aba<T extends string> { id: T; rotulo: ReactNode }

/**
 * Abas em carrossel estático (nada gira sozinho): a escolhida fica no centro,
 * maior e em laranja; as vizinhas menores e apagadas, sumindo nas bordas.
 * Setas ‹ › nos lados, pontinhos embaixo; arrastar a faixa com o dedo encaixa
 * numa aba e a escolhe.
 */
export function AbasCarrossel<T extends string>({ abas, atual, onMudar, rotulo }: {
  abas: Aba<T>[];
  atual: T;
  onMudar: (id: T) => void;
  rotulo: string;
}) {
  const faixa = useRef<HTMLDivElement>(null);
  const botoes = useRef(new Map<T, HTMLButtonElement>());
  const primeira = useRef(true);
  const espera = useRef<number | undefined>(undefined);
  const i = Math.max(0, abas.findIndex((a) => a.id === atual));

  // Centraliza a aba escolhida (sem animação na primeira vez e com movimento reduzido).
  useEffect(() => {
    const f = faixa.current;
    const b = botoes.current.get(atual);
    if (!f || !b) return;
    const suave = !primeira.current && !window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    primeira.current = false;
    f.scrollTo({ left: b.offsetLeft - (f.clientWidth - b.offsetWidth) / 2, behavior: suave ? 'smooth' : 'auto' });
  }, [atual]);

  useEffect(() => () => window.clearTimeout(espera.current), []);

  // Ao parar de arrastar, escolhe a aba que ficou mais perto do centro.
  const rolou = () => {
    window.clearTimeout(espera.current);
    espera.current = window.setTimeout(() => {
      const f = faixa.current;
      if (!f) return;
      const centro = f.scrollLeft + f.clientWidth / 2;
      let melhor: T | null = null;
      let distancia = Infinity;
      for (const [id, b] of botoes.current) {
        const d = Math.abs(b.offsetLeft + b.offsetWidth / 2 - centro);
        if (d < distancia) { distancia = d; melhor = id; }
      }
      if (melhor && melhor !== atual) onMudar(melhor);
    }, 140);
  };

  const teclado = (e: KeyboardEvent) => {
    const alvo = e.key === 'ArrowRight' ? abas[i + 1] : e.key === 'ArrowLeft' ? abas[i - 1] : null;
    if (!alvo) return;
    e.preventDefault();
    onMudar(alvo.id);
    botoes.current.get(alvo.id)?.focus();
  };

  return (
    <div className="carrossel">
      <button type="button" className="seta" aria-label="Aba anterior" disabled={i === 0}
        onClick={() => onMudar(abas[i - 1].id)}>‹</button>
      <div ref={faixa} className="abas-faixa" role="tablist" aria-label={rotulo} onScroll={rolou} onKeyDown={teclado}>
        {abas.map((a) => (
          <button key={a.id} type="button" role="tab" id={`aba-${a.id}`} aria-selected={a.id === atual}
            aria-controls={`painel-${a.id}`} tabIndex={a.id === atual ? 0 : -1}
            ref={(el) => { if (el) botoes.current.set(a.id, el); else botoes.current.delete(a.id); }}
            onClick={() => onMudar(a.id)}>
            {a.rotulo}
          </button>
        ))}
      </div>
      <button type="button" className="seta" aria-label="Próxima aba" disabled={i === abas.length - 1}
        onClick={() => onMudar(abas[i + 1].id)}>›</button>
      <div className="pontos" aria-hidden>
        {abas.map((a) => <i key={a.id} className={a.id === atual ? 'ativo' : undefined} />)}
      </div>
    </div>
  );
}
