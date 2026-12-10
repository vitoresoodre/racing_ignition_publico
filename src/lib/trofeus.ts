/**
 * Troféus dos campeões (seção 67): ouro, prata e bronze do Top 3 de cada divisão no fechamento
 * do turno e das Corujas. Regras puras da Sala de Troféus e do bloco no perfil; testadas em
 * `tests/trofeus.test.ts`. O 3D com o vórtice fica em `trofeu3d.ts`.
 */
import type { Divisao } from './tipos';

export type CategoriaTrofeu = 'ignicao' | 'combustao' | 'chama' | 'faisca' | 'corujas' | 'copa_stock';
export type Metal = 'ouro' | 'prata' | 'bronze';

export interface Trofeu {
  id: number;
  piloto_id: string;
  turno_numero: number;
  categoria: CategoriaTrofeu;
  posicao: 1 | 2 | 3;
  /** Divisão do piloto na entrega. */
  divisao: Divisao | null;
  /** PI no fechamento (divisão) ou pontos somados (evento). */
  valor: number | null;
  /** Nome e divisão de hoje do piloto (a cor do vórtice segue a divisão atual). */
  piloto?: { psn_id: string; divisao: Divisao | null } | null;
}

/** Ordem das categorias na tela: as divisões de cima para baixo e o evento no fim. */
export const CATEGORIAS: { id: CategoriaTrofeu; nome: string; evento: boolean }[] = [
  { id: 'ignicao', nome: 'Ignição', evento: false },
  { id: 'combustao', nome: 'Combustão', evento: false },
  { id: 'chama', nome: 'Chama', evento: false },
  { id: 'faisca', nome: 'Faísca', evento: false },
  { id: 'corujas', nome: 'Corujas', evento: true },
  { id: 'copa_stock', nome: 'Copa Stock', evento: true },
];

export const NOME_CATEGORIA: Record<CategoriaTrofeu, string> =
  Object.fromEntries(CATEGORIAS.map((c) => [c.id, c.nome])) as Record<CategoriaTrofeu, string>;

/** Cor do vórtice e da aura de cada divisão (as mesmas do app; a Ignição um pouco mais quente para brilhar). */
export const COR_DIVISAO: Record<Divisao, string> = {
  ignicao: '#FFE7C2',
  combustao: '#E0452B',
  chama: '#EE8A2C',
  faisca: '#E2B53A',
};

export const METAL_DA_POSICAO: Record<1 | 2 | 3, Metal> = { 1: 'ouro', 2: 'prata', 3: 'bronze' };

/** A cor do vórtice: a divisão de hoje do piloto; sem ela, a da entrega; sem nenhuma, a Chama (a cor da marca). */
export function divisaoDoVortice(t: Pick<Trofeu, 'divisao' | 'piloto'>): Divisao {
  return t.piloto?.divisao ?? t.divisao ?? 'chama';
}

/** "Campeão · Corujas · Turno 1", "2º lugar · Chama · Turno 1" (vai na plaquinha e no detalhe). */
export function legendaTrofeu(t: Pick<Trofeu, 'posicao' | 'categoria' | 'turno_numero'>): string {
  return `${t.posicao === 1 ? 'Campeão' : `${t.posicao}º lugar`} · ${NOME_CATEGORIA[t.categoria]} · Turno ${t.turno_numero}`;
}

/** Categoria de evento (Corujas, Copa Stock): pontos somados, não PI. */
export function ehEvento(c: CategoriaTrofeu): boolean {
  return CATEGORIAS.some((x) => x.id === c && x.evento);
}

/** Ícone da categoria de evento no Hall. */
export const ICONE_EVENTO: Partial<Record<CategoriaTrofeu, string>> = { corujas: '🦉', copa_stock: '🏁' };

/** "2128 PI" na divisão, "180 pts" no evento. */
export function valorTrofeu(t: Pick<Trofeu, 'categoria' | 'valor'>): string {
  if (t.valor === null || t.valor === undefined) return '';
  const n = Number(t.valor);
  const txt = Number.isInteger(n) ? String(n) : n.toLocaleString('pt-BR', { maximumFractionDigits: 2 });
  return ehEvento(t.categoria) ? `${txt} pts` : `${Math.round(n)} PI`;
}

export interface PodioCategoria {
  categoria: CategoriaTrofeu;
  nome: string;
  evento: boolean;
  /** Os lugares 1, 2 e 3 (null quando ninguém levou). */
  lugares: [Trofeu | null, Trofeu | null, Trofeu | null];
}

/** Os pódios do Hall de um turno, na ordem das categorias; categoria sem troféu fica de fora. */
export function podiosDoTurno(trofeus: Trofeu[], turno: number): PodioCategoria[] {
  const doTurno = trofeus.filter((t) => t.turno_numero === turno);
  return CATEGORIAS.flatMap((c) => {
    const da = doTurno.filter((t) => t.categoria === c.id);
    if (!da.length) return [];
    const lugar = (p: 1 | 2 | 3) => da.find((t) => t.posicao === p) ?? null;
    return [{ categoria: c.id, nome: c.nome, evento: c.evento, lugares: [lugar(1), lugar(2), lugar(3)] }];
  });
}

/** Turnos com troféu, do mais novo para o mais antigo. */
export function turnosComTrofeu(trofeus: Trofeu[]): number[] {
  return [...new Set(trofeus.map((t) => t.turno_numero))].sort((a, b) => b - a);
}

/** Quantos de cada metal. */
export function contarMetais(trofeus: Pick<Trofeu, 'posicao'>[]): Record<Metal, number> {
  const r: Record<Metal, number> = { ouro: 0, prata: 0, bronze: 0 };
  for (const t of trofeus) r[METAL_DA_POSICAO[t.posicao]]++;
  return r;
}

/** A vitrine de um piloto: do turno mais novo para o mais antigo e, no mesmo turno, o melhor metal primeiro. */
export function ordenarVitrine<T extends Pick<Trofeu, 'turno_numero' | 'posicao' | 'categoria'>>(trofeus: T[]): T[] {
  const ordemCat = (c: CategoriaTrofeu) => CATEGORIAS.findIndex((x) => x.id === c);
  return [...trofeus].sort((a, b) => b.turno_numero - a.turno_numero || a.posicao - b.posicao || ordemCat(a.categoria) - ordemCat(b.categoria));
}

/** Espaços vazios na prateleira: completa a fileira de 3 (sempre ao menos uma fileira). */
export function vagasVazias(quantos: number, porFileira = 3): number {
  if (quantos === 0) return porFileira;
  const resto = quantos % porFileira;
  return resto === 0 ? 0 : porFileira - resto;
}
