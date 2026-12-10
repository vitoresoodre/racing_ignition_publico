import { dados, rpc, supabase } from './supabase';
import type { Lobby, StatusResultado } from './tipos';
import type { VisualPaddock } from './paddock';
import { planoVigente, type Plano } from './planos';

/** Campeonato do paddock (seções 27 e 38 da especificação). */
export type Separacao = 'pi' | 'inscricao';

/** Quem pode participar (seção 38.13): aberto a todos, membros do paddock ou só apoiadores. */
export type Acesso = 'aberto' | 'membros' | 'apoiadores';

/** Campeonato em dupla (seção 38.17): como as duplas se formam; null = individual. */
export type ModoDupla = 'lider' | 'pi' | 'inscritos';
export const MODOS_DUPLA: { id: ModoDupla; titulo: string; texto: string }[] = [
  { id: 'lider', titulo: 'Em dupla · escolha do líder',
    texto: 'Quando as inscrições fecham, você monta as duplas na página do campeonato, até a 1ª etapa.' },
  { id: 'pi', titulo: 'Em dupla · pela classificação do app',
    texto: 'Quando as inscrições fecham, o sistema junta o maior PI com o menor, o 2º com o penúltimo e assim por diante: duplas equilibradas.' },
  { id: 'inscritos', titulo: 'Em dupla · escolha dos inscritos',
    texto: 'Os inscritos se convidam entre si na página do campeonato, até a 1ª etapa.' },
];
export const NOME_MODO_DUPLA: Record<ModoDupla, string> = {
  lider: 'Em dupla · escolha do líder', pi: 'Em dupla · pela classificação do app', inscritos: 'Em dupla · escolha dos inscritos',
};
export const ACESSOS: { id: Acesso; titulo: string; texto: string }[] = [
  { id: 'membros', titulo: 'Membros do paddock', texto: 'Só quem é do paddock se inscreve. A página do campeonato é dos membros.' },
  { id: 'apoiadores', titulo: 'Só apoiadores', texto: 'Só os pilotos apoiadores, os moderadores e você, como no lobby exclusivo.' },
  { id: 'aberto', titulo: 'Aberto a todos', texto: 'Qualquer piloto se inscreve, mesmo de fora do paddock. O campeonato aparece em “Campeonatos abertos”, na tela Lobbies, e o titular corre as etapas sem ser membro.' },
];
export const NOME_ACESSO: Record<Acesso, string> = { aberto: 'Aberto a todos', membros: 'Membros do paddock', apoiadores: 'Só apoiadores' };

/** Filtro do ranking: as divisões e 'sem' (fora do ranking). */
export type DivisaoFiltro = 'ignicao' | 'combustao' | 'chama' | 'faisca' | 'sem';
export const DIVISOES_FILTRO: { id: DivisaoFiltro; nome: string }[] = [
  { id: 'ignicao', nome: 'Ignição' }, { id: 'combustao', nome: 'Combustão' }, { id: 'chama', nome: 'Chama' },
  { id: 'faisca', nome: 'Faísca' }, { id: 'sem', nome: 'Sem divisão' },
];

/** "Chama, Faísca e sem divisão", ou null sem filtro (nenhuma ou todas marcadas, como no banco). */
export function textoDivisoes(divisoes: DivisaoFiltro[] | null | undefined): string | null {
  if (!divisoes || divisoes.length === 0 || divisoes.length === DIVISOES_FILTRO.length) return null;
  const nomes = DIVISOES_FILTRO.filter((d) => divisoes.includes(d.id)).map((d, i) => (i > 0 && d.id === 'sem' ? 'sem divisão' : d.nome));
  return nomes.length > 1 ? `${nomes.slice(0, -1).join(', ')} e ${nomes[nomes.length - 1]}` : nomes[0];
}

/** Divisão do piloto para o filtro (fora do ranking = 'sem'). */
export const divisaoParaFiltro = (divisao: string | null | undefined): DivisaoFiltro => (divisao ?? 'sem') as DivisaoFiltro;

/** Filtro por plano (seção 38.13): 'lider' vale para o Líder do Paddock e o Líder do Paddock Plus. */
export type PlanoFiltro = 'piloto' | 'plus' | 'elite' | 'lider';
export const PLANOS_FILTRO: { id: PlanoFiltro; nome: string }[] = [
  { id: 'piloto', nome: 'Piloto' }, { id: 'plus', nome: 'Piloto Plus' }, { id: 'elite', nome: 'Piloto Elite' },
  { id: 'lider', nome: 'Líder do Paddock' },
];

/** "Piloto Plus e Piloto Elite", ou null sem filtro (nenhum ou todos marcados, como no banco). */
export function textoPlanos(planos: PlanoFiltro[] | null | undefined): string | null {
  if (!planos || planos.length === 0 || planos.length === PLANOS_FILTRO.length) return null;
  const nomes = PLANOS_FILTRO.filter((p) => planos.includes(p.id)).map((p) => p.nome);
  return nomes.length > 1 ? `${nomes.slice(0, -1).join(', ')} e ${nomes[nomes.length - 1]}` : nomes[0];
}

/** Plano do piloto para o filtro: o vigente (vencido = Piloto), com os dois de líder juntos (como no banco). */
export function planoParaFiltro(p: { plano?: Plano | null; plano_ate?: string | null } | null | undefined): PlanoFiltro {
  if (!p?.plano) return 'piloto';
  const v = planoVigente({ plano: p.plano, plano_ate: p.plano_ate ?? null });
  return v === 'lider_plus' ? 'lider' : v;
}

export interface Campeonato {
  id: string;
  paddock_id: string;
  criado_por: string;
  nome: string;
  categoria: string;
  etapas: number;
  pilotos: number;
  /** Com mais de 16 pilotos: por PI (Ouro, Prata, Bronze, Cobre, classificação por divisão) ou por inscrição (classificação única). */
  separacao: Separacao | null;
  pontuacao: 'padrao' | 'posicao';
  /** Pontos do 1º, 2º, 3º... */
  pontos: number[];
  regras: string[];
  /** null só no rascunho com o prazo em branco (calculado ao publicar). */
  inscricoes_ate: string | null;
  inscricoes_fechadas_em: string | null;
  /** null = rascunho: só a organização vê; os lobbies das etapas são criados ao publicar (seção 38.13). */
  publicado_em: string | null;
  /** Calendário guardado no rascunho (o mesmo formato do criar). */
  calendario: EtapaDoCalendario[] | null;
  avisar: boolean;
  acesso: Acesso;
  /** Divisões do ranking que se inscrevem; null = todas. */
  divisoes: DivisaoFiltro[] | null;
  /** Planos que se inscrevem; null = todos. */
  planos: PlanoFiltro[] | null;
  /** Em dupla (seção 38.17); null = individual. Não muda depois de publicado. */
  dupla: ModoDupla | null;
  /** Quando as duplas fecharam (abertura da confirmação da 1ª etapa); depois disso nada muda. */
  duplas_fechadas_em: string | null;
  encerrado_em: string | null;
  criado_em: string;
}

export interface PaddockDoCampeonato extends VisualPaddock {
  id: string;
  nome: string;
  sigla: string;
  escudo_caminho: string | null;
  lider_id: string;
}

/** Numeração dos lobbies de uma etapa: 1 a 4 (Ouro, Prata, Bronze, Cobre ou lobby 1 a 4; seção 38.12). */
export type NumeroLobby = 1 | 2 | 3 | 4;

/** Lobby de uma etapa. numero: 1 (único, Ouro ou lobby 1) a 4 (Cobre ou lobby 4). */
export interface LobbyDaEtapa {
  lobby_id: string;
  campeonato_id: string;
  etapa: number;
  numero: NumeroLobby;
  a_completar: boolean;
  lobby: { id: string; nome: string; pista: string; horario_largada: string; estado: Lobby['estado']; encerrado_em: string | null };
}

export interface InscritoCampeonato {
  campeonato_id: string;
  piloto_id: string;
  inscrito_em: string;
  numero: NumeroLobby | null;
  reserva: boolean;
  pi_na_divisao: number | null;
  /** Número da dupla no campeonato (os dois têm o mesmo); null = sem dupla. */
  dupla: number | null;
  piloto: { id: string; psn_id: string; avatar_caminho: string | null; pi: number; corridas_competitivas: number };
}

export interface LinhaClassificacao {
  /** 1 = classificação única (ou Ouro); 2 Prata, 3 Bronze, 4 Cobre. */
  grupo: NumeroLobby;
  posicao: number;
  piloto_id: string;
  psn_id: string;
  avatar_caminho: string | null;
  pontos: number;
  vitorias: number;
  /** Só as etapas com resultado em que o piloto apareceu. */
  etapas: Record<string, { pos: number | null; status: StatusResultado; pts: number }>;
}

/** Linha da classificação das duplas (campeonato_classificacao_duplas). */
export interface LinhaDupla {
  grupo: NumeroLobby;
  posicao: number;
  dupla: number;
  pilotos: { piloto_id: string; psn_id: string; avatar_caminho: string | null; pontos: number }[];
  pontos: number;
  vitorias: number;
  /** Pontos da dupla em cada etapa com resultado. */
  etapas: Record<string, { pts: number }>;
}

/** Convite de dupla pendente (modo escolha dos inscritos). */
export interface ConviteDupla { campeonato_id: string; de_id: string; para_id: string; criado_em: string }

/** Campeonato ligado a um lobby (para a página do lobby). */
export interface EtapaDoLobby {
  campeonato_id: string;
  etapa: number;
  numero: NumeroLobby;
  a_completar: boolean;
  /** Nome do campeonato; null para quem não é do paddock. */
  nome: string | null;
  /** Sou titular deste lobby (o banco só deixa entrar no grid quem é). */
  inscritoAqui: boolean;
  /** Estou na reserva do campeonato. */
  reserva: boolean;
}

export const CATEGORIAS_CAMPEONATO = ['Gr.1', 'Gr.2', 'Gr.3', 'Gr.4', 'Gr.B'];
export const PONTOS_PADRAO = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1];
export const ETAPAS_MIN = 2;
export const ETAPAS_MAX = 12;
export const PILOTOS_MIN = 6;
/** Teto de reserva; o de verdade vem de `campeonato_pilotos_teto` (64 com o líder no Líder do Paddock Plus, seção 38.12). */
export const PILOTOS_MAX = 32;
export const POR_LOBBY = 16;
export const DIVISOES = ['Ouro', 'Prata', 'Bronze', 'Cobre'] as const;

/**
 * Vagas de pilotos: com mais de um lobby por etapa, 15 em cada (a 16ª da sala é do host, que no GT7
 * precisa estar em todas; seção 38.16). Igual a `campeonato_vagas` no banco.
 */
export function vagasDoCampeonato(c: { pilotos: number; separacao: string | null; dupla?: ModoDupla | null }): number {
  // Em dupla: com mais de um lobby, 14 em cada (7 duplas); com um, número par (campeonato_vagas_do).
  if (c.dupla) return c.separacao === null ? c.pilotos - (c.pilotos % 2) : lobbiesPorEtapa(c.pilotos) * 14;
  return c.separacao === null ? c.pilotos : lobbiesPorEtapa(c.pilotos) * 15;
}

/** Lobbies por etapa: um a cada 16 pilotos (1 a 4). */
export function lobbiesPorEtapa(pilotos: number): number {
  return Math.ceil(pilotos / POR_LOBBY);
}

/** Chave do horário do lobby N no calendário: inicio, inicio2, inicio3, inicio4. */
export function chaveInicio(numero: number): 'inicio' | 'inicio2' | 'inicio3' | 'inicio4' {
  return (numero === 1 ? 'inicio' : `inicio${numero}`) as 'inicio' | 'inicio2' | 'inicio3' | 'inicio4';
}

/** "Ouro, Prata e Bronze" (as divisões de N lobbies). */
export function listaDivisoes(n: number): string {
  const d = DIVISOES.slice(0, n);
  return d.length > 1 ? `${d.slice(0, -1).join(', ')} e ${d[d.length - 1]}` : d.join('');
}

/** Até quantos pilotos o campeonato deste paddock pode ter (o banco confere de novo). */
export async function tetoDePilotos(paddockId: string): Promise<number> {
  try {
    return (await rpc<number>('campeonato_pilotos_teto', { p_paddock: paddockId })) ?? PILOTOS_MAX;
  } catch {
    return PILOTOS_MAX;
  }
}
export const REGRAS_MAX = 10;
export const REGRA_MAX_CARACTERES = 200;
/** As inscrições fecham pelo menos N min antes da 1ª etapa (o banco confere pelo parâmetro). */
export const INSCRICAO_MIN_ANTES = 60;

/** "Ouro" a "Cobre", "Lobby 1" a "Lobby 4", ou null com um lobby só. */
export function nomeDoLobby(separacao: Separacao | null, numero: number): string | null {
  if (separacao === 'pi') return DIVISOES[numero - 1] ?? null;
  if (separacao === 'inscricao') return `Lobby ${numero}`;
  return null;
}

export interface DadosCampeonato {
  campeonato: Campeonato;
  paddock: PaddockDoCampeonato;
  lobbies: LobbyDaEtapa[];
  inscritos: InscritoCampeonato[];
  classificacao: LinhaClassificacao[];
  /** Em dupla: a classificação das duplas e os convites pendentes. */
  classificacaoDuplas: LinhaDupla[];
  convites: ConviteDupla[];
  podeGerir: boolean;
  /** Rascunho: as etapas como vão ficar (campeonato_previa). */
  previa: EtapaDaPrevia[];
  /** Sou membro ativo do paddock (o aberto, todos veem). */
  souMembro: boolean;
  /** Sou apoiador, moderador ou líder (campeonato só de apoiadores). */
  souApoiador: boolean;
}

export interface EtapaDaPrevia {
  etapa: number;
  pista: string | null;
  molde: string | null;
  regiao: string | null;
  configuracoes: { voltas?: number; duracao_min?: number; regras_host?: string[] } & Record<string, unknown>;
  lobbies: { numero: NumeroLobby; nome: string; inicio: string }[];
}

export async function carregarCampeonato(id: string): Promise<DadosCampeonato | null> {
  const campeonato = dados(await supabase.from('campeonato').select('*').eq('id', id).maybeSingle()) as Campeonato | null;
  if (!campeonato) return null;
  const meuId = (await supabase.auth.getSession()).data.session?.user.id ?? '';
  const [paddock, lobbies, inscritos, classificacao, podeGerir, previa, membro, classificacaoDuplas, convites] = await Promise.all([
    supabase.from('paddock')
      .select('id, nome, sigla, escudo_caminho, lider_id, banner_caminho, banner_fundo, banner_escurecer, cor_destaque, banner_cor')
      .eq('id', campeonato.paddock_id).maybeSingle(),
    supabase.from('campeonato_lobby')
      .select('*, lobby:lobby_id(id, nome, pista, horario_largada, estado, encerrado_em)')
      .eq('campeonato_id', id).order('etapa').order('numero'),
    supabase.from('campeonato_inscricao')
      .select('*, piloto:piloto_id(id, psn_id, avatar_caminho, pi, corridas_competitivas)')
      .eq('campeonato_id', id).order('inscrito_em'),
    rpc<LinhaClassificacao[]>('campeonato_classificacao', { p_campeonato: id }),
    rpc<boolean>('pode_gerir_campeonato', { p_paddock: campeonato.paddock_id }),
    campeonato.publicado_em ? Promise.resolve([] as EtapaDaPrevia[])
      : rpc<EtapaDaPrevia[]>('campeonato_previa', { p_campeonato: id }).catch(() => [] as EtapaDaPrevia[]),
    supabase.from('paddock_membro').select('papel, apoiador_em')
      .eq('paddock_id', campeonato.paddock_id).eq('piloto_id', meuId).maybeSingle(),
    campeonato.dupla ? rpc<LinhaDupla[]>('campeonato_classificacao_duplas', { p_campeonato: id }) : Promise.resolve([] as LinhaDupla[]),
    campeonato.dupla ? supabase.from('campeonato_dupla_convite').select('*').eq('campeonato_id', id)
      .then((r) => (r.data ?? []) as ConviteDupla[]) : Promise.resolve([] as ConviteDupla[]),
  ]);
  const m = membro.data as { papel: string; apoiador_em: string | null } | null;
  return {
    campeonato,
    paddock: dados(paddock) as PaddockDoCampeonato,
    lobbies: (dados(lobbies) as LobbyDaEtapa[]).filter((l) => l.lobby),
    inscritos: dados(inscritos) as InscritoCampeonato[],
    classificacao: classificacao ?? [],
    classificacaoDuplas: classificacaoDuplas ?? [],
    convites,
    podeGerir: !!podeGerir,
    previa: previa ?? [],
    souMembro: !!m,
    souApoiador: !!m && (m.papel !== 'membro' || !!m.apoiador_em),
  };
}

/** Campeonatos abertos a todos com as inscrições abertas (tela Lobbies, seção 38.13). */
export interface CampeonatoAberto extends Pick<Campeonato, 'id' | 'nome' | 'categoria' | 'etapas' | 'pilotos' | 'separacao' | 'inscricoes_ate' | 'divisoes' | 'planos' | 'dupla'> {
  paddock: { sigla: string; nome: string; escudo_caminho: string | null } | null;
}
export async function campeonatosAbertos(): Promise<CampeonatoAberto[]> {
  const { data } = await supabase.from('campeonato')
    .select('id, nome, categoria, etapas, pilotos, separacao, inscricoes_ate, divisoes, planos, dupla, paddock:paddock_id(sigla, nome, escudo_caminho)')
    .eq('acesso', 'aberto').not('publicado_em', 'is', null).is('encerrado_em', null).is('inscricoes_fechadas_em', null)
    .gt('inscricoes_ate', new Date().toISOString()).order('inscricoes_ate');
  return (data ?? []) as unknown as CampeonatoAberto[];
}

/** Campeonatos do paddock: o atual (se houver) primeiro, depois os terminados. */
export async function campeonatosDoPaddock(paddockId: string): Promise<Campeonato[]> {
  const lista = dados(await supabase.from('campeonato').select('*').eq('paddock_id', paddockId)
    .order('criado_em', { ascending: false })) as Campeonato[];
  return [...lista.filter((c) => !c.encerrado_em), ...lista.filter((c) => c.encerrado_em)];
}

/** O lobby é de uma etapa de campeonato? (qualquer um que vê o lobby pode saber) */
export async function etapaDoLobby(lobbyId: string, meuId?: string): Promise<EtapaDoLobby | null> {
  const { data } = await supabase.from('campeonato_lobby').select('campeonato_id, etapa, numero, a_completar')
    .eq('lobby_id', lobbyId).maybeSingle();
  if (!data) return null;
  const etapa = data as Omit<EtapaDoLobby, 'nome' | 'inscritoAqui' | 'reserva'>;
  // O nome e a inscrição só vêm para quem é do paddock (a página do campeonato é dos membros).
  const [c, minha] = await Promise.all([
    supabase.from('campeonato').select('nome').eq('id', etapa.campeonato_id).maybeSingle(),
    meuId
      ? supabase.from('campeonato_inscricao').select('numero, reserva')
        .eq('campeonato_id', etapa.campeonato_id).eq('piloto_id', meuId).maybeSingle()
      : Promise.resolve({ data: null }),
  ]);
  const i = minha.data as { numero: number | null; reserva: boolean } | null;
  return {
    ...etapa,
    nome: (c.data as { nome: string } | null)?.nome ?? null,
    inscritoAqui: !!i && !i.reserva && i.numero === etapa.numero,
    reserva: !!i?.reserva,
  };
}

/** Entre estes lobbies, quais são etapa de campeonato (resultado obrigatório e print liberado). */
export async function etapasEntre(lobbyIds: string[]): Promise<Set<string>> {
  if (!lobbyIds.length) return new Set();
  const { data } = await supabase.from('campeonato_lobby').select('lobby_id').in('lobby_id', lobbyIds);
  return new Set(((data ?? []) as { lobby_id: string }[]).map((l) => l.lobby_id));
}

export interface EtapaDoCalendario {
  inicio: string;
  inicio2?: string;
  inicio3?: string;
  inicio4?: string;
  lobby_salvo?: string;
  pista?: string;
}

/**
 * Cria (ou altera) o campeonato. O formato em dupla só muda no rascunho (definir_dupla_campeonato),
 * então o campeonato nasce como rascunho, recebe o formato e, se for o caso, é publicado em seguida.
 */
export async function criarCampeonato(c: {
  paddock: string; nome: string; categoria: string; etapas: number; pilotos: number;
  separacao: Separacao | null; pontos: number[] | null; regras: string[];
  calendario: EtapaDoCalendario[]; inscricoesAte: string | null; avisar: boolean;
  rascunho: boolean; acesso: Acesso; divisoes: DivisaoFiltro[] | null; planos: PlanoFiltro[] | null; idRascunho: string | null;
  dupla: ModoDupla | null;
}): Promise<string> {
  const id = await rpc<string>('criar_campeonato', {
    p_paddock: c.paddock, p_nome: c.nome, p_categoria: c.categoria, p_etapas: c.etapas, p_pilotos: c.pilotos,
    p_separacao: c.separacao, p_pontos: c.pontos, p_regras: c.regras, p_calendario: c.calendario,
    p_inscricoes_ate: c.inscricoesAte, p_avisar: c.avisar,
    p_rascunho: true, p_acesso: c.acesso, p_divisoes: c.divisoes, p_campeonato: c.idRascunho, p_planos: c.planos,
  });
  await rpc('definir_dupla_campeonato', { p_campeonato: id, p_modo: c.dupla });
  if (!c.rascunho) await rpc('publicar_campeonato', { p_campeonato: id });
  return id;
}

// Campeonato em dupla (seção 38.17)
export const convidarDuplaCampeonato = (id: string, para: string) =>
  rpc<'convite' | 'dupla'>('convidar_dupla_campeonato', { p_campeonato: id, p_para: para });
export const cancelarConviteDuplaCampeonato = (id: string) => rpc('cancelar_convite_dupla_campeonato', { p_campeonato: id });
export const responderConviteDuplaCampeonato = (id: string, de: string, aceitar: boolean) =>
  rpc('responder_convite_dupla_campeonato', { p_campeonato: id, p_de: de, p_aceitar: aceitar });
export const montarDuplaCampeonato = (id: string, a: string, b: string) =>
  rpc('montar_dupla_campeonato', { p_campeonato: id, p_a: a, p_b: b });
export const desfazerDuplaCampeonato = (id: string, piloto?: string) =>
  rpc('desfazer_dupla_campeonato', { p_campeonato: id, p_piloto: piloto ?? null });

/** As duplas ainda mudam (convite, montar, desfazer): pelo líder ou pelos inscritos, publicado e antes de fecharem. */
export function duplasAbertas(c: Pick<Campeonato, 'dupla' | 'publicado_em' | 'encerrado_em' | 'duplas_fechadas_em'>): boolean {
  return (c.dupla === 'lider' || c.dupla === 'inscritos') && !!c.publicado_em && !c.encerrado_em && !c.duplas_fechadas_em;
}

/** Os inscritos agrupados em duplas (pelo número), para a página: duplas formadas e quem está sem par. */
export function agruparDuplas<T extends { dupla: number | null; reserva: boolean }>(inscritos: T[]): { duplas: T[][]; semPar: T[] } {
  const mapa = new Map<number, T[]>();
  const semPar: T[] = [];
  for (const i of inscritos) {
    if (i.reserva) continue;
    if (i.dupla == null) semPar.push(i);
    else mapa.set(i.dupla, [...(mapa.get(i.dupla) ?? []), i]);
  }
  return { duplas: [...mapa.entries()].sort((a, b) => a[0] - b[0]).map(([, d]) => d), semPar };
}

export const publicarCampeonato = (id: string) => rpc('publicar_campeonato', { p_campeonato: id });
export const excluirRascunhoCampeonato = (id: string) => rpc('excluir_rascunho_campeonato', { p_campeonato: id });

export const inscreverCampeonato = (id: string) => rpc('inscrever_campeonato', { p_campeonato: id });
export const cancelarInscricaoCampeonato = (id: string) => rpc('cancelar_inscricao_campeonato', { p_campeonato: id });
export const fecharInscricoesCampeonato = (id: string) => rpc('fechar_inscricoes_campeonato', { p_campeonato: id });
export const encerrarCampeonato = (id: string) => rpc('encerrar_campeonato', { p_campeonato: id });
/** Abre um novo horário em cada etapa (seção 38.16): um horário por etapa, na ordem; a separação só vale no 1º. */
export const abrirHorarioCampeonato = (id: string, horarios: string[], separacao: 'pi' | 'inscricao', avisar: boolean) =>
  rpc<number>('abrir_horario_campeonato', { p_campeonato: id, p_horarios: horarios, p_separacao: separacao, p_avisar: avisar });

/** Situação do campeonato, para o selo: rascunho, inscrições abertas, em andamento ou terminado. */
export function situacaoCampeonato(
  c: Pick<Campeonato, 'encerrado_em' | 'inscricoes_fechadas_em' | 'publicado_em'>,
): 'rascunho' | 'inscricoes' | 'andamento' | 'terminado' {
  return c.encerrado_em ? 'terminado' : !c.publicado_em ? 'rascunho' : c.inscricoes_fechadas_em ? 'andamento' : 'inscricoes';
}

/** Por que o piloto não pode se inscrever (as mesmas regras do banco), ou null se pode. */
export function bloqueioDaInscricao(c: Pick<Campeonato, 'acesso' | 'divisoes'> & { planos?: PlanoFiltro[] | null }, eu: {
  souMembro: boolean; souApoiador: boolean; divisao: string | null | undefined; xbox: boolean; admin: boolean;
  plano?: PlanoFiltro;
}): string | null {
  if (eu.admin) return null;
  if (eu.xbox) return 'O campeonato é do GT7: conta do Xbox não se inscreve.';
  if (c.acesso === 'membros' && !eu.souMembro) return 'Só os membros do paddock se inscrevem neste campeonato.';
  if (c.acesso === 'apoiadores' && !eu.souApoiador) return 'Este campeonato é só para os pilotos apoiadores do paddock.';
  const div = textoDivisoes(c.divisoes);
  if (div && !c.divisoes!.includes(divisaoParaFiltro(eu.divisao))) return `Este campeonato é só para: ${div}. A sua divisão hoje não entra.`;
  const pl = textoPlanos(c.planos);
  if (pl && !c.planos!.includes(eu.plano ?? 'piloto')) return `Este campeonato é só para o plano ${pl}. O seu plano hoje não entra.`;
  return null;
}

/** Tabela de pontos válida: inteiros de 0 a 100, cada posição igual ou menor que a de cima. */
export function erroDaTabela(pontos: (number | '')[]): string | null {
  for (let i = 0; i < pontos.length; i++) {
    const x = pontos[i];
    if (x === '' || !Number.isInteger(x) || x < 0 || x > 100) return `Use números inteiros de 0 a 100 (${i + 1}º).`;
    if (i > 0 && x > (pontos[i - 1] as number)) return `O ${i + 1}º não pode valer mais que o ${i}º.`;
  }
  return null;
}

/**
 * Lobbies que são etapa de campeonato (lobby → campeonato) e os campeonatos em que o piloto é titular,
 * para a lista de lobbies (seção 38.15: só o inscrito entra; o resto vai para o paddock).
 */
export async function etapasDosLobbies(lobbyIds: string[], meuId?: string):
  Promise<{ etapas: Record<string, string>; titular: Set<string>; reserva: Set<string> }> {
  if (!lobbyIds.length) return { etapas: {}, titular: new Set(), reserva: new Set() };
  const [cl, minhas] = await Promise.all([
    supabase.from('campeonato_lobby').select('lobby_id, campeonato_id').in('lobby_id', lobbyIds),
    meuId ? supabase.from('campeonato_inscricao').select('campeonato_id, reserva').eq('piloto_id', meuId) : Promise.resolve({ data: [] }),
  ]);
  const linhas = (cl.data ?? []) as { lobby_id: string; campeonato_id: string }[];
  const minhasLinhas = (minhas.data ?? []) as { campeonato_id: string; reserva: boolean }[];
  return {
    etapas: Object.fromEntries(linhas.map((l) => [l.lobby_id, l.campeonato_id])),
    titular: new Set(minhasLinhas.filter((m) => !m.reserva).map((m) => m.campeonato_id)),
    reserva: new Set(minhasLinhas.filter((m) => m.reserva).map((m) => m.campeonato_id)),
  };
}
