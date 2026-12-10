import { useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { ehAdministrador, useSessao, useVerF1 } from '../lib/sessao';
import { useAcao } from '../lib/usarDados';
import { Erro } from './comuns';
import { RaposaF1 } from './RaposaF1';

/** A F1 está liberada para o piloto e ele ainda não viu a novidade (seção 62.9). */
export function usePrecisaNovidadeF1(): boolean {
  const { piloto } = useSessao();
  const verF1 = useVerF1();
  return verF1 && !!piloto && !piloto.novidade_f1_vista_em;
}

/**
 * Novidade do lobby de F1 (seção 62.9): uma vez, por cima do app, com a raposa no carro de
 * Fórmula. Os botões levam ao Criar lobby da F1 ou ao EA ID; qualquer um marca como vista.
 * Com `previa` (`/admin/previa-novidade-f1`, só o administrador), mostra sem gravar nada.
 */
export function NovidadeF1({ previa = false }: { previa?: boolean }) {
  const { piloto, recarregarPiloto } = useSessao();
  const acao = useAcao();
  const navegar = useNavigate();
  const xbox = piloto?.plataforma === 'xbox';
  const temEaId = !!piloto?.ea_id;

  // Trava a rolagem da página por baixo enquanto a tela estiver aberta.
  useEffect(() => {
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = antes; };
  }, []);

  if (previa && !ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;

  const fechar = async (destino?: string) => {
    if (!previa && !(await acao.executar(() => rpc('marcar_novidade_f1_vista')))) return;
    if (!previa) await recarregarPiloto();
    if (destino) navegar(destino);
    else if (previa) navegar('/');
  };

  return (
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="f1-titulo">
      <div className="termos-caixa novidade-f1">
        <RaposaF1 tamanho={250} />
        <div className="termos-cabeca">
          <span className="termos-selo">Novidade</span>
          <h1 id="f1-titulo">Agora tem lobby de F1 25!</h1>
        </div>
        <ul className="plus-lista">
          <li>No Criar lobby, escolha o jogo <b>F1 25</b>: circuitos, categoria, distância, safety car e o resto da sala.</li>
          <li>Amistoso ou <b>competitivo</b>: a competitiva de F1 vale o mesmo PI do GT7. Dá para correr em dupla e no paddock.</li>
          <li>Sem código da sala: o host convida o grid pelo <b>EA ID</b>, com crossplay.</li>
          {!xbox && <li>Quem joga no <b>Xbox</b> já pode se cadastrar com a Gamertag. Chame a galera!</li>}
        </ul>
        {!temEaId && (
          <p className="fraco pequeno">Para entrar num lobby de F1, informe o seu EA ID em Editar perfil.</p>
        )}
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <div className="pilha" style={{ gap: '.5rem' }}>
          {temEaId || previa ? (
            <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar('/lobbies/novo?jogo=f1')}>
              Criar lobby de F1
            </button>
          ) : (
            <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar(`/piloto/${piloto?.id}/editar?secao=ea`)}>
              Informar meu EA ID
            </button>
          )}
          <button type="button" className="botao secundario largo" disabled={acao.enviando} onClick={() => fechar()}>
            Agora não
          </button>
        </div>
      </div>
    </div>
  );
}
