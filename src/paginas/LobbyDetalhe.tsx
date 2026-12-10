import { emAvaliacao, textoAvaliacao } from '../lib/avaliacao';
import { useCallback, useEffect, useState, type FormEvent, type ReactNode } from 'react';
import { PuxarParaAtualizar } from '../componentes/PuxarParaAtualizar';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { ehAdministrador, ehSupervisor, semResultadoObrigatorio, usePodeHostNaoPontua, usePodeIncidente, usePodeLobbySecundario, usePodePassarHost, usePodeSalvarLobby, useSessao, useTravaAgenda, useVerPi } from '../lib/sessao';
import { conflitoDoLobby, textoCompromisso } from '../lib/agenda';
import { bloqueioDoLobby, podeCorrerExclusivo } from '../lib/exclusivo';
import { etiquetaOnde } from '../lib/ondeLobby';
import { RegistroLobby } from '../componentes/RegistroLobby';
import { ConviteParaSerHost, PassarHostForm, type ConviteHost } from '../componentes/PassarHost';
import { useAcao, useDados } from '../lib/usarDados';
import {
  classeDelta, deCampoDataHora, formatarDataHora, formatarDelta, formatarDia, formatarHora, formatarPI,
  inicioCorrida, paraCampoDataHora, tempoRelativo,
} from '../lib/formato';
import { formatarVolta, ordenarResultado } from '@shared/csv.ts';
import { etiquetasCarroLivre } from '../lib/carros';
import type { Contestacao, Corrida, DuplaConvite, Inscricao, LobbyStatus, PermissaoPaddock, PrintResultado, ResultadoCorrida, ResultadoCorridaExtra } from '../lib/tipos';
import { carregarPrints } from '../lib/prints';
import { PrintsResultado } from '../componentes/PrintsResultado';
import { ContestacaoResultado } from '../componentes/ContestacaoResultado';
import { ProblemasCorrida } from '../componentes/ProblemasCorrida';
import { contarPorClasse, EscolherClasse, REGRA_VGT } from '../componentes/Multiclasse';
import { CLASSES, type Classe } from '../lib/tipos';
import { BotaoConfirmar, Carregando, ChipDivisao, Erro, Icone, JanelaAviso, LinkPiloto, NomeGt7, SeloPlano, Status, Vagas, Vazio } from '../componentes/comuns';
import { ImagemPista } from '../componentes/ImagemPista';
import { TracadoPista } from '../componentes/TracadoPista';
import { ConfiguracaoLobby } from '../componentes/ConfiguracaoLobby';
import { normalizarDiscord, textoDiscord } from '../lib/discord';
import { DISCORD_COMUNIDADE, LinkDiscordComunidade } from '../componentes/DiscordComunidade';
import { MicroCarta } from '../componentes/MicroCarta';
import { BotaoPilotos, PilotosLobby, type GrupoPilotos } from '../componentes/PilotosLobby';
import { DestaquesCorrida } from '../componentes/DestaquesCorrida';
import { destaquesDaCorrida } from '../lib/destaques';
import { nomeCurtoDaPista } from '../lib/pistas';
import { carregarCartasMini } from '../lib/cartasMini';
import { divisaoDaCarta, type CartaMini } from '../lib/carta';
import { SalvarModelo } from '../componentes/LobbiesSalvos';
import { salvarLobbyDe } from '../lib/lobbiesSalvos';
import { SIGLA_JOGO, corridasDoLobby, jogoDo, textoDistancia, textoPerformance } from '../lib/f1';
import { CorridasF1 } from '../componentes/CorridasF1';
import { etapaDoLobby } from '../lib/campeonato';
import { avisoForaDoCampeonato, visualDoCampeonato } from '../lib/campeonatoVisual';
import { eventoDoLobby, textoMultiplicador } from '../lib/eventos';
import { ExplicacaoTime, PainelCarroDupla, PainelDupla, SeloTime, SortearDuplas, TabelaTimes, TimesFormados, textoFormato } from '../componentes/CorridaTime';

type LobbyLigado = { id: string; nome: string };

/** Corrida de um lobby estruturado (seção 61). */
interface CorridaDoBloco { id: string; estrutura_ordem: number; horario_largada: string; estado: string; fechado_em: string | null; status: string }

async function carregar(id: string, meuId?: string) {
  const lobby = dados(await supabase.from('lobby_status').select('*').eq('id', id).maybeSingle()) as LobbyStatus | null;
  if (!lobby) return null;

  const [conviteHost, inscricoes, codigo, host, corrida, permissoes, paddock, membro, convites, etapa, evento, meuMembro] = await Promise.all([
    // Passar o host (seção 44): o convite que aguarda resposta e as trocas já feitas (só o host vê as trocas).
    supabase.from('lobby_host_convite').select('id, para_id, estado').eq('lobby_id', id).in('estado', ['pendente', 'aceito']),
    supabase.from('inscricao')
      .select('*, piloto:piloto_id(id, psn_id, nome_gt7, ea_id, pi, divisao, status_pi, corridas_competitivas, avatar_caminho, plano, plano_ate, em_avaliacao)')
      .eq('lobby_id', id),
    supabase.from('lobby_codigo').select('codigo').eq('lobby_id', id).maybeSingle(),
    supabase.from('piloto').select('id, psn_id').eq('id', lobby.host_id).maybeSingle(),
    supabase.from('corrida').select('*').eq('lobby_id', id).maybeSingle(),
    // Lobby de paddock: o líder e os moderadores com a permissão agem como o host.
    lobby.paddock_id ? supabase.rpc('permissoes_no_paddock', { p_paddock: lobby.paddock_id }) : Promise.resolve({ data: [] }),
    lobby.paddock_id ? supabase.from('paddock').select('sigla, modo_entrada, link_apoio').eq('id', lobby.paddock_id).maybeSingle() : Promise.resolve({ data: null }),
    // Lobby privado: todos veem, mas só os membros do paddock (e o administrador) participam.
    lobby.paddock_id ? supabase.rpc('eh_membro_ativo', { p_paddock: lobby.paddock_id }) : Promise.resolve({ data: true }),
    // Corrida em time, modo escolha: convites pendentes do lobby (quem já foi convidado sai da lista).
    lobby.formato_time === 'escolha' && !lobby.times_formados_em
      ? supabase.from('dupla_convite').select('*').eq('lobby_id', id) : Promise.resolve({ data: [] }),
    // Etapa de campeonato do paddock (seção 38); antes da migration, não há nenhuma.
    lobby.paddock_id ? etapaDoLobby(id, meuId).catch(() => null) : Promise.resolve(null),
    // Evento (seção 42): só competitiva entra; antes da migration, não há nenhum.
    lobby.tipo === 'competitiva' ? eventoDoLobby(id) : Promise.resolve(null),
    // Lobby exclusivo (seção 60): sou apoiador, moderador ou líder do paddock?
    lobby.paddock_id && meuId && lobby.configuracoes?.exclusivo
      ? supabase.from('paddock_membro').select('papel, apoiador_em').eq('paddock_id', lobby.paddock_id).eq('piloto_id', meuId).maybeSingle()
      : Promise.resolve({ data: null }),
  ]);
  const listaInscricoes = dados(inscricoes) as Inscricao[];
  // Lobby estruturado (seção 61): as corridas do bloco, para navegar entre elas.
  const estrutura = lobby.estrutura_id
    ? dados(await supabase.from('lobby_status').select('id, estrutura_ordem, horario_largada, estado, fechado_em, status')
      .eq('estrutura_id', lobby.estrutura_id).order('estrutura_ordem')) as CorridaDoBloco[]
    : [];

  let resultado: ResultadoCorrida[] = [];
  let deltas: Record<string, number> = {};
  let prints: PrintResultado[] = [];
  let contestacoes: Contestacao[] = [];
  // Micro carta (seção 52): uma chamada só para todos os pilotos do lobby (grid, fila e quem está no resultado).
  const cartasPromessa = carregarCartasMini(
    [...listaInscricoes].sort((a, b) => Number(b.situacao === 'grid') - Number(a.situacao === 'grid')).map((i) => i.piloto_id));
  if (corrida.data) {
    const c = corrida.data as Corrida;
    // Prints e contestações: o banco só devolve o que a pessoa pode ver (seção 20).
    const [r, h, pr, ct] = await Promise.all([
      supabase.from('resultado_corrida').select('*').eq('corrida_id', c.id),
      supabase.from('historico_pi').select('piloto_id, delta_total').eq('corrida_id', c.id),
      carregarPrints(id),
      supabase.from('contestacao').select('*').eq('corrida_id', c.id).order('criada_em'),
    ]);
    resultado = dados(r) as ResultadoCorrida[];
    prints = pr;
    contestacoes = (ct.data ?? []) as Contestacao[];
    // Fase de avaliação (seção 68.4): o PI de quem ainda está em avaliação não aparece.
    const emAval = new Set(listaInscricoes.filter((i) => emAvaliacao(i.piloto)).map((i) => i.piloto_id));
    deltas = Object.fromEntries((dados(h) as { piloto_id: string; delta_total: number }[])
      .filter((x) => !emAval.has(x.piloto_id)).map((x) => [x.piloto_id, x.delta_total]));
  }

  // Lobby de F1 com mais de uma corrida (seção 62.10): o resultado das corridas 2 e 3.
  const extras = new Map<number, ResultadoCorridaExtra[]>();
  if (corridasDoLobby(lobby).length > 1) {
    const ce = (dados(await supabase.from('corrida_extra').select('id, numero').eq('lobby_id', id)) ?? []) as { id: string; numero: number }[];
    if (ce.length) {
      const r = dados(await supabase.from('resultado_corrida_extra').select('*').in('corrida_extra_id', ce.map((c) => c.id))) as ResultadoCorridaExtra[];
      for (const c of ce) extras.set(c.numero, r.filter((x) => x.corrida_extra_id === c.id));
    }
  }

  // Lobby secundário (seção 53): o que nasceu da fila deste e, se este é um, o original e se estou na fila dele.
  const [sec, orig] = await Promise.all([
    supabase.from('lobby').select('id, nome, estado, horario_largada').eq('secundario_de', id).maybeSingle(),
    supabase.from('lobby').select('original:secundario_de(id, nome)').eq('id', id).maybeSingle(),
  ]);
  const original = ((orig.data as { original: LobbyLigado | null } | null)?.original) ?? null;
  const naFilaDoOriginal = !!original && !!meuId && !!dados(await supabase.from('inscricao').select('id')
    .eq('lobby_id', original.id).eq('piloto_id', meuId).eq('situacao', 'fila').maybeSingle());

  return {
    lobby,
    estrutura,
    secundario: sec.data as (LobbyLigado & { estado: string; horario_largada: string }) | null,
    original,
    naFilaDoOriginal,
    inscricoes: listaInscricoes,
    codigo: (codigo.data as { codigo: string } | null)?.codigo ?? null,
    hostPsn: (host.data as { psn_id: string } | null)?.psn_id ?? '—',
    corrida: corrida.data as Corrida | null,
    resultado,
    extras,
    deltas,
    prints,
    contestacoes,
    cartas: await cartasPromessa,
    permissoesPaddock: (permissoes.data ?? []) as PermissaoPaddock[],
    sigla: (paddock.data as { sigla: string } | null)?.sigla,
    // Paddock aberto (seção 60.6): quem não é membro entra daqui mesmo.
    paddockAberto: (paddock.data as { modo_entrada: string } | null)?.modo_entrada === 'aberto',
    souMembro: membro.data === true,
    corroNoExclusivo: podeCorrerExclusivo(meuMembro.data as { papel: string; apoiador_em: string | null } | null),
    linkApoio: (paddock.data as { link_apoio: string | null } | null)?.link_apoio ?? null,
    convites: (convites.data ?? []) as DuplaConvite[],
    etapa,
    evento,
    conviteHost: ((conviteHost.data ?? []) as (ConviteHost & { estado: string })[]).find((c) => c.estado === 'pendente') ?? null,
    trocasDeHost: ((conviteHost.data ?? []) as { estado: string }[]).filter((c) => c.estado === 'aceito').length,
  };
}

function useAgora(intervalo = 15000) {
  const [agora, setAgora] = useState(Date.now());
  useEffect(() => {
    const t = setInterval(() => setAgora(Date.now()), intervalo);
    return () => clearInterval(t);
  }, [intervalo]);
  return agora;
}

/** Rola até um elemento, sem animar para quem pede menos movimento no aparelho. */
function rolarAte(id: string) {
  const el = document.getElementById(id);
  if (!el) return;
  const suave = !window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
  el.scrollIntoView({ behavior: suave ? 'smooth' : 'auto', block: 'center' });
  el.focus({ preventScroll: true });
}

/**
 * Tela do lobby (seção 52): capa com a foto da pista e o essencial, faixa de 3 blocos
 * (pista, carros, corrida), avisos, código da sala, abas estilo placar (Grid ou Resultado ·
 * Configuração), "Gerenciar lobby" em lista e a ação principal numa barra fixa embaixo.
 * Cada piloto do grid, da fila e do resultado aparece com a micro carta. A tela muda com o
 * horário (antes da confirmação, confirmação aberta, na pista, resultado) e com o papel
 * (host, piloto do grid, fila, visitante); as regras são as de sempre (seção 5).
 */
export function LobbyDetalhe() {
  const { id = '' } = useParams();
  const navegar = useNavigate();
  const { piloto, parametros } = useSessao();
  const podeSalvarLobby = usePodeSalvarLobby();
  const podePassarHost = usePodePassarHost();
  const podeLobbySecundario = usePodeLobbySecundario();
  const podeIncidente = usePodeIncidente();
  const podeHostNaoPontua = usePodeHostNaoPontua();
  const verPi = useVerPi();
  // Puxar para atualizar (seção 77): recarga automática só de 30 min antes até 2 min depois da largada, a cada 60 s.
  const [perto, setPerto] = useState(false);
  const { dados: d, erro, carregando, recarregar } = useDados(() => carregar(id, piloto?.id), [id, piloto?.id], perto ? 60000 : undefined);
  // Agenda (seção 59): lobby com horário perto de outro em que estou no grid.
  const travaAgenda = useTravaAgenda();
  const horarioLobby = d?.lobby.horario_largada;
  const { dados: conflito } = useDados(
    () => (travaAgenda && horarioLobby ? conflitoDoLobby(id, horarioLobby) : Promise.resolve(null)),
    [id, horarioLobby, travaAgenda, d?.inscricoes.length]);
  const acao = useAcao();
  const agora = useAgora();
  const largadaMs = d?.lobby.horario_largada ? new Date(d.lobby.horario_largada).getTime() : null;
  const estadoLobby = d?.lobby.estado;
  useEffect(() => {
    setPerto(largadaMs !== null && estadoLobby === 'agendado'
      && agora >= largadaMs - parametros.confirmacaoMinAntes * 60000 && agora < largadaMs + 2 * 60000);
  }, [largadaMs, estadoLobby, agora, parametros.confirmacaoMinAntes]);
  const [copiado, setCopiado] = useState(false);
  const [trocandoCodigo, setTrocandoCodigo] = useState(false);
  // Pilotos do lobby no menu lateral (seção 82).
  const [pilotosAbertos, setPilotosAbertos] = useState(false);
  const fecharPilotos = useCallback(() => setPilotosAbertos(false), []);
  const abrirPilotos = useCallback(() => setPilotosAbertos(true), []);
  // Gerenciar lobby: uma linha aberta por vez.
  const [itemAberto, setItemAberto] = useState<string | null>(null);
  // Janela de aviso: sair com a presença confirmada ou remover um piloto confirmado.
  const [aviso, setAviso] = useState<{ tipo: 'sair' } | { tipo: 'remover'; inscricao: Inscricao } | { tipo: 'classe' } | { tipo: 'carro_livre' } | null>(null);
  // Carro livre (seção 75.1): a caixa "Meu carro está dentro dos limites" acende o Confirmar presença.
  const [carroOk, setCarroOk] = useState(false);

  if (carregando && !d) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!d) return <Vazio acao={<Link to="/lobbies" className="botao">Ver lobbies</Link>}>Lobby não encontrado.</Vazio>;

  const { lobby, estrutura, secundario, original, naFilaDoOriginal, inscricoes, codigo, hostPsn, corrida, resultado, extras, deltas, prints, contestacoes, cartas, permissoesPaddock, sigla, paddockAberto, souMembro, corroNoExclusivo, linkApoio, convites, etapa, evento, conviteHost, trocasDeHost } = d;
  // Lobby exclusivo (seção 60): além de membro, apoiador, moderador ou líder (o administrador, sempre).
  const exclusivo = !!lobby.configuracoes?.exclusivo;
  // Lobby de F1 (seção 62): sem código da sala; o host convida o grid pelo EA ID.
  const f1 = jogoDo(lobby) === 'f1';
  // Lobby de ACC (seção 71): a senha da sala é opcional e o nome no jogo é o do cadastro.
  const acc = jogoDo(lobby) === 'acc';
  const nomeCodigo = acc ? 'senha da sala' : 'código da sala';
  const podeEntrar = souMembro && (!exclusivo || corroNoExclusivo || ehAdministrador(piloto));
  const largada = new Date(lobby.horario_largada).getTime();
  const limiteCodigo = new Date(largada - parametros.confirmacaoMinAntes * 60000).toISOString();
  const aberto = lobby.estado === 'agendado' && agora < largada;
  // Lobby estruturado (seção 61.3): até a largada da Corrida 1, a inscrição é por ela e vale para as duas.
  const corrida1 = estrutura.find((c) => c.estrutura_ordem === 1) ?? null;
  const naCorrida2 = (lobby.estrutura_ordem ?? 1) > 1;
  const corrida1Aberta = !!corrida1 && corrida1.estado === 'agendado' && !corrida1.fechado_em;
  const inscricaoPelaCorrida1 = naCorrida2 && corrida1Aberta;
  // O código da sala pode ser trocado também depois da largada (a sala caiu e o host abriu outra),
  // até o lobby terminar.
  const salaEditavel = lobby.estado === 'agendado' && lobby.status !== 'encerrado';
  const confirmacaoAberta = agora >= largada - parametros.confirmacaoMinAntes * 60000;
  const souHost = piloto?.id === lobby.host_id;
  // Quem age como o host: ele e, em lobby de paddock, o líder e os moderadores com a permissão
  // ("sala": código e confirmação; "gerenciar_lobby": regras, adiar, cancelar e encerrar).
  const gestorSala = souHost || permissoesPaddock.includes('sala');
  const gestorLobby = souHost || permissoesPaddock.includes('gerenciar_lobby');
  const supervisor = ehSupervisor(piloto);
  const minha = inscricoes.find((i) => i.piloto_id === piloto?.id && (i.situacao === 'grid' || i.situacao === 'fila'));
  const noGrid = minha?.situacao === 'grid';
  const removidoPeloHost = !minha && inscricoes.some((i) => i.piloto_id === piloto?.id && i.situacao === 'removido' && i.removido_pelo_host);

  const grid = inscricoes.filter((i) => i.situacao === 'grid')
    .sort((a, b) => (a.entrou_grid_em ?? '').localeCompare(b.entrou_grid_em ?? ''));
  const hostNoGrid = grid.find((i) => i.piloto_id === lobby.host_id);
  const fila = inscricoes.filter((i) => i.situacao === 'fila')
    .sort((a, b) => (a.entrou_fila_em ?? '').localeCompare(b.entrou_fila_em ?? ''));
  // Multiclasse (seção 55): metade das vagas para cada classe, com a fila de cada uma.
  const multi = !!lobby.configuracoes?.multiclasse;
  const vagasPorClasse = Math.floor(lobby.vagas / 2);
  const contaClasse = contarPorClasse(inscricoes);
  const outraClasse: Classe | null = multi && minha?.classe ? (minha.classe === 'Gr.3' ? 'Gr.1' : 'Gr.3') : null;
  const posicaoNaFila = minha?.situacao === 'fila'
    ? fila.filter((i) => !multi || i.classe === minha.classe).findIndex((i) => i.id === minha.id) + 1 : 0;

  // Seção 5.1b (06/11): na janela do DNS, quem sai com alguém na fila (da mesma classe) não leva DNS.
  const dentroDaJanelaDns = noGrid && lobby.tipo === 'competitiva' && !lobby.adiado
    && !minha.isento_dns && agora >= largada - parametros.saidaSemPenalidadeMinAntes * 60000;
  const temFilaParaMinhaVaga = fila.some((i) => !multi || i.classe === minha?.classe);
  const saidaGeraDns = dentroDaJanelaDns && !temFilaParaMinhaVaga;
  const saidaLivrePelaFila = dentroDaJanelaDns && temFilaParaMinhaVaga;
  // Quanto o DNS tira hoje (seção 32: pontos; no Elo antigo, a penalidade).
  const pontosDns = formatarDelta(parametros.pi.modoPontos === 0 ? parametros.pi.penalidadeDns : parametros.pi.pontosDns);

  const executar = async (fn: () => Promise<unknown>) => {
    if (await acao.executar(fn)) await recarregar(true);
  };

  const copiar = async () => {
    if (!codigo) return;
    try {
      await navigator.clipboard.writeText(codigo);
      setCopiado(true);
      setTimeout(() => setCopiado(false), 2000);
    } catch { /* navegador sem permissão: o código continua visível */ }
  };

  const irParaCodigo = () => rolarAte('campo-codigo');
  // "⚠ N regras" na capa: desce até as regras do host, na Configuração.
  const irParaRegras = () => rolarAte('ld-regras');
  const irParaLimites = () => rolarAte('ld-limites');

  const sair = () => executar(() => rpc('sair_lobby', { p_lobby: id }));
  const entrarNaClasse = (classe: Classe) => { setAviso(null); executar(() => rpc('entrar_lobby_classe', { p_lobby: id, p_classe: classe })); };
  const trocarClasse = (classe: Classe) => executar(() => rpc('trocar_classe', { p_lobby: id, p_classe: classe }));
  // Lobby secundário (seção 53): criar (vira o host do novo) e ir para ele.
  const criarSecundario = async () => {
    let novo: string | null = null;
    if (await acao.executar(async () => { novo = await rpc<string>('criar_lobby_secundario', { p_lobby: id }); })) {
      if (novo) navegar(`/lobby/${novo}`);
    }
  };
  const irParaSecundario = (original: string) => executar(() => rpc('ir_para_secundario', { p_lobby: original }));
  const remover = (i: Inscricao) => executar(() => rpc('remover_piloto_lobby', { p_lobby: id, p_piloto: i.piloto_id }));

  const salvarCodigo = async (c: string) => {
    await executar(() => rpc('definir_codigo_sala', { p_lobby: id, p_codigo: c }));
    setTrocandoCodigo(false);
  };

  // Sem o módulo PI não há resultado: o lobby encerra sozinho ou pelo host.
  // Com o módulo desligado, só o administrador (que vê tudo) envia e corrige resultado.
  // Amistosa sem resultado obrigatório (seção 5.8): também encerra sozinha ou pelo host;
  // o resultado é opcional e o host só o envia até encerrar.
  const semPrazo = semResultadoObrigatorio(lobby, parametros, !!etapa);
  const amistosaOpcional = semPrazo && parametros.moduloPi;
  const podeEnviarResultado = (parametros.moduloPi ? souHost || supervisor : ehAdministrador(piloto))
    && lobby.estado !== 'cancelado' && agora >= largada
    && (!amistosaOpcional || supervisor || lobby.status === 'na_pista');
  const podeEncerrar = semPrazo && gestorLobby && lobby.status === 'na_pista';
  const voltaMaisRapida = Math.min(...resultado.map((r) => r.melhor_volta_ms ?? Infinity));
  const motivoDsqDe = new Map(resultado.filter((r) => r.piloto_id && r.motivo_dsq).map((r) => [r.piloto_id!, r.motivo_dsq!]));
  // Destaques da corrida e Piloto do dia (seção 80): competitiva que valeu PI e corrida de Liga.
  // `modulo_destaques` (80.5): 0 só o administrador, 1 a Liga para todos, 2 também a competitiva.
  const verDestaques = !!corrida && (!!etapa
    ? parametros.moduloDestaques >= 1 || ehAdministrador(piloto)
    : corrida.tipo_final === 'competitiva' && corrida.modo_pi === 'completo' && (parametros.moduloDestaques >= 2 || ehAdministrador(piloto)));
  const largadaDe = new Map(resultado.flatMap((r) => (r.piloto_id && r.posicao_largada ? [[r.piloto_id, r.posicao_largada] as const] : [])));
  const confirmados = grid.filter((i) => i.presenca_confirmada_em).length;
  const corrida_inicio = inicioCorrida(lobby);
  const cfg = lobby.configuracoes ?? {};
  // Competitiva com carro livre e limites (seção 75), só no GT7.
  const carroLivre = !f1 && !acc ? cfg.carro_livre ?? null : null;
  const regrasHost = cfg.regras_host ?? [];
  // Convite do Discord (seção 57); conferido de novo para o botão nunca levar a outro site.
  const discord = cfg.discord ? normalizarDiscord(cfg.discord) : null;
  const temResultado = !!corrida && resultado.length > 0;
  const corridasF1 = corridasDoLobby(lobby);
  // Corrida em time (seção 35): time de cada piloto (depois do início) e dupla combinada (antes).
  const timeDe = new Map(inscricoes.filter((i) => i.time_numero).map((i) => [i.piloto_id, i.time_numero!]));
  const temTimes = timeDe.size > 0;
  const psnDe = (pilotoId: string | null) => inscricoes.find((i) => i.piloto_id === pilotoId)?.piloto.psn_id ?? '—';
  const avatarDe = (pilotoId: string | null) => inscricoes.find((i) => i.piloto_id === pilotoId)?.piloto.avatar_caminho ?? null;
  // Carro da dupla (seção 36): quem tem dupla (ou time) escolhe até o início da corrida.
  const prazoCarro = corrida_inicio ?? lobby.horario_largada;
  const temDupla = !!minha && (lobby.times_formados_em ? !!minha.time_numero : !!minha.parceiro_id);
  const podeEscolherCarro = !!lobby.formato_time && temDupla && lobby.estado === 'agendado'
    && lobby.status !== 'encerrado' && agora < new Date(prazoCarro).getTime();
  const chipDupla = (i: Inscricao) => (timeDe.get(i.piloto_id)
    ? <SeloTime numero={timeDe.get(i.piloto_id)!} />
    : lobby.formato_time === 'escolha' && i.parceiro_id && !lobby.times_formados_em
      ? <span className="chip-time">Dupla com {psnDe(i.parceiro_id)}</span> : null);

  // Uma única ação principal, conforme a situação.
  let principal: { texto: string; fazer: () => void; nota?: string; copia?: boolean; marcar?: string } | null = null;
  if (aberto && piloto && !removidoPeloHost) {
    if (inscricaoPelaCorrida1 && corrida1) {
      principal = {
        texto: 'Ir para a Corrida 1',
        fazer: () => navegar(`/lobby/${corrida1.id}`),
        nota: 'Lobby estruturado: entrar, confirmar e sair é pela Corrida 1 e vale para as duas corridas.',
      };
    } else if (!minha && etapa && !etapa.inscritoAqui && !ehAdministrador(piloto)) {
      // Etapa de campeonato (seção 38.15): só o titular entra; os outros vão para o paddock se inscrever.
      principal = {
        texto: 'Ir para o paddock',
        fazer: () => navegar(`/paddock/${lobby.paddock_id}?aba=campeonato`),
        nota: avisoForaDoCampeonato(etapa.nome ?? visualDoCampeonato(etapa.campeonato_id)?.nome, etapa.reserva),
      };
    } else if (!minha && !podeEntrar) {
      // Lobby privado ou exclusivo (seção 60): entrar no paddock, o link de apoio ou falar com o líder.
      const b = bloqueioDoLobby({ exclusivo, souMembro, paddockAberto, linkApoio, sigla });
      principal = {
        texto: b.texto,
        fazer: b.acao === 'entrar_paddock_aberto'
          ? () => executar(() => rpc('entrar_paddock_aberto', { p_paddock: lobby.paddock_id }))
          : b.acao === 'link_apoio' && linkApoio
            ? () => { window.open(linkApoio, '_blank', 'noopener,noreferrer'); }
            : () => navegar(`/paddock/${lobby.paddock_id}`),
        nota: b.nota,
      };
    } else if (!minha && conflito && lobby.status !== 'lotado') {
      principal = {
        texto: 'Ver minhas corridas',
        fazer: () => navegar('/minhas'),
        nota: `Horário perto demais: você já está no grid de ${textoCompromisso(conflito)}. Saia de lá para entrar neste.`,
      };
    } else if (!minha) {
      principal = multi ? {
        texto: 'Entrar e escolher a classe',
        fazer: () => setAviso({ tipo: 'classe' }),
        nota: regrasHost.length ? 'Ao entrar, você aceita as regras do host.' : undefined,
      } : {
        texto: lobby.status === 'lotado' ? 'Entrar na fila' : 'Entrar no grid',
        fazer: carroLivre ? () => setAviso({ tipo: 'carro_livre' }) : () => executar(() => rpc('entrar_lobby', { p_lobby: id })),
        nota: conflito
          ? `Você já está no grid de ${textoCompromisso(conflito)}: na fila daqui, só sobe se sair de lá.`
          : [lobby.estrutura_ordem === 1 ? 'Lobby estruturado: você entra nas 2 corridas.' : '',
            regrasHost.length ? 'Ao entrar, você aceita as regras do host.' : ''].filter(Boolean).join(' ') || undefined,
      };
    } else if (!f1 && !acc && gestorSala && !codigo) {
      principal = { texto: 'Informar código da sala', fazer: irParaCodigo };
    } else if (noGrid && !souHost && confirmacaoAberta && !minha.presenca_confirmada_em && !etapa?.a_completar) {
      principal = {
        texto: 'Confirmar presença',
        fazer: () => executar(() => rpc('confirmar_presenca', { p_lobby: id })),
        ...(carroLivre ? { marcar: 'Meu carro está dentro dos limites' } : {}),
      };
    } else if (noGrid && !souHost && codigo) {
      principal = { texto: copiado ? (acc ? 'Senha copiada' : 'Código copiado') : `Copiar ${nomeCodigo}`, fazer: copiar, copia: true };
    }
  } else if (podeEncerrar) {
    principal = {
      texto: 'Encerrar lobby',
      fazer: () => executar(() => rpc('encerrar_lobby', { p_lobby: id })),
      nota: `Se ninguém encerrar, o lobby encerra sozinho às ${formatarHora(lobby.encerra_em ?? new Date(largada + parametros.encerramentoAutoHoras * 3600_000).toISOString())}.`,
    };
  } else if (podeEnviarResultado && !corrida && !amistosaOpcional) {
    principal = {
      texto: 'Enviar resultado',
      fazer: () => navegar(`/lobby/${id}/resultado`),
      nota: `Prazo: ${formatarDataHora(new Date(largada + parametros.prazoResultadoHoras * 3600_000).toISOString())}. `
        + 'Depois disso, a corrida vai para os comissários.',
    };
  }

  // Faixa de 3 blocos (pista, carros, corrida); o que não foi informado fica "—".
  const pistaCurta = nomeCurtoDaPista(lobby.pista);
  const carrosTitulo = f1 ? `${SIGLA_JOGO.f1} · ${lobby.categoria ?? 'F1'}`
    : lobby.categoria ?? lobby.carro ?? (cfg.so_carros_rua ? 'Só carros de rua' : 'Carro livre');
  const carrosSub = f1 ? textoPerformance(lobby.bop) : [
    lobby.tipo === 'amistosa' && lobby.categoria && lobby.carro ? lobby.carro : null,
    lobby.tipo === 'amistosa' && cfg.so_carros_rua && (lobby.categoria || lobby.carro) ? 'Só de rua' : null,
    `BoP ${lobby.bop ? 'ligado' : 'desligado'}`,
  ].filter(Boolean).join(' · ');
  const duracao = f1 ? (corridasF1.length > 1 ? `${corridasF1.length} corridas` : textoDistancia(cfg.f1_distancia)) : cfg.voltas ? `${cfg.voltas} voltas` : cfg.minutos ? `${cfg.minutos} min` : null;
  const paradas = f1 ? (cfg.f1_qualificacao ? `Quali: ${cfg.f1_qualificacao.toLowerCase()}` : null) : cfg.paradas == null ? null : cfg.paradas === 0 ? 'Sem parada' : `${cfg.paradas} ${cfg.paradas === 1 ? 'parada' : 'paradas'}`;

  // Menu lateral dos pilotos (seção 82): a linha de baixo de cada piloto e as ações do host no cartão.
  const detalheInscricao = (i: Inscricao, naFila: boolean) => {
    const carta = cartas.get(i.piloto_id);
    return (
      <>
        {f1
          ? i.piloto.ea_id && <span className="ea-id" title="EA ID: o nome na F1">EA {i.piloto.ea_id}</span>
          : !acc && <NomeGt7 psn={i.piloto.psn_id} nome={i.piloto.nome_gt7} />}
        {!carta && verPi && <ChipDivisao piloto={i.piloto} limite={parametros.corridasAteEstabelecido} />}
        {carta && <span>{divisaoDaCarta(carta.divisao, emAvaliacao(i.piloto)).nome}</span>}
        {chipDupla(i)}
        {i.nao_pontua && <span className="selo" title="Fica fora do resultado desta corrida, sem DNS">não pontua</span>}
        {naFila && multi && i.classe && <span>{i.classe}</span>}
      </>
    );
  };
  const acoesInscricao = (i: Inscricao, naFila: boolean) => {
    if (naFila || !aberto || i.piloto_id === lobby.host_id) return null;
    const confirmar = gestorSala && confirmacaoAberta && !i.presenca_confirmada_em;
    if (!confirmar && !gestorLobby) return null;
    return (
      <>
        {confirmar && (
          <button type="button" className="botao secundario pequeno" disabled={acao.enviando}
            onClick={() => executar(() => rpc('confirmar_presenca', { p_lobby: id, p_piloto: i.piloto_id }))}>
            Confirmar
          </button>
        )}
        {gestorLobby && (i.presenca_confirmada_em
          ? (
            <button type="button" className="botao perigo pequeno" disabled={acao.enviando}
              onClick={() => { setPilotosAbertos(false); setAviso({ tipo: 'remover', inscricao: i }); }}>
              Remover
            </button>
          )
          : (
            <BotaoConfirmar classe="botao perigo pequeno" desabilitado={acao.enviando}
              confirmar="Remover mesmo" onConfirmar={() => remover(i)}>
              Remover
            </BotaoConfirmar>
          ))}
      </>
    );
  };
  const mostrarPresenca = confirmacaoAberta && lobby.estado === 'agendado';
  const hostDoGrid = grid.filter((i) => i.piloto_id === lobby.host_id);
  const semHost = grid.filter((i) => i.piloto_id !== lobby.host_id);
  const gruposPilotos: GrupoPilotos[] = multi
    ? [
      { titulo: 'Host', itens: hostDoGrid },
      ...CLASSES.flatMap((c) => [
        { titulo: `${c} · ${grid.filter((i) => i.classe === c).length} de ${vagasPorClasse}`, itens: semHost.filter((i) => i.classe === c) },
        { titulo: `Fila da ${c}`, itens: fila.filter((i) => i.classe === c), fila: true },
      ]),
    ]
    : [
      { titulo: 'Host', itens: hostDoGrid },
      ...(mostrarPresenca
        ? [
          { titulo: 'Confirmados', itens: semHost.filter((i) => i.presenca_confirmada_em) },
          { titulo: 'Sem confirmar', itens: semHost.filter((i) => !i.presenca_confirmada_em) },
        ]
        : [{ titulo: 'Grid', itens: semHost }]),
      { titulo: 'Fila', itens: fila, fila: true },
    ];
  const confirmadosComHost = confirmados + hostDoGrid.length;
  const resumoPilotos = [
    `${grid.length} de ${lobby.vagas} no grid`,
    mostrarPresenca ? `${confirmadosComHost} ${confirmadosComHost === 1 ? 'confirmado' : 'confirmados'}` : null,
    fila.length ? `${fila.length} na fila` : null,
  ].filter(Boolean).join(' · ');

  // Gerenciar lobby (host; em lobby de paddock, também quem tem a permissão): uma lista de linhas.
  const itensGerenciar: { id: string; titulo: string; texto: string; corpo?: ReactNode; link?: string; perigo?: boolean }[] = [
    { id: 'editar', titulo: 'Editar lobby', texto: 'Pista, carros, vagas, pneus e regras; grid e fila são avisados', link: `/lobby/${id}/editar` },
    {
      id: 'adiar', titulo: 'Adiar', texto: 'Grid e fila são avisados; quem confirmou continua confirmado',
      corpo: <FormAdiar atual={lobby.horario_largada} onAdiar={(novo) => executar(() => rpc('adiar_lobby', { p_lobby: id, p_novo_horario: novo }))} />,
    },
  ];
  // Host não pontua (seção 5.9): organiza sem correr; fica fora do resultado, sem DNS.
  if (podeHostNaoPontua && (souHost || ehAdministrador(piloto)) && hostNoGrid) {
    itensGerenciar.push({
      id: 'pontua',
      titulo: hostNoGrid.nao_pontua ? (souHost ? 'Vou correr e pontuar' : 'O host vai correr') : (souHost ? 'Só vou organizar' : 'O host só vai organizar'),
      texto: hostNoGrid.nao_pontua ? 'Hoje o host está como organizador, fora do resultado' : 'Fica no grid, fora do resultado e sem DNS',
      corpo: (
        <>
          <small className="fraco">
            {hostNoGrid.nao_pontua
              ? `${souHost ? 'Você está' : 'O host está'} como organizador: fica no grid, mas fora do resultado e sem DNS, e não conta para o mínimo de pilotos.`
              : 'Se for só organizar, marque que não pontua: o host fica no grid (ocupa a vaga dele na sala), mas fora do resultado e sem DNS. Dá para mudar até o início do lobby.'}
          </small>
          <div>
            <button type="button" className="botao secundario" disabled={acao.enviando}
              onClick={() => executar(() => rpc('definir_host_nao_pontua', { p_lobby: id, p_nao_pontua: !hostNoGrid.nao_pontua }))}>
              {hostNoGrid.nao_pontua ? 'Vou correr e pontuar' : 'Só vou organizar (não pontuo)'}
            </button>
          </div>
        </>
      ),
    });
  }
  if (podePassarHost && !etapa && (souHost || ehAdministrador(piloto))) {
    const esgotado = trocasDeHost >= parametros.passarHostMax;
    itensGerenciar.push({
      id: 'host', titulo: 'Passar o host',
      texto: esgotado ? 'O host deste lobby já foi passado' : conviteHost ? 'Convite aguardando resposta'
        : parametros.passarHostMax === 1 ? 'Uma vez por lobby' : `Até ${parametros.passarHostMax} vezes por lobby`,
      corpo: <PassarHostForm lobbyId={id} hostId={lobby.host_id} grid={grid} convite={conviteHost} esgotado={esgotado} onMudou={() => recarregar(true)} />,
    });
  }
  // O lobby salvo (seção 37) ainda é só do GT7.
  if (podeSalvarLobby && !f1 && !acc) {
    itensGerenciar.push({
      id: 'modelo', titulo: 'Salvar como modelo', texto: 'Para criar este lobby de novo no Criar lobby',
      corpo: (
        <>
          <small className="fraco">
            Guarda a pista, os carros, as vagas e as regras como modelo, para usar de novo no Criar lobby. Data, horário e código da sala ficam de fora.
          </small>
          <SalvarModelo rotulo="Salvar como modelo" sugestao={lobby.nome} onSalvar={(nome) => salvarLobbyDe(id, nome)} />
        </>
      ),
    });
  }
  itensGerenciar.push({
    id: 'cancelar', titulo: 'Cancelar lobby', texto: 'Grid e fila são avisados; ninguém é punido', perigo: true,
    corpo: (
      <>
        <small className="fraco">
          {souHost
            ? 'O host não sai do lobby que criou: sair é cancelar. Grid e fila são avisados, e ninguém é punido.'
            : 'Como organização do paddock, você pode cancelar este lobby. Grid, fila e o host são avisados, e ninguém é punido.'}
        </small>
        <div>
          <BotaoConfirmar desabilitado={acao.enviando} confirmar="Cancelar mesmo"
            onConfirmar={() => executar(() => rpc('cancelar_lobby', { p_lobby: id }))}>
            Cancelar lobby
          </BotaoConfirmar>
        </div>
      </>
    ),
  });
  // Lobby estruturado (seção 61.8): até a largada da Corrida 1, adiar, passar o host e cancelar são pelo bloco, na Corrida 1.
  const itensDoLobby = inscricaoPelaCorrida1
    ? itensGerenciar.filter((it) => !['adiar', 'host', 'cancelar'].includes(it.id))
    : itensGerenciar;

  return (
    <div className={principal ? 'ld com-barra' : 'ld'}>
      <PuxarParaAtualizar aoAtualizar={() => recarregar(true)} />
      {/* Passar o host (seção 44): convite para este piloto assumir o lobby */}
      {aberto && noGrid && conviteHost?.para_id === piloto?.id && (
        <ConviteParaSerHost lobbyId={id} hostPsn={hostPsn} exigeCodigo={!f1 && !acc && (!!codigo || confirmacaoAberta)} f1={f1} onMudou={() => recarregar(true)} />
      )}

      {/* 1. Capa: foto da pista, etiquetas, compartilhar, nome, horário e host */}
      <ImagemPista pista={lobby.pista} className={`ld-capa${visualDoCampeonato(etapa?.campeonato_id) ? ` ${visualDoCampeonato(etapa?.campeonato_id)!.classe}` : ''}`}>
        <div className="ld-capa-topo">
          <span className="ld-chips">
            <span className="ld-chip"><Status status={lobby.status} /></span>
            {!f1 && !acc && <span className="ld-chip gt7">{SIGLA_JOGO.gt7}</span>}
            {f1 && <span className="ld-chip f1">{SIGLA_JOGO.f1}</span>}
            {acc && <span className="ld-chip acc">{SIGLA_JOGO.acc}</span>}
            {(parametros.moduloPi || lobby.tipo === 'competitiva' || f1) && (lobby.tipo === 'competitiva'
              ? <span className={parametros.moduloPi ? 'ld-chip pi' : 'ld-chip'}>{parametros.moduloPi ? 'Vale PI' : 'Competitiva de teste'}</span>
              : <span className="ld-chip">{etapa ? 'Liga' : 'Amistosa'}</span>)}
            {/* Público verde, privado roxo, exclusivo dourado (seção 60.6). */}
            {lobby.paddock_id ? (
              <Link to={`/paddock/${lobby.paddock_id}`} className={`ld-chip onde-${exclusivo ? 'exclusivo' : 'privado'}`}
                title={exclusivo ? 'Lobby exclusivo: só os pilotos apoiadores e os moderadores do paddock participam'
                  : 'Lobby privado: só os membros do paddock participam'}>
                {etiquetaOnde(exclusivo ? 'exclusivo' : 'privado', sigla)}
              </Link>
            ) : <span className="ld-chip onde-publico" title="Lobby público: todos veem e participam">🌐 Público</span>}
            {lobby.adiado && <span className="ld-chip adiado">Adiado</span>}
            {lobby.formato_time && <span className="ld-chip time">{textoFormato(lobby.formato_time)}</span>}
            {/* Lobby estruturado (seção 61.11): as corridas do bloco, a atual em destaque. */}
            {estrutura.map((c) => (
              <Link key={c.id} to={`/lobby/${c.id}`} className="ld-chip estrutura" aria-current={c.id === lobby.id ? 'page' : undefined}>
                Corrida {c.estrutura_ordem} · {formatarHora(c.horario_largada)}
              </Link>
            ))}
            {etapa && <Link to={`/campeonato/${etapa.campeonato_id}`} className="ld-chip">🏆 Etapa {etapa.etapa}</Link>}
            {evento && <Link to={`/evento/${evento.id}`} className="ld-chip evento">Evento · {textoMultiplicador(evento.multiplicador)}</Link>}
            {cfg.carro_livre && !f1 && (
              <button type="button" className="ld-chip livre" onClick={irParaLimites}>🏁 Limites do carro</button>
            )}
            {regrasHost.length > 0 && (
              <button type="button" className="ld-chip regras" onClick={irParaRegras}>
                ⚠ {regrasHost.length} {regrasHost.length === 1 ? 'regra' : 'regras'}
              </button>
            )}
          </span>
          <BotaoCompartilhar titulo={lobby.nome}
            texto={`${lobby.nome}: ${lobby.pista}, ${formatarDia(lobby.horario_largada)} às ${formatarHora(lobby.horario_largada)}`} />
        </div>
        <div className="ld-capa-base">
          <h1>{lobby.nome}</h1>
          <p className="ld-quando">
            <b>{formatarHora(lobby.horario_largada)}</b>
            <span>
              {formatarDia(lobby.horario_largada)}
              {aberto && <> · <span className="ld-falta">começa {tempoRelativo(lobby.horario_largada, agora)}</span></>}
              {corrida_inicio && <> · corrida às {formatarHora(corrida_inicio)}</>}
            </span>
          </p>
          <div className="ld-host-linha">
            <p className="ld-host">
              Host <LinkPiloto id={lobby.host_id} psn={hostPsn} />
              {lobby.adiado && <s> antes {formatarDataHora(lobby.horario_original)}</s>}
            </p>
            <BotaoPilotos grid={grid} total={lobby.vagas} cartas={cartas} onAbrir={() => setPilotosAbertos(true)} />
          </div>
        </div>
      </ImagemPista>

      {/* 2. Faixa de 3 blocos */}
      <div className="ld-faixa">
        <div className="ld-faixa-pista">
          <TracadoPista pista={lobby.pista} tamanho={30} />
          <small>Pista</small>
          <b title={lobby.pista}>{pistaCurta || '—'}</b>
          {lobby.pista !== pistaCurta && <span title={lobby.pista}>{lobby.pista}</span>}
        </div>
        <div className={carroLivre ? 'ld-faixa-livre' : undefined}>
          <small>Carros</small>
          <b title={carrosTitulo}>{carrosTitulo}</b>
          <span>{carrosSub}</span>
          {carroLivre && <button type="button" className="link-botao" onClick={irParaLimites}>4 limites ›</button>}
        </div>
        <div>
          <small>Corrida</small>
          <b>{duracao ?? '—'}</b>
          <span>{paradas ?? '—'}</span>
        </div>
      </div>

      {corridasF1.length > 1 && (
        <CorridasF1 lobbyId={lobby.id} corridas={corridasF1} resultados={extras} meuId={piloto?.id}
          publicadas={new Set([...(temResultado ? [1] : []), ...extras.keys()])} podeEnviar={podeEnviarResultado} />
      )}

      {carroLivre && minha && (
        <div className="ld-seu-carro">
          <small>Seu carro</small>
          <span>{etiquetasCarroLivre(carroLivre).map((t) => <span key={t} className="ld-pneu">{t}</span>)}</span>
        </div>
      )}

      {/* 3. Avisos do lobby */}
      {evento && (
        <p className="ld-aviso">
          Corrida do evento <Link to={`/evento/${evento.id}`}>{evento.nome}</Link>: os pontos da posição valem{' '}
          {textoMultiplicador(evento.multiplicador)} no PI (DNF, DSQ e DNS continuam iguais). Quem somar mais pontos no evento ganha a insígnia no perfil.
        </p>
      )}
      {etapa && (etapa.a_completar && lobby.estado === 'agendado' ? (
        <p className="aviso atencao ld-aviso-forte">
          <b>Etapa a completar:</b> falta definir a pista. A confirmação de presença só abre depois.{' '}
          {gestorLobby && aberto && <Link to={`/lobby/${id}/editar`}>Completar em Editar lobby</Link>}
        </p>
      ) : (
        <p className="ld-aviso">
          Etapa {etapa.etapa} do campeonato{etapa.nome ? <> <Link to={`/campeonato/${etapa.campeonato_id}`}>{etapa.nome}</Link></> : ' do paddock'}:
          {' '}os pontos são só do campeonato e não mexem no PI.
        </p>
      ))}
      {lobby.virou_amistosa_em && (
        <p className="aviso ld-aviso-forte">
          Começou com menos de {parametros.minimoPilotosCompetitiva} pilotos e <b>virou amistosa</b>: não vale PI e ninguém leva DNS.
        </p>
      )}
      {multi && (
        <p className="ld-aviso">
          <b>Multiclasse:</b> {vagasPorClasse} vagas na Gr.3 e {vagasPorClasse} na Gr.1, cada classe com a sua fila. Dois vencedores e duas
          poles, um de cada classe{lobby.tipo === 'competitiva' ? '; o PI é calculado dentro da classe' : ''}. BoP ligado. {REGRA_VGT}.
        </p>
      )}
      {original && (
        <p className="ld-aviso">
          Lobby secundário de <Link to={`/lobby/${original.id}`}>{original.nome}</Link>: nasceu da fila de espera, com as mesmas regras e o mesmo horário.
        </p>
      )}
      {original && naFilaDoOriginal && aberto && !minha && (
        <div className="aviso atencao ld-aviso-forte">
          <p>Você está na fila de <b>{original.nome}</b>. Quer vir para este lobby? Você sai daquela fila e entra aqui.</p>
          <button type="button" className="botao" disabled={acao.enviando} onClick={() => irParaSecundario(original.id)}>Sim, me mover</button>
        </div>
      )}
      {lobby.cancelado_por === 'comissario' && (
        <p className="aviso ld-aviso-forte">
          <b>Invalidado pelo comissário:</b> a corrida não valeu e ninguém perdeu PI.
        </p>
      )}
      {lobby.sem_codigo_em && (
        <p className="aviso ld-aviso-forte">
          <b>Cancelado no início:</b> o host não informou o código da sala. Ninguém do grid foi punido.
        </p>
      )}

      {/* 4. Código da sala, conforme a situação; na F1, o convite pelo EA ID */}
      {f1 && aberto && (gestorSala || noGrid) && (
        <ConviteF1 gestor={gestorSala} grid={grid} meuEaId={piloto?.ea_id ?? null} hostId={lobby.host_id} />
      )}
      {acc && gestorSala && salaEditavel && aberto && !codigo && !trocandoCodigo && (
        <p className="ld-codigo-vazio">
          Sala sem senha. Se a sala do ACC tiver senha, informe aqui: só o grid vê.{' '}
          <button type="button" className="link-botao" onClick={() => setTrocandoCodigo(true)}>Informar senha</button>
        </p>
      )}
      {!f1 && gestorSala && salaEditavel && (aberto || codigo) && (acc ? trocandoCodigo : !codigo || trocandoCodigo) && (
        <section className="secao-curta">
          {!codigo && !acc && (
            <p className="aviso atencao">
              {parametros.hostSemCodigo ? (
                <>Informe o código da sala até <b>{formatarHora(lobby.horario_largada)}</b>, senão o lobby é cancelado
                  {/* Só a competitiva com o mínimo no grid pune o host (cálculo 4.8, seção 5.11). */}
                  {lobby.tipo === 'competitiva' && parametros.moduloPi && parametros.punicaoHostSemCodigo > 0
                    ? <> e, com {parametros.minimoPilotosCompetitiva} ou mais pilotos no grid, você perde <b>{parametros.punicaoHostSemCodigo} PI</b>.</>
                    : '.'}</>
              ) : (
                <>Informe o código da sala até <b>{formatarHora(limiteCodigo)}</b>.</>
              )}
            </p>
          )}
          <FormCodigo atual={codigo} acc={acc} onSalvar={salvarCodigo} onCancelar={codigo || acc ? () => setTrocandoCodigo(false) : undefined} />
        </section>
      )}
      {!f1 && lobby.estado === 'agendado' && codigo && !trocandoCodigo && (gestorSala || noGrid) && (
        <div className="ld-codigo">
          <span>
            <small>{acc ? 'Senha da sala' : 'Código da sala'}</small>
            <b>{codigo}</b>
          </span>
          <span className="ld-codigo-acoes">
            {gestorSala && salaEditavel && (
              <button type="button" className="botao secundario pequeno" onClick={() => setTrocandoCodigo(true)}>Trocar</button>
            )}
            {!principal?.copia && (
              <button type="button" className="botao pequeno" onClick={copiar}>{copiado ? 'Copiado' : 'Copiar'}</button>
            )}
          </span>
        </div>
      )}
      {!f1 && aberto && !codigo && noGrid && !gestorSala && (
        <p className="ld-codigo-vazio">{acc
          ? 'Sala sem senha por enquanto: se o host puser uma, ela aparece aqui.'
          : `O código da sala aparece aqui até ${formatarHora(limiteCodigo)}.`}</p>
      )}
      {aberto && !noGrid && !gestorSala && (
        <p className="ld-codigo-vazio">{f1
          ? 'Lobby de F1: o host convida o grid pelo EA ID. Para entrar, informe o seu EA ID no perfil.'
          : acc ? 'Lobby de ACC: PS5 e Xbox juntos. Se a sala tiver senha, ela aparece aqui para quem estiver no grid.'
          : 'O código da sala aparece aqui para quem estiver no grid.'}</p>
      )}


      {/* 5. Resultado (depois da corrida) ou a situação de quem está no lobby; o grid fica no menu lateral (seção 82) */}
      {temResultado ? (
        <section className="ld-painel" aria-label="Resultado">
          <>
            <div className="ld-cab">
              <span><b>{corridasF1.length > 1 ? 'Resultado da corrida 1' : 'Resultado'}</b> · {corrida!.tipo_final === 'competitiva' ? 'Competitiva' : corrida!.modo_pi === 'so_dns' ? 'Virou amistosa: só os DNS valem' : etapa ? 'Liga' : 'Amistosa'}</span>
            </div>
            {temTimes && (
              <>
                <TabelaTimes inscricoes={inscricoes} resultado={resultado} meuId={piloto?.id} />
                <h3 className="ld-sub">Ordem de chegada</h3>
              </>
            )}
            {(multi && resultado.some((r) => r.classe) ? CLASSES.map((c) => [c, resultado.filter((r) => r.classe === c)] as const)
              : [[null, resultado] as const]).map(([classe, linhas]) => {
              // Multiclasse: cada classe com o seu 1º, a sua pole e a sua volta mais rápida.
              const voltaRapidaDaLista = classe ? Math.min(...linhas.map((r) => r.melhor_volta_ms ?? Infinity)) : voltaMaisRapida;
              return (
            <div key={classe ?? 'todos'}>
            {classe && <h3 className="ld-sub">{classe}</h3>}
            {verDestaques && (
              <DestaquesCorrida dados={destaquesDaCorrida(linhas.map((r) => ({
                pilotoId: r.piloto_id, nome: r.nome_informado, posicao: r.posicao, largada: r.posicao_largada,
                status: r.status, melhorVoltaMs: r.melhor_volta_ms,
              })), { reiMinimo: parametros.destaqueReiMinimo })}
                revelar={etapa ? `${lobby.id}:${classe ?? 'todos'}` : undefined} />
            )}
            <ol className="ld-lista">
              {ordenarResultado(linhas.map((r) => ({
                pilotoId: r.piloto_id, nome: r.nome_informado, nomeOriginal: r.nome_informado,
                posicao: r.posicao, status: r.status, melhorVoltaMs: r.melhor_volta_ms,
              }))).map((r) => {
                const delta = r.pilotoId ? deltas[r.pilotoId] : undefined;
                // Classificação (seção 46): de onde largou e quantas posições ganhou até a chegada.
                const largou = r.pilotoId ? largadaDe.get(r.pilotoId) : undefined;
                const ganhou = largou && r.status === 'FIN' && r.posicao ? largou - r.posicao : 0;
                const fin = r.status === 'FIN';
                const classePos = fin ? (r.posicao && r.posicao <= 3 ? `p${r.posicao}` : '') : `st ${r.status.toLowerCase()}`;
                const maisRapida = !!r.melhorVoltaMs && r.melhorVoltaMs === voltaRapidaDaLista;
                return (
                  <li key={`${r.pilotoId}-${r.nome}`} className={r.pilotoId && r.pilotoId === piloto?.id ? 'eu' : undefined}>
                    <span className={`ld-num ${classePos}`}>{fin ? `${r.posicao}º` : r.status}</span>
                    <MicroCarta pilotoId={r.pilotoId} psnId={r.nome} carta={r.pilotoId ? cartas.get(r.pilotoId) : null}
                      avatarCaminho={avatarDe(r.pilotoId)} />
                    <span className="ld-quem">
                      <span className="ld-nome"><strong><LinkPiloto id={r.pilotoId} psn={r.nome} /></strong></span>
                      <span className="ld-detalhe">
                        {r.pilotoId && timeDe.has(r.pilotoId) && <SeloTime numero={timeDe.get(r.pilotoId)!} />}
                        {r.melhorVoltaMs
                          ? <span className={maisRapida ? 'volta-rapida' : undefined} title={maisRapida ? 'Volta mais rápida' : 'Melhor volta'}>
                              {maisRapida && '⚡ '}{formatarVolta(r.melhorVoltaMs)}
                            </span>
                          : !fin && <span>{r.status === 'DNF' ? 'Não terminou' : r.status === 'DSQ' ? (r.pilotoId && motivoDsqDe.get(r.pilotoId)) || 'Desclassificado' : 'Não largou'}</span>}
                        {largou && <span>{largou === 1 ? 'Pole' : `Largou em ${largou}º`}{ganhou > 0 ? ` · ▲ ${ganhou}` : ''}</span>}
                      </span>
                    </span>
                    <span className="ld-dir">
                      {verPi && delta !== undefined && <><b className={classeDelta(delta)}>{formatarDelta(delta)}</b><small>PI</small></>}
                    </span>
                  </li>
                );
              })}
            </ol>
            </div>
              );
            })}
            {corrida!.fora_do_lobby?.length > 0 && (
              <p className="pequeno fraco ld-nota">
                {corrida!.fora_do_lobby.length === 1 ? 'Também aparece no print, mas não estava no lobby' : 'Também aparecem no print, mas não estavam no lobby'}
                {' '}(fora do resultado, PI não afetado): {corrida!.fora_do_lobby.join(', ')}.
              </p>
            )}
            {corrida!.modo_pi !== 'nenhum' && !corrida!.pi_processado_em && (
              <p className="pequeno fraco ld-nota">O PI desta corrida está sendo calculado.</p>
            )}
            {podeEnviarResultado && (
              <div className="ld-nota">
                <Link to={`/lobby/${id}/resultado`} className="botao secundario">Corrigir resultado</Link>
              </div>
            )}
            {prints.some((p) => p.tipo === 'resultado') && (
              <div className="secao-curta">
                <h3 className="ld-sub">Print do resultado</h3>
                <PrintsResultado lobbyId={lobby.id} prints={prints.filter((p) => p.tipo === 'resultado')} />
              </div>
            )}
            {/* Print do grid de largada (seção 46.1a), quando o host mandou. */}
            {prints.some((p) => p.tipo === 'classificacao') && (
              <div className="secao-curta">
                <h3 className="ld-sub">Print da classificação</h3>
                <PrintsResultado lobbyId={lobby.id} prints={prints.filter((p) => p.tipo === 'classificacao')} />
              </div>
            )}
            {(lobby.tipo === 'competitiva' || etapa) && !corrida!.tipo_mudado_por_supervisor && (
              <ContestacaoResultado corrida={corrida!} resultado={resultado} contestacoes={contestacoes}
                hostId={lobby.host_id} agora={agora} onMudou={() => recarregar(true)} soLista={podeIncidente} />
            )}
          </>
        </section>
      ) : (
        <div className="ld-situacao">
          <>
            {lobby.formato_time && lobby.times_formados_em && (
              <div className="times-formados">
                <h2>Times</h2>
                <TimesFormados inscricoes={inscricoes} meuId={piloto?.id} />
              </div>
            )}
            {lobby.formato_time && !lobby.times_formados_em && lobby.estado === 'agendado' && <ExplicacaoTime lobby={lobby} />}
            {multi && aberto && minha && outraClasse && (
              <div className="minha-situacao">
                <span className="fraco">
                  Você está na <b>{minha.classe}</b>{minha.situacao === 'fila' ? ' (na fila)' : ''}.
                  {contaClasse[outraClasse].grid < vagasPorClasse ? ` A ${outraClasse} tem vaga.` : ` A ${outraClasse} está cheia.`}
                </span>
                {(contaClasse[outraClasse].grid < vagasPorClasse || minha.situacao === 'fila') && (
                  <BotaoConfirmar classe="link-botao" desabilitado={acao.enviando} confirmar={`Ir para a ${outraClasse}`}
                    onConfirmar={() => trocarClasse(outraClasse)}>
                    Trocar para a {outraClasse}
                  </BotaoConfirmar>
                )}
              </div>
            )}

            {/* Minha situação e a saída, discretas (o grid está no menu lateral) */}
            {aberto && noGrid && !souHost && !inscricaoPelaCorrida1 && (
              <div className="minha-situacao">
                <span className="fraco">
                  {minha.presenca_confirmada_em
                    ? 'Presença confirmada.'
                    : confirmacaoAberta
                      ? 'Confirme sua presença para garantir a vaga.'
                      : `A confirmação de presença abre ${parametros.confirmacaoMinAntes} min antes do início do lobby.`}
                </span>
                {minha.presenca_confirmada_em ? (
                  <button type="button" className="link-botao perigo" disabled={acao.enviando}
                    onClick={() => setAviso({ tipo: 'sair' })}>
                    Sair do grid
                  </button>
                ) : (
                  <BotaoConfirmar classe="link-botao perigo" desabilitado={acao.enviando}
                    confirmar={saidaGeraDns ? 'Sair e levar DNS' : 'Sair do grid'}
                    onConfirmar={sair}>
                    Sair do grid
                  </BotaoConfirmar>
                )}
                {saidaGeraDns && (
                  <p className="pequeno" style={{ color: 'var(--vermelho)', flexBasis: '100%' }}>
                    Faltam menos de {parametros.saidaSemPenalidadeMinAntes} min para o início do lobby: sair agora conta como DNS ({pontosDns} PI).
                  </p>
                )}
                {saidaLivrePelaFila && (
                  <p className="pequeno" style={{ flexBasis: '100%' }}>
                    Tem piloto na fila: se sair agora, a vaga vai para ele e você não leva DNS.
                  </p>
                )}
              </div>
            )}

            {lobby.formato_time === 'escolha' && aberto && minha && (
              <PainelDupla lobbyId={id} minha={minha} inscricoes={inscricoes} convites={convites}
                ocupado={acao.enviando} executar={executar} />
            )}

            {lobby.formato_time === 'escolha' && aberto && gestorLobby && (
              <SortearDuplas lobbyId={id} inscricoes={inscricoes} confirmacaoAberta={confirmacaoAberta}
                ocupado={acao.enviando} executar={executar} />
            )}

            {podeEscolherCarro && minha && (
              <PainelCarroDupla lobby={lobby} minha={minha} inscricoes={inscricoes} prazo={prazoCarro}
                ocupado={acao.enviando} executar={executar} />
            )}

            {removidoPeloHost && (
              <div className="minha-situacao">
                <span className="fraco">O host removeu você deste lobby. Você não pode entrar de novo.</span>
              </div>
            )}
            {aberto && minha?.situacao === 'fila' && !inscricaoPelaCorrida1 && (
              <div className="minha-situacao">
                <span className="fraco">Você é o {posicaoNaFila}º da fila. Se abrir vaga, você entra no grid e recebe um aviso.</span>
                <button type="button" className="link-botao perigo" disabled={acao.enviando}
                  onClick={sair}>
                  Sair da fila
                </button>
              </div>
            )}
            {aberto && minha?.situacao === 'fila' && secundario && secundario.estado === 'agendado' && (
              <div className="aviso atencao ld-aviso-forte">
                <p>A fila ganhou um lobby igual, no mesmo horário: <Link to={`/lobby/${secundario.id}`}>{secundario.nome}</Link>. Quer ir? Você sai desta fila e entra lá.</p>
                <button type="button" className="botao" disabled={acao.enviando} onClick={() => irParaSecundario(id)}>Sim, me mover</button>
              </div>
            )}
            {aberto && minha?.situacao === 'fila' && !secundario && !original && !etapa && !lobby.estrutura_id && podeLobbySecundario
              && fila.length >= parametros.lobbySecundarioFilaMin && (
              <div className="minha-situacao">
                <span className="fraco">
                  A fila tem {fila.length} pilotos. Você pode criar um lobby igual, no mesmo horário, e ser o host; os outros da fila recebem o convite.
                  Só dá para fazer uma vez por lobby.
                </span>
                <BotaoConfirmar classe="botao secundario" confirmar="Criar e ser o host" desabilitado={acao.enviando} onConfirmar={criarSecundario}>
                  Criar lobby secundário
                </BotaoConfirmar>
              </div>
            )}
          </>
        </div>
      )}

      {/* Relatar um problema (seção 26.8): no lançamento do resultado (contestação) ou com um piloto na
          pista (incidente). Só para quem enxerga o incidente; os outros contestam embaixo do resultado. */}
      {!aberto && (
        <ProblemasCorrida lobby={lobby} grid={grid} etapa={!!etapa} agora={agora} corrida={corrida}
          resultado={resultado} contestacoes={contestacoes} onMudou={() => recarregar(true)} />
      )}

      {discord && (
        <a className="ld-discord" href={discord} target="_blank" rel="noopener noreferrer">
          <svg viewBox="0 0 24 24" width="20" height="20" fill="currentColor" aria-hidden>
            <path d="M19.3 5.3A16.6 16.6 0 0 0 15.2 4l-.5 1a15 15 0 0 0-5.4 0l-.5-1a16.6 16.6 0 0 0-4.1 1.3C2.1 9.2 1.4 13 1.8 16.7a16.7 16.7 0 0 0 5 2.5l1.1-1.7c-.6-.2-1.2-.5-1.7-.9l.4-.3a11.9 11.9 0 0 0 10.8 0l.4.3c-.5.4-1.1.7-1.7.9l1.1 1.7a16.6 16.6 0 0 0 5-2.5c.5-4.3-.7-8.1-2.9-11.4ZM8.7 14.5c-1 0-1.8-.9-1.8-2s.8-2 1.8-2 1.8.9 1.8 2-.8 2-1.8 2Zm6.6 0c-1 0-1.8-.9-1.8-2s.8-2 1.8-2 1.8.9 1.8 2-.8 2-1.8 2Z" />
          </svg>
          <span><b>Discord do lobby</b><small>{textoDiscord(discord)}</small></span>
          <span className="in-seta" aria-hidden>↗</span>
        </a>
      )}
      {discord !== DISCORD_COMUNIDADE && <LinkDiscordComunidade />}

      {/* 6. Configuração, direto na página */}
      <section className="ld-painel ld-config-secao" aria-labelledby="ld-titulo-config">
        <h2 id="ld-titulo-config" className="ld-titulo">Configuração</h2>
        <ConfiguracaoLobby lobby={lobby} />
      </section>

      {/* Módulo PI desligado: o administrador ainda envia resultado e print (seção 0 e 20).
          Amistosa sem resultado obrigatório: envio opcional (seção 5.8). */}
      {semPrazo && podeEnviarResultado && !corrida && principal?.texto !== 'Enviar resultado' && corridasF1.length === 1 && (
        <section className="secao">
          <Link to={`/lobby/${id}/resultado`} className="botao secundario">
            {amistosaOpcional ? 'Enviar resultado (opcional)' : 'Enviar resultado'}
          </Link>
          {amistosaOpcional
            ? <p className="fraco">A amistosa não precisa de resultado. Se quiser registrar a ordem de chegada (sem PI), envie antes de encerrar o lobby.</p>
            : <p className="aviso-admin">Visível só para você: módulo PI desligado</p>}
        </section>
      )}

      {/* 6. Gerenciar lobby, recolhido; some quando o lobby começa */}
      {gestorLobby && aberto && (
        <details className="ld-gerenciar">
          <summary>
            Gerenciar lobby
            <small>{itensDoLobby.length} opções</small>
          </summary>
          <ul>
            {itensDoLobby.map((item) => {
              const conteudo = (
                <>
                  <span><b>{item.titulo}</b><small>{item.texto}</small></span>
                  <span className="ld-seta" aria-hidden>›</span>
                </>
              );
              const classe = `ld-ger-item${item.perigo ? ' perigo' : ''}`;
              return (
                <li key={item.id}>
                  {item.link
                    ? <Link to={item.link} className={classe}>{conteudo}</Link>
                    : (
                      <button type="button" className={classe} aria-expanded={itemAberto === item.id}
                        onClick={() => setItemAberto(itemAberto === item.id ? null : item.id)}>
                        {conteudo}
                      </button>
                    )}
                  {itemAberto === item.id && item.corpo && <div className="ld-ger-corpo">{item.corpo}</div>}
                </li>
              );
            })}
          </ul>
        </details>
      )}

      {/* O administrador passa o host de qualquer lobby (seção 44), mesmo sem ser o host */}
      {ehAdministrador(piloto) && !gestorLobby && aberto && !etapa && (
        <section className="secao">
          <PassarHostForm lobbyId={id} hostId={lobby.host_id} grid={grid} convite={conviteHost}
            esgotado={trocasDeHost >= parametros.passarHostMax} onMudou={() => recarregar(true)} />
        </section>
      )}

      {/* Guardar a configuração como modelo (seção 37.2): qualquer piloto, mesmo sem correr (06/11);
          antes da largada, o host e o administrador têm a opção no Gerenciar lobby */}
      {podeSalvarLobby && !f1 && !acc && !(aberto && (gestorLobby || ehAdministrador(piloto))) && (
        <section className="secao">
          <div className="pilha" style={{ gap: '.4rem' }}>
            <span className="rotulo-campo">Salvar a configuração deste lobby</span>
            <small className="fraco">
              Guarda a pista, os carros, as vagas e as regras desta corrida como modelo, para usar de novo no Criar lobby. Data, horário, código da sala, grid e resultado ficam de fora.
            </small>
            <SalvarModelo rotulo="Salvar como modelo" sugestao={lobby.nome} onSalvar={(nome) => salvarLobbyDe(id, nome)} />
          </div>
        </section>
      )}

      {/* Registro do lobby, só para os comissários e o administrador (seção 45.4) */}
      {supervisor && (
        <section className="secao">
          <RegistroLobby lobbyId={id} />
        </section>
      )}

      {acao.erro && <div style={{ marginTop: '1rem' }}><Erro>{acao.erro}</Erro></div>}

      {aviso?.tipo === 'sair' && (
        <JanelaAviso titulo="Sair com presença confirmada?" confirmar={saidaGeraDns ? 'Sair e levar DNS' : 'Sair mesmo'}
          onFechar={() => setAviso(null)} onConfirmar={() => { setAviso(null); sair(); }}>
          <p>Você já confirmou presença em <b>{lobby.nome}</b>. O host conta com você no grid.</p>
          <p>Se sair, sua vaga vai para o 1º da fila. Para voltar, você entra de novo no fim da fila (e sobe já confirmado) ou no grid, se sobrar vaga (aí precisa confirmar outra vez).</p>
          {saidaGeraDns && (
            <p style={{ color: 'var(--vermelho)' }}>
              Faltam menos de {parametros.saidaSemPenalidadeMinAntes} min para o início do lobby: sair agora conta como DNS ({pontosDns} PI).
            </p>
          )}
          {saidaLivrePelaFila && (
            <p>Tem piloto na fila: a vaga vai para ele e você não leva DNS.</p>
          )}
        </JanelaAviso>
      )}
      {aviso?.tipo === 'carro_livre' && carroLivre && (
        <JanelaAviso titulo={lobby.status === 'lotado' ? 'Entrar na fila' : 'Entrar no grid'} icone="🏁" classeConfirmar="botao"
          confirmar={lobby.status === 'lotado' ? 'Entrar na fila' : 'Entrar no grid'}
          onFechar={() => setAviso(null)} onConfirmar={() => { setAviso(null); executar(() => rpc('entrar_lobby', { p_lobby: id })); }}>
          <div className="ld-seu-carro">
            <small>Limites do carro</small>
            <span>{etiquetasCarroLivre(carroLivre).map((t) => <span key={t} className="ld-pneu">{t}</span>)}</span>
          </div>
          <p className="pequeno fraco">Fora dos limites: DSQ.</p>
        </JanelaAviso>
      )}
      {aviso?.tipo === 'classe' && (
        <EscolherClasse nome={lobby.nome} vagasPorClasse={vagasPorClasse} inscricoes={inscricoes} ocupado={acao.enviando}
          onEscolher={entrarNaClasse} onFechar={() => setAviso(null)} />
      )}
      {aviso?.tipo === 'remover' && (
        <JanelaAviso titulo="Remover piloto confirmado?" confirmar="Remover mesmo"
          onFechar={() => setAviso(null)} onConfirmar={() => { const i = aviso.inscricao; setAviso(null); remover(i); }}>
          <p><b>{aviso.inscricao.piloto.psn_id}</b> já confirmou presença neste lobby.</p>
          <p>Ao remover, o piloto sai do grid, recebe um aviso e não pode entrar de novo neste lobby. A vaga vai para o 1º da fila. Não há penalidade para o piloto.</p>
        </JanelaAviso>
      )}

      <PilotosLobby aberto={pilotosAbertos} onAbrir={abrirPilotos} onFechar={fecharPilotos} grupos={gruposPilotos} resumo={resumoPilotos}
        vagas={{ confirmados: mostrarPresenca ? confirmadosComHost : 0, ocupadas: grid.length, total: lobby.vagas }}
        cartas={cartas} hostId={lobby.host_id} meuId={piloto?.id} verPi={verPi} mostrarPresenca={mostrarPresenca}
        detalhe={detalheInscricao} acoes={acoesInscricao} />

      {/* 7. Ação principal fixa embaixo */}
      {principal && (
        <div className="barra-acao ld-barra">
          {principal.marcar && (
            <label className="opcao">
              <input type="checkbox" checked={carroOk} onChange={(e) => setCarroOk(e.target.checked)} /> {principal.marcar}
            </label>
          )}
          <button type="button" className="botao largo" disabled={acao.enviando || (!!principal.marcar && !carroOk)} onClick={principal.fazer}>
            {principal.texto}
          </button>
          {principal.nota && <p className="pequeno fraco">{principal.nota}</p>}
        </div>
      )}
    </div>
  );
}

/** Menu de compartilhar do aparelho (celular); sem ele, copia o link. Botão redondo na capa. */
function BotaoCompartilhar({ titulo, texto }: { titulo: string; texto: string }) {
  const [copiado, setCopiado] = useState(false);
  const compartilhar = async () => {
    const url = window.location.href;
    if (navigator.share) {
      try {
        await navigator.share({ title: titulo, text: texto, url });
      } catch {
        // cancelado pelo usuário
      }
      return;
    }
    try {
      await navigator.clipboard.writeText(`${texto}\n${url}`);
      setCopiado(true);
      setTimeout(() => setCopiado(false), 2500);
    } catch {
      window.prompt('Copie o link do lobby:', url);
    }
  };
  return (
    <button type="button" className={copiado ? 'ld-partilhar copiado' : 'ld-partilhar'} onClick={compartilhar}
      aria-label={copiado ? 'Link copiado' : 'Compartilhar lobby'} title="Compartilhar lobby">
      <Icone.Compartilhar />
      {copiado && <span>Link copiado</span>}
    </button>
  );
}

/**
 * Lobby de F1 (seção 62): no lugar do código da sala, o host convida cada piloto pelo EA ID no
 * jogo (crossplay). O host vê a lista para copiar; quem está no grid vê o próprio EA ID.
 */
function ConviteF1({ gestor, grid, meuEaId, hostId }: { gestor: boolean; grid: Inscricao[]; meuEaId: string | null; hostId: string }) {
  const [copiado, setCopiado] = useState(false);
  const convidar = grid.filter((i) => i.piloto_id !== hostId);
  const nomes = convidar.map((i) => i.piloto.ea_id ?? i.piloto.psn_id);
  const copiar = async () => {
    try {
      await navigator.clipboard.writeText(nomes.join('\n'));
      setCopiado(true);
      setTimeout(() => setCopiado(false), 2000);
    } catch { /* navegador sem permissão: a lista continua visível */ }
  };
  if (!gestor) {
    return (
      <p className="ld-codigo-vazio">
        Lobby de F1: o host convida você no jogo pelo EA ID <b>{meuEaId ?? '—'}</b>. Fique de olho nos convites da F1 perto do início.
      </p>
    );
  }
  return (
    <div className="ld-codigo">
      <span>
        <small>Convide pelo EA ID no jogo</small>
        <b>{nomes.length ? `${nomes.length} ${nomes.length === 1 ? 'piloto' : 'pilotos'} no grid` : 'Grid vazio'}</b>
        {nomes.length > 0 && <span className="pequeno fraco">{nomes.join(' · ')}</span>}
      </span>
      {nomes.length > 0 && (
        <span className="ld-codigo-acoes">
          <button type="button" className="botao pequeno" onClick={copiar}>{copiado ? 'Copiado' : 'Copiar EA IDs'}</button>
        </span>
      )}
    </div>
  );
}

function FormCodigo({ atual, acc = false, onSalvar, onCancelar }: {
  atual: string | null;
  /** Lobby de ACC (seção 71): é a senha da sala, opcional. */
  acc?: boolean;
  onSalvar: (codigo: string) => void;
  onCancelar?: () => void;
}) {
  const [codigo, setCodigo] = useState(atual ?? '');
  const enviar = (e: FormEvent) => { e.preventDefault(); if (codigo.trim()) onSalvar(codigo.trim()); };
  return (
    <form className="linha-acoes" onSubmit={enviar} style={{ marginTop: '.6rem' }}>
      <input id="campo-codigo" value={codigo} onChange={(e) => setCodigo(e.target.value)} placeholder={acc ? 'Senha da sala no ACC' : 'Código da sala no GT7'}
        aria-label={acc ? 'Senha da sala' : 'Código da sala'} style={{ flex: 1, minWidth: '10rem' }} maxLength={6} autoFocus={!!atual || acc} />
      <button className="botao secundario" disabled={!codigo.trim() || codigo.trim() === atual}>Salvar</button>
      {onCancelar && <button type="button" className="link-botao" onClick={onCancelar}>Voltar</button>}
    </form>
  );
}

function FormAdiar({ atual, onAdiar }: { atual: string; onAdiar: (novo: string) => void }) {
  const [valor, setValor] = useState('');
  const enviar = (e: FormEvent) => { e.preventDefault(); if (valor) onAdiar(deCampoDataHora(valor)); };
  return (
    <form className="pilha" onSubmit={enviar}>
      <label className="campo">
        <span>Adiar para</span>
        <input type="datetime-local" value={valor} min={paraCampoDataHora(atual)} onChange={(e) => setValor(e.target.value)} />
        <small>Quem já confirmou a presença continua confirmado. Qualquer piloto pode sair sem penalidade até o novo horário.</small>
      </label>
      <div><button className="botao secundario" disabled={!valor}>Adiar lobby</button></div>
    </form>
  );
}
