import { Link } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { ehAdministrador, usePodePagar, useSessao } from '../lib/sessao';
import { useDados } from '../lib/usarDados';
import type { AvisoCota as Aviso, MinhasCotas } from '../lib/cotas';
import { RaposaJoinha } from './RaposaJoinha';

/**
 * Saldo das cotas do plano (seção 29.2b), de `minhas_cotas()`. Só carrega para quem vê o aviso:
 * todos com `modulo_planos` = 1; até a cobrança, só o administrador (para conferir).
 */
export function useMinhasCotas(): MinhasCotas | null {
  const { piloto, parametros } = useSessao();
  const ver = !!piloto && (parametros.moduloPlanos || ehAdministrador(piloto));
  const { dados } = useDados(() => (ver ? rpc<MinhasCotas>('minhas_cotas') : Promise.resolve(null)), [ver, piloto?.id]);
  return ver ? dados : null;
}

/**
 * Linha do aviso. Com as cotas desligadas, o administrador vê como ficaria, marcado como prévia.
 * Quando o plano não inclui (`subirPlano`), vira o cartão com a raposa e o botão para a tela Planos.
 */
export function AvisoCota({ cotas, aviso }: { cotas: MinhasCotas | null; aviso: Aviso | null }) {
  const podePagar = usePodePagar();
  if (!cotas || !aviso) return null;
  if (!cotas.valendo) {
    return <p className="aviso-cota previa">Visível só para você (cotas desligadas até a cobrança): {aviso.texto}</p>;
  }
  if (aviso.subirPlano) {
    return (
      <div className="convite-plus" role="status">
        <RaposaJoinha tamanho={96} />
        <div className="convite-plus-texto">
          <b>Passe para o Piloto Plus</b>
          <p>{aviso.texto} Mudando de plano, você libera na hora.</p>
          {podePagar && <Link to="/planos" className="botao">Ver o Piloto Plus</Link>}
        </div>
      </div>
    );
  }
  return <p className={`aviso-cota${aviso.esgotada ? ' aviso atencao' : ''}`}>{aviso.texto}</p>;
}
