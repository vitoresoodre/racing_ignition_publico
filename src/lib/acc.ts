/**
 * Lobby de ACC (Assetto Corsa Competizione, seção 71): só amistosa, PS5 e Xbox juntos.
 * As classes são as de `acc_classes()` no banco e as chaves as de `validar_configuracoes_acc`:
 * mudou aqui, muda lá (migration nova).
 */

/** Classes dos carros (vão em `lobby.categoria`). */
export const CLASSES_ACC = ['GT3', 'GT4', 'GT2', 'Porsche Cup', 'Super Trofeo', 'Ferrari Challenge', 'BMW M2 (TCX)'] as const;

/** Pistas do ACC nos consoles (jogo base e pacotes). "Outra pista" fica para digitar. */
export const PISTAS_ACC = [
  'Barcelona', 'Brands Hatch', 'Circuit of the Americas', 'Donington Park', 'Hungaroring', 'Imola',
  'Indianapolis', 'Kyalami', 'Laguna Seca', 'Misano', 'Monza', 'Mount Panorama (Bathurst)',
  'Nürburgring', 'Oulton Park', 'Paul Ricard', 'Red Bull Ring', 'Silverstone', 'Snetterton',
  'Spa-Francorchamps', 'Suzuka', 'Valencia', 'Watkins Glen', 'Zandvoort', 'Zolder',
] as const;

/** Chaves da configuração do ACC (as outras saem no banco). */
export const CHAVES_ACC = ['fast_lobby', 'regras_host', 'corrida_apos_min', 'carros_permitidos', 'discord',
  'acc_treino_min', 'qualificacao_min', 'minutos'];

/** Limites dos tempos, os mesmos de `validar_configuracoes_acc` (a qualificação, do `qualificacao_max_min`). */
export const TREINO_ACC_MAX = 120;
export const CORRIDA_ACC_MIN = 5;
export const CORRIDA_ACC_MAX = 240;

/** Atalhos dos tempos no formulário (em minutos). */
export const TREINO_ACC_RAPIDOS = [10, 15, 20, 30];
export const QUALY_ACC_RAPIDOS = [10, 15, 20];
export const CORRIDA_ACC_RAPIDOS = [20, 30, 45, 60];

/** "10 min" ou "1 h 30" para os resumos. */
export function textoMinutos(min: number): string {
  if (min < 60) return `${min} min`;
  const h = Math.floor(min / 60);
  const m = min % 60;
  return m ? `${h} h ${String(m).padStart(2, '0')}` : `${h} h`;
}

/** Lista de carros digitada, um por linha: sem espaços sobrando nem repetição. */
export function carrosDoTexto(texto: string): string[] {
  const vistos = new Set<string>();
  const lista: string[] = [];
  for (const linha of texto.split('\n')) {
    const nome = linha.replace(/\s+/g, ' ').trim();
    const chave = nome.toLocaleLowerCase('pt-BR');
    if (!nome || vistos.has(chave)) continue;
    vistos.add(chave);
    lista.push(nome);
  }
  return lista;
}

/** Minutos digitados: '' = não informado; senão o inteiro (NaN se inválido). */
export function minutosDoCampo(valor: string): number | null {
  const t = valor.trim();
  if (!t) return null;
  return /^\d+$/.test(t) ? Number(t) : Number.NaN;
}

/** Configuração do lobby de ACC na tela (cartão da pista e aba Configuração): as sessões, na ordem do jogo. */
export function sessoesAcc(cfg: { acc_treino_min?: number; qualificacao_min?: number; minutos?: number | null }): [string, string][] {
  const lista: [string, string][] = [];
  if (cfg.acc_treino_min) lista.push(['Treino', textoMinutos(cfg.acc_treino_min)]);
  if (cfg.qualificacao_min) lista.push(['Classificação', textoMinutos(cfg.qualificacao_min)]);
  if (cfg.minutos) lista.push(['Corrida', textoMinutos(cfg.minutos)]);
  return lista;
}
