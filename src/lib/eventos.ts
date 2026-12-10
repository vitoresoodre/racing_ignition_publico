import { dados, supabase } from './supabase';
import type { LobbyStatus } from './tipos';

/**
 * Evento (seção 42 da especificação): série de competitivas, escolhidas pelo administrador,
 * em que os pontos da posição valem mais. Quem soma mais pontos ganha o selo no perfil.
 */
export interface Evento {
  id: string;
  nome: string;
  multiplicador: number;
  criado_em: string;
  /** Encerrado = selo entregue. */
  encerrado_em: string | null;
  /** Rodada de um evento fixo (seção 42.7): o evento fixo e o turno da rodada. */
  serie_id: string | null;
  turno_numero: number | null;
}

/** Evento fixo (seção 42.7): fica salvo e ganha uma rodada por turno. */
export interface EventoSerie {
  id: string;
  nome: string;
  multiplicador: number;
  criado_em: string;
  /** Rodadas, da mais nova para a mais antiga, com o número de corridas. */
  rodadas: (Evento & { lobbies: number })[];
}

export interface LinhaEvento {
  piloto_id: string;
  psn_id: string;
  avatar_caminho: string | null;
  pontos: number;
  corridas: number;
}

/** Selo de vencedor de evento, no perfil. */
export interface SeloEvento {
  evento_id: string;
  pontos: number;
  ganho_em: string;
  evento: { nome: string } | null;
}

/** Multiplicadores oferecidos na tela (o banco aceita qualquer valor acima de 1 até o parâmetro). */
export const MULTIPLICADORES = [1.5, 2, 2.5, 3];

/** "2×", "1,5×". */
export function textoMultiplicador(m: number): string {
  return `${String(Number(m)).replace('.', ',')}×`;
}

/** Evento de cada lobby da lista (só os que estão em evento). Falha = nenhum. */
export async function eventosDosLobbies(ids: string[]): Promise<Record<string, Evento>> {
  if (!ids.length) return {};
  const { data, error } = await supabase.from('evento_lobby').select('lobby_id, evento(*)').in('lobby_id', ids);
  if (error) return {};
  return Object.fromEntries(((data ?? []) as unknown as { lobby_id: string; evento: Evento | null }[])
    .filter((x) => x.evento).map((x) => [x.lobby_id, x.evento!]));
}

export async function eventoDoLobby(lobbyId: string): Promise<Evento | null> {
  return (await eventosDosLobbies([lobbyId]))[lobbyId] ?? null;
}

/** Eventos avulsos (fora dos eventos fixos). */
export async function carregarEventos(): Promise<(Evento & { lobbies: number })[]> {
  const lista = dados(await supabase.from('evento').select('*, evento_lobby(count)').is('serie_id', null)
    .order('criado_em', { ascending: false })) as unknown as (Evento & { evento_lobby: { count: number }[] })[];
  return lista.map(({ evento_lobby, ...e }) => ({ ...e, lobbies: evento_lobby[0]?.count ?? 0 }));
}

/** Eventos fixos com as rodadas. */
export async function carregarSeries(): Promise<EventoSerie[]> {
  const lista = dados(await supabase.from('evento_serie').select('*, evento(*, evento_lobby(count))')
    .order('criado_em', { ascending: true })) as unknown as
    (Omit<EventoSerie, 'rodadas'> & { evento: (Evento & { evento_lobby: { count: number }[] })[] })[];
  return lista.map(({ evento, ...s }) => ({
    ...s,
    rodadas: evento.map(({ evento_lobby, ...e }) => ({ ...e, lobbies: evento_lobby[0]?.count ?? 0 }))
      .sort((a, b) => (b.turno_numero ?? 0) - (a.turno_numero ?? 0)),
  }));
}

/** Rodada aberta mais antiga (a do turno de agora), ou null. */
export function rodadaAtual(s: EventoSerie): (Evento & { lobbies: number }) | null {
  return [...s.rodadas].reverse().find((r) => !r.encerrado_em) ?? null;
}

/** Corridas das rodadas abertas do evento fixo, com o turno de cada uma. */
export async function lobbiesDaSerie(s: EventoSerie): Promise<(LobbyStatus & { turno: number })[]> {
  const abertas = s.rodadas.filter((r) => !r.encerrado_em);
  if (!abertas.length) return [];
  const ligacoes = dados(await supabase.from('evento_lobby').select('lobby_id, evento_id')
    .in('evento_id', abertas.map((r) => r.id))) as { lobby_id: string; evento_id: string }[];
  if (!ligacoes.length) return [];
  const turno = Object.fromEntries(abertas.map((r) => [r.id, r.turno_numero ?? 0]));
  const deQual = Object.fromEntries(ligacoes.map((x) => [x.lobby_id, turno[x.evento_id]]));
  const lobbies = dados(await supabase.from('lobby_status').select('*').in('id', ligacoes.map((x) => x.lobby_id))
    .order('horario_largada')) as LobbyStatus[];
  return lobbies.map((l) => ({ ...l, turno: deQual[l.id] }));
}

/** Página do evento: o evento, as corridas (sem as canceladas), a classificação e quem levou o selo. */
export async function carregarEvento(id: string) {
  const evento = dados(await supabase.from('evento').select('*').eq('id', id).maybeSingle()) as Evento | null;
  if (!evento) return null;
  const [ligacoes, classificacao, selos] = await Promise.all([
    supabase.from('evento_lobby').select('lobby_id').eq('evento_id', id),
    supabase.rpc('evento_classificacao', { p_evento: id }),
    supabase.from('evento_selo').select('piloto_id').eq('evento_id', id),
  ]);
  const ids = (dados(ligacoes) as { lobby_id: string }[]).map((x) => x.lobby_id);
  const lobbies = ids.length
    ? dados(await supabase.from('lobby_status').select('*').in('id', ids).order('horario_largada')) as LobbyStatus[]
    : [];
  return {
    evento,
    lobbies,
    classificacao: ((classificacao.data ?? []) as LinhaEvento[]).map((l) => ({ ...l, pontos: Number(l.pontos) })),
    vencedores: new Set(((selos.data ?? []) as { piloto_id: string }[]).map((s) => s.piloto_id)),
  };
}

/**
 * Competitivas que ainda não começaram e não estão em outro evento: as que podem entrar.
 * `eventoId` é o evento (ou a lista das rodadas do evento fixo) que está sendo alterado.
 */
export async function lobbiesParaEvento(eventoId: string | string[] | null): Promise<LobbyStatus[]> {
  const meus = new Set(Array.isArray(eventoId) ? eventoId : eventoId ? [eventoId] : []);
  const [lista, ocupados] = await Promise.all([
    supabase.from('lobby_status').select('*').eq('estado', 'agendado').eq('tipo', 'competitiva')
      .gt('horario_largada', new Date().toISOString()).order('horario_largada'),
    supabase.from('evento_lobby').select('lobby_id, evento_id'),
  ]);
  const emOutro = new Set((dados(ocupados) as { lobby_id: string; evento_id: string }[])
    .filter((x) => !meus.has(x.evento_id)).map((x) => x.lobby_id));
  return (dados(lista) as LobbyStatus[]).filter((l) => !emOutro.has(l.id));
}

export async function selosDeEvento(pilotoId: string): Promise<SeloEvento[]> {
  const { data, error } = await supabase.from('evento_selo').select('evento_id, pontos, ganho_em, evento(nome)')
    .eq('piloto_id', pilotoId).order('ganho_em', { ascending: false });
  return error ? [] : (data ?? []) as unknown as SeloEvento[];
}
