import type { ReactNode } from 'react';
import { estiloBanner, linkValido, rotuloLink, type VisualPaddock } from '../lib/paddock';
import type { LinkPaddock } from '../lib/tipos';
import { Escudo } from './Escudo';

/** Cabeçalho do paddock: banner, escudo sobreposto, nome, ação (ex.: Personalizar) e as informações embaixo. */
export function CapaPaddock({ visual, escudo, sigla, nome, acao, linha, children }: {
  visual: VisualPaddock | null; escudo: string | null; sigla: string; nome: string; acao?: ReactNode;
  /** Linha curta logo abaixo do nome (papel e líder, revisão de 15/11). */
  linha?: ReactNode;
  children: ReactNode;
}) {
  return (
    <header className="capa-paddock">
      <div className="banner-paddock" style={visual ? estiloBanner(visual) : undefined} aria-hidden />
      <div className="capa-corpo">
        <Escudo caminho={escudo} sigla={sigla} tamanho={72} />
        <div className="capa-titulo"><h1>{nome}</h1>{linha}</div>
        {acao ?? <span />}
      </div>
      <div className="capa-info">{children}</div>
    </header>
  );
}

/** Links do cabeçalho (só os completos), abrindo em nova aba. */
export function LinksPaddock({ links }: { links: LinkPaddock[] | null | undefined }) {
  const validos = (links ?? []).filter((l) => linkValido(l.url));
  if (!validos.length) return null;
  return (
    <div className="links-paddock">
      {validos.map((l) => <a key={l.url} href={l.url} target="_blank" rel="noopener noreferrer">↗ {rotuloLink(l)}</a>)}
    </div>
  );
}
