import { useEffect, useLayoutEffect, useRef, type ReactNode } from 'react';

/** Folha de baixo do paddock (opções, pedido, recado), no estilo da prévia do lobby. */
export function FolhaPaddock({ titulo, onFechar, children }: { titulo: string; onFechar: () => void; children: ReactNode }) {
  const folha = useRef<HTMLElement>(null);
  // Ao fechar com o teclado aberto (campo em foco dentro da folha), tira o foco antes de a folha sumir: no iPhone,
  // o campo removido não avisa que perdeu o foco e a barra de baixo ficava solta no meio da tela (progresso 8z49/8z84).
  useLayoutEffect(() => () => {
    const ativo = document.activeElement;
    if (ativo instanceof HTMLElement && folha.current?.contains(ativo)) ativo.blur();
  }, []);
  useEffect(() => {
    const esc = (e: KeyboardEvent) => { if (e.key === 'Escape') onFechar(); };
    window.addEventListener('keydown', esc);
    return () => window.removeEventListener('keydown', esc);
  }, [onFechar]);
  return (
    <>
      <div className="previa-fundo" onClick={onFechar} aria-hidden />
      <aside className="previa pd-folha-baixo" ref={folha} role="dialog" aria-label={titulo}>
        <div className="alca" aria-hidden><i /></div>
        <button type="button" className="fechar" onClick={onFechar} aria-label="Fechar">✕</button>
        <h2>{titulo}</h2>
        {children}
      </aside>
    </>
  );
}
