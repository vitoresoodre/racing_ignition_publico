import { createContext, useCallback, useContext, useEffect, useState, type ReactNode } from 'react';
import type { Session } from '@supabase/supabase-js';
import { PARAMETROS_PADRAO, parametrosDoBanco, type ParametrosPI } from '@shared/pi.ts';
import { EVENTO_TERMOS_PENDENTES, supabase } from './supabase';
import { desativarPush } from './push';
import type { Piloto } from './tipos';
import { COLUNAS_PILOTO } from './colunasPiloto';
import { MARCOS_PADRAO, marcosDosParametros, type MarcosDosSelos } from './selos';
import { ehEliteOuAcima, planoVigente, type Plano } from './planos';

/** Parâmetros usados pela interface (tabela `parametros`), com os valores da especificação como reserva. */
export interface Parametros {
  pi: ParametrosPI;
  confirmacaoMinAntes: number;
  saidaSemPenalidadeMinAntes: number;
  minimoPilotosCompetitiva: number;
  toleranciaCsv: number;
  prazoResultadoHoras: number;
  /** Dias após a largada em que a competitiva sem resultado é cancelada sozinha. */
  cancelamentoAutoDias: number;
  corridasAteEstabelecido: number;
  /** Dias sem competitiva até sair do ranking. */
  janelaRankingDias: number;
  /** 1 = divisões por decil no fechamento do turno (seção 30); 0 = faixa de PI (modelo antigo). */
  modoDivisao: 0 | 1;
  turnoDias: number;
  /** Versão do cálculo do PI em vigor (docs/versoes-pi.md); null se o banco ainda não tem. */
  versaoCalculoPi: number | null;
  regrasHostMax: number;
  regrasHostMaxCaracteres: number;
  /** Módulo PI (ranking, resultado, comissário) ligado. Desligado, só o administrador vê. */
  moduloPi: boolean;
  encerramentoAutoHoras: number;
  /** Amistosa precisa de resultado (prazo de 24 h e comissários). Não: encerra sozinha, resultado opcional. */
  amistosaExigeResultado: boolean;
  /** Seção 5.11: sem código da sala no início, o lobby é cancelado; na competitiva com o mínimo no grid, o host perde `punicaoHostSemCodigo` PI. */
  hostSemCodigo: boolean;
  punicaoHostSemCodigo: number;
  /** Liberação do Paddock: 0 só administrador, 1 teste fechado, 2 todos. */
  moduloPaddock: number;
  paddockRequisitosMax: number;
  paddockTextoMax: number;
  paddockPedidoMsgMax: number;
  paddockModeradoresMax: number;
  paddockLinksMax: number;
  /** Seção 20: prints por corrida, leitura por IA (0 só administrador, 1 teste fechado, 2 todos) e contestação. */
  printsMax: number;
  /** Print e leitura também em lobby amistoso (0 = só competitiva). */
  printAmistosa: boolean;
  moduloLeituraPrint: number;
  leituraPrintPorLobby: number;
  contestacaoPrazoHoras: number;
  contestacaoTextoMax: number;
  /** Cotas por plano valendo (seção 29); desligado até a cobrança começar. */
  moduloPlanos: boolean;
  /** Pagamento dos planos no site (seção 33): 0 só administrador, 1 todos. */
  moduloPagamento: number;
  /** Dias antes do fim do plano que não renova sozinho em que aparece a faixa de vencimento. */
  pagamentoFaixaDias: number;
  /** Criar corrida em time (seção 35): 0 só administrador, 1 todos. */
  moduloCorridaTime: number;
  /** Competitiva em dupla (seção 35.9): 0 só administrador, 1 todos. */
  moduloCompetitivaDupla: number;
  /** Lobby estruturado, 2 corridas em sequência (seção 61): 0 só administrador, 1 todos. */
  moduloLobbyEstruturado: number;
  /** Fast lobby, quem entra no grid já fica confirmado (seção 74): 0 só administrador, 1 todos. */
  moduloFastLobby: number;
  /** Competitiva com carro livre e os quatro limites (seção 75): 0 só administrador, 1 todos. */
  moduloCarroLivre: number;
  /** Destaques da corrida e Piloto do dia (seção 80): 0 só administrador, 1 todos. */
  moduloDestaques: number;
  /** Mínimo de posições ganhas para o Rei das ultrapassagens (seção 80). */
  destaqueReiMinimo: number;
  /** Intervalo padrão entre as corridas do lobby estruturado, em minutos. */
  estruturadoIntervaloMin: number;
  /** Salvar lobby como modelo (seção 37): 0 só administrador, 1 todos. */
  moduloLobbySalvo: number;
  /** Criar campeonato do paddock (seção 38): 0 só administrador, 1 todos. */
  moduloCampeonato: number;
  /** Abrir novo horário no campeonato (seção 38.16): 0 só administrador, 1 o líder do paddock. */
  moduloCampeonatoNovoHorario: number;
  /** Selos e indicadores do perfil (seção 40): 0 só administrador, 1 todos. */
  moduloSelos: number;
  /** Retrospectiva do turno (seção 69): 0 só administrador, 1 aberta (Plus para cima; o banco confere). */
  moduloRetrospectiva: number;
  retrospectivaTurno: number;
  /** Rivais (seção 70): 0 só administrador, 1 aberta (Plus para cima; o banco confere). */
  moduloRivais: number;
  /** Arquétipo de piloto no perfil (seção 70.1): 0 só administrador, 1 todos. */
  moduloArquetipo: number;
  /** Número que cada nível de cada selo exige (seção 40.2). */
  selos: MarcosDosSelos;
  /** Dias em que o cartão dos líderes do turno fica no Início e no Ranking (seção 40.8). */
  lideresCartaoDias: number;
  /** Passar o host do lobby (seção 44): 0 só administrador, 1 todos. */
  moduloPassarHost: number;
  /** Quantas vezes o host de um mesmo lobby pode ser trocado. */
  passarHostMax: number;
  /** Lobby multiclasse Gr.3 + Gr.1 (seção 55): 0 só administrador, 1 liberado (pelo plano, com as cotas ligadas). */
  moduloMulticlasse: number;
  /** Lobby secundário pela fila de espera (seção 53): 0 só administrador, 1 todos. */
  moduloLobbySecundario: number;
  /** A partir de quantos na fila aparece a opção de criar o lobby secundário. */
  lobbySecundarioFilaMin: number;
  /** Classificação na competitiva (seção 46): 0 só administrador, 1 todos. */
  moduloClassificacao: number;
  /** Carta do Piloto no perfil (seção 48): 0 só administrador, 1 todos. */
  moduloCarta: number;
  /** Abrir incidente de corrida (seção 26): 0 só administrador, 1 todos. */
  moduloIncidente: number;
  /** Incidente decidido por votação dos comissários (seção 26.13): 1 votação, 0 um comissário decide. */
  moduloVotacaoIncidente: number;
  /** Tabela padrão de punições no incidente (seção 26.14): 1 tabela, 0 decisão livre. */
  moduloTabelaPunicoes: number;
  incidenteVotacaoHoras: number;
  /** Excluir minha conta (seção 28.1): dias para reativar. */
  exclusaoContaDias: number;
  /** Pesquisa controle ou volante (seção 58): 0 só administrador, 1 todos. */
  moduloPesquisaEquipamento: number;
  /** Agenda e trava de horário (seção 59): 0 só administrador, 1 todos. */
  moduloAgenda: number;
  /** Lobby de F1 (seção 62): 0 só administrador, 1 todos. */
  moduloF1: number;
  moduloF1Competitiva: number;
  /** Lobby de ACC (seção 71): 0 só administrador, 1 todos; vagas até `acc_vagas_max`. */
  moduloAcc: number;
  accVagasMax: number;
  incidentePrazoHoras: number;
  incidenteTextoMax: number;
  incidenteMaxPorCorrida: number;
  incidenteVideoMaxSegundos: number;
  /** Dias para pedir recurso contra punição (seção 26.2a). */
  recursoPrazoDias: number;
  /** Botão "host não pontua" (seção 5.9): 0 só administrador, 1 todos. */
  moduloHostNaoPontua: number;
  /** Fase de avaliação do novato (seção 68.4): competitivas até entrar no ranking. */
  avaliacaoCorridas: number;
  /** Corridas do próprio histórico que cada plano vê em Minhas corridas (seção 29.2a); sem número, todas. */
  historicoCorridas: Partial<Record<Plano, number>>;
}

/**
 * Lobby sem prazo de resultado (seções 0 e 5.8): módulo PI desligado, ou amistosa sem
 * resultado obrigatório. Fica "Na pista" e encerra sozinho ou pelo host.
 */
export function semResultadoObrigatorio(l: { tipo: string }, p: Parametros, etapaDeCampeonato = false): boolean {
  // Etapa de campeonato (seção 38): amistosa, mas com resultado obrigatório.
  return !p.moduloPi || (l.tipo === 'amistosa' && !p.amistosaExigeResultado && !etapaDeCampeonato);
}

const PARAMETROS_RESERVA: Parametros = {
  pi: PARAMETROS_PADRAO,
  confirmacaoMinAntes: 30,
  saidaSemPenalidadeMinAntes: 15,
  minimoPilotosCompetitiva: 6,
  toleranciaCsv: 2,
  prazoResultadoHoras: 48,
  cancelamentoAutoDias: 7,
  corridasAteEstabelecido: 8,
  janelaRankingDias: 30,
  modoDivisao: 1,
  turnoDias: 30,
  versaoCalculoPi: null,
  regrasHostMax: 5,
  regrasHostMaxCaracteres: 120,
  moduloPi: false,
  encerramentoAutoHoras: 2,
  amistosaExigeResultado: true,
  hostSemCodigo: false,
  punicaoHostSemCodigo: 25,
  moduloPaddock: 0,
  paddockRequisitosMax: 200,
  paddockTextoMax: 280,
  paddockPedidoMsgMax: 140,
  paddockModeradoresMax: 3,
  paddockLinksMax: 3,
  printsMax: 3,
  printAmistosa: false,
  moduloLeituraPrint: 0,
  leituraPrintPorLobby: 3,
  contestacaoPrazoHoras: 48,
  contestacaoTextoMax: 280,
  moduloPlanos: false,
  moduloPagamento: 0,
  pagamentoFaixaDias: 7,
  moduloCorridaTime: 0,
  moduloCompetitivaDupla: 0,
  moduloLobbyEstruturado: 0,
  moduloFastLobby: 0,
  moduloCarroLivre: 0,
  moduloDestaques: 0,
  destaqueReiMinimo: 3,
  estruturadoIntervaloMin: 10,
  moduloLobbySalvo: 0,
  moduloCampeonato: 0,
  moduloCampeonatoNovoHorario: 0,
  moduloSelos: 0,
  moduloRetrospectiva: 0,
  retrospectivaTurno: 1,
  moduloRivais: 0,
  moduloArquetipo: 0,
  selos: MARCOS_PADRAO,
  lideresCartaoDias: 7,
  moduloPassarHost: 0,
  moduloLobbySecundario: 0,
  moduloMulticlasse: 0,
  lobbySecundarioFilaMin: 6,
  moduloClassificacao: 0,
  moduloCarta: 0,
  moduloIncidente: 0,
  moduloVotacaoIncidente: 0,
  moduloTabelaPunicoes: 0,
  incidenteVotacaoHoras: 48,
  exclusaoContaDias: 15,
  moduloPesquisaEquipamento: 0,
  moduloAgenda: 0,
  moduloF1: 0,
  moduloF1Competitiva: 0,
  moduloAcc: 0,
  accVagasMax: 30,
  incidentePrazoHoras: 24,
  incidenteTextoMax: 280,
  incidenteMaxPorCorrida: 2,
  incidenteVideoMaxSegundos: 10,
  recursoPrazoDias: 7,
  moduloHostNaoPontua: 0,
  avaliacaoCorridas: 5,
  historicoCorridas: { piloto: 30, plus: 60 },
  passarHostMax: 1,
};

interface ValorSessao {
  sessao: Session | null;
  piloto: Piloto | null;
  carregando: boolean;
  recuperandoSenha: boolean;
  parametros: Parametros;
  /** Parâmetros já lidos do banco (antes disso valem os de reserva). */
  parametrosProntos: boolean;
  /** O usuário enxerga o Paddock (conforme `modulo_paddock`; o banco decide). */
  verPaddock: boolean;
  /** Falta aceitar as versões atuais dos termos e da política (seção 28; o banco decide). */
  precisaAceitarTermos: boolean;
  recarregarPiloto: () => Promise<void>;
  sair: () => Promise<void>;
}

const Contexto = createContext<ValorSessao | null>(null);

export function ProvedorSessao({ children }: { children: ReactNode }) {
  const [sessao, setSessao] = useState<Session | null>(null);
  const [piloto, setPiloto] = useState<Piloto | null>(null);
  const [carregando, setCarregando] = useState(true);
  const [recuperandoSenha, setRecuperandoSenha] = useState(false);
  const [parametros, setParametros] = useState<Parametros>(PARAMETROS_RESERVA);
  const [parametrosProntos, setParametrosProntos] = useState(false);
  const [verPaddock, setVerPaddock] = useState(false);
  const [precisaAceitarTermos, setPrecisaAceitarTermos] = useState(false);

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => {
      setSessao(data.session);
      if (!data.session) setCarregando(false);
    });
    const { data } = supabase.auth.onAuthStateChange((evento, novaSessao) => {
      setSessao(novaSessao);
      if (evento === 'PASSWORD_RECOVERY') setRecuperandoSenha(true);
      if (evento === 'USER_UPDATED') setRecuperandoSenha(false);
      if (!novaSessao) { setPiloto(null); setCarregando(false); }
    });
    return () => data.subscription.unsubscribe();
  }, []);

  const usuarioId = sessao?.user.id;

  const recarregarPiloto = useCallback(async () => {
    if (!usuarioId) return;
    const [{ data }, privado, ve, termos] = await Promise.all([
      supabase.from('piloto').select(COLUNAS_PILOTO).eq('id', usuarioId).maybeSingle(),
      supabase.rpc('meu_piloto_privado'),
      supabase.rpc('ve_modulo_paddock'),
      supabase.rpc('precisa_aceitar_termos'),
    ]);
    setPiloto(data ? ({ ...data, ...((privado.data ?? {}) as Partial<Piloto>) } as Piloto) : null);
    setVerPaddock(ve.data === true);
    setPrecisaAceitarTermos(termos.data === true);
    setCarregando(false);
  }, [usuarioId]);

  // Confere o aceite de novo ao voltar para o app e quando o banco recusa por falta dele
  // (quem já estava com o app aberto quando os termos entraram não passou pelo login).
  useEffect(() => {
    if (!usuarioId) return;
    const conferir = async () => {
      const { data } = await supabase.rpc('precisa_aceitar_termos');
      if (data === true) setPrecisaAceitarTermos(true);
    };
    const aoVoltar = () => { if (document.visibilityState === 'visible') conferir(); };
    document.addEventListener('visibilitychange', aoVoltar);
    window.addEventListener(EVENTO_TERMOS_PENDENTES, conferir);
    return () => {
      document.removeEventListener('visibilitychange', aoVoltar);
      window.removeEventListener(EVENTO_TERMOS_PENDENTES, conferir);
    };
  }, [usuarioId]);

  useEffect(() => {
    if (!usuarioId) return;
    recarregarPiloto();
    supabase.from('parametros').select('chave, valor').then(({ data }) => {
      setParametrosProntos(true);
      if (!data) return;
      const v = Object.fromEntries(data.map((p) => [p.chave, Number(p.valor)]));
      try {
        setParametros({
          pi: parametrosDoBanco(v),
          confirmacaoMinAntes: v.confirmacao_min_antes ?? 30,
          saidaSemPenalidadeMinAntes: v.saida_sem_penalidade_min_antes ?? 15,
          minimoPilotosCompetitiva: v.minimo_pilotos_competitiva ?? 6,
          toleranciaCsv: v.tolerancia_csv_letras ?? 2,
          prazoResultadoHoras: v.prazo_resultado_horas ?? 48,
          cancelamentoAutoDias: v.cancelamento_auto_dias ?? 7,
          corridasAteEstabelecido: v.corridas_ate_estabelecido ?? 8,
          janelaRankingDias: v.janela_ranking_dias ?? 60,
          modoDivisao: v.modo_divisao === 1 ? 1 : 0,
          turnoDias: v.turno_dias ?? 30,
          versaoCalculoPi: v.versao_calculo_pi ?? null,
          regrasHostMax: v.regras_host_max ?? 5,
          regrasHostMaxCaracteres: v.regras_host_max_caracteres ?? 120,
          moduloPi: (v.modulo_pi ?? 1) !== 0,
          encerramentoAutoHoras: v.encerramento_auto_horas ?? 2,
          amistosaExigeResultado: (v.amistosa_exige_resultado ?? 1) !== 0,
          hostSemCodigo: (v.modulo_host_sem_codigo ?? 0) !== 0,
          punicaoHostSemCodigo: v.punicao_host_sem_codigo ?? 25,
          moduloPaddock: v.modulo_paddock ?? 0,
          paddockRequisitosMax: v.paddock_requisitos_max ?? 200,
          paddockTextoMax: v.paddock_texto_max ?? 280,
          paddockPedidoMsgMax: v.paddock_pedido_msg_max ?? 140,
          paddockModeradoresMax: v.paddock_moderadores_max ?? 3,
          paddockLinksMax: v.paddock_links_max ?? 3,
          printsMax: v.prints_max ?? 3,
          printAmistosa: (v.print_amistosa ?? 0) >= 1,
          moduloLeituraPrint: v.modulo_leitura_print ?? 0,
          leituraPrintPorLobby: v.leitura_print_por_lobby ?? 3,
          contestacaoPrazoHoras: v.contestacao_prazo_horas ?? 48,
          contestacaoTextoMax: v.contestacao_texto_max ?? 280,
          moduloPlanos: (v.modulo_planos ?? 0) >= 1,
          moduloPagamento: v.modulo_pagamento ?? 0,
          pagamentoFaixaDias: v.pagamento_faixa_dias ?? 7,
          moduloCorridaTime: v.modulo_corrida_time ?? 0,
          moduloCompetitivaDupla: v.modulo_competitiva_dupla ?? 0,
          moduloLobbyEstruturado: v.modulo_lobby_estruturado ?? 0,
          moduloFastLobby: v.modulo_fast_lobby ?? 0,
          moduloCarroLivre: v.modulo_carro_livre ?? 0,
          moduloDestaques: v.modulo_destaques ?? 0,
          destaqueReiMinimo: v.destaque_rei_minimo ?? 3,
          estruturadoIntervaloMin: v.estruturado_intervalo_min ?? 10,
          moduloLobbySalvo: v.modulo_lobby_salvo ?? 0,
          moduloCampeonato: v.modulo_campeonato ?? 0,
          moduloCampeonatoNovoHorario: v.modulo_campeonato_novo_horario ?? 0,
          moduloSelos: v.modulo_selos ?? 0,
          moduloRetrospectiva: v.modulo_retrospectiva ?? 0,
          retrospectivaTurno: v.retrospectiva_turno ?? 1,
          moduloRivais: v.modulo_rivais ?? 0,
          moduloArquetipo: v.modulo_arquetipo ?? 0,
          selos: marcosDosParametros(v),
          lideresCartaoDias: v.lideres_cartao_dias ?? 7,
          moduloPassarHost: v.modulo_passar_host ?? 0,
          passarHostMax: v.passar_host_max ?? 1,
          moduloLobbySecundario: v.modulo_lobby_secundario ?? 0,
          moduloMulticlasse: v.modulo_multiclasse ?? 0,
          lobbySecundarioFilaMin: v.lobby_secundario_fila_min ?? 6,
          moduloClassificacao: v.modulo_classificacao ?? 0,
          moduloCarta: v.modulo_carta ?? 0,
          moduloIncidente: v.modulo_incidente ?? 0,
          moduloVotacaoIncidente: v.modulo_votacao_incidente ?? 0,
          moduloTabelaPunicoes: v.modulo_tabela_punicoes ?? 0,
          incidenteVotacaoHoras: v.incidente_votacao_horas ?? 48,
          exclusaoContaDias: v.exclusao_conta_dias ?? 15,
          moduloPesquisaEquipamento: v.modulo_pesquisa_equipamento ?? 0,
          moduloAgenda: v.modulo_agenda ?? 0,
          moduloF1: v.modulo_f1 ?? 0,
          moduloAcc: v.modulo_acc ?? 0,
          accVagasMax: Math.min(30, v.acc_vagas_max ?? 30),
          moduloF1Competitiva: v.modulo_f1_competitiva ?? 0,
          incidentePrazoHoras: v.incidente_prazo_horas ?? 24,
          incidenteTextoMax: v.incidente_texto_max ?? 280,
          incidenteMaxPorCorrida: v.incidente_max_por_corrida ?? 2,
          incidenteVideoMaxSegundos: v.incidente_video_max_segundos ?? 10,
          recursoPrazoDias: v.recurso_prazo_dias ?? 7,
          moduloHostNaoPontua: v.modulo_host_nao_pontua ?? 0,
          avaliacaoCorridas: v.avaliacao_corridas ?? 5,
          historicoCorridas: {
            piloto: v.historico_corridas_piloto, plus: v.historico_corridas_plus,
            elite: v.historico_corridas_elite, lider: v.historico_corridas_lider,
            lider_plus: v.historico_corridas_lider_plus,
          },
        });
      } catch {
        // mantém os valores de reserva
      }
    });
  }, [usuarioId, recarregarPiloto]);

  const sair = useCallback(async () => {
    // Este aparelho deixa de receber os avisos da conta (sem travar a saída se a rede falhar).
    await Promise.race([desativarPush().catch(() => undefined), new Promise((r) => setTimeout(r, 2000))]);
    // Só neste aparelho: não depende da rede, então não falha nem demora.
    await supabase.auth.signOut({ scope: 'local' });
  }, []);

  return (
    <Contexto.Provider value={{ sessao, piloto, carregando, recuperandoSenha, parametros, parametrosProntos, verPaddock, precisaAceitarTermos, recarregarPiloto, sair }}>
      {children}
    </Contexto.Provider>
  );
}

export function useSessao(): ValorSessao {
  const valor = useContext(Contexto);
  if (!valor) throw new Error('useSessao fora do ProvedorSessao');
  return valor;
}

export function ehSupervisor(piloto: Piloto | null): boolean {
  return piloto?.papel === 'supervisor' || piloto?.papel === 'administrador';
}

export function ehAdministrador(piloto: Piloto | null): boolean {
  return piloto?.papel === 'administrador';
}

/**
 * Quem vê o módulo PI (PI, divisões, ranking, resultado, faltas): todos com o
 * módulo ligado; com ele desligado, só o administrador.
 */
export function useVerPi(): boolean {
  const { piloto, parametros } = useSessao();
  return parametros.moduloPi || ehAdministrador(piloto);
}

/** Painel do comissário: comissários com o módulo PI ligado; desligado, só o administrador. */
export function useVerComissario(): boolean {
  const { piloto, parametros } = useSessao();
  return parametros.moduloPi ? ehSupervisor(piloto) : ehAdministrador(piloto);
}

/** Leitura do print por IA liberada (o banco confere de novo): administrador sempre; com o módulo PI, conforme `modulo_leitura_print`. */
export function useLeituraPrint(): boolean {
  const { piloto, parametros } = useSessao();
  if (ehAdministrador(piloto)) return true;
  if (!parametros.moduloPi) return false;
  return parametros.moduloLeituraPrint >= 2 || (parametros.moduloLeituraPrint >= 1 && ehSupervisor(piloto));
}

/**
 * Quantas corridas do próprio histórico o piloto vê em Minhas corridas (seção 29.2a; o banco
 * corta a lista): null = todas (cotas desligadas, administrador ou plano sem limite).
 */
export function useLimiteHistorico(): number | null {
  const { piloto, parametros } = useSessao();
  if (!piloto || ehAdministrador(piloto) || !parametros.moduloPlanos) return null;
  const vigente = piloto.plano_ate && new Date(piloto.plano_ate) < new Date() ? 'piloto' : piloto.plano;
  return parametros.historicoCorridas[vigente] ?? null;
}

/** Tela de planos e pagamento (seção 33; o banco confere de novo): administrador sempre; os outros com `modulo_pagamento` = 1. */
export function usePodePagar(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloPagamento >= 1;
}

/**
 * Criar corrida em time (seção 35; o banco confere de novo): administrador sempre; os outros com
 * `modulo_corrida_time` = 1 e, com as cotas ligadas, do Piloto Plus em diante (corrida_time_<plano>, 23/10).
 */
export function usePodeCriarTime(): boolean {
  const { piloto, parametros } = useSessao();
  if (ehAdministrador(piloto)) return true;
  if (parametros.moduloCorridaTime < 1) return false;
  return !parametros.moduloPlanos || (!!piloto && planoVigente(piloto) !== 'piloto');
}

/** Competitiva em dupla (seção 35.9; o banco confere de novo): quem cria dupla, com `modulo_competitiva_dupla` = 1. */
export function usePodeCompetitivaDupla(): boolean {
  const { piloto, parametros } = useSessao();
  const podeTime = usePodeCriarTime();
  return podeTime && (ehAdministrador(piloto) || parametros.moduloCompetitivaDupla >= 1);
}

/**
 * Lobby estruturado, 2 corridas em sequência (seção 61; o banco confere de novo): administrador sempre; os outros
 * com `modulo_lobby_estruturado` = 1 e, com as cotas ligadas, do Piloto Elite para cima (24/10, como o multiclasse).
 */
export function usePodeLobbyEstruturado(): boolean {
  const { piloto, parametros } = useSessao();
  if (ehAdministrador(piloto)) return true;
  if (parametros.moduloLobbyEstruturado < 1) return false;
  return !parametros.moduloPlanos || (!!piloto && ehEliteOuAcima(planoVigente(piloto)));
}

/**
 * Fast lobby (seção 74; o banco confere de novo): administrador sempre; os outros com
 * `modulo_fast_lobby` = 1 e, com as cotas ligadas, do Piloto Plus para cima.
 */
export function usePodeFastLobby(): boolean {
  const { piloto, parametros } = useSessao();
  if (ehAdministrador(piloto)) return true;
  if (parametros.moduloFastLobby < 1) return false;
  return !parametros.moduloPlanos || (!!piloto && planoVigente(piloto) !== 'piloto');
}

/** Salvar lobby como modelo (seção 37; o banco confere de novo): administrador sempre; os outros com `modulo_lobby_salvo` = 1. */
export function usePodeSalvarLobby(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloLobbySalvo >= 1;
}

/** Criar campeonato do paddock (seção 38; o banco confere de novo): administrador sempre; os outros com `modulo_campeonato` = 1. */
export function usePodeCriarCampeonato(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloCampeonato >= 1;
}

/** Carta do Piloto no perfil (seção 48; o banco confere de novo): administrador sempre; os outros com `modulo_carta` = 1. */
export function useVerCarta(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloCarta >= 1;
}

/** Retrospectiva do turno (seção 69; o banco confere o plano e o fechamento): administrador sempre; os outros com `modulo_retrospectiva` = 1. */
export function useVerRetrospectiva(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloRetrospectiva >= 1;
}

/** Arquétipo no perfil (seção 70.1; o banco confere de novo): administrador sempre; os outros com `modulo_arquetipo` = 1. */
export function useVerArquetipo(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloArquetipo >= 1;
}

/** Rivais (seção 70; o banco confere o plano): administrador sempre; os outros com `modulo_rivais` = 1. */
export function useVerRivais(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloRivais >= 1;
}

/** Selos e indicadores do perfil (seção 40; o banco confere de novo): administrador sempre; os outros com `modulo_selos` = 1. */
export function useVerSelos(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloSelos >= 1;
}

/** Agenda e trava de horário (seção 59; o banco confere de novo): administrador sempre; os outros com `modulo_agenda` = 1. */
export function useVerAgenda(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloAgenda >= 1;
}

/** Lobby de F1 (seção 62; o banco confere de novo em `pode_lobby_f1`): administrador sempre; os outros com `modulo_f1` = 1. */
export function useVerF1(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloF1 >= 1;
}

/** Lobby de ACC (seção 71; o banco confere de novo, `pode_lobby_acc`): administrador ou `modulo_acc` = 1. */
export function useVerAcc(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloAcc >= 1;
}

/** Competitiva de F1 (seção 62.11; o banco confere de novo): com `modulo_f1_competitiva` = 1 e o módulo PI ligado. */
export function usePodeCompetitivaF1(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || (parametros.moduloPi && parametros.moduloF1Competitiva >= 1);
}

/** A trava de horário vale para mim? (módulo ligado; o administrador fica de fora, como no banco) */
export function useTravaAgenda(): boolean {
  const { piloto, parametros } = useSessao();
  return parametros.moduloAgenda >= 1 && !!piloto && !ehAdministrador(piloto);
}

/**
 * Tela Comparar (seção 40.6; o banco confere de novo): quem enxerga os selos e tem a
 * comparação no plano (Elite e Líder). Sem as cotas por plano (`modulo_planos` = 0), todos.
 */
export function usePodeComparar(): boolean {
  const { piloto, parametros } = useSessao();
  const verSelos = useVerSelos();
  if (!verSelos || !piloto) return false;
  if (ehAdministrador(piloto) || !parametros.moduloPlanos) return true;
  return ehEliteOuAcima(planoVigente(piloto));
}

/** Classificação na competitiva (seção 46; o banco confere de novo): administrador sempre; os outros com `modulo_classificacao` = 1. */
export function usePodeClassificacao(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloClassificacao >= 1;
}

/** Abrir incidente de corrida (seção 26; o banco confere de novo): administrador sempre; os outros com `modulo_incidente` = 1. */
export function usePodeIncidente(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloIncidente >= 1;
}

/** Botão "host não pontua" (seção 5.9; o banco confere de novo): administrador sempre; os outros com `modulo_host_nao_pontua` = 1. */
export function usePodeHostNaoPontua(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloHostNaoPontua >= 1;
}

/** Passar o host do lobby (seção 44; o banco confere de novo): administrador sempre; os outros com `modulo_passar_host` = 1. */
/**
 * Cria lobby multiclasse (seção 55): o administrador sempre; os outros com o módulo liberado e,
 * com as cotas ligadas, só Elite e Líder (parâmetros multiclasse_<plano>, conferidos pelo banco).
 */
export function usePodeMulticlasse(): boolean {
  const { piloto, parametros } = useSessao();
  if (ehAdministrador(piloto)) return true;
  if (parametros.moduloMulticlasse < 1) return false;
  return !parametros.moduloPlanos || (!!piloto && ehEliteOuAcima(planoVigente(piloto)));
}

export function usePodeLobbySecundario(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloLobbySecundario >= 1;
}

export function usePodePassarHost(): boolean {
  const { piloto, parametros } = useSessao();
  return ehAdministrador(piloto) || parametros.moduloPassarHost >= 1;
}
