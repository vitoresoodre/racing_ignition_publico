import { useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { NOVIDADE_TRACADOS, precisaNovidade } from '../lib/novidades';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao } from '../lib/usarDados';
import { Erro } from './comuns';
import { TracadoPista } from './TracadoPista';

/** Traçados de exemplo no topo da tela (originais do GT7 que ganharam desenho em 02/11). */
const EXEMPLOS = [
  'Sardegna Road Track · A',
  'Circuit de Sainte-Croix · C',
  'Tokyo Expressway · Central',
  'Grand Valley · Highway 1',
];

export function usePrecisaNovidadeTracados(): boolean {
  const { piloto } = useSessao();
  return precisaNovidade(piloto, NOVIDADE_TRACADOS);
}

/**
 * Novidade dos traçados (seções 6.2 e 66): uma vez, por cima do app, para quem já tinha conta.
 * Qualquer botão marca como vista. Com `previa` (`/admin/previa-novidade-tracados`, só o
 * administrador), mostra sem gravar nada.
 */
export function NovidadeTracados({ previa = false }: { previa?: boolean }) {
  const { piloto, recarregarPiloto } = useSessao();
  const acao = useAcao();
  const navegar = useNavigate();

  useEffect(() => {
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = antes; };
  }, []);

  if (previa && !ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;

  const fechar = async (destino?: string) => {
    if (!previa && !(await acao.executar(() => rpc('marcar_novidade_vista', { p_chave: NOVIDADE_TRACADOS.chave })))) return;
    if (!previa) await recarregarPiloto();
    if (destino) navegar(destino);
    else if (previa) navegar('/');
  };

  return (
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="nt-titulo">
      <div className="termos-caixa novidade-f1 novidade-tracados">
        <div className="nt-desenhos" aria-hidden>
          {EXEMPLOS.map((p) => <TracadoPista key={p} pista={p} tamanho={64} />)}
        </div>
        <div className="termos-cabeca">
          <span className="termos-selo">Novidade</span>
          <h1 id="nt-titulo">Escolha a pista pelo traçado</h1>
        </div>
        <ul className="plus-lista">
          <li>No Criar lobby, toque em <b>Pista</b>: escolha na lista e depois o <b>traçado</b>, vendo o desenho de cada um.</li>
          <li>A chavinha <b>Sentido reverso</b> marca a pista ao contrário. Não achou? Em <b>Outra pista</b> você digita o nome.</li>
          <li>Agora são <b>84 traçados desenhados</b>, com os originais do GT7: Sardegna, Sainte-Croix, Grand Valley, Tokyo, Lago Maggiore, Alsace e outros.</li>
          <li>O lobby mostra o desenho do traçado certo, para todo mundo saber onde vai correr.</li>
        </ul>
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <div className="pilha" style={{ gap: '.5rem' }}>
          <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar('/lobbies/novo')}>
            Criar um lobby
          </button>
          <button type="button" className="botao secundario largo" disabled={acao.enviando} onClick={() => fechar()}>
            Agora não
          </button>
        </div>
      </div>
    </div>
  );
}
