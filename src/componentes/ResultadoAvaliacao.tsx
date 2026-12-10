import { useEffect } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { rpc, supabase } from '../lib/supabase';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { NOME_DIVISAO, classeDelta, formatarDataHora, formatarDelta, formatarPI } from '../lib/formato';
import {
  CHAVE_TELA_AVALIACAO, fraseAvaliacao, precisaTelaAvaliacao, resumoAvaliacao, textoAvaliacao,
  type CorridaDaAvaliacao, type ResultadoAvaliacao,
} from '../lib/avaliacao';
import { Carregando, Erro, Vazio } from './comuns';

async function carregarAvaliacao(pilotoId: string): Promise<ResultadoAvaliacao | null> {
  const { data, error } = await supabase.rpc('avaliacao_resultado', { p_piloto: pilotoId });
  if (error) throw new Error(error.message);
  return (data ?? null) as ResultadoAvaliacao | null;
}

export function usePrecisaTelaAvaliacao(): boolean {
  const { piloto } = useSessao();
  return precisaTelaAvaliacao(piloto);
}

function detalhe(c: CorridaDaAvaliacao): string {
  if (c.status === 'DNS') return 'Não largou (DNS)';
  if (c.status !== 'FIN') return `${c.status}: ${formatarDelta(Number(c.penalidade))}`;
  const partes = [`${c.posicao}º: ${formatarDelta(Number(c.pontos))}`];
  if (Number(c.fator_grid) < 1) partes.push(`× ${String(Number(c.fator_grid)).replace('.', ',')} pelo grid`);
  if (Number(c.superacao) > 0) partes.push(`${formatarDelta(Number(c.superacao))} de superação`);
  if (Number(c.pole) > 0) partes.push(`${formatarDelta(Number(c.pole))} pole`);
  if (Number(c.posicoes) > 0) partes.push(`${formatarDelta(Number(c.posicoes))} posições ganhas`);
  return partes.join(' · ');
}

/** O conteúdo: frase, as corridas, os DNS e a conta (seção 68.4). */
function Conteudo({ r }: { r: ResultadoAvaliacao }) {
  const { parametros } = useSessao();
  if (r.em_avaliacao && r.pi === undefined) {
    return (
      <p className="fraco">
        {textoAvaliacao(r.corridas, r.meta)}. O seu PI e a sua divisão aparecem quando a avaliação terminar,
        com todos os resultados levados em conta.
      </p>
    );
  }
  const s = resumoAvaliacao(r);
  const nome = r.divisao ? NOME_DIVISAO[r.divisao] : null;
  return (
    <div className="pilha">
      <p style={{ margin: 0 }}>{fraseAvaliacao(nome, r.percentual)}</p>
      <ul className="usuarios">
        {[...s.corridas, ...s.dns].map((c) => (
          <li key={c.lobby_id + c.status}>
            <div className="quem">
              <Link to={`/lobby/${c.lobby_id}`} className="nome">{c.nome}</Link>
              <span className="detalhe">
                <span>{c.pista}</span>
                <span>{formatarDataHora(c.largada)}</span>
              </span>
              <span className="detalhe"><span>{detalhe(c)}</span></span>
            </div>
            <b className={`mc-delta ${classeDelta(c.total)}`}>{formatarDelta(c.total)}</b>
          </li>
        ))}
      </ul>
      <div className="caixa pilha" style={{ gap: '.25rem' }}>
        <span className="linha-acoes"><span>Entrada</span><b style={{ marginLeft: 'auto' }}>{formatarPI(Number(r.pi_entrada ?? parametros.pi.piInicial))}</b></span>
        <span className="linha-acoes"><span>{s.corridas.length} {s.corridas.length === 1 ? 'corrida' : 'corridas'}</span><b style={{ marginLeft: 'auto' }}>{formatarDelta(s.somaCorridas)}</b></span>
        {s.dns.length > 0 && (
          <span className="linha-acoes"><span>{s.dns.length} DNS</span><b style={{ marginLeft: 'auto' }}>{formatarDelta(s.somaDns)}</b></span>
        )}
        {s.outros !== 0 && (
          <span className="linha-acoes"><span>Outros ajustes (punições, reinício do turno)</span><b style={{ marginLeft: 'auto' }}>{formatarDelta(s.outros)}</b></span>
        )}
        <span className="linha-acoes"><span>PI no fim da avaliação</span><b style={{ marginLeft: 'auto' }}>{formatarPI(s.piFinal)}</b></span>
        {r.posicao && r.total && (
          <small className="muito-fraco">Hoje: {r.posicao}º de {r.total} no ranking{nome ? `, ${nome}` : ''}.</small>
        )}
      </div>
    </div>
  );
}

/** Página "Resultado da avaliação" (`/avaliacao` e, para o administrador, `/avaliacao/:id`). */
export function PaginaAvaliacao() {
  const { id } = useParams();
  const { piloto } = useSessao();
  const alvo = id && ehAdministrador(piloto) ? id : piloto!.id;
  const { dados: r, erro, carregando } = useDados(() => carregarAvaliacao(alvo), [alvo]);
  if (carregando && !r) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!r) return <Vazio acao={<Link to="/" className="botao">Início</Link>}>Sem avaliação para mostrar.</Vazio>;
  return (
    <div className="pilha">
      <div className="cabeca"><h1>Resultado da avaliação</h1></div>
      <Conteudo r={r} />
    </div>
  );
}

/** A tela uma vez, por cima do app, quando a avaliação termina e a divisão sai (seção 68.4). */
export function TelaResultadoAvaliacao() {
  const { piloto, recarregarPiloto } = useSessao();
  const { dados: r, erro, carregando } = useDados(() => carregarAvaliacao(piloto!.id), [piloto!.id]);
  const acao = useAcao();
  const navegar = useNavigate();

  useEffect(() => {
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = antes; };
  }, []);

  const fechar = async (destino?: string) => {
    if (!(await acao.executar(() => rpc('marcar_novidade_vista', { p_chave: CHAVE_TELA_AVALIACAO })))) return;
    await recarregarPiloto();
    if (destino) navegar(destino);
  };

  return (
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="av-titulo">
      <div className="termos-caixa">
        <div className="termos-cabeca">
          <span className="termos-selo">Avaliação concluída</span>
          <h1 id="av-titulo">Bem-vindo ao ranking! 🦊</h1>
        </div>
        {erro && <Erro>{erro}</Erro>}
        {carregando && !r ? <Carregando /> : r && <Conteudo r={r} />}
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <div className="pilha" style={{ gap: '.5rem' }}>
          <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar('/ranking')}>Ver o ranking</button>
          <button type="button" className="botao secundario largo" disabled={acao.enviando} onClick={() => fechar()}>Fechar</button>
        </div>
      </div>
    </div>
  );
}
