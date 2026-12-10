import { rpc } from './supabase';
import type { Configuracoes, FormatoTime, TipoCorrida } from './tipos';

/** Lobby salvo (modelo de lobby, seção 37): a estrutura do lobby, sem data/horário nem código da sala. */
export interface LobbySalvo {
  id: string;
  /** Nome do modelo (não é o nome do lobby). */
  nome: string;
  tipo: TipoCorrida;
  nome_lobby: string;
  pista: string;
  regiao: string | null;
  categoria: string | null;
  carro: string | null;
  bop: boolean;
  vagas: number;
  configuracoes: Configuracoes;
  paddock_id: string | null;
  formato_time: FormatoTime | null;
  criado_em: string;
  /** Dentro do limite do plano: os mais antigos valem; os demais ficam guardados. */
  pode_usar: boolean;
}

/** Molde que o líder salvou para o paddock, dividido com os moderadores (seção 37.9; todos os moderadores desde 22/10): o moderador só usa. */
export interface LobbySalvoDoPaddock extends LobbySalvo {
  lider_psn: string;
  paddock_sigla: string;
  paddock_nome: string;
}

/** O que o Criar lobby manda para salvar (os mesmos campos do criar_lobby, menos horário e código). */
export interface DadosDoLobby {
  p_nome: string;
  p_pista: string;
  p_tipo: TipoCorrida;
  p_vagas: number;
  p_categoria: string | null;
  p_carro: string | null;
  p_bop: boolean;
  p_regiao: string | null;
  p_configuracoes: Configuracoes;
  p_paddock?: string;
  p_formato_time?: FormatoTime;
}

export const NOME_MODELO_MAX = 40;

/** Meus lobbies salvos (do mais antigo ao mais novo) e o limite (null = sem limite). */
export async function carregarLobbiesSalvos(): Promise<{ lista: LobbySalvo[]; limite: number | null }> {
  const [lista, limite] = await Promise.all([
    rpc<LobbySalvo[]>('meus_lobbies_salvos'),
    rpc<number | null>('meu_limite_lobby_salvo'),
  ]);
  return { lista: lista ?? [], limite: limite ?? null };
}

/** Moldes dos líderes dos paddocks em que sou moderador. */
export async function carregarLobbiesSalvosDoPaddock(): Promise<LobbySalvoDoPaddock[]> {
  return (await rpc<LobbySalvoDoPaddock[]>('lobbies_salvos_do_paddock')) ?? [];
}

export const salvarLobby = (nomeModelo: string, lobby: DadosDoLobby) =>
  rpc<string>('salvar_lobby', { p_nome_modelo: nomeModelo, ...lobby });

export const salvarLobbyDe = (lobbyId: string, nomeModelo: string) =>
  rpc<string>('salvar_lobby_de', { p_lobby: lobbyId, p_nome_modelo: nomeModelo });

export const renomearLobbySalvo = (id: string, nome: string) =>
  rpc('renomear_lobby_salvo', { p_id: id, p_nome: nome });

export const excluirLobbySalvo = (id: string) => rpc('excluir_lobby_salvo', { p_id: id });

/** "Competitiva · Gr.3 · Spa · 12 vagas" */
export function resumoLobbySalvo(m: LobbySalvo, nomePista: (pista: string) => string): string {
  return [
    `${m.tipo === 'competitiva' ? 'Competitiva' : 'Amistosa'}${m.formato_time ? ' em dupla' : ''}`,
    m.categoria ?? m.carro,
    nomePista(m.pista),
    `${m.vagas} vagas`,
  ].filter(Boolean).join(' · ');
}
