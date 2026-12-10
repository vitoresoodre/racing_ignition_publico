import { useState } from 'react';
import { rpc } from '../lib/supabase';
import { useVerArquetipo } from '../lib/sessao';
import { useDados } from '../lib/usarDados';
import { arquetipoDoPiloto, type DadosArquetipo } from '../lib/retrospectiva';

/**
 * Arquétipo de piloto no perfil (seção 70.1): selo na linha da identidade (seção 49.5); tocar mostra
 * o porquê. É o do turno aberto, recalculado sozinho (com menos de 5 corridas nele, o do último
 * turno fechado). Sem corridas, não aparece.
 */
export function ArquetipoChip({ pilotoId }: { pilotoId: string }) {
  const ver = useVerArquetipo();
  return ver ? <Chip pilotoId={pilotoId} /> : null;
}

function Chip({ pilotoId }: { pilotoId: string }) {
  const [aberto, setAberto] = useState(false);
  const { dados: d } = useDados(() => rpc<DadosArquetipo & { turno?: number }>('arquetipo', { p_piloto: pilotoId }), [pilotoId]);
  if (!d || !d.corridas) return null;
  const a = arquetipoDoPiloto(d);
  return (
    <>
      <button type="button" className="pf-chip aq-chip" aria-expanded={aberto} onClick={() => setAberto(!aberto)}
        title={`Arquétipo de piloto${d.turno ? ` · Turno ${d.turno}` : ''}`}>
        ⚡ {a.nome}
      </button>
      {aberto && <span className="aq-texto">Arquétipo de piloto{d.turno ? ` no Turno ${d.turno}` : ''}: {a.texto}</span>}
    </>
  );
}
