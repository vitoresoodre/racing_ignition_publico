import { useState, type CSSProperties } from 'react';
import { Link } from 'react-router-dom';
import { ordenarResultado } from '@shared/csv.ts';
import { dados, supabase } from '../lib/supabase';
import { useDados } from '../lib/usarDados';
import { formatarDataHora, NOME_ESTADO_CONTESTACAO, NOME_TIPO_CONTESTACAO } from '../lib/formato';
import { carregarPrints } from '../lib/prints';
import { NOME_TIPO_INCIDENTE, textoDaDecisao, type Incidente } from '../lib/incidentes';
import type { Contestacao, ResultadoCorrida } from '../lib/tipos';
import { Carregando, Erro } from './comuns';
import { PrintsResultado } from './PrintsResultado';
import { ProvaIncidente } from './ProblemasCorrida';
import { VotosDoIncidente } from './IncidentesComissario';
import { RegistroLobby } from './RegistroLobby';

/**
 * Aba Histórico do Painel do comissário (seção 50.3b): contestações e incidentes já decididos, do mais
 * recente para o mais antigo, com a decisão, quem decidiu, a resposta e, ao tocar, as provas (print e
 * resultado, ou o vídeo e os votos) e o registro do lobby. Só leitura; comissários e administrador
 * já leem tudo pela RLS das duas tabelas.
 */

type ContestacaoDecidida = Contestacao & {
  piloto: { psn_id: string };
  decisor: { psn_id: string } | null;
  corrida: { id: string; lobby_id: string; lobby: { nome: string; pista: string; horario_largada: string } };
};
type IncidenteDecidido = Incidente & {
  piloto: { psn_id: string };
  apontado: { psn_id: string };
  decisor: { psn_id: string } | null;
  lobby: { nome: string; pista: string; horario_largada: string };
};
type ItemHistorico =
  | { tipo: 'contestacao'; id: string; em: string; dado: ContestacaoDecidida }
  | { tipo: 'incidente'; id: string; em: string; dado: IncidenteDecidido };
type Filtro = 'todos' | ItemHistorico['tipo'];

const POR_VEZ = 30;
const COR = { contestacao: 'var(--laranja)', incidente: 'var(--vermelho)' } as const;

async function carregarHistorico(filtro: Filtro, limite: number) {
  const [contestacoes, incidentes] = await Promise.all([
    filtro === 'incidente' ? null : supabase.from('contestacao')
      .select('*, piloto:piloto_id(psn_id), decisor:decidida_por(psn_id), corrida:corrida_id(id, lobby_id, lobby:lobby_id(nome, pista, horario_largada))')
      .neq('estado', 'aberta').order('decidida_em', { ascending: false, nullsFirst: false }).limit(limite + 1),
    filtro === 'contestacao' ? null : supabase.from('incidente')
      .select('*, piloto:autor_id(psn_id), apontado:apontado_id(psn_id), decisor:decidido_por(psn_id), lobby:lobby_id(nome, pista, horario_largada)')
      .neq('estado', 'aberto').order('decidido_em', { ascending: false, nullsFirst: false }).limit(limite + 1),
  ]);
  const itens: ItemHistorico[] = [
    ...(contestacoes ? dados(contestacoes) as unknown as ContestacaoDecidida[] : [])
      .map((c): ItemHistorico => ({ tipo: 'contestacao', id: c.id, em: c.decidida_em ?? c.criada_em, dado: c })),
    ...(incidentes ? dados(incidentes) as unknown as IncidenteDecidido[] : [])
      .map((k): ItemHistorico => ({ tipo: 'incidente', id: k.id, em: k.decidido_em ?? k.criada_em, dado: k })),
  ].sort((a, b) => b.em.localeCompare(a.em));
  return { itens: itens.slice(0, limite), temMais: itens.length > limite };
}

const semAcento = (s: string) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();

function textosDaBusca(i: ItemHistorico): string[] {
  if (i.tipo === 'contestacao') {
    const c = i.dado;
    return [c.piloto.psn_id, c.decisor?.psn_id ?? '', c.corrida.lobby.nome, c.corrida.lobby.pista, c.motivo];
  }
  const k = i.dado;
  return [k.piloto.psn_id, k.apontado.psn_id, k.decisor?.psn_id ?? '', k.lobby.nome, k.lobby.pista, k.descricao];
}

export function AbaHistorico() {
  const [filtro, setFiltro] = useState<Filtro>('todos');
  const [limite, setLimite] = useState(POR_VEZ);
  const [busca, setBusca] = useState('');
  const [aberto, setAberto] = useState<string | null>(null);
  const { dados: d, erro, carregando } = useDados(() => carregarHistorico(filtro, limite), [filtro, limite]);

  const termo = semAcento(busca.trim());
  const lista = (d?.itens ?? []).filter((i) => !termo || textosDaBusca(i).some((t) => semAcento(t).includes(termo)));
  const trocarFiltro = (f: Filtro) => { setFiltro(f); setLimite(POR_VEZ); setAberto(null); };

  return (
    <>
      <div className="rk-busca">
        <svg viewBox="0 0 24 24" aria-hidden><circle cx="11" cy="11" r="6" /><path d="M20 20l-4.5-4.5" /></svg>
        <input type="search" placeholder="Buscar piloto, lobby, pista ou comissário" aria-label="Buscar piloto, lobby, pista ou comissário"
          autoComplete="off" value={busca} onChange={(e) => setBusca(e.target.value)} />
      </div>
      <div className="rk-chips cm-chips" role="group" aria-label="Filtrar">
        {([['todos', 'Tudo'], ['contestacao', 'Contestações'], ['incidente', 'Incidentes']] as [Filtro, string][]).map(([f, rotulo]) => (
          <button key={f} type="button" aria-pressed={filtro === f} onClick={() => trocarFiltro(f)}
            style={f === 'todos' ? undefined : { '--c': COR[f] } as CSSProperties}>
            {f !== 'todos' && <i aria-hidden />}{rotulo}
          </button>
        ))}
      </div>

      {erro && <Erro>{erro}</Erro>}
      {carregando && !d ? <Carregando /> : lista.length === 0 ? (
        <div className="cm-vazio"><b>Nada por aqui</b>{termo ? 'Nenhum caso com essa busca.' : 'Nenhum caso decidido ainda.'}</div>
      ) : (
        <ul className="cm-fila">
          {lista.map((i) => {
            const chave = `${i.tipo}:${i.id}`;
            return <CartaoHistorico key={chave} item={i} aberto={aberto === chave} onAlternar={() => setAberto(aberto === chave ? null : chave)} />;
          })}
        </ul>
      )}
      {d?.temMais && (
        <button type="button" className="botao secundario" disabled={carregando} onClick={() => setLimite(limite + POR_VEZ)}>
          {carregando ? 'Carregando…' : 'Carregar mais'}
        </button>
      )}
      <small className="cm-dica">Decididos mais recentes primeiro.{termo && d?.temMais ? ' A busca olha só os casos já carregados.' : ''}</small>
    </>
  );
}

/** Quem decidiu: o comissário, o administrador direto ou a votação. */
function quemDecidiu(i: ItemHistorico): string {
  if (i.tipo === 'incidente' && i.dado.decisao_origem === 'votacao') return 'votação dos comissários';
  const nome = i.dado.decisor?.psn_id;
  if (i.tipo === 'incidente' && i.dado.decisao_origem === 'administrador') return nome ? `${nome} (administrador)` : 'administrador';
  return nome ?? '—';
}

function CartaoHistorico({ item, aberto, onAlternar }: { item: ItemHistorico; aberto: boolean; onAlternar: () => void }) {
  let assunto: string, decisao: string, lobby: { nome: string; pista: string; horario_largada: string }, lobbyId: string, motivo: string;
  let quem;
  if (item.tipo === 'contestacao') {
    const c = item.dado;
    assunto = NOME_TIPO_CONTESTACAO[c.tipo];
    decisao = NOME_ESTADO_CONTESTACAO[c.estado];
    lobby = c.corrida.lobby;
    lobbyId = c.corrida.lobby_id;
    quem = <span>{c.piloto.psn_id}</span>;
    motivo = c.motivo;
  } else {
    const k = item.dado;
    assunto = NOME_TIPO_INCIDENTE[k.tipo];
    decisao = textoDaDecisao(k);
    lobby = k.lobby;
    lobbyId = k.lobby_id;
    quem = <><span>{k.piloto.psn_id}</span><span className="cm-seta" aria-label="contra">→</span><span>{k.apontado.psn_id}</span></>;
    motivo = `${k.descricao}${k.volta ? ` · ${k.volta}` : ''}`;
  }

  return (
    <li className={`cm-item${aberto ? ' aberto' : ''}`} style={{ '--c': COR[item.tipo] } as CSSProperties}>
      <button type="button" className="cm-cab" aria-expanded={aberto} onClick={onAlternar}>
        <span className="cm-tipo">{item.tipo === 'contestacao' ? 'Contestação' : 'Incidente'} · {assunto}</span>
        <span className="cm-prazo">{formatarDataHora(item.em)}</span>
        <span className="cm-lobby"><b>{lobby.nome}</b> · {lobby.pista} · {formatarDataHora(lobby.horario_largada)}</span>
        <span className="cm-quem">{quem}</span>
        <span className="cm-motivo">“{motivo}”</span>
        <span className="cm-veredito"><b>{decisao}</b> · por {quemDecidiu(item)}</span>
      </button>
      {aberto && (
        <div className="cm-corpo">
          <div className="cm-decisao">
            {item.dado.resposta && (
              <>
                <span className="rotulo-linha">Resposta ao piloto</span>
                <p className="pequeno">{item.dado.resposta}</p>
              </>
            )}
            {item.tipo === 'contestacao' ? <ProvasContestacao c={item.dado} /> : (
              <>
                <span className="rotulo-linha">Prova</span>
                <ProvaIncidente k={item.dado} />
                {item.dado.decisao_origem === 'votacao' && <VotosDoIncidente incidenteId={item.id} />}
              </>
            )}
            <Link to={`/lobby/${lobbyId}`} className="link-botao">Abrir o lobby</Link>
          </div>
          <RegistroLobby lobbyId={lobbyId} />
        </div>
      )}
    </li>
  );
}

/** Prints e resultado de hoje da corrida contestada (já com a correção, se houve), carregados ao abrir. */
function ProvasContestacao({ c }: { c: ContestacaoDecidida }) {
  const provas = useDados(async () => {
    const [prints, resultado] = await Promise.all([
      carregarPrints(c.corrida.lobby_id),
      supabase.from('resultado_corrida').select('*').eq('corrida_id', c.corrida_id),
    ]);
    return { prints, resultado: dados(resultado) as ResultadoCorrida[] };
  }, [c.id]);
  if (provas.carregando && !provas.dados) return <Carregando />;
  if (provas.erro) return <Erro>{provas.erro}</Erro>;
  if (!provas.dados) return null;
  const prints = provas.dados.prints;
  return (
    <div className="lado-a-lado">
      <div>
        <span className="rotulo-linha">Print</span>
        {prints.length === 0
          ? <p className="pequeno fraco">Sem print (apagado depois de 30 dias ou publicado por comissário).</p>
          : <PrintsResultado lobbyId={c.corrida.lobby_id} prints={prints} />}
      </div>
      <div>
        <span className="rotulo-linha">Resultado de hoje</span>
        <ol className="resultado-compacto">
          {ordenarResultado(provas.dados.resultado.map((r) => ({
            pilotoId: r.piloto_id, nome: r.nome_informado, nomeOriginal: r.nome_informado,
            posicao: r.posicao, status: r.status, melhorVoltaMs: r.melhor_volta_ms,
          }))).map((r) => (
            <li key={`${r.pilotoId}-${r.nome}`} className={r.pilotoId === c.piloto_id ? 'eu' : undefined}>
              <b>{r.status === 'FIN' ? `${r.posicao}º` : r.status}</b> {r.nome}
            </li>
          ))}
        </ol>
      </div>
    </div>
  );
}
