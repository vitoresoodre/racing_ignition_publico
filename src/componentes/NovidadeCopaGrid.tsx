import { useEffect } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { rpc, supabase } from '../lib/supabase';
import { NOVIDADE_COPA_GOJIRA_GRID as NOVIDADE } from '../lib/novidades';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { cartaComVisual } from '../lib/loja';
import { Erro } from './comuns';
import { CartaEscudo } from './CartaEscudo';

/** Copa GOJIRA depois do fechamento das inscrições (13/11): os grids e o calendário, conferidos no banco em 14/11. */
const COPA = {
  campeonato: '785d7e23-ba86-427a-a094-e99d9ebcb3e3',
  /** Largada da última etapa do Ouro (05/12, 21:00 de Brasília): depois disso a tela some. */
  ate: '2026-12-06T00:00:00Z',
  grids: { 1: { nome: 'Ouro', hora: '21h' }, 2: { nome: 'Prata', hora: '20h' } } as Record<number, { nome: string; hora: string }>,
  etapas: [
    { data: '14/11', pista: 'Suzuka' },
    { data: '21/11', pista: 'Interlagos' },
    { data: '28/11', pista: 'Le Mans' },
    { data: '05/12', pista: 'Laguna Seca' },
  ],
} as const;

/** O lobby (1 Ouro, 2 Prata) do piloto titular na Copa; null se não está inscrito ou é reserva. */
async function meuGrid(pilotoId: string): Promise<number | null> {
  const { data } = await supabase.from('campeonato_inscricao').select('numero, reserva')
    .eq('campeonato_id', COPA.campeonato).eq('piloto_id', pilotoId).limit(1);
  const r = (data as { numero: number | null; reserva: boolean }[] | null)?.[0];
  return r && !r.reserva && r.numero ? r.numero : null;
}

/** Uma vez por titular da Copa GOJIRA, até a última etapa. */
export function usePrecisaNovidadeCopaGrid(): boolean {
  const { piloto } = useSessao();
  const agora = Date.now();
  const naJanela = !!piloto && !piloto.novidades_vistas?.[NOVIDADE.chave]
    && agora >= new Date(NOVIDADE.desde).getTime() && agora < new Date(COPA.ate).getTime();
  const idPiloto = naJanela ? piloto!.id : null;
  const { dados: grid } = useDados(async () => (idPiloto ? meuGrid(idPiloto) : null), [idPiloto]);
  return naJanela && !!grid;
}

/**
 * "Seu grid na Copa GOJIRA" (seção 6.2): por cima do app, uma vez, com a carta do piloto no Escudo Gojira,
 * o grid (Ouro 21h ou Prata 20h) e as 4 etapas com a presença já confirmada. Com `previa`
 * (`/admin/previa-copa-grid`, `?grid=prata`), mostra sem gravar.
 */
export function NovidadeCopaGrid({ previa = false }: { previa?: boolean }) {
  const { piloto, recarregarPiloto } = useSessao();
  const acao = useAcao();
  const navegar = useNavigate();
  const [busca] = useSearchParams();
  const idPiloto = piloto?.id ?? null;
  const { dados: carta } = useDados(async () => (idPiloto ? (await cartaComVisual(idPiloto)).data : null), [idPiloto]);
  const { dados: numero } = useDados(async () => (idPiloto ? meuGrid(idPiloto) : null), [idPiloto]);
  const n = previa && busca.get('grid') ? (busca.get('grid') === 'prata' ? 2 : 1) : numero ?? null;
  const grid = n ? COPA.grids[n] : null;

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
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="ngg-titulo">
      <div className="termos-caixa novidade-f1 novidade-gojira novidade-gojira-vagas">
        <div className="ngj-carta">
          {carta && piloto ? (
            <CartaEscudo layout="escudo_gojira" psnId={piloto.psn_id} avatarCaminho={piloto.avatar_caminho}
              carta={{ ...carta, layout: 'escudo_gojira' }} emAvaliacao={!!piloto.em_avaliacao} />
          ) : <div className="ngj-carta-vazia" aria-hidden />}
        </div>
        <div className="termos-cabeca">
          <span className="termos-selo">Copa GOJIRA</span>
          <h1 id="ngg-titulo">{grid ? `Grid ${grid.nome} · ${grid.hora}` : 'Seu grid'}</h1>
        </div>
        <ul className="ngg-etapas">
          {COPA.etapas.map((e, i) => (
            <li key={e.data}>
              <span className="ngg-num">{i + 1}</span>
              <b>{e.pista}</b>
              <span>{e.data}{grid ? ` · ${grid.hora}` : ''}</span>
              <span className="ngg-ok">✓ Confirmado</span>
            </li>
          ))}
        </ul>
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <div className="pilha" style={{ gap: '.5rem' }}>
          <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar(`/campeonato/${COPA.campeonato}`)}>
            Ver o campeonato
          </button>
          <button type="button" className="botao secundario largo" disabled={acao.enviando} onClick={() => fechar()}>
            Fechar
          </button>
        </div>
      </div>
    </div>
  );
}
