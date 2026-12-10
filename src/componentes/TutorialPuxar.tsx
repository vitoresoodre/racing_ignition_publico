import { useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { TUTORIAL_PUXAR } from '../lib/novidades';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao } from '../lib/usarDados';
import { Erro } from './comuns';
import { RaposaJoinha } from './RaposaJoinha';
import { RaposaCorrendo } from './RaposaCorrendo';

/** Todo piloto vê uma vez (contas novas também: é o jeito de usar o app). */
export function usePrecisaTutorialPuxar(): boolean {
  const { piloto } = useSessao();
  return !!piloto && !piloto.novidades_vistas?.[TUTORIAL_PUXAR.chave];
}

/**
 * Micro tutorial do puxar para atualizar (seção 77): a raposa pede, e um celular de mentira mostra
 * a página do lobby sendo puxada, com a raposa aparecendo no topo. Com `previa`
 * (`/admin/previa-puxar`), mostra sem gravar.
 */
export function TutorialPuxar({ previa = false }: { previa?: boolean }) {
  const { piloto, recarregarPiloto } = useSessao();
  const acao = useAcao();
  const navegar = useNavigate();

  useEffect(() => {
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = antes; };
  }, []);

  if (previa && !ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;

  const fechar = async () => {
    if (!previa && !(await acao.executar(() => rpc('marcar_novidade_vista', { p_chave: TUTORIAL_PUXAR.chave })))) return;
    if (!previa) await recarregarPiloto();
    else navegar('/');
  };

  return (
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="tp-titulo">
      <div className="termos-caixa tp">
        <div className="tp-cena" aria-hidden>
          <div className="tp-raposa"><RaposaJoinha tamanho={96} /></div>
          <div className="tp-celular">
            <div className="tp-indicador"><RaposaCorrendo tamanho={34} /></div>
            <div className="tp-tela">
              <div className="tp-capa"><b>Daytona · Road Course</b><span>Competitiva · 21:45</span></div>
              {[0, 1, 2, 3, 4].map((i) => (
                <div key={i} className="tp-linha"><i /><span style={{ width: `${70 - i * 9}%` }} /></div>
              ))}
            </div>
            <div className="tp-dedo" />
          </div>
        </div>
        <div className="termos-cabeca">
          <span className="termos-selo">Novidade</span>
          <h1 id="tp-titulo">Puxe para atualizar</h1>
        </div>
        <ul className="plus-lista">
          <li>No topo da tela, <b>puxe para baixo</b> e solte: a raposa busca o que mudou.</li>
          <li>Na <b>página do lobby</b>, perto da largada, continua atualizando sozinha.</li>
        </ul>
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar()}>Entendi</button>
      </div>
    </div>
  );
}
