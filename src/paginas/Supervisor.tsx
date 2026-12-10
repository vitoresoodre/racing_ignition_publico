import { Fragment, useEffect, useState, type CSSProperties, type ReactNode } from 'react';
import { Link, useLocation, useNavigate, useSearchParams } from 'react-router-dom';
import { PuxarParaAtualizar } from '../componentes/PuxarParaAtualizar';
import { ordenarResultado } from '@shared/csv.ts';
import { dados, processarFilaPi, rpc, supabase } from '../lib/supabase';
import { ehAdministrador, ehSupervisor, usePodeIncidente, useSessao } from '../lib/sessao';
import { temPrioridadeNaFila, type Plano } from '../lib/planos';
import { useAcao, useDados } from '../lib/usarDados';
import { formatarDataHora, formatarHora, NOME_TIPO_CONTESTACAO } from '../lib/formato';
import { carregarPrints } from '../lib/prints';
import { NOME_TIPO_INCIDENTE } from '../lib/incidentes';
import {
  alteracoesDaCorrida, casaBusca, NOME_TIPO_ITEM, ordenarFila, textoAlteracao, textoDoPrazo, venceEm,
  type EdicaoResultado, type ItemFila, type TipoItemFila,
} from '../lib/painelComissario';
import { carregarFins } from '../lib/agenda';
import type { Contestacao, Corrida, LobbyStatus, ResultadoCorrida } from '../lib/tipos';
import { BotaoConfirmar, Carregando, Erro, SeloPlano } from '../componentes/comuns';
import { PrintsResultado } from '../componentes/PrintsResultado';
import { carregarIncidentesAbertos, DecisaoIncidente, type IncidenteCompleto } from '../componentes/IncidentesComissario';
import { SuspensaoPerfil } from '../componentes/SuspensaoPerfil';
import { RegistroLobby } from '../componentes/RegistroLobby';
import { AbaHistorico } from '../componentes/HistoricoComissario';

/**
 * Painel do comissário (seção 50, redesenho de 15/10): resumo com 4 números, abas placar
 * (A decidir · Publicadas · Histórico · Conduta), fila única. Desde 11/11 (seção 20.4f), tocar num
 * cartão abre a tela só daquele caso (`?item=tipo:id`), com o relato inteiro e a decisão.
 * As regras são as de antes (seções 20.4, 26.2, 26.9, 26.11 e 29.2c); só a tela mudou.
 */

type CorridaComLobby = Corrida & {
  lobby: {
    id: string; nome: string; pista: string; horario_largada: string; encerrado_em: string | null;
    host_id: string; host: { psn_id: string } | null;
  };
};
/** Linha da planilha da aba Publicadas: a corrida, o término e as alterações (seção 50.3a). */
type Publicada = CorridaComLobby & { termino: string | null; terminoEstimado: boolean; alteracoes: EdicaoResultado[] };
type ContestacaoCompleta = Contestacao & {
  piloto: { psn_id: string; plano?: Plano; plano_ate?: string | null };
  corrida: { id: string; lobby_id: string; publicado_em: string; lobby: { nome: string; pista: string } };
};
type SemResultado = LobbyStatus & { host_psn: string | null };
type SuspensaoAtiva = { id: string; piloto_id: string; fim: string; motivo: string; automatica: boolean; piloto: { psn_id: string } };

type Item =
  | (ItemFila<ContestacaoCompleta> & { tipo: 'contestacao' })
  | (ItemFila<IncidenteCompleto> & { tipo: 'incidente' })
  | (ItemFila<SemResultado> & { tipo: 'sem_resultado' });

type Aba = 'fila' | 'publicadas' | 'historico' | 'conduta';
type Filtro = 'todos' | TipoItemFila;

const COR: Record<TipoItemFila, string> = { contestacao: 'var(--laranja)', incidente: 'var(--vermelho)', sem_resultado: 'var(--amarelo)' };

/** Os números e a fila numa carga só; prints, vídeo e resultado ficam para quando o cartão abre. */
async function carregar() {
  const agora = new Date().toISOString();
  const [pendentes, recentes, contestacoes, incidentes, suspensoes] = await Promise.all([
    supabase.from('lobby_status').select('*').lt('horario_largada', new Date().toISOString()).is('encerrado_em', null).not('estado', 'in', '(cancelado,publicado)').eq('status', 'com_supervisor').order('horario_largada'),
    supabase.from('corrida').select('*, lobby:lobby_id(id, nome, pista, horario_largada, encerrado_em, host_id, host:host_id(psn_id))')
      .order('ordem', { ascending: false }).limit(30),
    supabase.from('contestacao')
      .select('*, piloto:piloto_id(psn_id, plano, plano_ate), corrida:corrida_id(id, lobby_id, publicado_em, lobby:lobby_id(nome, pista))')
      .eq('estado', 'aberta').order('criada_em'),
    carregarIncidentesAbertos(),
    supabase.from('suspensao').select('id, piloto_id, fim, motivo, automatica, piloto:piloto_id(psn_id)')
      .is('cancelada_em', null).lte('inicio', agora).gt('fim', agora).order('fim'),
  ]);
  const semResultado = dados(pendentes) as LobbyStatus[];
  const hostIds = [...new Set(semResultado.map((l) => l.host_id))];
  const hosts = hostIds.length
    ? dados(await supabase.from('piloto').select('id, psn_id').in('id', hostIds)) as { id: string; psn_id: string }[]
    : [];
  return {
    recentes: await carregarPublicadas(dados(recentes) as unknown as CorridaComLobby[]),
    semResultado: semResultado.map((l) => ({ ...l, host_psn: hosts.find((h) => h.id === l.host_id)?.psn_id ?? null })) as SemResultado[],
    contestacoes: dados(contestacoes) as unknown as ContestacaoCompleta[],
    incidentes,
    suspensoes: dados(suspensoes) as unknown as SuspensaoAtiva[],
    em: Date.now(),
  };
}

/**
 * Planilha da aba Publicadas (seção 50.3a): término (o encerramento do lobby ou, sem ele, o fim
 * estimado da Agenda) e quem alterou o resultado, pelo registro de edições que o banco já guarda.
 */
async function carregarPublicadas(corridas: CorridaComLobby[]): Promise<Publicada[]> {
  if (!corridas.length) return [];
  type Linha = { corrida_id: string; acao: EdicaoResultado['acao']; feito_em: string; usuario_id: string; usuario: { psn_id: string } | null };
  const [log, fins] = await Promise.all([
    supabase.from('log_edicao_resultado').select('corrida_id, acao, feito_em, usuario_id, usuario:usuario_id(psn_id)')
      .in('corrida_id', corridas.map((c) => c.id)),
    carregarFins(corridas.filter((c) => !c.lobby.encerrado_em).map((c) => c.lobby.id)).catch(() => ({} as Record<string, string>)),
  ]);
  const linhas = dados(log) as unknown as Linha[];
  return corridas.map((c) => ({
    ...c,
    termino: c.lobby.encerrado_em ?? fins[c.lobby.id] ?? null,
    terminoEstimado: !c.lobby.encerrado_em,
    alteracoes: alteracoesDaCorrida(
      linhas.filter((l) => l.corrida_id === c.id).map((l) => ({
        acao: l.acao, feitoEm: l.feito_em, usuarioId: l.usuario_id, usuario: l.usuario?.psn_id ?? 'conta excluída',
      })),
      c.lobby.host_id,
    ),
  }));
}

/** "17/10 às 22:00" */
function diaEHora(iso: string): string {
  return `${new Date(iso).toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' })} às ${formatarHora(iso)}`;
}

export function Supervisor() {
  const { piloto, parametros } = useSessao();
  const podeIncidente = usePodeIncidente();
  const { dados: d, erro, carregando, recarregar } = useDados(carregar, []);
  const [aba, setAba] = useState<Aba>('fila');
  const [filtro, setFiltro] = useState<Filtro>('todos');
  const [busca, setBusca] = useSearchParams();
  const local = useLocation();
  const navegar = useNavigate();
  const itemAberto = busca.get('item');
  const [agora, setAgora] = useState(Date.now());
  useEffect(() => {
    const t = setInterval(() => setAgora(Date.now()), 30000);
    return () => clearInterval(t);
  }, []);

  if (!ehSupervisor(piloto)) return <Erro>Esta página é só para comissários.</Erro>;
  if (carregando && !d) return <Carregando />;
  if (erro && !d) return <Erro>{erro}</Erro>;
  if (!d) return null;

  // O incidente (e a suspensão, que vem com ele) só aparece com o módulo liberado para quem vê,
  // ou se já houver algo aberto (seção 26.6).
  const mostraIncidente = podeIncidente || d.incidentes.length > 0;
  const mostraConduta = podeIncidente || d.suspensoes.length > 0;
  // Elite e Líder primeiro (seção 29.2c): só com as cotas ligadas; o administrador já vê assim.
  const comPrioridade = parametros.moduloPlanos || ehAdministrador(piloto);
  const prazos = { contestacaoPrazoHoras: parametros.contestacaoPrazoHoras, cancelamentoAutoDias: parametros.cancelamentoAutoDias };

  const fila = ordenarFila<unknown>([
    ...d.contestacoes.map((c): Item => ({
      tipo: 'contestacao', id: c.id, dado: c, prioritario: temPrioridadeNaFila(c.piloto),
      vence: venceEm('contestacao', c.corrida.publicado_em, prazos), desde: new Date(c.criada_em).getTime(),
    })),
    ...(mostraIncidente ? d.incidentes : []).map((k): Item => ({
      tipo: 'incidente', id: k.id, dado: k, prioritario: temPrioridadeNaFila(k.piloto),
      vence: venceEm('incidente', k.criada_em, prazos), desde: new Date(k.criada_em).getTime(),
    })),
    ...d.semResultado.map((l): Item => ({
      tipo: 'sem_resultado', id: l.id, dado: l, prioritario: false,
      vence: venceEm('sem_resultado', l.horario_largada, prazos), desde: new Date(l.horario_largada).getTime(),
    })),
  ], comPrioridade) as Item[];
  const conta = (t: TipoItemFila) => fila.filter((i) => i.tipo === t).length;
  const visiveis = fila.filter((i) => filtro === 'todos' || i.tipo === filtro);
  const minutos = Math.floor((agora - d.em) / 60000);
  const atualizado = minutos < 1 ? 'atualizado agora' : `atualizado há ${minutos} min`;

  const irPara = (f: Filtro) => { setAba('fila'); setFiltro(f); };
  // A tela do caso entra no histórico do navegador: o "voltar" do aparelho volta para a fila.
  const abrir = (chave: string) => setBusca({ item: chave });
  const fechar = () => (local.key !== 'default' ? navegar(-1) : setBusca({}, { replace: true }));
  const decidido = () => { fechar(); recarregar(true); };

  if (itemAberto) {
    const item = fila.find((i) => `${i.tipo}:${i.id}` === itemAberto);
    return (
      <div className="cm">
        <button type="button" className="botao secundario cm-voltar" onClick={fechar}>← Voltar para a fila</button>
        {item ? (
          <TelaCaso key={itemAberto} item={item} agora={agora} onDecidido={decidido} />
        ) : (
          <div className="cm-vazio">
            <b>Este caso não está mais pendente</b>
            Outro comissário já decidiu (ou o prazo acabou). A decisão fica na aba Histórico.
          </div>
        )}
      </div>
    );
  }

  const resumo: [TipoItemFila | 'suspensos', string, number, string][] = [
    ['contestacao', 'Contestações', conta('contestacao'), COR.contestacao],
    ...(mostraIncidente ? [['incidente', 'Incidentes', conta('incidente'), COR.incidente] as [TipoItemFila, string, number, string]] : []),
    ['sem_resultado', 'Sem result.', conta('sem_resultado'), COR.sem_resultado],
    ...(mostraConduta ? [['suspensos', 'Suspensos', d.suspensoes.length, 'var(--roxo)'] as ['suspensos', string, number, string]] : []),
  ];

  return (
    <div className="cm">
      <PuxarParaAtualizar aoAtualizar={() => recarregar(true)} />
      <div>
        <h1>Painel do comissário</h1>
        <p className="cm-sub">
          {fila.length === 0 ? 'Nada para decidir' : `${fila.length} ${fila.length === 1 ? 'item' : 'itens'} para decidir`} · {atualizado}
        </p>
      </div>

      <div className="cm-resumo" style={{ gridTemplateColumns: `repeat(${resumo.length}, 1fr)` }}>
        {resumo.map(([chave, rotulo, n, cor]) => (
          <button key={chave} type="button" className={n > 0 ? 'tem' : undefined} style={{ '--c': cor } as CSSProperties}
            onClick={() => (chave === 'suspensos' ? setAba('conduta') : irPara(chave))}>
            <b>{n}</b><small>{rotulo}</small>
          </button>
        ))}
      </div>

      <div className="rk-abas mc-abas cm-abas" role="group" aria-label="Aba">
        <button type="button" aria-pressed={aba === 'fila'} onClick={() => setAba('fila')}>
          <span className="aba">A decidir<small>{fila.length} {fila.length === 1 ? 'item' : 'itens'}</small></span>
        </button>
        <button type="button" aria-pressed={aba === 'publicadas'} onClick={() => setAba('publicadas')}>
          <span className="aba">Publicadas<small>últimas 30</small></span>
        </button>
        <button type="button" aria-pressed={aba === 'historico'} onClick={() => setAba('historico')}>
          <span className="aba">Histórico<small>decididos</small></span>
        </button>
        {mostraConduta && (
          <button type="button" aria-pressed={aba === 'conduta'} onClick={() => setAba('conduta')}>
            <span className="aba">Conduta<small>{d.suspensoes.length} {d.suspensoes.length === 1 ? 'suspenso' : 'suspensos'}</small></span>
          </button>
        )}
      </div>

      {erro && <Erro>{erro}</Erro>}

      {aba === 'fila' && (
        <>
          <div className="rk-chips cm-chips" role="group" aria-label="Filtrar">
            {([['todos', 'Tudo'], ['contestacao', 'Contestações'], ...(mostraIncidente ? [['incidente', 'Incidentes']] : []), ['sem_resultado', 'Sem resultado']] as [Filtro, string][])
              .map(([f, rotulo]) => (
                <button key={f} type="button" aria-pressed={filtro === f} onClick={() => setFiltro(f)}
                  style={f === 'todos' ? undefined : { '--c': COR[f] } as CSSProperties}>
                  {f !== 'todos' && <i aria-hidden />}{rotulo} · {f === 'todos' ? fila.length : conta(f)}
                </button>
              ))}
          </div>
          {visiveis.length === 0 ? (
            <div className="cm-vazio"><b>Tudo em dia</b>Nada para decidir aqui.</div>
          ) : (
            <ul className="cm-fila">
              {visiveis.map((i) => {
                const chave = `${i.tipo}:${i.id}`;
                return (
                  <CartaoFila key={chave} item={i} agora={agora} onAbrir={() => abrir(chave)} />
                );
              })}
            </ul>
          )}
          <small className="cm-dica">
            Mais urgente primeiro.{comPrioridade && ' Com as cotas ligadas, Elite e Líder passam na frente.'}
          </small>
        </>
      )}

      {aba === 'publicadas' && <AbaPublicadas recentes={d.recentes} onMudou={() => recarregar(true)} />}

      {aba === 'historico' && <AbaHistorico />}

      {aba === 'conduta' && mostraConduta && (
        <AbaConduta suspensoes={d.suspensoes} podeSuspender={podeIncidente} onMudou={() => recarregar(true)} />
      )}
    </div>
  );
}

/** Tipo e assunto, lobby, quem abriu e o motivo de um caso da fila. */
function resumoDoCaso(item: Item, prazoResultadoHoras: number): { assunto: string; lobby: { nome: string; pista: string }; quem: ReactNode; motivo: string; desde: string } {
  if (item.tipo === 'contestacao') {
    const c = item.dado;
    return {
      assunto: NOME_TIPO_CONTESTACAO[c.tipo], lobby: c.corrida.lobby, motivo: c.motivo, desde: c.criada_em,
      quem: <><span>{c.piloto.psn_id}</span><SeloPlano piloto={c.piloto} /></>,
    };
  }
  if (item.tipo === 'incidente') {
    const k = item.dado;
    return {
      assunto: NOME_TIPO_INCIDENTE[k.tipo], lobby: k.lobby, motivo: `${k.descricao}${k.volta ? ` · ${k.volta}` : ''}`, desde: k.criada_em,
      quem: <><span>{k.piloto.psn_id}</span><SeloPlano piloto={k.piloto} /><span className="cm-seta" aria-label="contra">→</span><span>{k.apontado.psn_id}</span></>,
    };
  }
  const l = item.dado;
  return {
    assunto: `${l.inscritos} ${l.inscritos === 1 ? 'piloto' : 'pilotos'} no grid`, lobby: l, desde: l.horario_largada,
    quem: <span>Host: {l.host_psn ?? '—'}</span>,
    motivo: `O host não publicou o resultado no prazo de ${prazoResultadoHoras} h.`,
  };
}

/** Um cartão da fila: tipo e assunto, prazo, lobby, quem abriu e o começo do motivo; tocar abre a tela do caso. */
function CartaoFila({ item, agora, onAbrir }: { item: Item; agora: number; onAbrir: () => void }) {
  const { parametros } = useSessao();
  const prazo = textoDoPrazo(item, agora);
  const { assunto, lobby, quem, motivo } = resumoDoCaso(item, parametros.prazoResultadoHoras);
  return (
    <li className="cm-item" style={{ '--c': COR[item.tipo] } as CSSProperties}>
      <button type="button" className="cm-cab" onClick={onAbrir}>
        <span className="cm-tipo">{NOME_TIPO_ITEM[item.tipo]} · {assunto}</span>
        <span className={`cm-prazo${prazo.urgente ? ' urgente' : ''}`}>{prazo.texto}</span>
        <span className="cm-lobby"><b>{lobby.nome}</b> · {lobby.pista}</span>
        <span className="cm-quem">{quem}</span>
        <span className="cm-motivo">“{motivo}”</span>
      </button>
    </li>
  );
}

/**
 * A tela de um caso só (seção 20.4f): o relato inteiro, sem corte, em cima; embaixo a decisão
 * (a mesma de antes) e o registro do lobby.
 */
function TelaCaso({ item, agora, onDecidido }: { item: Item; agora: number; onDecidido: () => void }) {
  const { parametros } = useSessao();
  const prazo = textoDoPrazo(item, agora);
  const { assunto, lobby, quem, motivo, desde } = resumoDoCaso(item, parametros.prazoResultadoHoras);
  const rotuloRelato = item.tipo === 'contestacao' ? 'O que o piloto contestou' : item.tipo === 'incidente' ? 'O que o piloto relatou' : 'Situação';
  return (
    <article className="cm-caso" style={{ '--c': COR[item.tipo] } as CSSProperties}>
      <header className="cm-caso-cab">
        <span className="cm-tipo">{NOME_TIPO_ITEM[item.tipo]} · {assunto}</span>
        <span className={`cm-prazo${prazo.urgente ? ' urgente' : ''}`}>{prazo.texto}</span>
        <h1>{lobby.nome}</h1>
        <span className="cm-lobby">{lobby.pista}</span>
        <span className="cm-quem">{quem}</span>
        <small className="muito-fraco">{item.tipo === 'sem_resultado' ? 'Largada' : 'Aberto'} em {formatarDataHora(desde)}</small>
      </header>
      <section className="cm-relato">
        <span className="rotulo-linha">{rotuloRelato}</span>
        <p>{motivo}</p>
      </section>
      <div className="cm-corpo">
        {item.tipo === 'contestacao' && <DecisaoContestacao c={item.dado} onDecidida={onDecidido} />}
        {item.tipo === 'incidente' && <DecisaoIncidente k={item.dado} onDecidido={onDecidido} />}
        {item.tipo === 'sem_resultado' && <DecisaoSemResultado item={item} onDecidido={onDecidido} />}
        <RegistroLobby lobbyId={item.tipo === 'contestacao' ? item.dado.corrida.lobby_id : item.tipo === 'incidente' ? item.dado.lobby_id : item.id} />
      </div>
    </article>
  );
}

/** Lobby sem resultado: publicar ou, se a corrida não aconteceu, invalidar (seção 20.4b). */
function DecisaoSemResultado({ item, onDecidido }: { item: ItemFila<SemResultado>; onDecidido: () => void }) {
  const { parametros } = useSessao();
  const [motivo, setMotivo] = useState('');
  const acao = useAcao();

  const invalidar = async () => {
    if (await acao.executar(() => rpc('invalidar_lobby', { p_lobby: item.id, p_motivo: motivo }))) onDecidido();
  };

  return (
    <div className="cm-decisao">
      <small className="muito-fraco">
        O resultado fica com os comissários. Com {parametros.cancelamentoAutoDias} dias da largada sem resultado, a corrida é cancelada
        sozinha ({formatarDataHora(new Date(item.vence).toISOString())}).
      </small>
      <div className="linha-acoes">
        <Link to={`/lobby/${item.id}/resultado`} className="botao">Publicar o resultado</Link>
        <Link to={`/lobby/${item.id}`} className="botao secundario">Ver o lobby</Link>
      </div>
      <label className="campo">
        <span>Não aconteceu? Motivo da invalidação</span>
        <textarea value={motivo} maxLength={200} rows={2}
          onChange={(e) => setMotivo(e.target.value)} placeholder="Ex.: a corrida não foi realizada." />
      </label>
      {acao.erro && <Erro>{acao.erro}</Erro>}
      <BotaoConfirmar classe="botao perigo" confirmar="Invalidar mesmo" desabilitado={acao.enviando || !motivo.trim()} onConfirmar={invalidar}>
        Invalidar o lobby
      </BotaoConfirmar>
      <small className="muito-fraco">Cancela o lobby sem mexer no PI de ninguém (sem DNS, sem falta). O grid e o host recebem o aviso com o motivo.</small>
    </div>
  );
}

/** Prints e resultado da corrida contestada, carregados ao abrir. */
async function carregarProvas(c: ContestacaoCompleta) {
  const [prints, resultado] = await Promise.all([
    carregarPrints(c.corrida.lobby_id),
    supabase.from('resultado_corrida').select('*').eq('corrida_id', c.corrida_id),
  ]);
  return { prints, resultado: dados(resultado) as ResultadoCorrida[] };
}

/** A decisão de uma contestação (seção 20.4): prints e resultado lado a lado, resposta, manter ou corrigir. */
function DecisaoContestacao({ c, onDecidida }: { c: ContestacaoCompleta; onDecidida: () => void }) {
  const { parametros } = useSessao();
  const [resposta, setResposta] = useState('');
  const provas = useDados(() => carregarProvas(c), [c.id]);
  const acao = useAcao();

  const manter = async () => {
    if (await acao.executar(() => rpc('decidir_contestacao', { p_contestacao: c.id, p_estado: 'mantida', p_resposta: resposta }))) onDecidida();
  };

  return (
    <div className="cm-decisao">
      {provas.carregando && !provas.dados ? <Carregando /> : provas.erro ? <Erro>{provas.erro}</Erro> : provas.dados && (
        <div className="lado-a-lado">
          <div>
            <span className="rotulo-linha">Print</span>
            {provas.dados.prints.every((p) => p.tipo === 'classificacao')
              ? <p className="pequeno fraco">Sem print (publicado por comissário).</p>
              : <PrintsResultado lobbyId={c.corrida.lobby_id} prints={provas.dados.prints.filter((p) => p.tipo !== 'classificacao')} />}
            {provas.dados.prints.some((p) => p.tipo === 'classificacao') && (
              <>
                <span className="rotulo-linha">Print da classificação</span>
                <PrintsResultado lobbyId={c.corrida.lobby_id} prints={provas.dados.prints.filter((p) => p.tipo === 'classificacao')} />
              </>
            )}
          </div>
          <div>
            <span className="rotulo-linha">Resultado publicado</span>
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
      )}

      <label className="campo">
        <span>Resposta ao piloto</span>
        <textarea value={resposta} maxLength={parametros.contestacaoTextoMax} rows={2}
          onChange={(e) => setResposta(e.target.value)} placeholder="Ex.: o print mostra a ordem publicada." />
      </label>
      {acao.erro && <Erro>{acao.erro}</Erro>}
      <div className="linha-acoes">
        <button type="button" className="botao secundario" disabled={acao.enviando || !resposta.trim()} onClick={manter}>Manter o resultado</button>
        <Link to={`/lobby/${c.corrida.lobby_id}/resultado?contestacao=${c.id}`} className="botao">Corrigir o resultado</Link>
      </div>
      <small className="muito-fraco">Corrigir abre a correção; ao publicar, o PI é refeito e as contestações abertas desta corrida fecham com a sua resposta.</small>
    </div>
  );
}

function etiquetaDaCorrida(c: Corrida): { texto: string; classe: string } {
  if (c.tipo_mudado_por_supervisor) return { texto: 'Anulada pelo comissário', classe: 'anulada' };
  if (c.tipo_final === 'competitiva') return { texto: 'Competitiva', classe: 'comp' };
  return { texto: c.modo_pi === 'so_dns' ? 'Só DNS' : 'Amistosa', classe: '' };
}

/**
 * Aba Publicadas: busca, filtro "Alteradas" e as últimas 30 numa planilha (seção 50.3a): lobby, host,
 * largada, término, publicação, tipo e quem alterou o resultado. O "⋯" de cada linha abre Corrigir e,
 * quando cabe, Mudar para amistosa.
 */
function AbaPublicadas({ recentes, onMudou }: { recentes: Publicada[]; onMudou: () => void }) {
  const [busca, setBusca] = useState('');
  const [soAlteradas, setSoAlteradas] = useState(false);
  const [menu, setMenu] = useState<string | null>(null);
  const acao = useAcao();
  const alteradas = recentes.filter((c) => c.alteracoes.length > 0).length;
  const lista = recentes.filter((c) => (!soAlteradas || c.alteracoes.length > 0)
    && casaBusca(busca, c.lobby.nome, c.lobby.pista, c.lobby.host?.psn_id, ...c.alteracoes.map((a) => a.usuario)));

  const mudar = async (id: string) => {
    if (await acao.executar(async () => { await rpc('mudar_para_amistosa', { p_corrida: id }); await processarFilaPi(); })) {
      setMenu(null);
      onMudou();
    }
  };

  return (
    <>
      <div className="rk-busca">
        <svg viewBox="0 0 24 24" aria-hidden><circle cx="11" cy="11" r="6" /><path d="M20 20l-4.5-4.5" /></svg>
        <input type="search" placeholder="Buscar lobby, pista, host ou comissário" aria-label="Buscar lobby, pista, host ou comissário"
          autoComplete="off" value={busca} onChange={(e) => setBusca(e.target.value)} />
      </div>
      <div className="cm-filtros-pub" role="group" aria-label="Filtro">
        <button type="button" aria-pressed={!soAlteradas} onClick={() => setSoAlteradas(false)}>Todas · {recentes.length}</button>
        <button type="button" aria-pressed={soAlteradas} onClick={() => setSoAlteradas(true)}>Alteradas · {alteradas}</button>
      </div>
      {acao.erro && <Erro>{acao.erro}</Erro>}
      {lista.length === 0 ? (
        <p className="fraco">{busca.trim() || soAlteradas ? 'Nenhuma corrida com esse filtro.' : 'Nenhuma corrida publicada.'}</p>
      ) : (
        <div className="cm-planilha-caixa">
          <table className="cm-planilha">
            <thead>
              <tr>
                <th>Lobby</th><th>Host</th><th>Largada</th><th>Término</th><th>Publicada</th><th>Tipo</th><th>Alterações</th>
                <th aria-label="Ações" />
              </tr>
            </thead>
            <tbody>
              {lista.map((c) => {
                const etq = etiquetaDaCorrida(c);
                const podeMudar = !c.tipo_mudado_por_supervisor && c.modo_pi !== 'nenhum';
                return (
                  <Fragment key={c.id}>
                    <tr className={c.alteracoes.length ? 'alterada' : undefined}>
                      <td>
                        <Link to={`/lobby/${c.lobby.id}`} className="cm-nome">{c.lobby.nome}</Link>
                        <small>{c.lobby.pista}</small>
                      </td>
                      <td>{c.lobby.host?.psn_id ?? '—'}</td>
                      <td>{formatarDataHora(c.lobby.horario_largada)}</td>
                      <td title={c.terminoEstimado ? 'Fim estimado (qualificação + corrida + margem)' : 'Hora em que o lobby encerrou'}>
                        {c.termino ? `${c.terminoEstimado ? '≈ ' : ''}${formatarDataHora(c.termino)}` : '—'}
                      </td>
                      <td>{formatarDataHora(c.publicado_em)}</td>
                      <td><span className={`cm-etq ${etq.classe}`}>{etq.texto}</span></td>
                      <td>
                        {c.alteracoes.length === 0 ? <span className="muito-fraco">—</span> : (
                          <ul className="cm-alteracoes">
                            {c.alteracoes.map((a) => (
                              <li key={`${a.feitoEm}-${a.usuarioId}-${a.acao}`}>
                                <b>{textoAlteracao(a, c.lobby.host_id)}</b>
                                <small>{formatarDataHora(a.feitoEm)}</small>
                              </li>
                            ))}
                          </ul>
                        )}
                      </td>
                      <td>
                        <button type="button" className="cm-mais" aria-label={`Ações de ${c.lobby.nome}`} aria-expanded={menu === c.id}
                          onClick={() => setMenu(menu === c.id ? null : c.id)}>⋯</button>
                      </td>
                    </tr>
                    {menu === c.id && (
                      <tr className="cm-planilha-menu">
                        <td colSpan={8}>
                          <div className="linha-acoes">
                            <Link to={`/lobby/${c.lobby.id}/resultado`} className="botao secundario pequeno">Corrigir</Link>
                            {podeMudar && (
                              <BotaoConfirmar classe="botao perigo pequeno" desabilitado={acao.enviando}
                                confirmar="Anular o efeito no PI" onConfirmar={() => mudar(c.id)}>
                                Mudar para amistosa
                              </BotaoConfirmar>
                            )}
                          </div>
                        </td>
                      </tr>
                    )}
                  </Fragment>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
      <small className="cm-dica">
        "≈" é o fim estimado (qualificação + corrida + margem); sem ele, a hora em que o lobby encerrou. Alterações: correções,
        mudança para amistosa e publicação feita por quem não é o host. "Mudar para amistosa" anula o efeito no PI e pede confirmação.
      </small>
    </>
  );
}

type PilotoAchado = { id: string; psn_id: string; papel: string };

/** Aba Conduta: suspensões ativas e "Suspender um piloto" pela busca do ID da PSN (seção 26.11). */
function AbaConduta({ suspensoes, podeSuspender, onMudou }: { suspensoes: SuspensaoAtiva[]; podeSuspender: boolean; onMudou: () => void }) {
  const { piloto: eu } = useSessao();
  const acao = useAcao();
  const [busca, setBusca] = useState('');
  const [achados, setAchados] = useState<PilotoAchado[] | null>(null);
  const [escolhido, setEscolhido] = useState<PilotoAchado | null>(null);

  useEffect(() => {
    const termo = busca.trim();
    if (termo.length < 2) { setAchados(null); return; }
    let vivo = true;
    const t = setTimeout(async () => {
      // "Contém", sem diferenciar maiúsculas; % e _ do texto valem como letras.
      const padrao = `%${termo.replace(/[\\%_]/g, (x) => `\\${x}`)}%`;
      const r = await supabase.from('piloto').select('id, psn_id, papel').ilike('psn_id', padrao).order('psn_id').limit(8);
      if (vivo) setAchados(r.error ? [] : r.data as PilotoAchado[]);
    }, 250);
    return () => { vivo = false; clearTimeout(t); };
  }, [busca]);

  const cancelar = async (id: string) => {
    if (await acao.executar(() => rpc('cancelar_suspensao', { p_suspensao: id }))) onMudou();
  };
  const suspensaoDe = (id: string) => {
    const s = suspensoes.filter((x) => x.piloto_id === id).sort((a, b) => b.fim.localeCompare(a.fim))[0];
    return s ? { id: s.id, fim: s.fim, motivo: s.motivo, automatica: s.automatica } : null;
  };

  return (
    <>
      <h2 className="cm-rotulo">Suspensões ativas</h2>
      {acao.erro && <Erro>{acao.erro}</Erro>}
      {suspensoes.length === 0 ? <p className="fraco">Ninguém suspenso agora.</p> : (
        <ul className="cm-lista">
          {suspensoes.map((s) => (
            <li key={s.id}>
              <Link to={`/piloto/${s.piloto_id}`} className="cm-nome">{s.piloto.psn_id}</Link>
              <span className={`cm-etq ${s.automatica ? 'anulada' : 'roxo'}`}>{s.automatica ? 'Automática' : 'Comissário'}</span>
              <small>{s.motivo} · até {diaEHora(s.fim)}</small>
              {ehAdministrador(eu) && (
                <div className="cm-menu">
                  <BotaoConfirmar classe="link-botao perigo" confirmar="Cancelar mesmo" desabilitado={acao.enviando} onConfirmar={() => cancelar(s.id)}>
                    Cancelar suspensão
                  </BotaoConfirmar>
                </div>
              )}
            </li>
          ))}
        </ul>
      )}

      {podeSuspender && (
        <>
          <h2 className="cm-rotulo">Suspender um piloto</h2>
          {escolhido ? (
            <div className="pilha">
              <p className="pequeno" style={{ margin: 0 }}>
                <b>{escolhido.psn_id}</b> · <Link to={`/piloto/${escolhido.id}`} className="link-botao">ver o perfil</Link>
              </p>
              <SuspensaoPerfil key={escolhido.id} pilotoId={escolhido.id} psnId={escolhido.psn_id} suspensao={suspensaoDe(escolhido.id)}
                souEu={escolhido.id === eu?.id} papelDoPiloto={escolhido.papel} abrirJa
                onVoltar={() => setEscolhido(null)} onMudou={onMudou} />
              {suspensaoDe(escolhido.id) && (
                <button type="button" className="link-botao" onClick={() => setEscolhido(null)}>Escolher outro piloto</button>
              )}
            </div>
          ) : (
            <>
              <div className="rk-busca">
                <svg viewBox="0 0 24 24" aria-hidden><circle cx="11" cy="11" r="6" /><path d="M20 20l-4.5-4.5" /></svg>
                <input type="search" placeholder="ID da PSN do piloto" aria-label="ID da PSN do piloto" autoComplete="off"
                  value={busca} onChange={(e) => setBusca(e.target.value)} />
              </div>
              {achados && (achados.length === 0 ? <p className="pequeno fraco">Nenhum piloto com esse ID.</p> : (
                <ul className="cm-lista cm-achados">
                  {achados.map((p) => {
                    // O banco recusa suspender a si mesmo e o administrador: ficam na lista, desligados, com o motivo.
                    const motivo = p.id === eu?.id ? 'você' : p.papel === 'administrador' ? 'administrador' : null;
                    return (
                      <li key={p.id}>
                        <button type="button" className="cm-achado" disabled={!!motivo} onClick={() => setEscolhido(p)}>
                          <b>{p.psn_id}</b>
                          {motivo ? <small>{motivo}</small> : suspensaoDe(p.id) ? <small>suspenso</small> : <span aria-hidden>›</span>}
                        </button>
                      </li>
                    );
                  })}
                </ul>
              ))}
            </>
          )}
        </>
      )}
      <small className="cm-dica">A suspensão impede competitivas pelo prazo escolhido. Só o administrador cancela.</small>
    </>
  );
}
