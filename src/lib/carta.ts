import type { Divisao } from './tipos';
import type { Plano } from './planos';
import { NOME_DIVISAO } from './lideres';

/** O que a carta mostra sem foto (seção 48.1); padrão: raposa. */
export type SemFotoCarta = 'raposa' | 'capacete';

/** Material da carta: o do plano atual (seção 48.3); com `modulo_planos` = 0, o banco manda sempre `piloto`. */
export type MaterialCarta = Plano;

/** Materiais dos planos de líder: escudo grande e insígnias lado a lado (seção 48.3). */
export function materialDeLider(m: MaterialCarta): boolean {
  return m === 'lider' || m === 'lider_plus';
}

/**
 * Materiais que o Piloto Elite escolhe para a própria carta (seção 48.3b), pela aparência (a tela
 * não fala de plano); o primeiro é o padrão (`carta_material` null).
 */
export const MATERIAIS_DO_ELITE: { material: MaterialCarta; nome: string }[] = [
  { material: 'elite', nome: 'Holográfica' },
  { material: 'plus', nome: 'Laranja metálica' },
  { material: 'piloto', nome: 'Grafite' },
];

/** Os seis números da carta (seção 48.2): só competitivas que valeram PI. */
export interface NumerosDaCarta {
  corridas: number;
  vitorias: number;
  podios: number;
  poles: number;
  terminadas: number;
  posicoes: number;
}

/** Nota da carta (seção 51.2): de 40 a 99, com os 4 pilares; calculada no banco (`nota_carta`). */
export interface NotaDaCarta {
  nota: number;
  posicao: number;
  velocidade: number;
  seguranca: number;
  experiencia: number;
  /** Menos de 3 corridas com volta registrada: a Velocidade é o valor neutro. */
  velocidade_neutra: boolean;
}

/** Conquista da faixa dourada (seção 48.5): a mais recente dentro de `lideres_cartao_dias`. */
export interface FaixaDaCarta {
  tipo: 'top1' | 'top2' | 'top3' | 'progressao' | 'evento' | 'campeonato';
  divisao: Divisao | null;
  turno: number | null;
  nome: string | null;
  em: string;
}

/** O que `carta_piloto` devolve; null para quem ainda não enxerga a carta (`modulo_carta`). */
export interface CartaDoPiloto {
  divisao: Divisao | null;
  sem_foto: SemFotoCarta;
  material: MaterialCarta;
  numeros: NumerosDaCarta;
  /** Quem enxerga a nota (`modulo_nota_carta`) vê a nota no lugar dos seis números; ausente nas versões antigas. */
  ve_nota?: boolean;
  /** Null sem nenhuma competitiva que valeu PI (a carta mostra "—"). */
  nota?: NotaDaCarta | null;
  paddock: { id: string; nome: string; sigla: string; escudo_caminho: string | null } | null;
  /** Etapa 3; ausente nas versões antigas da função. */
  faixa?: FaixaDaCarta | null;
  /** Etapa 4 (seção 48.1a): a foto recortada, quando vale (opção ligada, com foto e no plano). */
  foto_sem_fundo?: string | null;
  /** Se o plano do piloto permite tirar o fundo (com `modulo_planos` = 0, todos). */
  pode_tirar_fundo?: boolean;
  /** Loja da carta (seção 73): o layout e a animação que o piloto usa (de `carta_visual`). */
  layout?: string | null;
  animacao?: string | null;
}

/** Foto da carta: em pé, 3 × 4, gravada em 600 × 800 (seção 48.1). */
export const FOTO_CARTA = { largura: 600, altura: 800 } as const;

/** % de corridas terminadas, arredondada; sem corrida, null (a carta mostra "—"). */
export function percentualTerminadas(n: Pick<NumerosDaCarta, 'corridas' | 'terminadas'>): number | null {
  if (n.corridas <= 0) return null;
  return Math.round((Math.min(n.terminadas, n.corridas) / n.corridas) * 100);
}

/** Os seis números na ordem da carta, já como texto. */
export function numerosDaCarta(n: NumerosDaCarta): { valor: string; rotulo: string }[] {
  const pct = percentualTerminadas(n);
  return [
    { valor: String(n.corridas), rotulo: 'Corridas' },
    { valor: String(n.vitorias), rotulo: n.vitorias === 1 ? 'Vitória' : 'Vitórias' },
    { valor: String(n.podios), rotulo: n.podios === 1 ? 'Pódio' : 'Pódios' },
    { valor: String(n.poles), rotulo: n.poles === 1 ? 'Pole' : 'Poles' },
    { valor: pct === null ? '—' : `${pct}%`, rotulo: 'Terminou' },
    { valor: n.posicoes > 0 ? `+${n.posicoes}` : '0', rotulo: 'Posições' },
  ];
}

/** Os 4 pilares na ordem da carta, com a sigla (cabe na carta) e o nome inteiro; sem nota, "—". */
export function pilaresDaCarta(n: NotaDaCarta | null | undefined): { sigla: string; nome: string; valor: string }[] {
  const v = (x: number | undefined) => (n ? String(x) : '—');
  return [
    { sigla: 'POS', nome: 'Posição', valor: v(n?.posicao) },
    { sigla: 'VEL', nome: n?.velocidade_neutra ? 'Velocidade (poucas voltas registradas)' : 'Velocidade', valor: v(n?.velocidade) },
    { sigla: 'SEG', nome: 'Segurança', valor: v(n?.seguranca) },
    { sigla: 'EXP', nome: 'Experiência', valor: v(n?.experiencia) },
  ];
}

/** A nota grande da carta; sem competitiva, "—". */
export function textoNota(n: NotaDaCarta | null | undefined): string {
  return n ? String(n.nota) : '—';
}

/** Nome da divisão na carta; fora do ranking, "Sem divisão". */
export function divisaoDaCarta(divisao: Divisao | null | undefined, emAvaliacao = false): { nome: string; classe: string } {
  // Fase de avaliação (seção 68.4): fora do ranking até o fim das primeiras competitivas.
  if (emAvaliacao) return { nome: 'Em avaliação', classe: 'nenhuma' };
  return divisao ? { nome: NOME_DIVISAO[divisao], classe: divisao } : { nome: 'Sem divisão', classe: 'nenhuma' };
}

/** Texto da faixa: "Top 1 · Chama · Turno 2", "Top 2 · Ignição · Turno 1", "Maior progressão · Turno 2", "Campeão · nome". */
export function textoFaixa(f: FaixaDaCarta): string {
  switch (f.tipo) {
    case 'top1':
    case 'top2':
    case 'top3': return [`Top ${f.tipo.slice(3)}`, f.divisao ? NOME_DIVISAO[f.divisao] : null, f.turno !== null ? `Turno ${f.turno}` : null].filter(Boolean).join(' · ');
    case 'progressao': return f.turno !== null ? `Maior progressão · Turno ${f.turno}` : 'Maior progressão';
    case 'evento':
    case 'campeonato': return f.nome ? `Campeão · ${f.nome}` : 'Campeão';
  }
}

/** Cor da faixa: prata no Top 2, bronze no Top 3 e dourada nas outras conquistas. */
export type MetalFaixa = 'ouro' | 'prata' | 'bronze';
export function metalDaFaixa(f: Pick<FaixaDaCarta, 'tipo'>): MetalFaixa {
  return f.tipo === 'top2' ? 'prata' : f.tipo === 'top3' ? 'bronze' : 'ouro';
}

/** Degradê da faixa em cada metal (as mesmas cores de `.carta-faixa` no `src/estilo.css`; o canvas não lê o CSS). */
export const DEGRADE_FAIXA: Record<MetalFaixa, [number, string][]> = {
  ouro: [[0, '#9C7420'], [0.25, '#E2B84A'], [0.5, '#FFE7A0'], [0.75, '#E2B84A'], [1, '#9C7420']],
  prata: [[0, '#6E747D'], [0.25, '#BCC2CA'], [0.5, '#F2F4F7'], [0.75, '#BCC2CA'], [1, '#6E747D']],
  bronze: [[0, '#7A4520'], [0.25, '#C27C45'], [0.5, '#F1BE90'], [0.75, '#C27C45'], [1, '#7A4520']],
};

/**
 * Tirar o fundo (seção 48.1a): transparência de cada ponto a partir da confiança do modelo
 * de que ali é a pessoa (0 a 1). Abaixo de 0,35 some, acima de 0,65 fica inteiro e, no meio,
 * uma transição suave, para a borda não ficar serrilhada.
 */
export function alfaDoRecorte(confianca: number): number {
  const t = Math.min(1, Math.max(0, (confianca - 0.35) / 0.3));
  return Math.round(t * t * (3 - 2 * t) * 255);
}

/** Pessoa encontrada se pelo menos esta fração da foto ficou com a confiança acima de 0,5. */
export const PESSOA_MINIMA = 0.03;

/**
 * Micro carta (seção 52): o que `cartas_mini` devolve para cada piloto de uma lista (grid, fila, resultado).
 * Sem linha para quem não enxerga a carta (`modulo_carta`): a tela mostra o Avatar.
 */
export interface CartaMini {
  piloto_id: string;
  divisao: Divisao | null;
  sem_foto: SemFotoCarta;
  material: MaterialCarta;
  avatar_caminho: string | null;
  /** A recortada, quando vale (seção 48.1a); senão, null. */
  foto_sem_fundo: string | null;
  /** Quem enxerga a nota (`modulo_nota_carta`); sem ela, a micro carta fica sem o número. */
  ve_nota: boolean;
  /** Null sem nenhuma competitiva que valeu PI ("—"). */
  nota: number | null;
}

/** Texto da micro carta ao segurar o dedo: "nome · Chama · nota 81" (sem a nota para quem não a vê). */
export function tituloMicroCarta(psnId: string, c: Pick<CartaMini, 'divisao' | 've_nota' | 'nota'>): string {
  return [psnId, divisaoDaCarta(c.divisao).nome, c.ve_nota ? `nota ${c.nota ?? '—'}` : null].filter(Boolean).join(' · ');
}

/** Ids distintos (sem nulos), na ordem, até o limite da função do banco (100). */
export function idsParaCartas(ids: (string | null | undefined)[], limite = 100): string[] {
  return [...new Set(ids.filter((x): x is string => !!x))].slice(0, limite);
}
