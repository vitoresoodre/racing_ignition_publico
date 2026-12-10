import { supabase } from './supabase';
import type { Campeonato } from './campeonato';
import type { ConvitePaddock, MeuPaddock, Turno } from './tipos';

/**
 * Números da tela Início (seção 39 da especificação). Cada bloco é carregado à parte e
 * nenhum trava a tela: se uma consulta falhar, o número só não aparece.
 */

/** Etiqueta "NOVO": some sozinha 30 dias depois da liberação de cada função. */
const LIBERADO_EM = { time: '2026-10-08', campeonato: '2026-10-10' } as const;
const NOVO_DIAS = 30;
export function ehNovidade(qual: keyof typeof LIBERADO_EM, agora = Date.now()): boolean {
  return agora < new Date(`${LIBERADO_EM[qual]}T00:00:00-03:00`).getTime() + NOVO_DIAS * 86400_000;
}

export interface NumerosGerais {
  /** Lobbies abertos ou lotados, ainda por começar. */
  marcados: number | null;
  turno: Turno | null;
  /** Corridas com os comissários e contestações abertas (só para quem vê o painel). */
  comissario: number | null;
}

export async function carregarNumeros(o: { turno: boolean; comissario: boolean }): Promise<NumerosGerais> {
  // Os filtros em colunas da tabela (horário, estado) não mudam o número: "aberto"/"lotado" só
  // existem antes da largada e "com_supervisor" só depois, sem cancelar/publicar/encerrar. Eles
  // fazem o banco calcular o status só desses lobbies, e não de todos (a visão é cara por linha;
  // esta contagem, repetida a cada minuto por quem está no Início, travou o banco em 11/11).
  const agora = new Date().toISOString();
  const [marcados, turno, pendentes, contestacoes] = await Promise.all([
    supabase.from('lobby_status').select('id', { count: 'exact', head: true })
      .gt('horario_largada', agora).in('status', ['aberto', 'lotado']),
    o.turno
      ? supabase.from('turno').select('numero, inicio, fim, fechado_em, ranking_total').is('fechado_em', null).maybeSingle()
      : Promise.resolve({ data: null, error: null }),
    o.comissario
      ? supabase.from('lobby_status').select('id', { count: 'exact', head: true })
        .lt('horario_largada', agora).is('encerrado_em', null).not('estado', 'in', '(cancelado,publicado)')
        .eq('status', 'com_supervisor')
      : Promise.resolve({ count: null, error: null }),
    o.comissario
      ? supabase.from('contestacao').select('id', { count: 'exact', head: true }).eq('estado', 'aberta')
      : Promise.resolve({ count: null, error: null }),
  ]);
  return {
    marcados: marcados.error ? null : marcados.count ?? 0,
    turno: (turno.error ? null : turno.data) as Turno | null,
    comissario: !o.comissario || pendentes.error || contestacoes.error ? null : (pendentes.count ?? 0) + (contestacoes.count ?? 0),
  };
}

/** Para onde vai o botão Campeonato e a linha de baixo dele. */
export interface DestinoCampeonato { para: string; linha: string }

export interface NumerosPaddock {
  paddocks: MeuPaddock[];
  convites: number;
  /** null: abre /paddocks ("Inscrições e classificação"). */
  campeonato: DestinoCampeonato | null;
}

/**
 * Meus paddocks, convites pendentes e o destino do botão Campeonato:
 * a) inscrito ou líder de um campeonato em andamento → a página dele (o de etapa mais próxima);
 * b) líder que pode criar, sem campeonato → o criar do paddock;
 * c) nos outros casos → /paddocks.
 */
export async function carregarPaddock(meuId: string, podeCriarCampeonato: boolean): Promise<NumerosPaddock> {
  const [meus, convites, abertos, inscricoes] = await Promise.all([
    supabase.rpc('meus_paddocks'),
    supabase.rpc('meus_convites_paddock'),
    supabase.from('campeonato').select('id, paddock_id, nome').is('encerrado_em', null),
    supabase.from('campeonato_inscricao').select('campeonato_id').eq('piloto_id', meuId),
  ]);
  const paddocks = ((meus.data ?? []) as MeuPaddock[]).filter((p) => p.estado === 'ativo');
  const lidero = new Set(paddocks.filter((p) => p.papel === 'lider').map((p) => p.id));
  const inscrito = new Set(((inscricoes.data ?? []) as { campeonato_id: string }[]).map((i) => i.campeonato_id));
  const emAndamento = (abertos.data ?? []) as Pick<Campeonato, 'id' | 'paddock_id' | 'nome'>[];
  const meusCampeonatos = emAndamento.filter((c) => inscrito.has(c.id) || lidero.has(c.paddock_id));

  let campeonato: DestinoCampeonato | null = null;
  if (meusCampeonatos.length > 0) {
    let escolhido = meusCampeonatos[0];
    if (meusCampeonatos.length > 1) {
      // Com mais de um, o de etapa mais próxima de acontecer.
      const { data } = await supabase.from('campeonato_lobby')
        .select('campeonato_id, lobby:lobby_id(horario_largada, estado)')
        .in('campeonato_id', meusCampeonatos.map((c) => c.id));
      const proximaDe = new Map<string, number>();
      for (const l of (data ?? []) as unknown as { campeonato_id: string; lobby: { horario_largada: string; estado: string } | null }[]) {
        const quando = l.lobby ? new Date(l.lobby.horario_largada).getTime() : NaN;
        if (!l.lobby || l.lobby.estado !== 'agendado' || quando < Date.now()) continue;
        proximaDe.set(l.campeonato_id, Math.min(proximaDe.get(l.campeonato_id) ?? Infinity, quando));
      }
      escolhido = [...meusCampeonatos].sort((a, b) => (proximaDe.get(a.id) ?? Infinity) - (proximaDe.get(b.id) ?? Infinity))[0];
    }
    campeonato = { para: `/campeonato/${escolhido.id}`, linha: escolhido.nome };
  } else if (podeCriarCampeonato) {
    const semCampeonato = paddocks.find((p) => lidero.has(p.id) && !emAndamento.some((c) => c.paddock_id === p.id));
    if (semCampeonato) campeonato = { para: `/paddock/${semCampeonato.id}/campeonato/novo`, linha: 'Crie o do seu paddock' };
  }

  return { paddocks, convites: ((convites.data ?? []) as ConvitePaddock[]).length, campeonato };
}
