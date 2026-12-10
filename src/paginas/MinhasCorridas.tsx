import { emAvaliacao } from '../lib/avaliacao';
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { PuxarParaAtualizar } from '../componentes/PuxarParaAtualizar';
import { Link } from 'react-router-dom';
import { formatarVolta } from '@shared/csv.ts';
import { dados, supabase } from '../lib/supabase';
import { semResultadoObrigatorio, useLimiteHistorico, usePodePagar, useSessao, type Parametros } from '../lib/sessao';
import { NOME_PLANO } from '../lib/planos';
import { useDados } from '../lib/usarDados';
import { siglasDosPaddocks } from '../lib/paddock';
import { etapasEntre } from '../lib/campeonato';
import { classeDelta, formatarDataHora, formatarDelta, formatarHora } from '../lib/formato';
import type { ItemHistorico, LobbyStatus, SituacaoInscricao, StatusLobby, TipoCorrida } from '../lib/tipos';
import { Carregando, Erro, Vazio } from '../componentes/comuns';
import { TracadoPista } from '../componentes/TracadoPista';

/**
 * Minhas corridas (seção 23 da especificação): abas estilo placar, resumo do
 * período, cartão "agora" quando há algo a fazer, próximas com o traçado e uma
 * lista só de resultados/encerrados, filtrada no banco e carregada por partes.
 */

type Aba = 'participei' | 'criados';

/** Tamanho de cada parte carregada na lista ("Carregar mais"). */
const POR_PAGINA = 20;
/** O cartão "agora" da aba Participei mostra a próxima corrida se começar dentro dessas horas. */
const AGORA_HORAS = 3;

const EM_ANDAMENTO: StatusLobby[] = ['na_pista', 'aguardando_resultado', 'com_supervisor'];
const PROXIMOS: StatusLobby[] = ['aberto', 'lotado'];
const ENCERRADOS: StatusLobby[] = ['publicado', 'encerrado', 'cancelado'];

const PERIODOS = [
  { rotulo: '30 dias', dias: 30 },
  { rotulo: '3 meses', dias: 90 },
  { rotulo: '12 meses', dias: 365 },
  { rotulo: 'Tudo', dias: null },
] as const;
type Periodo = (typeof PERIODOS)[number]['dias'];
const TIPOS = [
  { rotulo: 'Todas', tipo: null },
  { rotulo: 'Competitivas', tipo: 'competitiva' },
  { rotulo: 'Amistosas', tipo: 'amistosa' },
] as const;
type FiltroTipo = (typeof TIPOS)[number]['tipo'];
interface Filtros { busca: string; periodo: Periodo; tipo: FiltroTipo }
const SEM_FILTRO: Filtros = { busca: '', periodo: null, tipo: null };

const NOME_ESTADO: Partial<Record<StatusLobby, string>> = {
  publicado: 'Publicado', encerrado: 'Encerrado', cancelado: 'Cancelado',
  na_pista: 'Na pista', aguardando_resultado: 'Aguardando resultado', com_supervisor: 'Com os comissários',
};

interface Resumo {
  dias_participei: number;
  dias_criados: number;
  participei: { corridas: number; vitorias?: number; podios?: number; pi?: number; melhor_posicao?: number; melhor_pista?: string | null };
  criados: { criados: number; pilotos: number; media: number | null; cancelados: number };
}

interface Inscrito { situacao: SituacaoInscricao; confirmada: boolean; posicaoFila: number | null; lobby: LobbyStatus }

const desde = (dias: Periodo) => (dias === null ? null : new Date(Date.now() - dias * 86400_000).toISOString());
/** Texto da busca sem os caracteres que a sintaxe de filtro do banco usa. */
const termo = (busca: string) => busca.replace(/[,()*%\\]/g, ' ').trim();

/** Hoje · Amanhã · Ontem · Sáb (até 6 dias) · 12/10 */
function diaCurto(iso: string): string {
  const d = new Date(iso);
  const zero = (x: Date) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
  const dias = Math.round((zero(d) - zero(new Date())) / 86400_000);
  if (dias === 0) return 'Hoje';
  if (dias === 1) return 'Amanhã';
  if (dias === -1) return 'Ontem';
  if (dias > 1 && dias < 7) { const s = d.toLocaleDateString('pt-BR', { weekday: 'short' }).replace('.', ''); return s[0].toUpperCase() + s.slice(1); }
  return d.toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' });
}

/** Começa em 45 min · Começa em 1 h 12 min */
function contagem(iso: string): string {
  const min = Math.max(0, Math.round((new Date(iso).getTime() - Date.now()) / 60000));
  if (min < 1) return 'Começando agora';
  return `Começa em ${min >= 60 ? `${Math.floor(min / 60)} h ${min % 60} min` : `${min} min`}`;
}

const minusculo = (texto: string) => texto.replace(/^(Hoje|Amanhã|Ontem)/, (d) => d.toLowerCase());

/** `comResumo` falso (tela Início): pula os números do período, que só Minhas corridas mostra. */
export async function carregarMinhasCorridas(meuId: string, comResumo = true) {
  const [ativos, inscricoes, resumo] = await Promise.all([
    supabase.from('lobby_status').select('*').eq('host_id', meuId).in('status', [...EM_ANDAMENTO, ...PROXIMOS]).order('horario_largada'),
    supabase.from('inscricao').select('lobby_id, situacao, presenca_confirmada_em, entrou_fila_em').eq('piloto_id', meuId).in('situacao', ['grid', 'fila']),
    comResumo ? supabase.rpc('minhas_corridas_resumo') : Promise.resolve({ data: null, error: null }),
  ]);
  const minhas = dados(inscricoes) as { lobby_id: string; situacao: SituacaoInscricao; presenca_confirmada_em: string | null; entrou_fila_em: string | null }[];
  const ids = minhas.map((i) => i.lobby_id);
  const [lobbies, filas] = ids.length ? await Promise.all([
    supabase.from('lobby_status').select('*').in('id', ids).in('status', [...PROXIMOS, ...EM_ANDAMENTO]),
    supabase.from('inscricao').select('lobby_id, entrou_fila_em').in('lobby_id', ids).eq('situacao', 'fila'),
  ]) : [{ data: [], error: null }, { data: [], error: null }];
  const filaDe = dados(filas) as { lobby_id: string; entrou_fila_em: string | null }[];
  const todos = dados(lobbies) as LobbyStatus[];
  // Próximas: só o que ainda não começou.
  const proximas: Inscrito[] = todos
    .filter((l) => PROXIMOS.includes(l.status) && new Date(l.horario_largada).getTime() > Date.now())
    .map((l) => {
      const i = minhas.find((m) => m.lobby_id === l.id)!;
      const posicaoFila = i.situacao === 'fila'
        ? filaDe.filter((f) => f.lobby_id === l.id && (f.entrou_fila_em ?? '') <= (i.entrou_fila_em ?? '')).length : null;
      return { situacao: i.situacao, confirmada: !!i.presenca_confirmada_em, posicaoFila, lobby: l };
    })
    .sort((a, b) => a.lobby.horario_largada.localeCompare(b.lobby.horario_largada));
  // Aguardando resultado: já começou, sem resultado, e eu estava no grid (a fila já encerrou).
  const aguardando = todos
    .filter((l) => EM_ANDAMENTO.includes(l.status) && minhas.find((m) => m.lobby_id === l.id)!.situacao === 'grid')
    .sort((a, b) => b.horario_largada.localeCompare(a.horario_largada));
  const meusAtivos = dados(ativos) as LobbyStatus[];
  const siglas = await siglasDosPaddocks([...meusAtivos, ...proximas.map((p) => p.lobby), ...aguardando].map((l) => l.paddock_id));
  // Etapas de campeonato (seção 38): amistosas com resultado obrigatório.
  const etapas = await etapasEntre([...meusAtivos, ...aguardando].filter((l) => l.paddock_id).map((l) => l.id)).catch(() => new Set<string>());
  return { ativos: meusAtivos, proximas, aguardando, resumo: dados(resumo) as Resumo, siglas, etapas };
}

type DadosCorridas = Awaited<ReturnType<typeof carregarMinhasCorridas>>;

/**
 * O que pede atenção agora: os lobbies meus esperando o host (resultado, ou encerrar quando
 * não há prazo) e a próxima corrida em que estou no grid, se começar nas próximas horas.
 * A tela Início usa o mesmo cálculo para o cartão "agora" e o contador de pendências.
 */
export function agoraDasCorridas(d: DadosCorridas, parametros: Parametros) {
  const semPrazo = (l: LobbyStatus) => semResultadoObrigatorio(l, parametros, d.etapas.has(l.id));
  const esperandoHost = d.ativos.filter((l) => (semPrazo(l) ? l.status === 'na_pista' : l.status === 'aguardando_resultado' || l.status === 'na_pista'))
    .sort((a, b) => (a.status === b.status ? a.horario_largada.localeCompare(b.horario_largada) : a.status === 'aguardando_resultado' ? -1 : 1));
  const agoraParticipei = d.proximas.find((p) => p.situacao === 'grid'
    && new Date(p.lobby.horario_largada).getTime() - Date.now() <= AGORA_HORAS * 3600_000) ?? null;
  return { semPrazo, esperandoHost, agoraCriado: esperandoHost[0] ?? null, agoraParticipei };
}

export function MinhasCorridas() {
  const { piloto, parametros } = useSessao();
  const [aba, setAba] = useState<Aba>('participei');
  const moduloPi = parametros.moduloPi;
  const meuId = piloto!.id;
  const { dados: d, erro, carregando, recarregar } = useDados(() => carregarMinhasCorridas(meuId), [meuId, moduloPi]);

  if (carregando && !d) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!d) return null;

  // Lobbies criados esperando o host: resultado, ou encerrar (PI desligado ou amistosa sem resultado obrigatório).
  const { semPrazo, esperandoHost, agoraCriado, agoraParticipei } = agoraDasCorridas(d, parametros);
  const proximosCriados = d.ativos.filter((l) => l.id !== agoraCriado?.id);
  const proximas = d.proximas.filter((p) => p !== agoraParticipei);
  const sigla = (l: { paddock_id: string | null }) => (l.paddock_id ? d.siglas[l.paddock_id] || '🔒' : null);

  return (
    <div className="mc">
      <PuxarParaAtualizar aoAtualizar={() => recarregar(true)} />
      <h1>Minhas corridas</h1>
      <div className="rk-abas mc-abas" role="group" aria-label="Aba">
        <button type="button" aria-pressed={aba === 'participei'} onClick={() => setAba('participei')}><span className="aba">Participei</span></button>
        <button type="button" aria-pressed={aba === 'criados'} onClick={() => setAba('criados')}>
          <span className="aba">
            Criados
            {esperandoHost.length > 0 && <span className="mc-bolinha" aria-label={`${esperandoHost.length} esperando você`}>{esperandoHost.length}</span>}
          </span>
        </button>
      </div>

      <ResumoFaixa aba={aba} r={d.resumo} moduloPi={moduloPi} />

      {aba === 'participei' ? (
        <>
          {agoraParticipei && <CartaoAgoraCorrida p={agoraParticipei} confirmacaoMin={parametros.confirmacaoMinAntes} />}
          <section className="mc-bloco">
            <h2>Próximas{proximas.length > 0 && <small>{proximas.length} {proximas.length === 1 ? 'inscrição' : 'inscrições'}</small>}</h2>
            {proximas.length === 0 ? (
              agoraParticipei ? <p className="mc-vazio">Nenhuma outra inscrição.</p>
                : <Vazio acao={<Link to="/lobbies" className="botao secundario">Ver lobbies</Link>}>Você não está inscrito em nenhum lobby.</Vazio>
            ) : (
              <div className="mc-proximas">
                {proximas.map((p) => (
                  <CartaoProximo key={p.lobby.id} l={p.lobby} sigla={sigla(p.lobby)}>
                    <span className="mc-tags">
                      {p.situacao === 'grid' ? <span className="mc-tag grid">No grid</span> : <span className="mc-tag fila">Na fila{p.posicaoFila ? ` · ${p.posicaoFila}º` : ''}</span>}
                      <span>{p.lobby.inscritos}/{p.lobby.vagas}</span>
                    </span>
                  </CartaoProximo>
                ))}
              </div>
            )}
          </section>
          {d.aguardando.length > 0 && (
            <section className="mc-bloco">
              <h2>Aguardando resultado</h2>
              <div className="mc-proximas">
                {d.aguardando.map((l) => (
                  <CartaoAguardando key={l.id} l={l} sigla={sigla(l)} semPrazo={semPrazo(l)}
                    prazoHoras={parametros.prazoResultadoHoras} encerraHoras={parametros.encerramentoAutoHoras} />
                ))}
              </div>
            </section>
          )}
          <ListaEncerrados key="participei" aba="participei" meuId={meuId} moduloPi={moduloPi} />
        </>
      ) : (
        <>
          {agoraCriado && <CartaoAgoraHost l={agoraCriado} semPrazo={semPrazo(agoraCriado)} moduloPi={moduloPi} prazoHoras={parametros.prazoResultadoHoras} encerraHoras={parametros.encerramentoAutoHoras} />}
          <section className="mc-bloco">
            <h2>Próximos lobbies<small><Link to="/lobbies/novo">+ Criar lobby</Link></small></h2>
            {proximosCriados.length === 0 ? (
              <p className="mc-vazio">Nenhum lobby seu agendado. <Link to="/lobbies/novo">Criar lobby</Link></p>
            ) : (
              <div className="mc-proximas">
                {proximosCriados.map((l) => {
                  const pendente = EM_ANDAMENTO.includes(l.status);
                  return (
                    <CartaoProximo key={l.id} l={l} sigla={sigla(l)}
                      destino={pendente && !semPrazo(l) && l.status !== 'com_supervisor' ? `/lobby/${l.id}/resultado` : `/lobby/${l.id}`}
                      estado={pendente ? NOME_ESTADO[l.status] : undefined}>
                      <span className="mc-tags"><span>{l.inscritos} de {l.vagas} no grid</span></span>
                      <span className="mc-ocupacao" aria-hidden><i style={{ width: `${Math.min(100, (l.inscritos / l.vagas) * 100)}%` }} /></span>
                    </CartaoProximo>
                  );
                })}
              </div>
            )}
          </section>
          <ListaEncerrados key="criados" aba="criados" meuId={meuId} moduloPi={moduloPi} />
        </>
      )}
    </div>
  );
}

function ResumoFaixa({ aba, r, moduloPi }: { aba: Aba; r: Resumo; moduloPi: boolean }) {
  const p = r.participei;
  const c = r.criados;
  const celulas: [ReactNode, string][] = aba === 'participei'
    ? moduloPi
      ? [[p.corridas, p.corridas === 1 ? 'Corrida' : 'Corridas'], [p.vitorias ?? 0, p.vitorias === 1 ? 'Vitória' : 'Vitórias'],
        [p.podios ?? 0, p.podios === 1 ? 'Pódio' : 'Pódios'],
        [<span className={classeDelta(p.pi ?? 0)}>{formatarDelta(p.pi ?? 0)}</span>, 'PI']]
      : [[p.corridas, p.corridas === 1 ? 'Corrida' : 'Corridas'], [c.criados, c.criados === 1 ? 'Lobby criado' : 'Lobbies criados']]
    : [[c.criados, c.criados === 1 ? 'Criado' : 'Criados'], [c.pilotos, 'Pilotos'],
      [c.media === null ? '—' : String(c.media).replace('.', ','), 'Média'], [c.cancelados, c.cancelados === 1 ? 'Cancelado' : 'Cancelados']];
  const legenda = aba === 'participei'
    ? moduloPi
      ? `Nos últimos ${r.dias_participei} dias${p.melhor_posicao ? ` · melhor resultado: ${p.melhor_posicao}º${p.melhor_pista ? ` em ${p.melhor_pista}` : ''}` : ''}`
      : `Corridas nos últimos ${r.dias_participei} dias · lobbies criados nos últimos ${r.dias_criados}`
    : `Nos últimos ${r.dias_criados} dias · pilotos que correram nos seus lobbies`;
  return (
    <div className="mc-resumo-bloco">
      <dl className="mc-resumo" style={{ gridTemplateColumns: `repeat(${celulas.length}, 1fr)` }}>
        {celulas.map(([valor, rotulo]) => <div key={rotulo}><dd>{valor}</dd><dt>{rotulo}</dt></div>)}
      </dl>
      <p className="mc-legenda">{legenda}</p>
    </div>
  );
}

export function CartaoAgoraCorrida({ p, confirmacaoMin }: { p: Inscrito; confirmacaoMin: number }) {
  const l = p.lobby;
  const abre = new Date(new Date(l.horario_largada).getTime() - confirmacaoMin * 60000);
  const frase = Date.now() < abre.getTime()
    ? `Você está no grid. A confirmação de presença abre às ${formatarHora(abre.toISOString())}.`
    : !p.confirmada ? 'Confirme sua presença agora: quem não confirmar perde a vaga para a fila.'
      : l.jogo === 'f1' ? 'Presença confirmada. O host convida você no jogo pelo EA ID.'
      : l.jogo === 'acc' ? (l.codigo_informado ? 'Presença confirmada. A senha da sala já está no lobby.' : 'Presença confirmada. Entre na sala do ACC no horário.')
      : l.codigo_informado ? 'Presença confirmada. O código da sala já está no lobby.'
        : 'Presença confirmada. O código da sala aparece no lobby assim que o host informar.';
  return (
    <section className="mc-agora" aria-label="Agora">
      <span className="mc-agora-rotulo"><i aria-hidden />{contagem(l.horario_largada)}</span>
      <b>{l.nome} · {minusculo(formatarDataHora(l.horario_largada))}</b>
      <p>{frase}</p>
      <div className="mc-agora-pe">
        <span>{l.inscritos} de {l.vagas} no grid</span>
        <Link to={`/lobby/${l.id}`} className="botao pequeno">Abrir lobby</Link>
      </div>
    </section>
  );
}

export function CartaoAgoraHost({ l, semPrazo, moduloPi, prazoHoras, encerraHoras }: {
  l: LobbyStatus; semPrazo: boolean; moduloPi: boolean; prazoHoras: number; encerraHoras: number;
}) {
  const largada = new Date(l.horario_largada).getTime();
  const print = l.tipo === 'competitiva' ? ' com o print' : '';
  const [frase, pe, botao, destino] = !semPrazo
    ? [l.status === 'na_pista'
        ? `A corrida está na pista. Quando acabar, envie o resultado${print}.`
        : `Envie o resultado${print}. Depois do prazo, a corrida vai para os comissários.`,
      `Prazo: ${minusculo(formatarDataHora(new Date(largada + prazoHoras * 3600_000).toISOString()))}`,
      'Enviar resultado', `/lobby/${l.id}/resultado`]
    : [moduloPi ? 'Encerre o lobby quando a corrida acabar. Na amistosa, o resultado é opcional.' : 'Encerre o lobby quando a corrida acabar.',
      `Encerra sozinho às ${formatarHora(new Date(largada + encerraHoras * 3600_000).toISOString())}`,
      'Abrir lobby', `/lobby/${l.id}`];
  return (
    <section className="mc-agora" aria-label="Aguardando você">
      <span className="mc-agora-rotulo"><i aria-hidden />Aguardando você</span>
      <b>{l.nome} · {minusculo(formatarDataHora(l.horario_largada))}</b>
      <p>{frase}</p>
      <div className="mc-agora-pe">
        <span>{pe}</span>
        <Link to={destino} className="botao pequeno">{botao}</Link>
      </div>
    </section>
  );
}

function Etiquetas({ tipo, sigla }: { tipo: TipoCorrida; sigla: string | null }) {
  return (
    <>
      {tipo === 'competitiva' ? <span className="mc-tag comp">Competitiva</span> : <span className="mc-tag">Amistosa</span>}
      {sigla && <span className="mc-tag pad">{sigla}</span>}
    </>
  );
}

function CartaoProximo({ l, sigla, destino, estado, children }: {
  l: LobbyStatus; sigla: string | null; destino?: string; estado?: string; children: ReactNode;
}) {
  return (
    <Link to={destino ?? `/lobby/${l.id}`} className="mc-prox">
      <span className="mc-hora"><b>{formatarHora(l.horario_largada)}</b><small>{diaCurto(l.horario_largada)}</small></span>
      <span className="mc-info">
        <b>{l.nome}</b>
        <span className="mc-tags">
          <Etiquetas tipo={l.tipo} sigla={sigla} />
          {estado && <span className="mc-tag fila">{estado}</span>}
          <span>{[l.pista, l.categoria].filter(Boolean).join(' · ')}</span>
        </span>
        {children}
      </span>
      <TracadoPista pista={l.pista} tamanho={48} />
    </Link>
  );
}

/**
 * Lobby em que corri e que ainda não tem resultado (aba Participei). Mostra a data da
 * corrida, não um horário futuro, e o estado do ponto de vista do piloto.
 */
function CartaoAguardando({ l, sigla, semPrazo, prazoHoras, encerraHoras }: {
  l: LobbyStatus; sigla: string | null; semPrazo: boolean; prazoHoras: number; encerraHoras: number;
}) {
  const largada = new Date(l.horario_largada).getTime();
  // Sem prazo de resultado (PI desligado, amistosa) o lobby fica "na pista" até encerrar:
  // depois de 1 h, espera o host.
  const naPista = semPrazo ? Date.now() < largada + 3600_000 : l.status === 'na_pista';
  const [estado, nota] = naPista
    ? ['Na pista agora', null]
    : semPrazo
      ? ['Aguardando o host encerrar', `Encerra sozinho às ${formatarHora(new Date(largada + encerraHoras * 3600_000).toISOString())}.`]
      : l.status === 'com_supervisor'
        ? ['Aguardando resultado', 'O host não enviou no prazo: os comissários vão publicar.']
        : ['Aguardando resultado', `O host tem até ${minusculo(formatarDataHora(new Date(largada + prazoHoras * 3600_000).toISOString()))} para enviar.`];
  return (
    <Link to={`/lobby/${l.id}`} className="mc-prox">
      <span className="mc-hora dia"><b>{diaCurto(l.horario_largada)}</b><small>{formatarHora(l.horario_largada)}</small></span>
      <span className="mc-info">
        <b>{l.nome}</b>
        <span className="mc-tags">
          <Etiquetas tipo={l.tipo} sigla={sigla} />
          <span className={`mc-tag ${naPista ? 'pista' : 'fila'}`}>{estado}</span>
          <span>{[l.pista, l.categoria].filter(Boolean).join(' · ')}</span>
        </span>
        <span className="mc-tags"><span className="mc-tag">Você correu</span></span>
        {nota && <small className="mc-nota">{nota}</small>}
      </span>
      <TracadoPista pista={l.pista} tamanho={48} />
    </Link>
  );
}

type Linha = { tipo: 'corrida'; c: ItemHistorico } | { tipo: 'lobby'; l: LobbyStatus; sigla: string | null };

/**
 * Resultados (Participei) ou Encerrados (Criados): uma lista só, filtrada no banco
 * (lobby ou pista, período e tipo) e carregada em partes de POR_PAGINA.
 */
function ListaEncerrados({ aba, meuId, moduloPi }: { aba: Aba; meuId: string; moduloPi: boolean }) {
  const [filtros, setFiltros] = useState<Filtros>(SEM_FILTRO);
  const [caixa, setCaixa] = useState(false);
  const [itens, setItens] = useState<Linha[] | null>(null);
  const [total, setTotal] = useState<number | null>(null);
  const [geral, setGeral] = useState<number | null>(null);
  const [pagina, setPagina] = useState(0);
  const [buscando, setBuscando] = useState(false);
  const [erro, setErro] = useState<string | null>(null);
  const pedido = useRef(0);
  const ligados = (termo(filtros.busca) ? 1 : 0) + (filtros.periodo !== null ? 1 : 0) + (filtros.tipo ? 1 : 0);
  const corridas = aba === 'participei' && moduloPi;
  // Histórico por plano (seção 29.2a): o banco só entrega as corridas mais recentes do limite.
  const { piloto, parametros } = useSessao();
  const limite = useLimiteHistorico();
  const podePagar = usePodePagar();
  const noLimite = corridas && limite !== null && (geral ?? total ?? 0) >= limite;

  // Uma parte da lista, com o total que bate com o filtro.
  const buscar = async (f: Filtros, n: number): Promise<{ linhas: Linha[]; total: number }> => {
    const de = n * POR_PAGINA;
    const ate = de + POR_PAGINA - 1;
    const q = termo(f.busca);
    const inicio = desde(f.periodo);
    if (corridas) {
      // Corridas publicadas + lobbies encerrados sem resultado (amistosa, seção 5.8).
      let consulta = supabase.rpc('minhas_corridas_lista', {}, { count: 'exact' });
      if (inicio) consulta = consulta.gte('horario_largada', inicio);
      if (f.tipo) consulta = consulta.eq('tipo_final', f.tipo);
      if (q) consulta = consulta.or(`lobby_nome.ilike.*${q}*,pista.ilike.*${q}*`);
      const r = await consulta.order('horario_largada', { ascending: false }).range(de, ate);
      return { linhas: ((dados(r) ?? []) as ItemHistorico[]).map((c) => ({ tipo: 'corrida', c })), total: r.count ?? 0 };
    }
    let consulta = supabase.from('lobby_status').select('*', { count: 'exact' });
    if (aba === 'criados') {
      consulta = consulta.eq('host_id', meuId).in('status', ENCERRADOS);
    } else {
      const ids = (dados(await supabase.from('inscricao').select('lobby_id').eq('piloto_id', meuId).eq('situacao', 'grid')) as { lobby_id: string }[])
        .map((i) => i.lobby_id);
      if (ids.length === 0) return { linhas: [], total: 0 };
      consulta = consulta.in('id', ids).in('status', ['publicado', 'encerrado']);
    }
    if (inicio) consulta = consulta.gte('horario_largada', inicio);
    if (f.tipo) consulta = consulta.eq('tipo', f.tipo);
    if (q) consulta = consulta.or(`nome.ilike.*${q}*,pista.ilike.*${q}*`);
    const r = await consulta.order('horario_largada', { ascending: false }).range(de, ate);
    const lobbies = dados(r) as LobbyStatus[];
    const siglas = await siglasDosPaddocks(lobbies.map((l) => l.paddock_id));
    return {
      linhas: lobbies.map((l) => ({ tipo: 'lobby', l, sigla: l.paddock_id ? siglas[l.paddock_id] || '🔒' : null })),
      total: r.count ?? 0,
    };
  };

  const carregarParte = async (f: Filtros, n: number) => {
    const meu = ++pedido.current;
    setBuscando(true);
    try {
      const r = await buscar(f, n);
      if (meu !== pedido.current) return;
      setItens((atuais) => (n === 0 ? r.linhas : [...(atuais ?? []), ...r.linhas]));
      setTotal(r.total);
      if (f === SEM_FILTRO || (!termo(f.busca) && f.periodo === null && !f.tipo)) setGeral(r.total);
      setPagina(n);
      setErro(null);
    } catch (e) {
      if (meu === pedido.current) setErro(e instanceof Error ? e.message : 'Não foi possível carregar a lista.');
    } finally {
      if (meu === pedido.current) setBuscando(false);
    }
  };

  // Recarrega do começo quando o filtro muda (a busca espera a digitação parar).
  useEffect(() => {
    const espera = setTimeout(() => carregarParte(filtros, 0), filtros.busca ? 300 : 0);
    return () => clearTimeout(espera);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [filtros]);

  // Total sem filtro, para o "X de N".
  useEffect(() => {
    if (ligados && geral === null) buscar(SEM_FILTRO, 0).then((r) => setGeral(r.total)).catch(() => undefined);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ligados]);

  const mudar = (m: Partial<Filtros>) => setFiltros((f) => ({ ...f, ...m }));

  return (
    <section className="mc-bloco">
      <h2>{aba === 'participei' ? 'Resultados' : 'Encerrados'}</h2>
      <div className="rk-barra-filtro">
        <button type="button" className="rk-bt-filtro" aria-expanded={caixa} aria-controls={`mc-caixa-${aba}`} onClick={() => setCaixa((c) => !c)}>
          <svg viewBox="0 0 24 24" aria-hidden><path d="M3 5h18l-7 8v6l-4 2v-8z" /></svg>
          Filtrar
          {ligados > 0 && <span className="rk-contador" aria-label={`${ligados} filtros ligados`}>{ligados}</span>}
        </button>
        <span className="rk-resumo">
          {total === null ? '' : ligados ? `${total} de ${geral ?? '…'}` : `${total} no total`}
        </span>
      </div>
      {caixa && (
        <div className="rk-caixa" id={`mc-caixa-${aba}`}>
          <label className="rk-rotulo" htmlFor={`mc-busca-${aba}`}>Lobby ou pista</label>
          <div className="rk-busca">
            <svg viewBox="0 0 24 24" aria-hidden><circle cx="11" cy="11" r="6" /><path d="M20 20l-4.5-4.5" /></svg>
            <input id={`mc-busca-${aba}`} type="search" placeholder="Ex.: Spa, quinta à noite" autoComplete="off"
              value={filtros.busca} onChange={(e) => mudar({ busca: e.target.value })} />
          </div>
          <span className="rk-rotulo">Período</span>
          <div className="rk-chips">
            {PERIODOS.map((p) => (
              <button key={p.rotulo} type="button" aria-pressed={filtros.periodo === p.dias} onClick={() => mudar({ periodo: p.dias })}>{p.rotulo}</button>
            ))}
          </div>
          <span className="rk-rotulo">Tipo</span>
          <div className="rk-chips">
            {TIPOS.map((t) => (
              <button key={t.rotulo} type="button" aria-pressed={filtros.tipo === t.tipo} onClick={() => mudar({ tipo: t.tipo })}>{t.rotulo}</button>
            ))}
          </div>
          <div className="rk-acoes">
            <button type="button" className="rk-limpar" onClick={() => setFiltros(SEM_FILTRO)}>Limpar filtros</button>
            <button type="button" className="rk-aplicar" onClick={() => setCaixa(false)}>Ver resultado</button>
          </div>
        </div>
      )}
      {erro && <Erro>{erro}</Erro>}
      {itens === null ? <Carregando /> : itens.length === 0 ? (
        <p className="mc-vazio">
          {ligados ? 'Nada com esse filtro. Tente um período maior.'
            : aba === 'participei' ? (moduloPi ? 'Nenhuma corrida ainda.' : 'Nenhum lobby encerrado ainda.')
              : 'Nenhum lobby encerrado ainda.'}
        </p>
      ) : (
        <ol className="mc-resultados">
          {itens.map((x) => (x.tipo === 'corrida'
            ? <LinhaCorrida key={x.c.corrida_id ?? `l-${x.c.lobby_id ?? x.c.horario_largada}`} c={x.c} />
            : <LinhaLobby key={x.l.id} l={x.l} sigla={x.sigla} />))}
        </ol>
      )}
      {itens && total !== null && itens.length < total && (
        <button type="button" className="mc-mais" disabled={buscando} onClick={() => carregarParte(filtros, pagina + 1)}>
          {buscando ? 'Carregando…' : `Carregar mais (${total - itens.length})`}
        </button>
      )}
      {noLimite && piloto && (
        <p className="mc-limite">
          Seu plano {NOME_PLANO[piloto.plano_ate && new Date(piloto.plano_ate) < new Date() ? 'piloto' : piloto.plano]} mostra
          as últimas {limite} corridas.{' '}
          {parametros.historicoCorridas.plus && limite! < parametros.historicoCorridas.plus
            ? `No Piloto Plus são ${parametros.historicoCorridas.plus}; no Piloto Elite, todas.`
            : 'No Piloto Elite você vê todas.'}
          {podePagar && <> <Link to="/planos">Ver planos</Link></>}
        </p>
      )}
    </section>
  );
}

function LinhaCorrida({ c }: { c: ItemHistorico }) {
  // Fase de avaliação (seção 68.4): o PI só aparece no fim da avaliação.
  const emAval = emAvaliacao(useSessao().piloto);
  // Lobby encerrado sem resultado: mesmo visual da linha de lobby (pilotos no selo, estado à direita).
  const selo = c.encerrado
    ? <span className="mc-selo st pilotos" title="Pilotos no grid">{c.inscritos || '—'}</span>
    : c.status === 'FIN'
      ? <span className={`mc-selo${c.posicao && c.posicao <= 3 ? ` p${c.posicao}` : ''}`}>{c.posicao}º</span>
      : <span className={`mc-selo st ${c.status}`}>{c.status}</span>;
  const corpo = (
    <>
      {selo}
      <span className="mc-info">
        <b>{c.lobby_nome}</b>
        <small>{[c.pista, c.categoria, diaCurto(c.horario_largada)].filter(Boolean).join(' · ')}</small>
        <span className="mc-tags"><Etiquetas tipo={c.tipo_final} sigla={c.privado ? null : c.paddock_sigla} /></span>
      </span>
      <span className="mc-dir">
        {c.encerrado ? <span className="mc-tag grid">Encerrado</span> : emAval && c.delta_total !== null
          ? <span className="mc-delta nada">avaliação</span> : c.delta_total === null
          ? <span className="mc-delta nada">sem PI</span>
          : <span className={`mc-delta ${classeDelta(c.delta_total)}`}>{formatarDelta(c.delta_total)}</span>}
        {c.melhor_volta_ms && (
          <span className={`mc-volta${c.volta_mais_rapida ? ' rapida' : ''}`} title={c.volta_mais_rapida ? 'Volta mais rápida da corrida' : 'Melhor volta'}>
            {c.volta_mais_rapida ? '⚡ ' : ''}{formatarVolta(c.melhor_volta_ms)}
          </span>
        )}
      </span>
    </>
  );
  return <li>{c.lobby_id ? <Link to={`/lobby/${c.lobby_id}`} className="mc-res">{corpo}</Link> : <div className="mc-res">{corpo}</div>}</li>;
}

function LinhaLobby({ l, sigla }: { l: LobbyStatus; sigla: string | null }) {
  const cancelado = l.status === 'cancelado';
  return (
    <li>
      <Link to={`/lobby/${l.id}`} className="mc-res">
        <span className="mc-selo st pilotos" title="Pilotos no grid">{cancelado || !l.inscritos ? '—' : l.inscritos}</span>
        <span className="mc-info">
          <b>{l.nome}</b>
          <small>{[l.pista, l.categoria, diaCurto(l.horario_largada)].filter(Boolean).join(' · ')}</small>
          <span className="mc-tags">
            <Etiquetas tipo={l.tipo} sigla={sigla} />
            {!cancelado && l.inscritos > 0 && <span>{l.inscritos} {l.inscritos === 1 ? 'piloto' : 'pilotos'}</span>}
          </span>
        </span>
        <span className="mc-dir"><span className={`mc-tag${cancelado ? '' : ' grid'}`}>{NOME_ESTADO[l.status] ?? l.status}</span></span>
      </Link>
    </li>
  );
}
