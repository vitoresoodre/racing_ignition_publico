import { TRACADOS, type Tracado } from '../lib/tracados';
import { desenhoDaPista } from '../lib/catalogoPistas';

/** Desenho genérico para pistas sem traçado próprio. */
export const PADRAO = 'M18 62C18 38 26 24 44 24 58 24 60 36 70 36 80 36 84 44 84 54 84 68 74 76 60 76H30C22 76 18 70 18 62Z';

/**
 * Acha o desenho pelo nome da pista do lobby: o do traçado escolhido no catálogo (seção 66), e o
 * desenho neutro se aquele traçado ainda não tem o seu (nunca o de outro traçado da mesma pista).
 */
export function tracadoDaPista(pista: string): Tracado | null {
  const chave = desenhoDaPista(pista);
  return (chave && TRACADOS[chave]) || null;
}

/** Traçado da pista (linha laranja sobre linha escura) ou o desenho padrão. */
export function TracadoPista({ pista, tamanho = 56 }: { pista: string; tamanho?: number }) {
  const tracado = tracadoDaPista(pista);
  const d = tracado?.d ?? PADRAO;
  return (
    <svg className={`tracado${tracado ? '' : ' padrao'}`} width={tamanho} height={tamanho} viewBox="0 0 100 100"
      role="img" aria-label={tracado ? `Traçado de ${tracado.nome}` : 'Traçado da pista não disponível'}>
      <title>{tracado ? `Traçado: ${tracado.credito}` : 'Traçado ilustrativo'}</title>
      <path className="base" d={d} />
      <path className="linha" d={d} />
    </svg>
  );
}
