import { useMemo, useState } from 'react';
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom';
import { calcularPorClasse, calcularSoDns, type Participante, type VariacaoPI } from '@shared/pi.ts';
import { motivosDsq } from '../lib/carros';
import { formatarVolta, lerVolta, ordenarResultado, type LinhaResultado, type PilotoDoGrid } from '@shared/csv.ts';
import { ausentesDoRascunho, largadaDoPrint, rascunhoDoPrint, resultadoDoRascunho, type LargadaLida, type LinhaRascunho } from '@shared/leitura.ts';
import { dados, mensagemDeErro, processarFilaPi, rpc, supabase } from '../lib/supabase';
import { ehAdministrador, ehSupervisor, useLeituraPrint, usePodeClassificacao, useSessao } from '../lib/sessao';
import { carregarPrints, lerPrint } from '../lib/prints';
import { etapasEntre } from '../lib/campeonato';
import { eventoDoLobby, textoMultiplicador } from '../lib/eventos';
import { FaixaPrint } from '../componentes/FaixaPrint';
import { OrdemArrastavel, type PropsLinhaArrastavel } from '../componentes/OrdemArrastavel';
import { useAcao, useDados } from '../lib/usarDados';
import { classeDelta, formatarDelta } from '../lib/formato';
import { corridasDoLobby, jogoDo } from '../lib/f1';
import { linkResultadoCorrida } from '../componentes/CorridasF1';
import type { Corrida, Inscricao, LobbyStatus, Piloto, ResultadoCorrida, ResultadoCorridaExtra, StatusResultado, TipoPrint } from '../lib/tipos';
import { Carregando, Erro, Vazio } from '../componentes/comuns';
import { COLUNAS_PILOTO } from '../lib/colunasPiloto';

type InscricaoCompleta = Inscricao & { piloto: Piloto };

/** `numero`: a corrida do lobby (1 a 3; 2 e 3 só no lobby de F1 com mais de uma corrida, seção 62.10). */
async function carregar(id: string, numero: number) {
  const lobby = dados(await supabase.from('lobby_status').select('*').eq('id', id).maybeSingle()) as LobbyStatus | null;
  if (!lobby) return null;
  const [inscricoes, corrida, prints, leituras, etapas, evento] = await Promise.all([
    supabase.from('inscricao').select(`*, piloto:piloto_id(${COLUNAS_PILOTO})`).eq('lobby_id', id),
    numero > 1
      ? supabase.from('corrida_extra').select('id').eq('lobby_id', id).eq('numero', numero).maybeSingle()
      : supabase.from('corrida').select('*').eq('lobby_id', id).maybeSingle(),
    carregarPrints(id),
    supabase.from('leitura_print').select('tipo').eq('lobby_id', id),
    lobby.paddock_id ? etapasEntre([id]).catch(() => new Set<string>()) : Promise.resolve(new Set<string>()),
    lobby.tipo === 'competitiva' ? eventoDoLobby(id) : Promise.resolve(null),
  ]);
  let resultado: ResultadoCorrida[] = [];
  // Contestações abertas desta corrida (só o comissário lê todas): a correção as fecha (seção 20.4f).
  let contestacoesAbertas: string[] = [];
  if (corrida.data && numero === 1) {
    contestacoesAbertas = ((await supabase.from('contestacao').select('id').eq('corrida_id', (corrida.data as Corrida).id)
      .eq('estado', 'aberta').order('criada_em')).data ?? []).map((x) => x.id as string);
  }
  if (corrida.data && numero > 1) {
    // Corridas 2 e 3: a mesma forma do resultado de sempre, sem classificação.
    resultado = (dados(await supabase.from('resultado_corrida_extra').select('*').eq('corrida_extra_id', (corrida.data as { id: string }).id)) as ResultadoCorridaExtra[])
      .map((r) => ({ ...r, corrida_id: r.corrida_extra_id, posicao_largada: null, tempo_classificacao_ms: null }));
  } else if (corrida.data) {
    resultado = (dados(await supabase.from('resultado_corrida').select('*').eq('corrida_id', (corrida.data as Corrida).id)) as ResultadoCorrida[])
      // Multiclasse (seção 55): a correção trabalha na ordem geral, como no GT7 (o banco divide por classe de novo).
      .map((r) => ({ ...r, posicao: r.posicao_geral ?? r.posicao, posicao_largada: r.posicao_largada_geral ?? r.posicao_largada }));
  }
  const tipoPrint: TipoPrint = numero > 1 ? (`corrida${numero}` as TipoPrint) : 'resultado';
  return {
    lobby, numero, tipoPrint, inscricoes: dados(inscricoes) as InscricaoCompleta[], corrida: corrida.data as Pick<Corrida, 'id'> | null, resultado,
    prints: prints.filter((p) => p.tipo === tipoPrint), printsGrid: prints.filter((p) => p.tipo === 'classificacao'),
    leiturasFeitas: (leituras.data ?? []).filter((x) => x.tipo === tipoPrint).length,
    leiturasGrid: (leituras.data ?? []).filter((x) => x.tipo === 'classificacao').length,
    etapaDeCampeonato: etapas.has(id), evento, contestacoesAbertas,
  };
}

// chave: identifica a linha ao arrastar. foraDoLobby: lido no print, mas não estava no lobby
// (fica registrado, fora do resultado e do PI).
type LinhaPrint = LinhaRascunho & { chave: string; semConta?: boolean; foraDoLobby?: boolean };

interface LinhaManual { pilotoId: string; nome: string; nomeGt7?: string | null; status: StatusResultado; melhorVoltaMs: number | null }

/** Ordem da regra (seção 22): FIN → DNF/DSQ → DNS, mantendo a ordem relativa. Sem status fica com os FIN. */
const PESO_STATUS: Record<StatusResultado, number> = { FIN: 0, DNF: 1, DSQ: 1, DNS: 2 };
function porStatus<T extends { status: StatusResultado | null }>(linhas: T[]): T[] {
  return linhas.map((l, i) => ({ l, i }))
    .sort((a, b) => (a.l.status ? PESO_STATUS[a.l.status] : 0) - (b.l.status ? PESO_STATUS[b.l.status] : 0) || a.i - b.i)
    .map((x) => x.l);
}

/** Posição de cada linha: numera só os FIN, na ordem da lista (os outros mostram "—"). */
function posicoes<T>(linhas: T[], status: (l: T) => StatusResultado | null): (number | null)[] {
  let n = 0;
  return linhas.map((l) => (status(l) === 'FIN' ? ++n : null));
}

const NOME_CURTO: Record<StatusResultado, string> = { FIN: 'terminou', DNF: 'não terminou', DSQ: 'desclass.', DNS: 'não largou' };

export function Resultado() {
  const { id = '' } = useParams();
  const [busca] = useSearchParams();
  const numero = Number(busca.get('corrida')) || 1;
  const { dados: d, erro, carregando, recarregar } = useDados(() => carregar(id, numero), [id, numero]);
  if ((carregando && !d) || (d && d.numero !== numero)) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!d) return <Vazio>Lobby não encontrado.</Vazio>;
  if (numero < 1 || numero > corridasDoLobby(d.lobby).length) {
    return <Vazio acao={<Link to={`/lobby/${id}`} className="botao secundario">Voltar ao lobby</Link>}>Este lobby não tem a corrida {numero}.</Vazio>;
  }
  return <Formulario key={numero} {...d} recarregar={() => recarregar(true)} />;
}

function Formulario({ lobby, numero: numeroCorrida, tipoPrint, inscricoes, corrida, resultado, prints, printsGrid, leiturasFeitas, leiturasGrid, etapaDeCampeonato, evento, contestacoesAbertas, recarregar }:
  NonNullable<Awaited<ReturnType<typeof carregar>>> & { recarregar: () => void }) {
  const { piloto, parametros } = useSessao();
  const multiplicador = evento ? Number(evento.multiplicador) : 1;
  const navegar = useNavigate();
  const publicar = useAcao();
  const competitiva = lobby.tipo === 'competitiva';
  const f1 = jogoDo(lobby) === 'f1';
  const rotuloNome = f1 ? 'EA' : 'GT7';
  // Lobby de ACC (seção 71): o nome no jogo é o do cadastro (ID da PSN ou Gamertag).
  const acc = jogoDo(lobby) === 'acc';
  const nomeNoJogo = (p: { ea_id?: string | null; nome_gt7?: string | null }) => (f1 ? p.ea_id ?? null : acc ? null : p.nome_gt7 ?? null);
  const leituraLiberada = useLeituraPrint();
  // Correção vinda de uma contestação (Painel do comissário): a resposta vai junto.
  const [busca] = useSearchParams();
  // Corrigida por fora (aba Publicadas, página do lobby): a primeira aberta vai junto, e a decisão fecha
  // todas da corrida; assim o caso não fica pendente para os outros comissários (seção 20.4f).
  // Quem correu não decide a contestação: a correção dele não leva a resposta.
  const correuNesta = !ehAdministrador(piloto) && (lobby.host_id === piloto?.id || resultado.some((r) => r.piloto_id === piloto?.id));
  // A do link só vale se ainda estiver aberta (outro comissário pode ter decidido nesse meio-tempo).
  const daUrl = busca.get('contestacao');
  const contestacaoId = !ehSupervisor(piloto) ? null
    : daUrl && contestacoesAbertas.includes(daUrl) ? daUrl
    : !correuNesta ? contestacoesAbertas[0] ?? null : null;
  const [resposta, setResposta] = useState('');
  const [menuStatus, setMenuStatus] = useState<string | null>(null);
  const [trocandoPiloto, setTrocandoPiloto] = useState<string | null>(null);
  // Substituto pelo print (seção 20.4e).
  const [mexendoSubstituto, setMexendoSubstituto] = useState(false);
  const [erroSubstituto, setErroSubstituto] = useState<string | null>(null);

  const noGrid = useMemo(
    // Quem não pontua (host suspenso, seção 26.11) fica fora do resultado.
    // Quem o administrador liberou (correu fora da lista, seção 20.4d) entra como se estivesse no grid.
    () => inscricoes.filter((i) => (i.situacao === 'grid' || !!i.liberado_resultado_em) && !i.nao_pontua)
      .sort((a, b) => (a.entrou_grid_em ?? '').localeCompare(b.entrou_grid_em ?? '')),
    [inscricoes],
  );
  // Lobby de F1 (seção 62): o nome no jogo é o EA ID; o print e a ordem manual reconhecem por ele.
  const grid: PilotoDoGrid[] = useMemo(() => noGrid.map((i) => ({ id: i.piloto_id, psnId: i.piloto.psn_id, nomeGt7: nomeNoJogo(i.piloto) })), [noGrid, f1, acc]);
  const dnsAutomaticos = competitiva ? inscricoes.filter((i) => i.gera_dns && i.situacao !== 'grid') : [];
  // Suplente que subiu da fila a menos de 30 min (seção 5.1): se não largou, fica fora do resultado, sem DNS.
  const isentos = useMemo(() => new Set(noGrid.filter((i) => i.isento_dns).map((i) => i.piloto_id)), [noGrid]);
  // DNS tirado pelo comissário (seção 20.4a): o piloto fica fora do resultado, sem perder PI.
  const [semDns, setSemDns] = useState<Set<string>>(() => new Set(inscricoes.filter((i) => i.dns_dispensado).map((i) => i.piloto_id)));

  // Resultado pela leitura do print (IA) ou pela ordem manual; sem CSV (02/10).
  const [modo, setModo] = useState<'print' | 'manual'>('manual');
  const [rascunho, setRascunho] = useState<LinhaPrint[] | null>(null);
  const [leiturasNestaTela, setLeiturasNestaTela] = useState(0);
  const [lendo, setLendo] = useState(false);
  const [erroLeitura, setErroLeitura] = useState<string | null>(null);
  // Na correção, parte do resultado publicado (ordem, status e melhor volta).
  const [manual, setManual] = useState<LinhaManual[]>(() => {
    const ordem = new Map(ordenarResultado(resultado.map((r) => ({ pilotoId: r.piloto_id, nome: '', nomeOriginal: '', posicao: r.posicao, status: r.status, melhorVoltaMs: r.melhor_volta_ms })))
      .map((r, i) => [r.pilotoId, { i, status: r.status, volta: r.melhorVoltaMs }]));
    return porStatus(grid.map((g) => ({ pilotoId: g.id, nome: g.psnId, nomeGt7: g.nomeGt7, status: ordem.get(g.id)?.status ?? (semDns.has(g.id) ? 'DNS' : 'FIN'), melhorVoltaMs: ordem.get(g.id)?.volta ?? null }))
      .sort((a, b) => (ordem.get(a.pilotoId)?.i ?? 999) - (ordem.get(b.pilotoId)?.i ?? 999)));
  });

  // Motivo do DSQ (seção 75.1): opcional; na correção, parte do que foi publicado.
  const [motivos, setMotivos] = useState<Record<string, string>>(() =>
    Object.fromEntries(resultado.filter((r) => r.piloto_id && r.motivo_dsq).map((r) => [r.piloto_id!, r.motivo_dsq!])));

  const leitura = useMemo(() => {
    const semIsentos = (r: { linhas: LinhaResultado[]; avisos: { linha: number | null; texto: string; bloqueia: boolean }[] }) =>
      ({ ...r, linhas: r.linhas.filter((l) => !(l.status === 'DNS' && l.pilotoId && (isentos.has(l.pilotoId) || semDns.has(l.pilotoId)))) });
    if (modo === 'print' && rascunho) return semIsentos(resultadoDoRascunho(rascunho, grid, { competitiva, tolerancia: parametros.toleranciaCsv }));
    let posicao = 0;
    const linhas: LinhaResultado[] = manual
      .filter((m) => competitiva || m.status !== 'DNS')
      .map((m) => ({
        pilotoId: m.pilotoId, nome: m.nome, nomeOriginal: m.nome,
        posicao: m.status === 'DNS' ? null : ++posicao, status: m.status, melhorVoltaMs: m.melhorVoltaMs,
      }));
    return semIsentos({ linhas, avisos: [] });
  }, [modo, rascunho, manual, grid, competitiva, parametros.toleranciaCsv, isentos, semDns]);
  // Isentos marcados como "não largou" nesta conferência (aviso abaixo da lista).
  const isentosFora = competitiva ? noGrid.filter((i) => isentos.has(i.piloto_id) && (modo === 'print' && rascunho
    ? rascunho.some((l) => l.pilotoId === i.piloto_id && l.status === 'DNS' && !l.foraDoLobby)
    : manual.some((m) => m.pilotoId === i.piloto_id && m.status === 'DNS'))) : [];

  // Classificação (seção 46): ordem de largada de quem largou; null = não informada. O 1º é a pole.
  // Liga (seção 38.17): a etapa de campeonato também lança o grid de largada, sem PI.
  const liga = etapaDeCampeonato && !competitiva;
  const podeClassificacao = usePodeClassificacao() && (competitiva || liga);
  // Print da classificação lido pela IA (seção 46.1a): o que a leitura achou, para o aviso de conferência.
  const [lendoGrid, setLendoGrid] = useState(false);
  const [erroGrid, setErroGrid] = useState<string | null>(null);
  const [gridLido, setGridLido] = useState<LargadaLida | null>(null);
  const [largada, setLargada] = useState<string[] | null>(() => {
    const com = resultado.filter((r) => r.piloto_id && r.posicao_largada != null)
      .sort((a, b) => a.posicao_largada! - b.posicao_largada!);
    return com.length > 0 ? com.map((r) => r.piloto_id!) : null;
  });
  const [tempoPole, setTempoPole] = useState(() => {
    const ms = resultado.find((r) => r.posicao_largada === 1)?.tempo_classificacao_ms;
    return ms ? formatarVolta(ms) : '';
  });
  // Dois trechos (seção 46.1): 1º o grid de largada (opcional), 2º o resultado da corrida. A correção abre no resultado.
  const [trecho, setTrecho] = useState<'largada' | 'chegada'>(podeClassificacao && !corrida ? 'largada' : 'chegada');
  // No 1º trecho o host ordena o lobby inteiro; quem ficar como DNS no resultado sai do grid sozinho.
  const elegiveis = useMemo(() => grid.filter((g) => !semDns.has(g.id)).map((g) => g.id), [grid, semDns]);
  const ordemLargada = useMemo(
    () => (largada ? [...largada.filter((id) => elegiveis.includes(id)), ...elegiveis.filter((id) => !largada.includes(id))] : []),
    [largada, elegiveis],
  );
  const largaram = useMemo(() => leitura.linhas.filter((l) => l.pilotoId && l.status !== 'DNS').map((l) => l.pilotoId!), [leitura]);
  // Quem entrou na ordem de chegada depois de a classificação ser montada vai para o fim do grid.
  const gridLargada = useMemo(
    () => (podeClassificacao && largada ? [...largada.filter((id) => largaram.includes(id)), ...largaram.filter((id) => !largada.includes(id))] : []),
    [podeClassificacao, largada, largaram],
  );
  const largadaDe = useMemo(() => new Map(gridLargada.map((id, i) => [id, i + 1])), [gridLargada]);
  // Posição de chegada entre os que terminaram, como na conta do PI.
  const chegadaDe = useMemo(() => new Map(leitura.linhas.filter((l) => l.pilotoId && l.status === 'FIN')
    .sort((a, b) => (a.posicao ?? 0) - (b.posicao ?? 0)).map((l, i) => [l.pilotoId!, i + 1])), [leitura]);
  const tempoPoleMs = tempoPole.trim() ? lerVolta(tempoPole) : null;
  const tempoPoleInvalido = gridLargada.length > 0 && !!tempoPole.trim() && tempoPoleMs === null;

  const ehComissario = ehSupervisor(piloto);
  const printsAtivos = prints.filter((p) => !p.apagado_em);
  // Corrida em time (seção 35.5) e etapa de campeonato (seção 38): print e leitura liberados mesmo na amistosa.
  const printPermitido = competitiva || parametros.printAmistosa || !!lobby.formato_time || etapaDeCampeonato || f1;
  // Competitiva publicada pelo host exige print (seção 20.1); o banco confere de novo.
  const faltaPrint = competitiva && !ehComissario && printsAtivos.length === 0;
  const faltaResposta = !!contestacaoId && ehComissario && !resposta.trim();
  const bloqueios = leitura.avisos.filter((a) => a.bloqueia);
  const leituraValida = leitura.linhas.length > 0 && bloqueios.length === 0;
  const bloqueado = !leituraValida || faltaPrint || faltaResposta || tempoPoleInvalido;

  // Prévia do PI com o mesmo cálculo do servidor (na ponta de cada linha).
  const previa = useMemo(() => {
    if (!competitiva || !leituraValida || !parametros.moduloPi) return null;
    const estadoDe = new Map(inscricoes.map((i) => [i.piloto_id, i.piloto]));
    // DNS que aparece no print fora da lista do lobby fica com 0 (seção 31), como no banco.
    const lidosFora = new Set((modo === 'print' && rascunho ? rascunho.filter((l) => l.foraDoLobby) : [])
      .map((l) => l.nomeLido.trim().toLowerCase()));
    const participantes: Participante[] = [
      ...leitura.linhas.filter((l) => l.pilotoId),
      ...dnsAutomaticos.filter((i) => !semDns.has(i.piloto_id) && !leitura.linhas.some((l) => l.pilotoId === i.piloto_id))
        .map((i) => ({ pilotoId: i.piloto_id, status: 'DNS' as const, posicao: null })),
    ].map((l) => {
      const p = estadoDe.get(l.pilotoId!)!;
      return {
        pilotoId: l.pilotoId!, status: l.status, posicao: l.posicao,
        estado: { pi: p.pi, corridasCompetitivas: p.corridas_competitivas, statusPi: p.status_pi, divisao: p.divisao, faltas: p.faltas },
        correuForaDaLista: l.status === 'DNS' && [p.psn_id, p.nome_gt7, p.ea_id].some((n) => !!n && lidosFora.has(n.trim().toLowerCase())),
        posicaoLargada: largadaDe.get(l.pilotoId!) ?? null,
      };
    });
    // Multiclasse (seção 55): cada classe é uma corrida à parte, com a largada contada dentro dela;
    // a classe abaixo do mínimo fica só com os DNS. Basta uma classe chegar ao mínimo.
    const classeDe = new Map(inscricoes.map((i) => [i.piloto_id, i.classe ?? null]));
    if (lobby.configuracoes?.multiclasse) {
      for (const x of participantes) x.classe = classeDe.get(x.pilotoId) ?? null;
      for (const c of new Set(participantes.map((x) => x.classe))) {
        const daClasse = participantes.filter((x) => x.classe === c);
        const vale = daClasse.filter((x) => x.status !== 'DNS').length >= parametros.minimoPilotosCompetitiva;
        daClasse.filter((x) => x.posicaoLargada != null).sort((a, b) => a.posicaoLargada! - b.posicaoLargada!)
          .forEach((x, n) => { x.posicaoLargada = n + 1; });
        for (const x of daClasse) x.classeValePi = vale;
      }
    }
    const porClasse = new Map<string | null, number>();
    for (const x of participantes) if (x.status !== 'DNS') porClasse.set(x.classe ?? null, (porClasse.get(x.classe ?? null) ?? 0) + 1);
    const correram = Math.max(0, ...porClasse.values());
    const valeCompleta = correram >= parametros.minimoPilotosCompetitiva;
    try {
      // Corrida de evento (seção 42): os pontos da posição saem multiplicados, como na fila do PI.
      const pi = { ...parametros.pi, pontosMaximo: parametros.pi.pontosMaximo * multiplicador };
      const variacoes = valeCompleta ? calcularPorClasse(participantes, pi) : calcularSoDns(participantes, pi);
      return { valeCompleta, correram, porPiloto: new Map<string, VariacaoPI>(variacoes.map((v) => [v.pilotoId, v])) };
    } catch {
      return null;
    }
  }, [competitiva, leituraValida, leitura, inscricoes, dnsAutomaticos, parametros, modo, rascunho, multiplicador, semDns, largadaDe]);

  if (piloto?.id !== lobby.host_id && !ehSupervisor(piloto)) {
    return <Erro>Só o host ou um comissário pode enviar o resultado deste lobby.</Erro>;
  }
  if (Date.now() < new Date(lobby.horario_largada).getTime()) {
    return <Vazio acao={<Link to={`/lobby/${lobby.id}`} className="botao secundario">Voltar ao lobby</Link>}>O resultado só pode ser enviado depois do início do lobby.</Vazio>;
  }
  if (lobby.estado === 'cancelado') return <Erro>Este lobby foi cancelado.</Erro>;

  const lerOPrint = async () => {
    setLendo(true);
    setErroLeitura(null);
    try {
      const texto = await lerPrint(lobby.id, tipoPrint);
      const n = leiturasNestaTela + 1;
      setLeiturasNestaTela(n);
      setRascunho(porStatus(rascunhoDoPrint(texto, grid, { competitiva, tolerancia: parametros.toleranciaCsv })
        .map((l, i) => ({ ...l, chave: `p${n}-${i}` }))));
      setModo('print');
      setMenuStatus(null);
      setTrocandoPiloto(null);
    } catch (e) {
      setErroLeitura(mensagemDeErro(e));
    }
    setLendo(false);
    recarregar();
  };

  // Grid de largada pelo print: os reconhecidos entram na ordem lida; o resto do lobby vai para o fim.
  const lerOGrid = async () => {
    setLendoGrid(true);
    setErroGrid(null);
    try {
      const texto = await lerPrint(lobby.id, 'classificacao');
      const lida = largadaDoPrint(texto, grid.filter((g) => !semDns.has(g.id)), { competitiva, tolerancia: parametros.toleranciaCsv });
      if (lida.ordem.length === 0) throw new Error('A leitura não reconheceu nenhum piloto do lobby no print. Arraste o grid de largada na mão.');
      setLargada(lida.ordem);
      setTempoPole(lida.tempoPoleMs ? formatarVolta(lida.tempoPoleMs) : '');
      setGridLido(lida);
    } catch (e) {
      setErroGrid(mensagemDeErro(e));
    }
    setLendoGrid(false);
    recarregar();
  };
  const foraDoPrint = gridLido ? elegiveis.filter((id) => !gridLido.ordem.includes(id)) : [];

  // ----- Rascunho do print -----
  const ajustar = (chave: string, mudanca: Partial<LinhaPrint>) =>
    setRascunho((atual) => atual && porStatus(atual.map((l) => (l.chave === chave ? { ...l, ...mudanca } : l))));
  // Piloto do grid que não foi encontrado no print: o host inclui na ordem ou marca DNS / deixa de fora.
  const incluirAusente = (g: PilotoDoGrid, status: StatusResultado) =>
    setRascunho((atual) => atual && porStatus([...atual, { chave: `a-${g.id}`, nomeLido: g.psnId, pilotoId: g.id, status, melhorVoltaMs: null, aviso: 'incluído pelo host' }]));
  // Substituto pelo print (seção 20.4e): não aparece como "não apareceu no print" se o host tirar a linha dele.
  const substitutos = inscricoes.filter((i) => i.substituto_print && !!i.liberado_resultado_em);
  const ausentes = rascunho ? ausentesDoRascunho(rascunho, grid).filter((g) => !substitutos.some((i) => i.piloto_id === g.id)) : [];
  const podeSubstituto = !lobby.configuracoes?.multiclasse;
  // REGRA SUPREMA: só entra quem a IA leu no print; o banco confere o nome na leitura guardada.
  const incluirSubstituto = async (l: LinhaPrint) => {
    setErroSubstituto(null);
    setMexendoSubstituto(true);
    try {
      const pilotoId = await rpc<string>('incluir_substituto_print', { p_lobby: lobby.id, p_nome: l.nomeLido, p_incluir: true });
      ajustar(l.chave, { pilotoId, foraDoLobby: false, semConta: false, aviso: 'substituto pelo print' });
      recarregar();
    } catch (e) {
      setErroSubstituto(mensagemDeErro(e));
    }
    setMexendoSubstituto(false);
  };
  const tirarSubstituto = async (i: InscricaoCompleta) => {
    setErroSubstituto(null);
    setMexendoSubstituto(true);
    try {
      const nome = i.liberado_resultado_motivo?.replace(/^Substituto lido no print: /, '') || i.piloto.psn_id;
      await rpc('incluir_substituto_print', { p_lobby: lobby.id, p_nome: nome, p_incluir: false });
      setRascunho((atual) => atual && porStatus(atual.map((x) => (x.pilotoId === i.piloto_id ? { ...x, pilotoId: null, foraDoLobby: true } : x))));
      setManual((atual) => atual.filter((m) => m.pilotoId !== i.piloto_id));
      recarregar();
    } catch (e) {
      setErroSubstituto(mensagemDeErro(e));
    }
    setMexendoSubstituto(false);
  };
  const naLista = rascunho ? rascunho.filter((l) => !l.foraDoLobby && !(l.pilotoId && semDns.has(l.pilotoId))) : [];
  const manualNaLista = manual.filter((m) => !semDns.has(m.pilotoId));
  const foraDoLobby = rascunho && modo === 'print' ? rascunho.filter((l) => l.foraDoLobby) : [];
  // Linhas que bloqueiam (sem piloto, sem status, repetidas): o aviso traz o número da linha no rascunho.
  const chavesPendentes = new Set(bloqueios.filter((a) => a.linha).map((a) => rascunho?.[a.linha! - 1]?.chave));

  const reordenarRascunho = (chaves: string[]) => setRascunho((atual) => {
    if (!atual) return atual;
    const porChave = new Map(atual.map((l) => [l.chave, l]));
    return porStatus([...chaves.map((c) => porChave.get(c)!), ...atual.filter((l) => !chaves.includes(l.chave))]);
  });
  const reordenarManual = (chaves: string[]) => setManual((atual) => {
    const porChave = new Map(atual.map((m) => [m.pilotoId, m]));
    return porStatus([...chaves.map((c) => porChave.get(c)!), ...atual.filter((m) => !chaves.includes(m.pilotoId))]);
  });
  const statusManual = (pilotoId: string, status: StatusResultado) =>
    setManual((atual) => porStatus(atual.map((x) => (x.pilotoId === pilotoId ? { ...x, status } : x))));

  // Comissário tira o DNS: o piloto vai para "Fora do resultado" (como DNS nas duas listas, para o desfazer).
  const podeTirarDns = competitiva && ehComissario;
  const tirarDns = (pilotoId: string) => {
    setSemDns((atual) => new Set(atual).add(pilotoId));
    statusManual(pilotoId, 'DNS');
    setRascunho((atual) => atual && porStatus(atual.map((l) => (l.pilotoId === pilotoId ? { ...l, status: 'DNS' as const } : l))));
    setMenuStatus(null);
  };
  const devolverDns = (pilotoId: string) => setSemDns((atual) => {
    const novo = new Set(atual);
    novo.delete(pilotoId);
    return novo;
  });
  const dispensados = inscricoes.filter((i) => semDns.has(i.piloto_id) && (i.situacao === 'grid' || i.gera_dns));

  const opcoesMotivo = motivosDsq(!!lobby.configuracoes?.carro_livre);
  const desclassificados = numeroCorrida === 1 ? leitura.linhas.filter((l) => l.status === 'DSQ' && l.pilotoId) : [];
  const escolherMotivo = (pilotoId: string, m: string) =>
    setMotivos((atual) => ({ ...atual, [pilotoId]: atual[pilotoId] === m ? '' : m }));

  const corridas = corridasDoLobby(lobby);
  const enviar = async () => {
    if (numeroCorrida > 1) {
      // Corridas 2 e 3 do lobby de F1 (seção 62.10): amistosa, sem PI e sem contestação.
      const ok = await publicar.executar(() => rpc<string>('publicar_resultado_corrida', {
        p_lobby: lobby.id, p_numero: numeroCorrida,
        p_linhas: leitura.linhas.map((l) => ({ piloto_id: l.pilotoId, nome: l.nome, posicao: l.posicao, status: l.status, melhor_volta_ms: l.melhorVoltaMs })),
      }));
      if (ok) navegar(`/lobby/${lobby.id}`, { replace: true });
      return;
    }
    const ok = await publicar.executar(async () => {
      if (podeTirarDns) await rpc('dispensar_dns', { p_lobby: lobby.id, p_pilotos: dispensados.map((i) => i.piloto_id) });
      await rpc<string>('publicar_resultado', {
        p_lobby: lobby.id,
        p_linhas: leitura.linhas.map((l) => ({
          piloto_id: l.pilotoId, nome: l.nome, posicao: l.posicao, status: l.status, melhor_volta_ms: l.melhorVoltaMs,
          motivo_dsq: l.status === 'DSQ' && l.pilotoId ? motivos[l.pilotoId] || null : null,
          posicao_largada: (l.pilotoId && largadaDe.get(l.pilotoId)) || null,
          tempo_classificacao_ms: l.pilotoId && largadaDe.get(l.pilotoId) === 1 ? tempoPoleMs : null,
        })),
      });
      // Só a leitura do print sabe quem era de fora; a ordem manual mantém a lista publicada.
      if (modo === 'print' && rascunho) await rpc('registrar_fora_do_lobby', { p_lobby: lobby.id, p_nomes: foraDoLobby.map((l) => l.nomeLido) });
      await processarFilaPi();
      if (contestacaoId && ehComissario) {
        await rpc('decidir_contestacao', { p_contestacao: contestacaoId, p_estado: 'corrigida', p_resposta: resposta });
      }
    });
    if (ok) navegar(contestacaoId ? '/comissario' : `/lobby/${lobby.id}`, { replace: true });
  };

  // ----- Pedaços de cada linha (funções, não componentes: a alça mantém o foco ao soltar) -----
  const opcoesStatus = (atual: StatusResultado | null): StatusResultado[] =>
    competitiva || (modo === 'print' && atual === 'DNS') ? ['FIN', 'DNF', 'DSQ', 'DNS'] : ['FIN', 'DNF', 'DSQ'];
  const seloStatus = (s: StatusResultado) => (s === 'DNS' && !competitiva ? 'FORA' : s);
  const nomeStatus = (s: StatusResultado) => (s === 'DNS' && !competitiva ? 'fora do resultado' : NOME_CURTO[s]);

  const alca = (p: PropsLinhaArrastavel) => (
    <button type="button" className="er-alca" ref={p.alca.ref} {...p.alca.props}>⠿</button>
  );
  // Selo do status: toca e abre as opções embaixo da linha.
  const selo = (chave: string, status: StatusResultado | null, nome: string) => (
    <button type="button" className={`er-st ${status ?? 'falta'}`} aria-expanded={menuStatus === chave}
      aria-label={status ? `Status de ${nome}: ${seloStatus(status)}. Trocar` : `Escolher o status de ${nome}`}
      onClick={() => setMenuStatus((m) => (m === chave ? null : chave))}>
      {status ? seloStatus(status) : 'Status?'}
    </button>
  );
  const menu = (atual: StatusResultado | null, escolher: (s: StatusResultado) => void, pilotoId?: string | null) => (
    <div className="er-menu-st" role="group" aria-label="Status">
      {opcoesStatus(atual).map((s) => (
        <button key={s} type="button" aria-pressed={atual === s} onClick={() => { escolher(s); setMenuStatus(null); }}>
          {seloStatus(s)}<small>{nomeStatus(s)}</small>
        </button>
      ))}
      {podeTirarDns && pilotoId && atual === 'DNS' && (
        <button type="button" onClick={() => tirarDns(pilotoId)}>FORA<small>sem DNS</small></button>
      )}
    </div>
  );
  const delta = (pilotoId: string | null) => {
    const v = pilotoId ? previa?.porPiloto.get(pilotoId) : undefined;
    // Fase de avaliação (seção 68.4): o PI do novato só aparece no fim da avaliação.
    if (v && inscricoes.find((i) => i.piloto_id === pilotoId)?.piloto.em_avaliacao) {
      return <span className="er-delta" title="Em avaliação: o PI aparece no fim da avaliação">aval.</span>;
    }
    // Cálculo 5.0 (seção 68): o fator do grid e o bônus de superação, na dica.
    const dica = v && (v.fatorGrid < 1 || v.bonusSuperacao > 0)
      ? [v.fatorGrid < 1 ? `pontos × ${String(v.fatorGrid).replace('.', ',')} pelo grid` : null,
         v.bonusSuperacao > 0 ? `${formatarDelta(v.bonusSuperacao)} de superação` : null].filter(Boolean).join(' · ')
      : undefined;
    return (
      <span className={`er-delta ${v ? classeDelta(v.deltaTotal) : ''}`} title={dica}>
        {v ? formatarDelta(v.deltaTotal) : ''}
        {v && v.bonusSuperacao > 0 && <small className="er-superacao"> 🦊</small>}
      </span>
    );
  };
  const posicao = (pos: number | null) => <span className={`er-pos${pos === 1 ? ' p1' : ''}`}>{pos ?? '—'}</span>;
  // Com o grid informado: de onde largou e quantas posições ganhou ou perdeu até a chegada.
  const textoLargada = (pilotoId: string | null) => {
    const l = pilotoId ? largadaDe.get(pilotoId) : undefined;
    if (!l) return null;
    const c = chegadaDe.get(pilotoId!);
    const ganho = c ? l - c : 0;
    return `${l === 1 ? 'Pole' : `Largou em ${l}º`}${ganho > 0 ? ` · ▲ ${ganho}` : ganho < 0 ? ` · ▼ ${-ganho}` : ''}`;
  };

  const linhaRascunho = (l: LinhaPrint, pos: number | null, p: PropsLinhaArrastavel) => {
    const g = grid.find((x) => x.id === l.pilotoId);
    const semPiloto = !l.pilotoId && !l.semConta;
    const nome = g?.psnId ?? l.nomeLido;
    // Nome ambíguo: o aviso traz os candidatos entre parênteses; ficam marcados como sugeridos.
    const sugeridos = semPiloto ? (l.aviso?.match(/\(([^)]+)\)/)?.[1].split(', ') ?? []) : [];
    const sub = [
      g && l.nomeLido !== g.psnId && l.nomeLido !== g.nomeGt7 ? `Lido: ${l.nomeLido}` : g?.nomeGt7 ? `${rotuloNome}: ${g.nomeGt7}` : l.semConta ? 'sem conta' : null,
      textoLargada(l.pilotoId),
      g && l.aviso && !/^incluído/.test(l.aviso) ? l.aviso : null,
      l.melhorVoltaMs ? formatarVolta(l.melhorVoltaMs) : null,
    ].filter(Boolean).join(' · ');
    return (
      <div className={`er-linha${chavesPendentes.has(l.chave) ? ' pendente' : ''}`}>
        {alca(p)}
        {posicao(pos)}
        <span className="er-nome">
          {semPiloto || trocandoPiloto === l.chave ? (
            <>
              <select value={l.pilotoId ?? (l.semConta ? '__sem_conta' : '')} aria-label={`Quem é ${l.nomeLido}`}
                className={semPiloto ? 'falta' : undefined}
                disabled={mexendoSubstituto}
                onChange={(e) => {
                  setTrocandoPiloto(null);
                  // Substituto pelo print (seção 20.4e) direto daqui: o banco confere conta e print.
                  if (e.target.value === '__substituto') { incluirSubstituto(l); return; }
                  ajustar(l.chave, e.target.value === '__fora'
                    ? { pilotoId: null, semConta: false, foraDoLobby: true }
                    : e.target.value === '__sem_conta'
                      ? { pilotoId: null, semConta: true, foraDoLobby: false }
                      : { pilotoId: e.target.value || null, semConta: false, foraDoLobby: false });
                }}>
                <option value="">— quem é? —</option>
                {/* Nome não reconhecido: "não estava no lobby" vem primeiro, para o host não
                    jogar quem correu sem se inscrever em cima de um piloto do grid. */}
                {semPiloto && <option value="__fora">Não estava no lobby: fora do resultado</option>}
                {semPiloto && podeSubstituto && <option value="__substituto">Entrou para completar a sala: incluir como substituto</option>}
                {noGrid.map((i) => (
                  <option key={i.piloto_id} value={i.piloto_id}>
                    {i.piloto.psn_id}{nomeNoJogo(i.piloto) ? ` (${nomeNoJogo(i.piloto)})` : ''}{sugeridos.includes(i.piloto.psn_id) ? ' · sugerido' : ''}
                  </option>
                ))}
                {!competitiva && <option value="__sem_conta">Sem conta: {l.nomeLido}</option>}
                {!semPiloto && <option value="__fora">Não estava no lobby: fora do resultado</option>}
              </select>
              <small className={semPiloto ? 'alerta' : undefined}>Lido no print: {l.nomeLido}</small>
            </>
          ) : (
            <>
              <button type="button" className="er-trocar" aria-label={`${nome}: trocar o piloto`} onClick={() => setTrocandoPiloto(l.chave)}>
                {nome}
              </button>
              {sub && <small>{sub}</small>}
            </>
          )}
        </span>
        {selo(l.chave, l.status, nome)}
        {delta(l.pilotoId)}
        {menuStatus === l.chave && menu(l.status, (s) => ajustar(l.chave, { status: s }), l.pilotoId)}
      </div>
    );
  };

  const linhaManual = (m: LinhaManual, pos: number | null, p: PropsLinhaArrastavel) => {
    const sub = [textoLargada(m.pilotoId), m.nomeGt7 && m.nomeGt7 !== m.nome ? `${rotuloNome}: ${m.nomeGt7}` : null, m.melhorVoltaMs ? formatarVolta(m.melhorVoltaMs) : null]
      .filter(Boolean).join(' · ');
    return (
      <div className="er-linha">
        {alca(p)}
        {posicao(pos)}
        <span className="er-nome"><b>{m.nome}</b>{sub && <small>{sub}</small>}</span>
        {selo(m.pilotoId, m.status, m.nome)}
        {delta(m.pilotoId)}
        {menuStatus === m.pilotoId && menu(m.status, (s) => statusManual(m.pilotoId, s), m.pilotoId)}
      </div>
    );
  };

  // Linha do grid de largada (1º trecho): posição no grid e quem é. Quem está como DNS no resultado não conta.
  const nomeNoGrid = (id: string) => grid.find((g) => g.id === id)?.psnId ?? '?';
  const linhaLargada = (id: string, pos: number | null, p: PropsLinhaArrastavel) => (
    <div className="er-linha">
      {alca(p)}
      {posicao(pos)}
      <span className="er-nome">
        <b>{nomeNoGrid(id)}</b>
        {(pos === 1 || pos === null) && <small>{pos === 1 ? 'Pole' : 'não largou: fica fora do grid'}</small>}
      </span>
    </div>
  );
  const numero = (n: number) => n.toLocaleString('pt-BR');
  const irPara = (t: 'largada' | 'chegada') => {
    setTrecho(t);
    setMenuStatus(null);
    window.scrollTo(0, 0);
  };

  // Avisos que não bloqueiam ficam curtos, logo acima do botão (a tabela de conferência saiu).
  const avisosLeitura = modo === 'print' ? leitura.avisos.filter((a) => !a.bloqueia) : [];
  const pendencias = modo === 'print' && rascunho ? bloqueios.length : 0;
  const textosPendentes = bloqueios.filter((a) => a.linha).map((a) => a.texto);
  const motivo = faltaPrint ? 'Envie o print do resultado para publicar.'
    : pendencias ? `Resolva ${pendencias} ${pendencias === 1 ? 'item' : 'itens'} para publicar.`
      : !leituraValida ? 'Monte a ordem de chegada para publicar.'
        : tempoPoleInvalido ? 'Confira o tempo da pole (ex.: 1:35.123) ou deixe em branco.'
        : faltaResposta ? 'Escreva a resposta ao piloto para publicar.'
          : 'O resultado fica oficial ao publicar.';

  const explicacaoPrint = modo === 'print' && rascunho ? 'Rascunho lido pela IA: confira antes de publicar.'
    : printsAtivos.length === 0
      ? (competitiva ? (ehComissario ? 'Obrigatório para o host na competitiva; opcional para comissários.' : 'Obrigatório na competitiva: é a prova do resultado.') : 'Opcional.')
      : corrida ? 'Depois da publicação, o print não pode ser removido, só complementado.'
        : leituraLiberada ? 'A IA lê o print e monta a ordem para você conferir.' : 'É a prova do resultado.';

  const explicacaoGrid = gridLido ? 'Rascunho lido pela IA: confira a ordem abaixo.'
    : printsGrid.every((p) => p.apagado_em)
      ? (leituraLiberada ? 'Opcional. A IA lê o print e monta o grid para você conferir.' : 'Opcional. Fica guardado com o resultado.')
      : corrida ? 'Depois da publicação, o print não pode ser removido, só complementado.'
        : leituraLiberada ? 'A IA lê o print e monta o grid para você conferir.' : 'Fica guardado com o resultado.';

  const dnsAuto = dnsAutomaticos.filter((i) => !semDns.has(i.piloto_id));
  const posPrint = posicoes(naLista, (l) => l.status);
  const posManual = posicoes(manualNaLista, (m) => m.status);
  const marcadosDns = new Set(modo === 'print' && rascunho
    ? rascunho.filter((l) => l.status === 'DNS' && l.pilotoId && !l.foraDoLobby).map((l) => l.pilotoId!)
    : manual.filter((m) => m.status === 'DNS').map((m) => m.pilotoId));
  const posLargada = posicoes(ordemLargada, (id) => (marcadosDns.has(id) ? 'DNS' : 'FIN'));

  return (
    <div className="er">
      <div className="er-cab">
        <Link to={`/lobby/${lobby.id}`} className="pequeno">{lobby.nome}</Link>
        <h1>{corrida ? 'Corrigir resultado' : 'Enviar resultado'}{corridas.length > 1 ? ` · Corrida ${numeroCorrida}` : ''}</h1>
        {corridas.length > 1 && (
          <div className="segmentos" role="group" aria-label="Corrida">
            {corridas.map((c) => (
              <button key={c.numero} type="button" aria-pressed={c.numero === numeroCorrida}
                onClick={() => navegar(linkResultadoCorrida(lobby.id, c.numero), { replace: true })}>
                Corrida {c.numero}
              </button>
            ))}
          </div>
        )}
        {corrida && numeroCorrida === 1 && (
          <p className="aviso atencao">
            A correção refaz o PI desta corrida e de todas as publicadas depois dela. Quem tiver o PI alterado é avisado.
          </p>
        )}
      </div>

      {podeClassificacao && (
        <div className="segmentos er-trechos" role="group" aria-label="Trechos do envio">
          <button type="button" aria-pressed={trecho === 'largada'} onClick={() => irPara('largada')}>1 · Grid de largada</button>
          <button type="button" aria-pressed={trecho === 'chegada'} disabled={tempoPoleInvalido} onClick={() => irPara('chegada')}>2 · Resultado</button>
        </div>
      )}

      {trecho === 'largada' ? (
        <>
          <section className="er-class">
            <div className="er-titulo-lista">
              <h2>Grid de largada</h2>
              <small>{liga ? 'Opcional · Liga, sem PI' : 'Opcional · vale bônus no PI'}</small>
            </div>
            {largada === null && liga && (
              <p className="pequeno fraco">Tem a ordem de largada (a classificação)? Informe aqui: a pole fica no resultado da Liga.</p>
            )}
            {largada === null && !liga && (
              <>
                <p className="pequeno fraco">
                  Tem a ordem de largada (a classificação)? Informe aqui: a pole vale +{numero(parametros.pi.pontosPole)} e cada posição ganha
                  até a chegada vale +{numero(parametros.pi.pontosPosicaoGanha)} (até +{numero(parametros.pi.pontosPosicoesTeto)}).
                </p>
                <p className="pequeno fraco">Não tem? É opcional: siga para o resultado e a corrida vale como sempre.</p>
              </>
            )}
            <FaixaPrint lobbyId={lobby.id} prints={printsGrid} tipo="classificacao" max={parametros.printsMax} podeRemover={!corrida || ehComissario}
              explicacao={explicacaoGrid} onMudou={recarregar}
              leitura={leituraLiberada ? {
                feitas: leiturasGrid, max: ehAdministrador(piloto) ? null : parametros.leituraPrintPorLobby, lendo: lendoGrid, jaLeu: !!gridLido, onLer: lerOGrid,
              } : null} />
            {erroGrid && <Erro>{erroGrid}</Erro>}
            {largada === null ? (
              <button type="button" className="botao secundario" disabled={elegiveis.length === 0} onClick={() => setLargada(elegiveis)}>
                Informar o grid na mão
              </button>
            ) : (
              <>
                {gridLido && (
                  <div className="er-fora">
                    <b>Lido do print:</b> {gridLido.ordem.length} de {elegiveis.length} pilotos do lobby.
                    {foraDoPrint.length > 0 && <> Não achei no print (foram para o fim): {foraDoPrint.map(nomeNoGrid).join(', ')}.</>}
                    {gridLido.naoReconhecidos.length > 0 && <> Nomes do print que não são do lobby: {gridLido.naoReconhecidos.join(', ')}.</>}
                  </div>
                )}
                <p className="pequeno fraco">Arraste até ficar igual ao grid da corrida. O 1º é a pole. Quem não largou você marca na próxima tela.</p>
                <OrdemArrastavel key="largada" itens={ordemLargada} chave={(id) => id} nome={nomeNoGrid}
                  onReordenar={setLargada} rotulo="Grid de largada" className="er-ordem">
                  {(id, i, p) => linhaLargada(id, posLargada[i], p)}
                </OrdemArrastavel>
                <label className="campo">
                  <span>Tempo da pole (opcional)</span>
                  <input type="text" inputMode="decimal" value={tempoPole} placeholder="1:35.123" aria-invalid={tempoPoleInvalido}
                    onChange={(e) => setTempoPole(e.target.value)} />
                </label>
                <button type="button" className="botao secundario pequeno" onClick={() => { setLargada(null); setGridLido(null); }}>Tirar o grid de largada</button>
              </>
            )}
          </section>
          <div className="barra-acao er-barra">
            <button type="button" className="botao largo" disabled={tempoPoleInvalido} onClick={() => irPara('chegada')}>
              {largada ? 'Continuar: resultado da corrida' : 'Continuar sem o grid de largada'}
            </button>
            <p className="pequeno fraco">
              {tempoPoleInvalido ? 'Confira o tempo da pole (ex.: 1:35.123) ou deixe em branco.'
                : largada ? 'Na próxima tela, a ordem de chegada.' : 'O grid de largada é opcional.'}
            </p>
          </div>
        </>
      ) : (
      <>
      {/* Print só nas corridas que valem PI (seção 20.1; amistosa só com print_amistosa). */}
      {printPermitido && (
        <FaixaPrint lobbyId={lobby.id} prints={prints} tipo={tipoPrint} max={parametros.printsMax} podeRemover={!corrida || ehComissario}
          explicacao={explicacaoPrint} onMudou={recarregar}
          leitura={leituraLiberada ? {
            feitas: leiturasFeitas, max: ehAdministrador(piloto) ? null : parametros.leituraPrintPorLobby, lendo, jaLeu: !!rascunho, onLer: lerOPrint,
          } : null} />
      )}
      {erroLeitura && <Erro>{erroLeitura}</Erro>}

      {pendencias > 0 && (
        <div className="er-pendencias" role="alert">
          <b>Antes de publicar, resolva {pendencias} {pendencias === 1 ? 'item' : 'itens'}:</b>
          {textosPendentes.length > 0 && (
            <ul>{textosPendentes.map((t, i) => <li key={i}>{t}</li>)}</ul>
          )}
          {ausentes.map((g) => (
            <div key={g.id} className="er-ausente">
              <span><b>{g.psnId}</b><small>não apareceu no print</small></span>
              <button type="button" className="botao secundario pequeno" onClick={() => incluirAusente(g, 'FIN')}>Incluir</button>
              <button type="button" className="botao secundario pequeno" onClick={() => incluirAusente(g, 'DNS')}>
                {competitiva ? 'Não largou' : 'Deixar de fora'}
              </button>
            </div>
          ))}
        </div>
      )}

      {podeClassificacao && (
        <div className="er-fora">
          <b>Grid de largada:</b>{' '}
          {gridLargada.length > 0 ? `informado, pole de ${nomeNoGrid(gridLargada[0])}` : 'não informado (é opcional)'}.{' '}
          <button type="button" onClick={() => irPara('largada')}>{largada ? 'alterar' : 'informar'}</button>
        </div>
      )}

      <div className="er-titulo-lista">
        <h2>{podeClassificacao ? 'Resultado da corrida' : 'Ordem de chegada'}</h2>
        <small>Arraste para ordenar · toque no status</small>
      </div>
      {rascunho && (
        <div className="segmentos" role="group" aria-label="Forma de envio">
          <button type="button" aria-pressed={modo === 'print'} onClick={() => { setModo('print'); setMenuStatus(null); }}>Rascunho do print</button>
          <button type="button" aria-pressed={modo === 'manual'} onClick={() => { setModo('manual'); setMenuStatus(null); }}>Ordem manual</button>
        </div>
      )}

      {modo === 'print' && rascunho ? (
        <OrdemArrastavel key="print" itens={naLista} chave={(l) => l.chave} nome={(l) => grid.find((g) => g.id === l.pilotoId)?.psnId ?? l.nomeLido}
          onReordenar={reordenarRascunho} rotulo="Ordem de chegada (rascunho do print)" className="er-ordem">
          {(l, i, p) => linhaRascunho(l, posPrint[i], p)}
        </OrdemArrastavel>
      ) : (
        <OrdemArrastavel key="manual" itens={manualNaLista} chave={(m) => m.pilotoId} nome={(m) => m.nome}
          onReordenar={reordenarManual} rotulo="Ordem de chegada" className="er-ordem">
          {(m, i, p) => linhaManual(m, posManual[i], p)}
        </OrdemArrastavel>
      )}

      {foraDoLobby.length > 0 && (
        <div className="er-fora">
          <b>Fora do resultado ({foraDoLobby.length}):</b>{' '}
          {foraDoLobby.map((l, i) => (
            <span key={l.chave}>
              {i > 0 && ', '}{l.nomeLido}{' '}
              <button type="button" onClick={() => ajustar(l.chave, { foraDoLobby: false })} aria-label={`Voltar ${l.nomeLido} para a lista`}>desfazer</button>
              {podeSubstituto && (
                <>{' '}<button type="button" disabled={mexendoSubstituto} onClick={() => incluirSubstituto(l)}
                  aria-label={`Incluir ${l.nomeLido} no resultado como substituto`}>incluir como substituto</button></>
              )}
            </span>
          ))}
          . {foraDoLobby.length === 1 ? 'Apareceu no print, mas não estava no lobby. O PI dele não muda.' : 'Apareceram no print, mas não estavam no lobby. O PI deles não muda.'}
          {podeSubstituto && ' Se entrou para quebrar o galho, inclua como substituto: entra nas posições e o PI conta normalmente (só quem tem conta).'}
        </div>
      )}
      {substitutos.length > 0 && (
        <div className="er-fora">
          <b>Substitutos pelo print ({substitutos.length}):</b>{' '}
          {substitutos.map((i, n) => (
            <span key={i.piloto_id}>
              {n > 0 && ', '}{i.piloto.psn_id}{' '}
              {!resultado.some((r) => r.piloto_id === i.piloto_id) && (
                <button type="button" disabled={mexendoSubstituto} onClick={() => tirarSubstituto(i)}
                  aria-label={`Tirar ${i.piloto.psn_id} dos substitutos`}>tirar</button>
              )}
            </span>
          ))}
          . Não estavam no lobby, mas estão no print: entram no resultado como os outros.
        </div>
      )}
      {erroSubstituto && <Erro>{erroSubstituto}</Erro>}

      {competitiva && dispensados.length > 0 && (
        <div className="er-fora">
          <b>Sem DNS ({dispensados.length}):</b>{' '}
          {dispensados.map((i, n) => (
            <span key={i.piloto_id}>
              {n > 0 && ', '}{i.piloto.psn_id}
              {podeTirarDns && (
                <> <button type="button" onClick={() => devolverDns(i.piloto_id)} aria-label={`Devolver o DNS de ${i.piloto.psn_id}`}>desfazer</button></>
              )}
            </span>
          ))}
          . {dispensados.length === 1 ? 'O comissário tirou o DNS: fica fora do resultado e o PI dele não muda.' : 'O comissário tirou o DNS: ficam fora do resultado e o PI deles não muda.'}
        </div>
      )}

      {numeroCorrida === 1 && ehAdministrador(piloto) && <LiberarForaDaLista lobbyId={lobby.id} inscricoes={inscricoes} resultado={resultado} />}

      {desclassificados.length > 0 && (
        <section className="er-motivos" aria-label="Motivo do DSQ">
          <h3>Motivo do DSQ</h3>
          {desclassificados.map((l) => (
            <div key={l.pilotoId}>
              <b>{l.nome}</b>
              <span>
                {opcoesMotivo.map((m) => (
                  <button key={m} type="button" aria-pressed={motivos[l.pilotoId!] === m} onClick={() => escolherMotivo(l.pilotoId!, m)}>{m}</button>
                ))}
              </span>
            </div>
          ))}
        </section>
      )}

      <ul className="er-avisos">
        {avisosLeitura.map((a, i) => <li key={`l${i}`}>{a.texto}</li>)}
        {dnsAuto.length > 0 && (
          <li>
            Entram como DNS automaticamente (saíram perto do início do lobby):{' '}
            {dnsAuto.map((i, n) => (
              <span key={i.piloto_id}>
                {n > 0 && ', '}{i.piloto.psn_id}
                {podeTirarDns && (
                  <> <button type="button" className="er-tirar-dns" onClick={() => tirarDns(i.piloto_id)} aria-label={`Tirar o DNS de ${i.piloto.psn_id}`}>tirar o DNS</button></>
                )}
              </span>
            ))}.
          </li>
        )}
        {isentosFora.length > 0 && (
          <li>Sem DNS (entraram pela fila a menos de 30 min do início): {isentosFora.map((i) => i.piloto.psn_id).join(', ')} {isentosFora.length === 1 ? 'fica' : 'ficam'} fora do resultado, sem mudar o PI.</li>
        )}
        {competitiva && evento && (
          <li>Corrida do evento <b>{evento.nome}</b>: os pontos da posição valem {textoMultiplicador(evento.multiplicador)} (DNF, DSQ e DNS continuam iguais).</li>
        )}
        {competitiva && previa && !previa.valeCompleta && (
          <li className="atencao">Só {previa.correram} pilotos correram (mínimo {parametros.minimoPilotosCompetitiva}): a corrida vai valer como amistosa, e só os DNS perdem PI.</li>
        )}
        {competitiva && !parametros.moduloPi && (
          <li className="admin">Módulo PI desligado: esta competitiva de teste não mexe no PI nem gera DNS.</li>
        )}
        {corrida && competitiva && previa && (
          <li>Na correção, a prévia parte do PI atual. O cálculo oficial refaz a partir do PI de antes da corrida.</li>
        )}
      </ul>

      {contestacaoId && ehComissario && (
        <label className="campo">
          <span>
            {contestacoesAbertas.length > 1 ? `Esta corrida tem ${contestacoesAbertas.length} contestações abertas: resposta aos pilotos` : 'Esta corrida tem uma contestação aberta: resposta ao piloto'} (obrigatória)
          </span>
          <textarea value={resposta} maxLength={parametros.contestacaoTextoMax} rows={3}
            onChange={(e) => setResposta(e.target.value)} placeholder="Ex.: corrigido, o print mostra que você terminou em 3º." />
          <small>Ao publicar a correção, todas as contestações abertas desta corrida fecham como "resultado corrigido", com esta resposta.</small>
        </label>
      )}

      {publicar.erro && <Erro>{publicar.erro}</Erro>}
      <div className="barra-acao er-barra">
        <button type="button" className="botao largo" disabled={bloqueado || publicar.enviando} onClick={enviar}>
          {publicar.enviando ? 'Publicando…' : corrida ? 'Publicar correção' : 'Publicar resultado'}
        </button>
        <p className="pequeno fraco">{motivo}</p>
      </div>
      </>
      )}
    </div>
  );
}

/**
 * Administrador libera no resultado quem correu fora da lista do lobby (seção 20.4d): problema de
 * organização do lobby, com motivo. O piloto passa a contar como se estivesse no grid nesta tela.
 */
function LiberarForaDaLista({ lobbyId, inscricoes, resultado }: { lobbyId: string; inscricoes: InscricaoCompleta[]; resultado: { piloto_id: string | null }[] }) {
  const candidatos = inscricoes.filter((i) => i.situacao !== 'grid' && !i.liberado_resultado_em);
  // O substituto pelo print (seção 20.4e) tem o bloco dele.
  const liberados = inscricoes.filter((i) => i.situacao !== 'grid' && !!i.liberado_resultado_em && !i.substituto_print);
  const [escolhido, setEscolhido] = useState('');
  const [motivo, setMotivo] = useState('');
  const [erro, setErro] = useState<string | null>(null);
  const [enviando, setEnviando] = useState(false);
  if (candidatos.length === 0 && liberados.length === 0) return null;
  const chamar = async (pilotoId: string, texto: string | null) => {
    setErro(null);
    setEnviando(true);
    try {
      await rpc('liberar_no_resultado', { p_lobby: lobbyId, p_piloto: pilotoId, p_motivo: texto });
      window.location.reload();
    } catch (e) {
      setErro(mensagemDeErro(e));
      setEnviando(false);
    }
  };
  return (
    <div className="er-fora">
      <b>Administrador · correu fora da lista</b>
      {liberados.map((i) => (
        <div key={i.piloto_id}>
          {i.piloto.psn_id} liberado: {i.liberado_resultado_motivo}
          {!resultado.some((r) => r.piloto_id === i.piloto_id) && (
            <> <button type="button" disabled={enviando} onClick={() => chamar(i.piloto_id, null)}>desfazer</button></>
          )}
        </div>
      ))}
      {candidatos.length > 0 && (
        <div style={{ display: 'grid', gap: '.4rem', marginTop: '.4rem' }}>
          <label htmlFor="liberar-piloto">Piloto que saiu da lista e correu</label>
          <select id="liberar-piloto" value={escolhido} onChange={(e) => setEscolhido(e.target.value)}>
            <option value="">Escolha</option>
            {candidatos.map((i) => <option key={i.piloto_id} value={i.piloto_id}>{i.piloto.psn_id}</option>)}
          </select>
          <label htmlFor="liberar-motivo">Motivo (fica no registro do lobby)</label>
          <input id="liberar-motivo" value={motivo} maxLength={300} onChange={(e) => setMotivo(e.target.value)} />
          <button type="button" disabled={!escolhido || motivo.trim().length < 10 || enviando} onClick={() => chamar(escolhido, motivo)}>
            Liberar no resultado
          </button>
        </div>
      )}
      {erro && <div role="alert">{erro}</div>}
    </div>
  );
}
