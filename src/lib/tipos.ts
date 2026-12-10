import type { Plano } from './planos';
import type { CarroLivre } from './carros';
import type { Divisao, StatusPi, StatusResultado } from '@shared/pi.ts';

export type { Divisao, StatusPi, StatusResultado };
export type Papel = 'piloto' | 'supervisor' | 'administrador';
export type TipoCorrida = 'competitiva' | 'amistosa';
export type SituacaoInscricao = 'grid' | 'fila' | 'saiu' | 'removido' | 'fila_encerrada';
export type StatusLobby =
  | 'aberto' | 'lotado' | 'na_pista' | 'aguardando_resultado' | 'com_supervisor' | 'publicado' | 'encerrado' | 'cancelado';

export interface Piloto {
  id: string;
  psn_id: string;
  /** Nome que aparece no GT7; null nas contas antigas até o piloto preencher. */
  nome_gt7: string | null;
  papel: Papel;
  pi: number;
  corridas_competitivas: number;
  status_pi: StatusPi;
  divisao: Divisao | null;
  /** "Top X%" do ranking na última atualização diária das divisões (seção 30.13); null fora do ranking. */
  divisao_percentual: number | null;
  faltas: number;
  ultima_competitiva_em: string | null;
  /** Fase de avaliação (seção 68.4): nas primeiras competitivas, fora do ranking e com o PI escondido. */
  em_avaliacao?: boolean;
  avaliacao_concluida_em?: string | null;
  avatar_caminho: string | null;
  /** Carta do Piloto sem foto (seção 48.1): raposa (padrão) ou capacete. */
  carta_sem_foto?: 'raposa' | 'capacete';
  /** Foto sem fundo da carta (seção 48.1a), guardada ao lado da original, e se a opção está ligada. */
  avatar_sem_fundo_caminho?: string | null;
  carta_sem_fundo?: boolean;
  frase: string | null;
  /** Banner do perfil (seção 19): imagem no espaço "banners-pilotos" ou fundo pronto, com escurecimento 0–90. */
  banner_caminho: string | null;
  banner_fundo: FundoBanner;
  banner_escurecer: number;
  /** Papel de Líder do paddock: acompanha o plano Líder do Paddock (seção 29). */
  lider_paddock: boolean;
  /** Plano (seção 29); por enquanto o administrador escolhe. `plano_ate` null = sem vencimento. */
  plano: Plano;
  plano_ate: string | null;
  /** Paddock que dá o plano pelo apoio (seção 29.9); null = o plano não vem do apoio. */
  plano_apoio_paddock?: string | null;
  /** Material da carta fixado pelo administrador (seção 48.3a) ou escolhido pelo Elite (48.3b); null = o do plano. */
  carta_material?: Plano | null;
  criado_em: string;
  /** Teste grátis do Plus (seção 29.7): fim do teste (marca quem já ganhou) e quando viu a tela de boas-vindas. */
  teste_plus_ate?: string | null;
  teste_plus_visto_em?: string | null;
  /** Excluir minha conta (seção 28.1): quando o piloto pediu; null = conta normal. */
  exclusao_pedida_em?: string | null;
  /** Pesquisa da seção 58: no que o piloto corre (null = não respondeu). */
  equipamento?: 'controle' | 'volante' | null;
  /** EA ID (seção 62): obrigatório para entrar em lobby de F1 (crossplay); null = não informado. */
  ea_id?: string | null;
  /** Plataforma do cadastro (seção 62.8): 'xbox' guarda a Gamertag em `psn_id`, sem nome no GT7, e só corre F1. */
  plataforma?: 'psn' | 'xbox';
  /** Quando fechou a tela de novidade do lobby de F1 (seção 62.9); null = ainda não viu. */
  novidade_f1_vista_em?: string | null;
  novidade_f1_competitiva_vista_em?: string | null;
  /** Paddock da novidade do plano pelo apoio a mostrar (seção 29.9a); null = nada a mostrar. */
  novidade_apoio_paddock?: string | null;
  /** Telas de novidade genéricas já fechadas (seção 6.2): chave → quando. */
  novidades_vistas?: Record<string, string>;
  /** Convite do Discord do piloto (seção 57.1, privado): o Criar lobby já abre com ele. */
  discord_convite?: string | null;
  /** Aviso de lobby público novo (seção 6.3), privado; sem a chave = migration ainda não aplicada. */
  aviso_lobby_novo?: boolean;
}

export type PilotoResumo = Pick<Piloto, 'id' | 'psn_id' | 'nome_gt7' | 'pi' | 'divisao' | 'status_pi' | 'corridas_competitivas' | 'avatar_caminho' | 'ea_id'>
  // O plano vem só onde o selo do plano aparece (grid e fila do lobby, seção 29.3).
  & Partial<Pick<Piloto, 'plano' | 'plano_ate' | 'em_avaliacao'>>;

export interface Configuracoes {
  /** Lobby exclusivo do paddock (seção 60): só apoiadores, moderadores e o líder participam. */
  exclusivo?: boolean;
  voltas?: number | null;
  minutos?: number | null;
  /** Texto livre dos lobbies antigos (antes das listas abaixo). */
  pneus?: string;
  /** "Grupo|Tipo", ex.: "Corrida|Macio". */
  pneus_permitidos?: string[];
  /** Subconjunto dos permitidos que cada piloto usa pelo menos uma vez. */
  pneus_obrigatorios?: string[];
  /** Paradas obrigatórias nos boxes (0 = sem parada obrigatória). */
  paradas?: number;
  /** Trocar de composto (cada piloto usa pelo menos dois compostos): true sim, false não; ausente = não informado. */
  troca_composto?: boolean;
  /** Amistosa: só carros de rua (sem Gr.1 a Gr.4 nem Gr.B). */
  so_carros_rua?: boolean;
  /** Fantasma (carros sem colisão entre si): true com, false sem; ausente = não informado. */
  fantasma?: boolean;
  /** Grid invertido (seção 54): o mais rápido da classificação larga em último; ausente = não informado. */
  grid_invertido?: boolean;
  /** Fast lobby (seção 74): quem entra no grid já fica com a presença confirmada. */
  fast_lobby?: boolean;
  /** Lobby multiclasse Gr.3 + Gr.1 (seção 55): metade das vagas para cada classe; quem entra escolhe. */
  multiclasse?: boolean;
  /** Carros que valem (seção 36); sem a chave = todos da categoria. */
  carros_permitidos?: string[];
  /** PP máximo do carro (seção 41); sem a chave = sem limite. Acima dele, DSQ pelo host. */
  pp_maximo?: number;
  /** Competitiva com carro livre (seção 75): peso, PP, potência e período obrigatórios; fora deles, DSQ pelo host. */
  carro_livre?: CarroLivre;
  /** Regras específicas do host, uma por item. */
  regras_host?: string[];
  /** Minutos entre o início do lobby e o início da corrida (só informativo). */
  corrida_apos_min?: number;
  /** Multiclasse (seção 55.4): carros válidos de cada classe; sem a classe = todos dela. */
  carros_por_classe?: Partial<Record<'Gr.3' | 'Gr.1', string[]>>;
  /** Tempo de qualificação em minutos (seção 59; obrigatório na competitiva). */
  qualificacao_min?: number;
  desgaste?: string;
  combustivel?: string;
  /** Texto livre, como aparece no GT7. */
  reabastecimento?: string;
  /** Multiplicador do Sistema de Ultrapassagem, texto livre como no GT7. */
  ultrapassagem?: string;
  clima?: string;
  dano?: string;
  /** Convite do Discord do lobby (seção 57), já completo: https://discord.gg/… */
  discord?: string;
  /** Lobby de F1 (seção 62; listas em src/lib/f1.ts). No GT7 essas chaves não existem. */
  f1_qualificacao?: string;
  f1_distancia?: string;
  f1_safety_car?: string;
  f1_colisoes?: string;
  f1_corte_curva?: string;
  f1_assistencias?: string;
  f1_parc_ferme?: boolean;
  f1_volta_formacao?: boolean;
  /** Crossplay ligado na sala da F1 (PS5, Xbox e PC). */
  crossplay?: boolean;
  /** Lobby de F1 com mais de uma corrida (seção 62.10): as corridas 2 e 3; a 1 é a pista do lobby. */
  f1_corridas?: { pista: string; distancia?: string }[];
  /** Lobby de ACC (seção 71): treino em minutos (sem a chave = sem treino). A corrida vai em `minutos`. */
  acc_treino_min?: number;
}

export interface Lobby {
  id: string;
  host_id: string;
  nome: string;
  pista: string;
  regiao: string | null;
  tipo: TipoCorrida;
  categoria: string | null;
  carro: string | null;
  bop: boolean;
  vagas: number;
  configuracoes: Configuracoes;
  horario_largada: string;
  horario_original: string;
  estado: 'agendado' | 'publicado' | 'cancelado';
  cancelado_por: 'host' | 'sistema' | 'comissario' | null;
  /** Lobby de paddock (null = público). */
  paddock_id: string | null;
  /** Corrida em time (seção 35): null = individual. */
  formato_time: FormatoTime | null;
  /** Quando os times foram formados (início do lobby). */
  times_formados_em: string | null;
  /** Jogo do lobby (seção 62); ausente nos dados de antes = GT7. */
  jogo?: 'gt7' | 'f1' | 'acc';
}

export type FormatoTime = 'escolha' | 'aleatorio';

/** Convite de dupla pendente (corrida em time, modo escolha). */
export interface DuplaConvite {
  lobby_id: string;
  de_piloto: string;
  para_piloto: string;
  criado_em: string;
}

/** Linha da visão lobby_status. */
export interface LobbyStatus extends Lobby {
  /** Competitiva que largou com menos pilotos que o mínimo e virou amistosa (seção 5.10). */
  virou_amistosa_em?: string | null;
  /** Cancelado no início porque o host não informou o código da sala (seção 5.11). */
  sem_codigo_em?: string | null;
  /** Lobby estruturado (seção 61): o bloco e a ordem da corrida (1, 2); null fora de bloco. */
  estrutura_id?: string | null;
  estrutura_ordem?: number | null;
  /** Só na lista de Lobbies: início da Corrida 2, no cartão da Corrida 1. */
  corrida2_horario?: string | null;
  inscritos: number;
  na_fila: number;
  adiado: boolean;
  codigo_informado: boolean;
  status: StatusLobby;
  /** Quando a amistosa encerra sozinha (na F1 com mais de uma corrida, depois da última). */
  encerra_em?: string | null;
}

/** Classes do lobby multiclasse (seção 55). */
export type Classe = 'Gr.3' | 'Gr.1';
export const CLASSES: Classe[] = ['Gr.3', 'Gr.1'];

export interface Inscricao {
  id: string;
  lobby_id: string;
  piloto_id: string;
  situacao: SituacaoInscricao;
  /** Multiclasse (seção 55): a classe escolhida; null nos outros lobbies. */
  classe?: Classe | null;
  entrou_fila_em: string | null;
  entrou_grid_em: string | null;
  isento_dns: boolean;
  /** O comissário tirou o DNS deste piloto: fica fora do resultado, sem perder PI (seção 20.4a). */
  dns_dispensado: boolean;
  /** Fica no grid, mas não entra no resultado nem leva DNS: host suspenso (seção 26.11) e, depois, o botão "host não pontua". */
  nao_pontua?: boolean;
  /** Correu fora da lista e o administrador o liberou no resultado, com motivo (seção 20.4d). */
  liberado_resultado_em?: string | null;
  liberado_resultado_motivo?: string | null;
  /** Substituto lido no print, incluído no resultado pelo host ou comissário (seção 20.4e). */
  substituto_print?: boolean;
  presenca_confirmada_em: string | null;
  confirmado_por: 'piloto' | 'host' | null;
  saiu_em: string | null;
  gera_dns: boolean;
  /** Removido pelo host (ou organização do paddock): não volta sozinho a esse lobby. */
  removido_pelo_host: boolean;
  /** Corrida em time, modo escolha: parceiro combinado até o início do lobby. */
  parceiro_id: string | null;
  /** Corrida em time: time formado no início do lobby. */
  time_numero: number | null;
  /** Corrida em time: carro escolhido pela dupla (o mesmo nas linhas do time). */
  carro_dupla: string | null;
  piloto: PilotoResumo;
}

export interface Corrida {
  id: string;
  lobby_id: string;
  ordem: number;
  tipo_final: TipoCorrida;
  tipo_mudado_por_supervisor: boolean;
  modo_pi: 'completo' | 'so_dns' | 'nenhum';
  categoria: string | null;
  publicado_em: string;
  pi_processado_em: string | null;
  /** Nomes do print que não estavam no lobby: fora do resultado e do PI. */
  fora_do_lobby: string[];
}

/** Resultado das corridas 2 e 3 do lobby de F1 (seção 62.10): amistosa, sem DNS e sem PI. */
export interface ResultadoCorridaExtra {
  id: string;
  corrida_extra_id: string;
  piloto_id: string | null;
  nome_informado: string;
  posicao: number | null;
  status: StatusResultado;
  melhor_volta_ms: number | null;
}

export interface ResultadoCorrida {
  id: string;
  corrida_id: string;
  piloto_id: string | null;
  nome_informado: string;
  /** Multiclasse (seção 55): a classe; `posicao` e `posicao_largada` são dentro dela e a ordem geral fica em `posicao_geral`. */
  classe?: Classe | null;
  posicao_geral?: number | null;
  posicao_largada_geral?: number | null;
  posicao: number | null;
  status: StatusResultado;
  melhor_volta_ms: number | null;
  /** Classificação (seção 46): posição de largada e, quando informado, o tempo da classificação. */
  posicao_largada: number | null;
  tempo_classificacao_ms: number | null;
  /** Motivo do DSQ escolhido pelo host (seção 75.1). */
  motivo_dsq?: string | null;
}

/** Linha da função perfil_corridas. */
export interface CorridaDoPerfil {
  corrida_id: string;
  ordem: number;
  publicado_em: string;
  tipo_final: TipoCorrida;
  categoria: string | null;
  /** null quando a corrida é de um paddock que quem vê não enxerga. */
  lobby_id: string | null;
  lobby_nome: string;
  pista: string | null;
  horario_largada: string;
  posicao: number | null;
  status: StatusResultado;
  melhor_volta_ms: number | null;
  delta_total: number | null;
  pi_depois: number | null;
  paddock_sigla: string | null;
  /** Corrida de paddock mostrada mascarada ("🔒 SIGLA · lobby privado"). */
  privado: boolean;
  /** A melhor volta do piloto foi a mais rápida da corrida. */
  volta_mais_rapida: boolean;
}

/**
 * Linha do histórico de Minhas corridas (minhas_corridas_lista): corrida publicada, ou
 * lobby encerrado sem resultado em que o piloto esteve no grid (encerrado = true; sem
 * corrida, posição, status nem PI).
 */
export interface ItemHistorico {
  corrida_id: string | null;
  tipo_final: TipoCorrida;
  categoria: string | null;
  lobby_id: string | null;
  lobby_nome: string;
  pista: string | null;
  horario_largada: string;
  posicao: number | null;
  status: StatusResultado | null;
  melhor_volta_ms: number | null;
  delta_total: number | null;
  paddock_sigla: string | null;
  privado: boolean;
  volta_mais_rapida: boolean;
  encerrado: boolean;
  inscritos: number | null;
}

export interface Notificacao {
  id: number;
  tipo: string;
  lobby_id: string | null;
  paddock_id: string | null;
  texto: string;
  /** Para onde o aviso leva (caminho do site), quando ele traz um link próprio: aviso de novidade. */
  url: string | null;
  criada_em: string;
  lida_em: string | null;
}

export interface LinhaRanking {
  posicao: number;
  id: string;
  psn_id: string;
  pi: number;
  /** null: ainda não passou por um fechamento de turno (seção 30). */
  divisao: Divisao | null;
  pi_atualizado_em: string | null;
  ultima_competitiva_em: string;
  avatar_caminho: string | null;
  banner_caminho: string | null;
  banner_fundo: FundoBanner;
  banner_escurecer: number;
  /** Posição dentro da divisão do piloto. */
  posicao_divisao: number;
  /** Mudança de PI na corrida mais recente (null = sem histórico). */
  variacao: number | null;
  status_pi: StatusPi;
  corridas_competitivas: number;
  /** "Top X%" na última atualização das divisões, diária ou do fechamento (seção 30.13). */
  percentual: number | null;
  turno_numero: number | null;
}

/** Turno do PI (seção 30): 30 dias; no fechamento, divisões por decil e reinício suave. */
export interface Turno {
  numero: number;
  inicio: string;
  fim: string;
  fechado_em: string | null;
  ranking_total: number | null;
}

/** Linha de turno_classificacao: o selo de um turno fechado no perfil. */
export interface SeloTurno {
  turno_numero: number;
  piloto_id: string;
  posicao: number;
  total: number;
  pi_fechamento: number;
  pi_reinicio: number | null;
  decil: number;
  percentual: number;
  divisao_anterior: Divisao | null;
  divisao_nova: Divisao;
}

/** Ajuste de PI fora de corrida (historico_pi com evento): reinício do turno ou PI inicial. */
export interface EventoPiDoPerfil {
  pi_antes: number;
  pi_depois: number;
  delta_total: number;
  /** 'conduta': pontos tirados pelo comissário num incidente procedente (seção 26.9).
   *  'sem_codigo': punição do host cujo lobby chegou ao início sem o código da sala (seção 5.11).
   *  'compressao': ajuste de todos em direção ao meio, fora do fechamento do turno (seção 30.14). */
  evento: { tipo: 'reinicio' | 'pi_inicial' | 'conduta' | 'sem_codigo' | 'compressao'; turno_numero: number | null; apos_ordem: number; criado_em: string };
}

export type EstadoPaddock = 'ativo' | 'suspenso' | 'arquivado';
export type PapelPaddock = 'lider' | 'moderador' | 'membro';
export type ModoEntrada = 'convite' | 'pedidos' | 'aberto';
/** Permissões marcadas por moderador (seção 18.14); o líder tem todas. */
export type PermissaoPaddock = 'criar_lobby' | 'gerenciar_lobby' | 'sala' | 'convidar' | 'pedidos' | 'remover' | 'recado' | 'apoiador' | 'painel';
export type FundoBanner = 'asfalto' | 'bandeira' | 'ignicao' | 'noite' | 'zebra';
export type CorPaddock = 'vermelho' | 'laranja' | 'amarelo' | 'verde' | 'azul' | 'roxo' | 'branco' | 'grafite';
/** Link do cabeçalho do paddock (nome opcional). */
export interface LinkPaddock { nome: string | null; url: string }

export interface Paddock {
  id: string;
  nome: string;
  sigla: string;
  lider_id: string;
  escudo_caminho: string | null;
  descricao: string | null;
  modo_entrada: ModoEntrada;
  requisitos: string | null;
  /** Link para virar apoiador (seção 60), do líder. */
  link_apoio?: string | null;
  estado: EstadoPaddock;
  motivo_suspensao: string | null;
  suspenso_em: string | null;
  arquivado_em: string | null;
  criado_em: string;
  /** Banner enviado (espaço "banners"); sem ele, vale o fundo pronto. */
  banner_caminho: string | null;
  banner_fundo: FundoBanner;
  /** Escurecimento do banner, 0 a 90 (%). */
  banner_escurecer: number;
  /** Cor de destaque: 'auto' (tirada do banner) ou uma das 8 cores. */
  cor_destaque: CorPaddock | 'auto';
  /** Cor tirada do banner enviado (para a automática); null sem imagem. */
  banner_cor: string | null;
  links: LinkPaddock[];
}

/** Linha de meus_paddocks(). */
export interface MeuPaddock {
  id: string;
  nome: string;
  sigla: string;
  escudo_caminho: string | null;
  estado: EstadoPaddock;
  papel: PapelPaddock;
  silenciado: boolean;
  motivo_suspensao: string | null;
  membros: number;
  proximo_lobby_id: string | null;
  proximo_lobby_em: string | null;
  permissoes: PermissaoPaddock[];
}

/** Linha de explorar_paddocks(). */
export interface PaddockExplorar {
  id: string;
  nome: string;
  sigla: string;
  escudo_caminho: string | null;
  descricao: string | null;
  modo_entrada: ModoEntrada;
  requisitos: string | null;
  lider_id: string;
  lider_psn: string;
  membros: number;
  criado_em: string;
  relacao: 'membro' | 'convite' | 'pedido' | 'removido' | 'espera' | null;
  pedir_a_partir: string | null;
}

/** Linha de meus_convites_paddock(). */
export interface ConvitePaddock {
  id: string;
  paddock_id: string;
  nome: string;
  sigla: string;
  escudo_caminho: string | null;
  convidado_por: string;
  criado_em: string;
  vence_em: string;
}

export interface MembroPaddock {
  paddock_id: string;
  piloto_id: string;
  papel: PapelPaddock;
  silenciado: boolean;
  entrou_em: string;
  permissoes: PermissaoPaddock[];
  /** Piloto apoiador desde (seção 60); null = não é. */
  apoiador_em: string | null;
  piloto: Pick<Piloto, 'id' | 'psn_id' | 'nome_gt7' | 'avatar_caminho'>;
}

/** Print do resultado (seção 20) ou da classificação, o grid de largada (seção 46.1a). */
/** 'corrida2' e 'corrida3': os prints das corridas a mais do lobby de F1 (seção 62.10). */
export type TipoPrint = 'resultado' | 'classificacao' | 'corrida2' | 'corrida3';

/** Print da tela de resultado do GT7 (seção 20), no espaço privado "prints-resultado". */
export interface PrintResultado {
  id: string;
  lobby_id: string;
  tipo: TipoPrint;
  caminho: string;
  enviado_por: string;
  enviado_em: string;
  /** Arquivo apagado pelo prazo de guarda; o resultado fica. */
  apagado_em: string | null;
}

export type TipoContestacao = 'ordem' | 'status' | 'outro';
export type EstadoContestacao = 'aberta' | 'mantida' | 'corrigida';

export interface Contestacao {
  id: string;
  corrida_id: string;
  piloto_id: string;
  tipo: TipoContestacao;
  motivo: string;
  criada_em: string;
  estado: EstadoContestacao;
  decidida_por: string | null;
  decidida_em: string | null;
  resposta: string | null;
}
