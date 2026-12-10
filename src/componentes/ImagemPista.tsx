import type { ReactNode } from 'react';
import { creditoFoto, fotoDaPista, paletaDaPista } from '../lib/pistas';
import { PADRAO, tracadoDaPista } from './TracadoPista';

/**
 * Faixa 10:4 com a imagem da pista (seção 25 da especificação): a foto livre, se houver,
 * ou o fundo desenhado (degradê nas cores da pista + o traçado grande e fraco). Sempre com
 * o mesmo escurecimento embaixo, para o texto por cima. A imagem é decorativa.
 */
export function ImagemPista({ pista, className, children }: { pista: string; className?: string; children?: ReactNode }) {
  const foto = fotoDaPista(pista);
  const [brilho, meio, sombra] = paletaDaPista(pista);
  const d = tracadoDaPista(pista)?.d ?? PADRAO;
  return (
    <div className={`img-pista${className ? ` ${className}` : ''}`}
      style={foto ? undefined : { background: `radial-gradient(110% 130% at 75% 0%, ${brilho}, ${meio} 48%, ${sombra} 88%)` }}>
      {foto ? (
        <img src={`/pistas/${foto.arquivo}`} alt="" width={1000} height={400} loading="lazy" decoding="async"
          title={`Foto: ${creditoFoto(foto)}`} />
      ) : (
        <svg className="img-pista-tracado" viewBox="0 0 100 100" preserveAspectRatio="xMidYMid meet" aria-hidden>
          <path d={d} />
        </svg>
      )}
      {children}
    </div>
  );
}

/** Traçado pequeno em linha clara, para ficar sobre a imagem. */
export function TracadoClaro({ pista }: { pista: string }) {
  const d = tracadoDaPista(pista)?.d ?? PADRAO;
  return (
    <svg className="tracado-claro" viewBox="0 0 100 100" aria-hidden>
      <path d={d} />
    </svg>
  );
}
