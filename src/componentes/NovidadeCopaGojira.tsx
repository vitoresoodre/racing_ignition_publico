import { useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { NOVIDADE_COPA_GOJIRA_VAGAS as NOVIDADE } from '../lib/novidades';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { cartaComVisual } from '../lib/loja';
import { planoVigente } from '../lib/planos';
import { Erro } from './comuns';
import { CartaEscudo } from './CartaEscudo';

/** Copa GOJIRA (campeonato do Judite racing team, paddock aberto, Gr.3; dois horários, 32 vagas, desde 10/11). */
const COPA = {
  campeonato: '785d7e23-ba86-427a-a094-e99d9ebcb3e3',
  paddock: 'e69453d2-ac19-4058-bc63-ad04b1e0cc86',
  paddockNome: 'Judite racing team',
  /** Fim das inscrições (13/11, 23:58 de Brasília): depois disso a tela some. */
  ate: '2026-11-14T02:58:00Z',
} as const;

/** Vagas do campeonato (o teto de pilotos) e quantos já se inscreveram; `inscrito` = o próprio piloto. */
async function carregarVagas(pilotoId: string | null) {
  const [camp, total, meu] = await Promise.all([
    supabase.from('campeonato').select('pilotos').eq('id', COPA.campeonato).maybeSingle(),
    supabase.from('campeonato_inscricao').select('piloto_id', { count: 'exact', head: true }).eq('campeonato_id', COPA.campeonato),
    pilotoId
      ? supabase.from('campeonato_inscricao').select('piloto_id').eq('campeonato_id', COPA.campeonato).eq('piloto_id', pilotoId).limit(1)
      : Promise.resolve({ data: [] as { piloto_id: string }[] }),
  ]);
  const vagas = (camp.data as { pilotos: number } | null)?.pilotos ?? null;
  const inscritos = total.count ?? null;
  return {
    restam: vagas !== null && inscritos !== null ? Math.max(0, vagas - inscritos) : null,
    inscrito: ((meu.data as unknown[] | null) ?? []).length > 0,
  };
}

/**
 * Uma vez por piloto do GT7 que ainda não se inscreveu, até as inscrições fecharem e enquanto houver vaga.
 * Desde 11/11 a chave é a das vagas: quem já tinha fechado as chamadas anteriores vê de novo.
 */
export function usePrecisaNovidadeCopaGojira(): boolean {
  const { piloto } = useSessao();
  const agora = Date.now();
  const naJanela = !!piloto && piloto.plataforma !== 'xbox' && !piloto.novidades_vistas?.[NOVIDADE.chave]
    && agora >= new Date(NOVIDADE.desde).getTime() && agora < new Date(COPA.ate).getTime();
  const idPiloto = naJanela ? piloto!.id : null;
  const { dados: v } = useDados(async () => (idPiloto ? carregarVagas(idPiloto) : null), [idPiloto]);
  return naJanela && !!v && !v.inscrito && v.restam !== 0;
}

/**
 * Chamada "ainda tem vaga" da Copa GOJIRA (seção 6.2): por cima do app, uma vez, com a carta do próprio
 * piloto no Escudo Gojira girando em 3D (o prêmio do campeão). Quem já é membro do paddock vai direto ao
 * campeonato; quem não é entra no paddock (aberto, entra na hora). Com `previa` (`/admin/previa-copa-gojira`),
 * mostra sem gravar.
 */
export function NovidadeCopaGojira({ previa = false }: { previa?: boolean }) {
  const { piloto, recarregarPiloto } = useSessao();
  const acao = useAcao();
  const navegar = useNavigate();
  const idPiloto = piloto?.id ?? null;
  const { dados: carta } = useDados(async () => (idPiloto ? (await cartaComVisual(idPiloto)).data : null), [idPiloto]);
  const { dados: vagas } = useDados(() => carregarVagas(idPiloto), [idPiloto]);
  const { dados: membro } = useDados(async () => {
    if (!idPiloto) return false;
    const r = dados(await supabase.from('paddock_membro').select('piloto_id')
      .eq('paddock_id', COPA.paddock).eq('piloto_id', idPiloto).limit(1));
    return r.length > 0;
  }, [idPiloto]);
  const doPlanoPiloto = !!piloto && planoVigente(piloto) === 'piloto';
  const restam = vagas?.restam ?? null;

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
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="ngj-titulo">
      <div className="termos-caixa novidade-f1 novidade-gojira novidade-gojira-vagas">
        <div className="ngj-carta">
          {carta && piloto ? (
            <CartaEscudo layout="escudo_gojira" psnId={piloto.psn_id} avatarCaminho={piloto.avatar_caminho}
              carta={{ ...carta, layout: 'escudo_gojira' }} emAvaliacao={!!piloto.em_avaliacao} />
          ) : <div className="ngj-carta-vazia" aria-hidden />}
          <small className="ngj-carta-legenda">A Carta Gojira com o seu nome: só o campeão leva.</small>
        </div>
        <div className="termos-cabeca">
          <span className="termos-selo">{restam !== null && restam > 0 ? `Últimas ${restam} ${restam === 1 ? 'vaga' : 'vagas'}` : 'Ainda tem vaga'}</span>
          <h1 id="ngj-titulo">Copa GOJIRA</h1>
        </div>
        <p className="nturno-texto">
          Ainda dá tempo: a Copa do <b>{COPA.paddockNome}</b> tem vaga nos dois horários, <b>20:00 e 21:00</b>. Gr.3 com BoP,
          4 etapas a partir de <b>14/11</b>. O campeão leva a <b>Carta Gojira</b> para sempre.
        </p>
        <div className="ngj-premios">
          <span><img src="/trofeus/trofeu-ouro.webp" alt="" /><b>Troféu</b>na Sala de Troféus do app</span>
          <span><i aria-hidden>🏷️</i><b>Adesivo de campeão</b>exclusivo, com o seu nome, no GT7</span>
          <span><i aria-hidden>🃏</i><b>Carta exclusiva</b>a Carta Gojira, só do campeão</span>
        </div>
        <ul className="plus-lista">
          <li>Para os planos <b>Piloto Plus</b>, <b>Piloto Elite</b> e <b>Líder do Paddock</b>.</li>
          {membro === false && <li>Para se inscrever, entre no paddock <b>{COPA.paddockNome}</b>: é aberto, você entra na hora.</li>}
          <li>Os inscritos são divididos por PI entre os dois horários quando as inscrições fecharem, com um campeão em cada (Ouro e Prata).</li>
          <li>Inscrições até <b>13/11, às 23h58</b>, ou até acabarem as vagas.</li>
        </ul>
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <div className="pilha" style={{ gap: '.5rem' }}>
          {membro ? (
            <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar(`/campeonato/${COPA.campeonato}`)}>
              Garantir a minha vaga
            </button>
          ) : (
            <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar(`/paddock/${COPA.paddock}`)}>
              Entrar no {COPA.paddockNome}
            </button>
          )}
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
