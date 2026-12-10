import { useEffect, useRef, useState, type CSSProperties } from 'react';

/**
 * Fases das luzes de largada:
 * - parado: acendem uma a uma e apagam, em loop;
 * - acendendo: acendem uma a uma e ficam acesas (esperando a largada);
 * - largada: apagam todas de uma vez ("lights out");
 * - erro: piscam e voltam ao loop.
 */
export type FaseLuzes = 'parado' | 'acendendo' | 'largada' | 'erro';

export const QUANTIDADE_LUZES = 5;
/** Tempo entre uma luz e a próxima ao acender (ms). */
export const INTERVALO_LUZ = 180;
/** Tempo para acender todas as luzes (ms). */
export const TEMPO_ACENDER = QUANTIDADE_LUZES * INTERVALO_LUZ;
/** Quanto tempo o "lights out" fica na tela antes de seguir (ms). */
export const TEMPO_LARGADA = 650;

export const esperar = (ms: number) => new Promise((resolver) => setTimeout(resolver, ms));

/**
 * Cinco luzes de largada. Com `fase` controlada pela tela (login), acompanham
 * a entrada; sem controle, um toque dá uma largada de brincadeira.
 */
export function LuzesLargada({ fase }: { fase?: FaseLuzes }) {
  const [local, setLocal] = useState<FaseLuzes>('parado');
  const montado = useRef(true);
  useEffect(() => () => { montado.current = false; }, []);

  const atual = fase && fase !== 'parado' ? fase : local;

  async function darLargada() {
    if (atual !== 'parado') return;
    setLocal('acendendo');
    // Como na largada de verdade, as luzes ficam acesas um instante imprevisível.
    await esperar(TEMPO_ACENDER + 300 + Math.random() * 900);
    if (!montado.current) return;
    setLocal('largada');
    await esperar(1200);
    if (montado.current) setLocal('parado');
  }

  return (
    <button type="button" className={`luzes ${atual}`} onClick={darLargada}
      aria-label="Luzes de largada: toque para dar a largada" title="Toque para dar a largada">
      {Array.from({ length: QUANTIDADE_LUZES }, (_, i) => (
        <i key={i} style={{ '--i': i } as CSSProperties} />
      ))}
    </button>
  );
}
