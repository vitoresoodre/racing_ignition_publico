import { supabase } from './supabase';
import { idsParaCartas, type CartaMini } from './carta';

/**
 * Guarda as micro cartas pela lista de pilotos: a página do lobby se recarrega a cada 30 s e,
 * enquanto ninguém entra nem sai, não pede de novo ao banco (`cartas_mini` é cara; travou o banco
 * no pico de 13/11). Depois de `VALIDADE_MS`, busca de novo (PI, divisão e nota mudam devagar).
 */
const VALIDADE_MS = 5 * 60 * 1000;
const MAX_GUARDADAS = 10;
const guardadas = new Map<string, { em: number; mapa: Map<string, CartaMini> }>();

/**
 * Micro cartas de uma lista de pilotos numa chamada só (`cartas_mini`, seção 52).
 * Quem não enxerga a carta recebe um mapa vazio; se a função falhar (ou ainda não existir), também:
 * a tela continua com o Avatar.
 */
export async function carregarCartasMini(ids: (string | null | undefined)[]): Promise<Map<string, CartaMini>> {
  const lista = idsParaCartas(ids);
  if (!lista.length) return new Map();
  const chave = [...lista].sort().join(',');
  const guardada = guardadas.get(chave);
  if (guardada && Date.now() - guardada.em < VALIDADE_MS) return guardada.mapa;
  const { data, error } = await supabase.rpc('cartas_mini', { p_pilotos: lista });
  if (error || !data) return new Map();
  const mapa = new Map((data as CartaMini[]).map((c) => [c.piloto_id, c]));
  guardadas.delete(chave);
  guardadas.set(chave, { em: Date.now(), mapa });
  if (guardadas.size > MAX_GUARDADAS) guardadas.delete(guardadas.keys().next().value as string);
  return mapa;
}
