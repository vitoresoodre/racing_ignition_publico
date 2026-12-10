import { supabase } from './supabase';
import type { IndicadoresDoPerfil } from './selos';
import { agruparPorTurno, type LinhaLider, type TurnoComLideres } from './lideres';
import type { Comparacao } from './comparar';
import { rpc } from './supabase';

/** Indicadores de um piloto (seção 40); null para quem ainda não enxerga os selos (`modulo_selos`). */
export async function carregarIndicadores(pilotoId: string): Promise<IndicadoresDoPerfil | null> {
  const { data, error } = await supabase.rpc('perfil_indicadores', { p_piloto: pilotoId });
  if (error) return null;
  return (data as IndicadoresDoPerfil | null) ?? null;
}

/** Líderes de todos os turnos fechados (seção 40.8), do mais novo para o mais antigo; vazio para quem não enxerga os selos. */
export async function carregarLideres(): Promise<TurnoComLideres[]> {
  const { data, error } = await supabase.from('turno_lider')
    .select('turno_numero, tipo, divisao, piloto_id, posicao_fim, posicao_inicio, posicoes, pi_fechamento, corridas_turno, piloto(psn_id, avatar_caminho), turno(inicio, fim, fechado_em, ranking_total)')
    .order('turno_numero', { ascending: false });
  return error ? [] : agruparPorTurno((data ?? []) as unknown as LinhaLider[]);
}

/** Os dois lados da tela Comparar (seção 40.6); o banco recusa quem não tem a comparação no plano. */
export async function carregarComparacao(outroId: string): Promise<Comparacao> {
  return (await rpc('comparar_pilotos', { p_outro: outroId })) as Comparacao;
}
