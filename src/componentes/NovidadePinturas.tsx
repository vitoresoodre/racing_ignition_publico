import { useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { NOVIDADE_PINTURAS as NOVIDADE, PINTURAS_CAMPEONATO } from '../lib/novidades';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { exposicoesAbertas, urlPintura } from '../lib/pinturas';
import { formatarDataHora } from '../lib/formato';
import { Erro } from './comuns';

/** A exposição da Copa GOJIRA aberta (vazio com o módulo desligado, menos para o administrador). */
async function exposicaoDaCopa() {
  return (await exposicoesAbertas()).find((e) => e.campeonato_id === PINTURAS_CAMPEONATO) ?? null;
}

/** Uma vez por piloto (também contas novas), enquanto a votação da Copa estiver aberta e o módulo ligado. */
export function usePrecisaNovidadePinturas(): boolean {
  const { piloto } = useSessao();
  const naJanela = !!piloto && !piloto.novidades_vistas?.[NOVIDADE.chave] && Date.now() >= new Date(NOVIDADE.desde).getTime();
  const { dados: e } = useDados(async () => (naJanela ? exposicaoDaCopa() : null), [naJanela]);
  return naJanela && !!e;
}

/**
 * Aviso da exposição das pinturas (seções 6.2 e 79): por cima do app, uma vez. "Ver as pinturas" abre os
 * stories; o inscrito também vê "Expor minha pintura". Com `previa` (`/admin/previa-pinturas`), mostra sem gravar.
 */
export function NovidadePinturas({ previa = false }: { previa?: boolean }) {
  const { piloto, recarregarPiloto } = useSessao();
  const acao = useAcao();
  const navegar = useNavigate();
  const { dados: e } = useDados(exposicaoDaCopa, []);

  useEffect(() => {
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = antes; };
  }, []);

  const fechar = async (destino?: string) => {
    if (!previa && !(await acao.executar(() => rpc('marcar_novidade_vista', { p_chave: NOVIDADE.chave })))) return;
    if (!previa) await recarregarPiloto();
    if (destino) navegar(destino);
    else if (previa) navegar('/');
  };

  if (previa && !ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;
  const pagina = `/pinturas/${PINTURAS_CAMPEONATO}`;
  return (
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="npt-titulo">
      <div className="termos-caixa novidade-f1 npt-caixa">
        <div className="npt-capa">
          {e?.capa ? <img src={urlPintura(e.capa)} alt="" /> : <span aria-hidden>🎨</span>}
          <span className="npt-barras" aria-hidden><i /><i /><i /></span>
        </div>
        <div className="termos-cabeca">
          <span className="termos-selo">Novidade</span>
          <h1 id="npt-titulo">Exposição de pinturas</h1>
        </div>
        <p className="nturno-texto">
          Os pilotos da <b>Copa GOJIRA</b> estão mostrando a pintura do carro. Veja em stories e <b>vote na sua favorita</b>:
          um voto só, que dá para trocar até <b>{e ? formatarDataHora(e.votacao_ate).toLowerCase() : '05/12'}</b>. A mais votada leva prêmio.
        </p>
        {e?.inscrito && (
          <ul className="plus-lista">
            <li>Você está na Copa: exponha a sua pintura, com até <b>3 fotos</b>.</li>
          </ul>
        )}
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <div className="pilha" style={{ gap: '.5rem' }}>
          <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar(e?.pinturas ? `${pagina}?ver=1` : pagina)}>
            ▶ Ver as pinturas
          </button>
          {e?.inscrito && (
            <button type="button" className="botao secundario largo" disabled={acao.enviando} onClick={() => fechar(pagina)}>
              Expor minha pintura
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
