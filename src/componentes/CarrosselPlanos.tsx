import { useRef, useState } from 'react';
import { NOME_CURTO_PLANO, PLANOS, type CelulaPlano, type PaginaComparacao, type Plano } from '../lib/planos';

/**
 * "Compare os planos" (tela Planos, seção 33.9): carrossel em que cada página compara um assunto
 * entre os cinco planos, lado a lado. Desliza com o dedo (scroll-snap); os pontos e as setas também
 * trocam a página. A coluna do plano de quem vê fica em destaque; tocar no nome de um plano desce
 * até o cartão dele (`#plano-<id>`).
 */
export function CarrosselPlanos({ paginas, vigente, precos, porAno }: {
  paginas: PaginaComparacao[];
  vigente: Plano;
  /** Preço de cada plano no período escolhido, já formatado ("9,90", "Grátis"). */
  precos: Record<Plano, string>;
  porAno: boolean;
}) {
  const trilho = useRef<HTMLDivElement>(null);
  const [atual, setAtual] = useState(0);

  const irPara = (i: number) => {
    const el = trilho.current;
    if (!el) return;
    const alvo = Math.max(0, Math.min(paginas.length - 1, i));
    el.scrollTo({ left: alvo * el.clientWidth, behavior: 'smooth' });
  };
  const aoRolar = () => {
    const el = trilho.current;
    if (el) setAtual(Math.round(el.scrollLeft / Math.max(1, el.clientWidth)));
  };
  const verPlano = (plano: Plano) => document.getElementById(`plano-${plano}`)?.scrollIntoView({ behavior: 'smooth', block: 'start' });

  const celula = (v: CelulaPlano) =>
    v === true ? <span className="cp-sim" aria-label="sim">✓</span>
      : v === false ? <span className="cp-nao" aria-label="não">—</span>
        : <span className="cp-valor">{v}</span>;

  return (
    <section className="cp" aria-roledescription="carrossel" aria-label="Compare os planos">
      <div className="cp-topo">
        <h2>Compare os planos</h2>
        <span className="cp-contador">{atual + 1}/{paginas.length}</span>
      </div>

      <div className="cp-trilho" ref={trilho} onScroll={aoRolar}>
        {paginas.map((pg, i) => (
          <div key={pg.titulo} className="cp-pagina" role="group" aria-roledescription="página" aria-label={`${pg.titulo} (${i + 1} de ${paginas.length})`}>
            <h3><span aria-hidden>{pg.icone}</span> {pg.titulo}</h3>
            <div className="cp-tabela" role="table" aria-label={pg.titulo}>
              <div className="cp-linha cp-cab" role="row">
                <span className="cp-rotulo" role="columnheader">{porAno ? 'R$ por ano' : 'R$ por mês'}</span>
                {PLANOS.map((pl) => (
                  <button key={pl} type="button" role="columnheader" className={`cp-plano ${pl}${pl === vigente ? ' atual' : ''}`}
                    onClick={() => verPlano(pl)} aria-label={`Ver o plano ${NOME_CURTO_PLANO[pl]}`}>
                    <b>{NOME_CURTO_PLANO[pl]}</b>
                    <small>{precos[pl]}</small>
                  </button>
                ))}
              </div>
              {pg.linhas.map((l) => (
                <div key={l.rotulo} className="cp-linha" role="row">
                  <span className="cp-rotulo" role="rowheader">{l.rotulo}</span>
                  {PLANOS.map((pl) => (
                    <span key={pl} role="cell" className={`cp-cel${pl === vigente ? ' atual' : ''}`}>{celula(l.valores[pl])}</span>
                  ))}
                </div>
              ))}
            </div>
          </div>
        ))}
      </div>

      <div className="cp-navega">
        <button type="button" className="cp-seta" aria-label="Página anterior" disabled={atual === 0} onClick={() => irPara(atual - 1)}>‹</button>
        <div className="cp-pontos">
          {paginas.map((pg, i) => (
            <button key={pg.titulo} type="button" aria-label={pg.titulo} aria-current={i === atual} onClick={() => irPara(i)} />
          ))}
        </div>
        <button type="button" className="cp-seta" aria-label="Próxima página" disabled={atual === paginas.length - 1} onClick={() => irPara(atual + 1)}>›</button>
      </div>
      <p className="cp-rodape">∞ sem limite · /sem por semana · ✓ incluído · — não tem. Correr, entrar em lobbies e o PI são grátis em todos.</p>
    </section>
  );
}
