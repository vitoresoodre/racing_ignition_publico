import { useEffect } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { NOME_PLANO, planoVigente, type Plano } from '../lib/planos';
import { Carregando, Erro } from './comuns';
import { RaposaJoinha } from './RaposaJoinha';

/** O piloto tem a novidade do plano pelo apoio a mostrar (seção 29.9a). */
export function usePrecisaNovidadeApoio(): boolean {
  const { piloto } = useSessao();
  return !!piloto?.novidade_apoio_paddock;
}

interface PaddockApoio { id: string; nome: string; plano_apoiador: Plano; lider_id: string }

function dinheiro(v: number): string {
  return v.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
}

/**
 * Novidade do plano pelo apoio ao paddock (seção 29.9a): uma vez, por cima do app, com a raposa do
 * joinha. O apoiador vê o plano que ganhou e o desconto; o líder vê o que os apoiadores dele ganham.
 * Com `previa` (`/admin/previa-novidade-apoio`, só o administrador; `?lider=1` mostra a do líder),
 * usa o primeiro paddock que dá plano e não grava nada.
 */
export function NovidadeApoio({ previa = false }: { previa?: boolean }) {
  const { piloto, recarregarPiloto } = useSessao();
  const acao = useAcao();
  const navegar = useNavigate();
  const [busca] = useSearchParams();
  const idPaddock = piloto?.novidade_apoio_paddock ?? null;

  const { dados: info, erro } = useDados(async () => {
    let consulta = supabase.from('paddock').select('id, nome, plano_apoiador, lider_id');
    consulta = previa ? consulta.not('plano_apoiador', 'is', null) : consulta.eq('id', idPaddock ?? '');
    const [pd, pr] = await Promise.all([
      consulta.limit(1).maybeSingle(),
      supabase.from('plano_preco').select('plano, periodo, valor').eq('periodo', 'mensal'),
    ]);
    const precos = Object.fromEntries(((dados(pr) ?? []) as { plano: string; valor: number }[]).map((x) => [x.plano, Number(x.valor)]));
    return { paddock: dados(pd) as PaddockApoio | null, precos };
  }, [previa, idPaddock]);

  // Trava a rolagem da página por baixo enquanto a tela estiver aberta.
  useEffect(() => {
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = antes; };
  }, []);

  const fechar = async (destino?: string) => {
    if (!previa && !(await acao.executar(() => rpc('marcar_novidade_apoio_vista')))) return;
    if (!previa) await recarregarPiloto();
    if (destino) navegar(destino);
    else if (previa) navegar('/');
  };

  // Paddock que deixou de dar plano: nada a mostrar; marca como vista sem abrir a tela.
  const semPlano = !!info && !info.paddock?.plano_apoiador;
  useEffect(() => {
    if (semPlano && !previa) void fechar();
  }, [semPlano, previa]);

  if (previa && !ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;

  if (erro) return null;
  if (!info) return <div className="termos-tela"><Carregando /></div>;
  const pd = info.paddock;
  if (!pd || !pd.plano_apoiador) return null;

  const plano = pd.plano_apoiador;
  const lider = previa ? busca.get('lider') === '1' : pd.lider_id === piloto?.id;
  const elite = info.precos.elite != null && info.precos[plano] != null && plano === 'plus'
    ? info.precos.elite - info.precos[plano] : null;
  const vigente = piloto ? planoVigente(piloto) : 'piloto';
  const acimaAte = !lider && !previa && piloto?.plano_ate && vigente !== plano && vigente !== 'piloto' ? piloto.plano_ate : null;

  return (
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="apoio-titulo">
      <div className="termos-caixa novidade-f1">
        <RaposaJoinha tamanho={190} />
        <div className="termos-cabeca">
          <span className="termos-selo">Paddock {pd.nome}</span>
          <h1 id="apoio-titulo">
            {lider ? `Seus apoiadores agora têm o ${NOME_PLANO[plano]}!` : `O ${NOME_PLANO[plano]} é seu, de graça!`}
          </h1>
        </div>
        {lider ? (
          <ul className="plus-lista">
            <li>Todo piloto <b>apoiador</b> do {pd.nome} tem o <b>{NOME_PLANO[plano]} de graça</b>, enquanto continuar apoiador.</li>
            <li>Quem você marcar como apoiador ganha na hora; quem deixar de ser volta ao plano que tinha.</li>
            {elite != null && (
              <li>Os apoiadores pagam o <b>Piloto Elite</b> com o preço do Plus descontado: <b>{dinheiro(elite)}</b> por mês.</li>
            )}
          </ul>
        ) : (
          <ul className="plus-lista">
            <li>Como <b>apoiador do {pd.nome}</b>, você tem o <b>{NOME_PLANO[plano]}</b> sem pagar nada, enquanto continuar apoiador.</li>
            {acimaAte && (
              <li>Seu <b>{NOME_PLANO[vigente]}</b> continua até <b>{new Date(acimaAte).toLocaleDateString('pt-BR')}</b>; depois, você fica no {NOME_PLANO[plano]}.</li>
            )}
            {elite != null && (
              <li>Quer mais? O <b>Piloto Elite</b> sai com o preço do Plus descontado: <b>{dinheiro(elite)}</b> por mês.</li>
            )}
          </ul>
        )}
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <div className="pilha" style={{ gap: '.5rem' }}>
          {lider ? (
            <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar(`/paddock/${pd.id}`)}>
              Ver o paddock
            </button>
          ) : (
            <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar('/planos')}>
              Ver meus planos
            </button>
          )}
          <button type="button" className="botao secundario largo" disabled={acao.enviando} onClick={() => fechar()}>
            Entendi
          </button>
        </div>
      </div>
    </div>
  );
}
