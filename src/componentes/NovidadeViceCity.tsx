import { useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { NOVIDADE_VICE_CITY as NOVIDADE, VICE_CITY_ATE } from '../lib/novidades';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { cartaComVisual } from '../lib/loja';
import { planoVigente } from '../lib/planos';
import { Erro } from './comuns';
import { CartaEscudo } from './CartaEscudo';

/** Uma vez por piloto (GT7 e Xbox: a F1 também vale), da publicação até o fim do evento (19/11, 23:59). */
export function usePrecisaNovidadeViceCity(): boolean {
  const { piloto } = useSessao();
  if (!piloto || piloto.novidades_vistas?.[NOVIDADE.chave]) return false;
  const agora = Date.now();
  return agora >= new Date(NOVIDADE.desde).getTime() && agora < new Date(VICE_CITY_ATE).getTime();
}

/**
 * Chamada do evento VICE CITY BABY (seções 42.8 e 42.9): por cima do app, uma vez, com a carta do
 * próprio piloto no Escudo Vice City girando em 3D. Com `previa` (`/admin/previa-vice-city`), mostra
 * sem gravar.
 */
export function NovidadeViceCity({ previa = false }: { previa?: boolean }) {
  const { piloto, recarregarPiloto } = useSessao();
  const acao = useAcao();
  const navegar = useNavigate();
  const idPiloto = piloto?.id ?? null;
  const { dados: carta } = useDados(async () => (idPiloto ? (await cartaComVisual(idPiloto)).data : null), [idPiloto]);
  const doPlanoPiloto = !!piloto && planoVigente(piloto) === 'piloto';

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
  return (
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="nvc-titulo">
      <div className="termos-caixa novidade-f1 novidade-vice">
        <div className="nvc-carta">
          {carta && piloto ? (
            <CartaEscudo layout="escudo_vice_city" psnId={piloto.psn_id} avatarCaminho={piloto.avatar_caminho}
              carta={{ ...carta, layout: 'escudo_vice_city' }} emAvaliacao={!!piloto.em_avaliacao} />
          ) : <div className="nvc-carta-vazia" aria-hidden />}
        </div>
        <div className="termos-cabeca">
          <span className="termos-selo">Evento · até 19/11</span>
          <h1 id="nvc-titulo">VICE CITY BABY 🌴</h1>
        </div>
        <p className="nturno-texto">
          Até <b>19/11</b>, o dia do lançamento do GTA 6, toda competitiva em <b>pista dos Estados Unidos</b> vale <b>3× nos pontos
          da posição</b>. Ela entra no evento sozinha: é só criar o lobby ou correr.
        </p>
        <ul className="plus-lista">
          <li><b>Pistas:</b> Daytona, Road Atlanta, Watkins Glen, Laguna Seca, Willow Springs e Blue Moon Bay (GT7); Miami, Circuit of
            the Americas e Las Vegas (F1).</li>
          <li><b>Prêmio:</b> os <b>5 pilotos</b> que mais somarem pontos no evento, entre os do <b>Piloto Plus para cima</b>, ganham
            a <b>carta Vice City</b> para sempre. O fundo se mexe quando você gira a carta, com o brilho de tazo antigo.</li>
          <li>Valem as corridas que largarem até <b>19/11, às 23:59</b>. O 1º colocado geral leva também a insígnia do evento.</li>
          <li>DNF, DSQ e DNS continuam valendo o mesmo de sempre.</li>
        </ul>
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <div className="pilha" style={{ gap: '.5rem' }}>
          <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar('/lobbies')}>
            Ver lobbies
          </button>
          {doPlanoPiloto && (
            <button type="button" className="botao secundario largo" disabled={acao.enviando} onClick={() => fechar('/planos')}>
              Conhecer os planos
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
