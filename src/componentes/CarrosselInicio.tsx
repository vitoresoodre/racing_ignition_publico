import { useEffect, useRef, useState, type ReactNode } from 'react';

/**
 * Banners do Início num carrossel só (seção 39.2): um de cada vez, passa com o dedo, pontinhos embaixo.
 * Cada banner decide sozinho se aparece (devolve null fora do prazo); a ordem dos filhos é a prioridade
 * (ao vivo ou de hoje, depois com prazo, depois o resto). Sem nenhum banner, o espaço some; com um só,
 * sem pontinhos.
 */
export function CarrosselInicio({ children }: { children: ReactNode }) {
  const trilho = useRef<HTMLDivElement>(null);
  const [total, setTotal] = useState(0);
  const [atual, setAtual] = useState(0);

  // Conta os banners que de fato apareceram (os filhos que devolveram null não viram elemento).
  useEffect(() => {
    const el = trilho.current;
    if (!el) return;
    const contar = () => setTotal(el.children.length);
    contar();
    const obs = new MutationObserver(contar);
    obs.observe(el, { childList: true });
    return () => obs.disconnect();
  }, []);

  useEffect(() => { if (atual >= total) setAtual(Math.max(0, total - 1)); }, [atual, total]);

  const aoRolar = () => {
    const el = trilho.current;
    if (!el || !el.children.length) return;
    const largura = (el.children[0] as HTMLElement).offsetWidth + 8;
    setAtual(Math.min(el.children.length - 1, Math.round(el.scrollLeft / largura)));
  };

  const irPara = (i: number) => {
    const alvo = trilho.current?.children[i] as HTMLElement | undefined;
    alvo?.scrollIntoView({ behavior: 'smooth', block: 'nearest', inline: 'start' });
  };

  return (
    <section className={`in-carrossel${total === 0 ? ' vazio' : ''}${total > 1 ? ' varios' : ''}`} aria-label="Destaques" aria-roledescription="carrossel">
      <div className="in-carrossel-trilho" ref={trilho} onScroll={aoRolar}>
        {children}
      </div>
      {total > 1 && (
        <div className="in-carrossel-pontos">
          {Array.from({ length: total }, (_, i) => (
            <button key={i} type="button" className={i === atual ? 'atual' : undefined}
              aria-label={`Destaque ${i + 1} de ${total}`} aria-current={i === atual} onClick={() => irPara(i)} />
          ))}
        </div>
      )}
    </section>
  );
}

const CHAVE_FECHADOS = 'inicio_banners_fechados';

/** Banners que o piloto fechou com o ✕ (guardado no aparelho). */
export function bannersFechados(): string[] {
  try {
    const v = JSON.parse(localStorage.getItem(CHAVE_FECHADOS) ?? '[]');
    return Array.isArray(v) ? v.filter((x) => typeof x === 'string') : [];
  } catch {
    return [];
  }
}

export function fecharBanner(id: string) {
  try {
    const lista = bannersFechados();
    if (!lista.includes(id)) localStorage.setItem(CHAVE_FECHADOS, JSON.stringify([...lista, id].slice(-50)));
  } catch { /* sem armazenamento: só some agora */ }
}

/** Banner com o ✕ no canto; o ✕ fica fora do link do banner. */
export function BannerFechavel({ id, children, aoFechar }: { id: string; children: ReactNode; aoFechar: () => void }) {
  return (
    <div className="in-fechavel">
      {children}
      <button type="button" className="in-fechar" aria-label="Fechar este destaque"
        onClick={() => { fecharBanner(id); aoFechar(); }}>✕</button>
    </div>
  );
}
