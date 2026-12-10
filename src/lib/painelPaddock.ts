// Painel do paddock (seção 78 da especificação): regras puras da aba Painel.
// O banco (`painel_paddock`) devolve os números de cada membro separados por origem; aqui se junta a origem
// escolhida, se calculam os números do paddock, os alertas, a ordem do ranking e a planilha.

import type { Divisao, PapelPaddock } from './tipos';

export type PeriodoPainel = '30d' | 'turno' | 'tudo';
export type OrigemPainel = 'tudo' | 'priv' | 'lid';
export type MetricaPainel = 'freq' | 'pres' | 'pos' | 'pi' | 'cond' | 'host';
export type FiltroPainel = 'todos' | 'apo' | 'pil';

export const NOME_PERIODO: Record<PeriodoPainel, string> = { '30d': '30 dias', turno: 'Turno atual', tudo: 'Desde o início' };
export const NOME_ORIGEM: Record<Exclude<OrigemPainel, 'tudo'>, string> = { priv: 'Lobbies do paddock', lid: 'Lobbies do líder' };
export const NOME_METRICA: Record<MetricaPainel, string> = {
  freq: 'Frequência', pres: 'Presença', pos: 'Posição média', pi: 'PI', cond: 'Conduta', host: 'Host',
};
export const NOME_FILTRO: Record<FiltroPainel, string> = { todos: 'Todos', apo: '★ Apoiadores', pil: 'Pilotos' };

/** Ativo = correu numa das duas origens nos últimos 14 dias (78.2). */
export const DIAS_ATIVO = 14;
/** DNS em alta = 2 ou mais no período (78.3). */
export const DNS_ALTO = 2;

export interface NumerosOrigem {
  corridas: number; grid: number; dns: number; saiu: number; dnf: number;
  pos_soma: number; pos_n: number; vitorias: number; podios: number;
}

export interface MembroPainel {
  piloto_id: string;
  psn_id: string;
  avatar_caminho: string | null;
  papel: PapelPaddock;
  apoiador: boolean;
  entrou_em: string;
  divisao: Divisao | null;
  pi: number | null;
  equipamento: 'controle' | 'volante' | null;
  ultima_em: string | null;
  procedentes: number;
  confirma_min: number | null;
  origens: { priv: NumerosOrigem | null; lid: NumerosOrigem | null };
  host: { priv: number; lid: number };
}

export interface PainelPaddock {
  inicio: string;
  lider_id: string;
  lobbies: { priv: number; lid: number };
  lobbies_anterior: { priv: number; lid: number } | null;
  semanas: { inicio: string; priv: number; lid: number }[];
  membros: MembroPainel[];
}

export interface FichaPainel {
  semanas: number[];
  ultimas: { lobby_id: string; nome: string; largada: string; origem: 'priv' | 'lid'; tipo: string; posicao: number | null; status: string | null }[];
  ritmo: { pista: string; categoria: string | null; n: number; media_ms: number } | null;
}

const ZERO: NumerosOrigem = { corridas: 0, grid: 0, dns: 0, saiu: 0, dnf: 0, pos_soma: 0, pos_n: 0, vitorias: 0, podios: 0 };

/** Números do membro na origem escolhida ("tudo" soma as duas). */
export function numerosDe(m: MembroPainel, origem: OrigemPainel): NumerosOrigem {
  const priv = m.origens.priv ?? ZERO, lid = m.origens.lid ?? ZERO;
  if (origem === 'priv') return priv;
  if (origem === 'lid') return lid;
  const soma = { ...ZERO };
  for (const k of Object.keys(ZERO) as (keyof NumerosOrigem)[]) soma[k] = priv[k] + lid[k];
  return soma;
}

export const hostDe = (m: MembroPainel, origem: OrigemPainel) =>
  origem === 'priv' ? m.host.priv : origem === 'lid' ? m.host.lid : m.host.priv + m.host.lid;

/** Presença = largou ÷ entrou no grid, em %; null sem grid. */
export const presenca = (n: NumerosOrigem): number | null => n.grid ? Math.round((100 * n.corridas) / n.grid) : null;

/** Posição média de quem terminou; null sem corrida terminada. */
export const posicaoMedia = (n: NumerosOrigem): number | null => n.pos_n ? n.pos_soma / n.pos_n : null;

/** Dias desde a última corrida (null = nunca correu nas duas origens). */
export function diasSemCorrer(m: MembroPainel, agora = Date.now()): number | null {
  if (!m.ultima_em) return null;
  return Math.floor((agora - new Date(m.ultima_em).getTime()) / 86_400_000);
}

export function ativo(m: MembroPainel, agora = Date.now()): boolean {
  const d = diasSemCorrer(m, agora);
  return d !== null && d <= DIAS_ATIVO;
}

export const categoriaMembro = (m: MembroPainel): 'lider' | 'mod' | 'apo' | 'pil' =>
  m.papel === 'lider' ? 'lider' : m.papel === 'moderador' ? 'mod' : m.apoiador ? 'apo' : 'pil';

export function filtrar(membros: MembroPainel[], filtro: FiltroPainel): MembroPainel[] {
  if (filtro === 'todos') return membros;
  return membros.filter((m) => (categoriaMembro(m) === 'apo') === (filtro === 'apo'));
}

/** Valor da métrica para ordenar (null vai para o fim). */
export function valorMetrica(m: MembroPainel, metrica: MetricaPainel, origem: OrigemPainel): number | null {
  const n = numerosDe(m, origem);
  switch (metrica) {
    case 'freq': return n.corridas;
    case 'pres': return presenca(n);
    case 'pos': return posicaoMedia(n);
    case 'pi': return m.pi;
    case 'cond': return m.procedentes;
    case 'host': return hostDe(m, origem);
  }
}

/** Maior primeiro, menos Posição média e Conduta (menor é melhor). Empate pelo ID da PSN. */
export const MENOR_E_MELHOR: Record<MetricaPainel, boolean> = { freq: false, pres: false, pos: true, pi: false, cond: true, host: false };

export function ordenar(membros: MembroPainel[], metrica: MetricaPainel, origem: OrigemPainel): MembroPainel[] {
  const menor = MENOR_E_MELHOR[metrica];
  return membros.slice().sort((a, b) => {
    const va = valorMetrica(a, metrica, origem), vb = valorMetrica(b, metrica, origem);
    if (va === null && vb === null) return a.psn_id.localeCompare(b.psn_id);
    if (va === null) return 1;
    if (vb === null) return -1;
    return (menor ? va - vb : vb - va) || a.psn_id.localeCompare(b.psn_id);
  });
}

export const lobbiesNa = (x: { priv: number; lid: number }, origem: OrigemPainel) =>
  origem === 'priv' ? x.priv : origem === 'lid' ? x.lid : x.priv + x.lid;

/** Números do alto (78.3): ativos, lobbies (com a variação em %), presença e corridas por ativo. */
export function resumo(p: PainelPaddock, origem: OrigemPainel, agora = Date.now()) {
  const ativos = p.membros.filter((m) => ativo(m, agora)).length;
  const lobbies = lobbiesNa(p.lobbies, origem);
  const antes = p.lobbies_anterior ? lobbiesNa(p.lobbies_anterior, origem) : null;
  const variacao = antes ? Math.round((100 * (lobbies - antes)) / antes) : null;
  const tot = p.membros.map((m) => numerosDe(m, origem)).reduce((s, n) => ({ c: s.c + n.corridas, g: s.g + n.grid }), { c: 0, g: 0 });
  return {
    ativos,
    membros: p.membros.length,
    lobbies,
    variacao,
    presenca: tot.g ? Math.round((100 * tot.c) / tot.g) : null,
    porAtivo: ativos ? tot.c / ativos : null,
  };
}

/** Alertas (78.3): sumidos há mais de 14 dias (ou que nunca correram), DNS em alta, quem entrou no período. */
export function alertas(p: PainelPaddock, origem: OrigemPainel, agora = Date.now()) {
  return {
    sumidos: p.membros.filter((m) => !ativo(m, agora)),
    dnsAlto: p.membros.filter((m) => numerosDe(m, origem).dns >= DNS_ALTO),
    novos: p.membros.filter((m) => new Date(m.entrou_em) >= new Date(p.inicio) && m.papel !== 'lider'),
  };
}

export const formatarPosicao = (v: number | null) => v === null ? '—' : `${v.toFixed(1).replace('.', ',')}º`;

/** Volta em m:ss,mmm. */
export function formatarVolta(ms: number): string {
  const min = Math.floor(ms / 60_000);
  const s = ((ms % 60_000) / 1000).toFixed(3).padStart(6, '0').replace('.', ',');
  return `${min}:${s}`;
}

/** Planilha (CSV com ponto e vírgula, para abrir no Excel em português). */
export function planilha(membros: MembroPainel[], origem: OrigemPainel, agora = Date.now()): string {
  const cab = ['PSN', 'Papel', 'Apoiador', 'Divisão', 'PI', 'Equipamento', 'Corridas', 'Corridas no paddock', 'Corridas do líder',
    'Entrou no grid', 'Presença %', 'DNS', 'Saiu antes', 'DNF/DSQ', 'Posição média', 'Vitórias', 'Pódios', 'Host',
    'Procedentes', 'Confirma (min antes)', 'Dias sem correr', 'No paddock desde'];
  const csv = (v: unknown) => {
    const t = v === null || v === undefined ? '' : String(v);
    return /[;"\n]/.test(t) ? `"${t.replace(/"/g, '""')}"` : t;
  };
  const linhas = membros.map((m) => {
    const n = numerosDe(m, origem);
    const pos = posicaoMedia(n);
    return [m.psn_id, m.papel, m.apoiador ? 'sim' : 'não', m.divisao ?? '', m.pi ?? '', m.equipamento ?? '', n.corridas,
      numerosDe(m, 'priv').corridas, numerosDe(m, 'lid').corridas, n.grid, presenca(n) ?? '', n.dns, n.saiu, n.dnf,
      pos === null ? '' : pos.toFixed(2).replace('.', ','), n.vitorias, n.podios, hostDe(m, origem), m.procedentes,
      m.confirma_min ?? '', diasSemCorrer(m, agora) ?? '', m.entrou_em.slice(0, 10)];
  });
  return [cab, ...linhas].map((l) => l.map(csv).join(';')).join('\n');
}

// ---------------------------------------------------------------------------
// Visão Campeonatos (78.5) e Ritmo por pista (78.6) — etapa 2
// ---------------------------------------------------------------------------

/** Etapa do campeonato para o painel: feita = algum lobby dela com resultado publicado (ou encerrado). */
export interface EtapaPainel { etapa: number; feita: boolean; inicio: string | null; pista: string | null }

export function etapasDoCampeonato(
  total: number,
  lobbies: { etapa: number; lobby: { pista: string; horario_largada: string; estado: string; encerrado_em: string | null } }[],
): EtapaPainel[] {
  return Array.from({ length: total }, (_, i) => {
    const daEtapa = lobbies.filter((l) => l.etapa === i + 1);
    return {
      etapa: i + 1,
      feita: daEtapa.some((l) => l.lobby.estado === 'publicado' || !!l.lobby.encerrado_em),
      inicio: daEtapa.map((l) => l.lobby.horario_largada).sort()[0] ?? null,
      pista: daEtapa[0]?.lobby.pista ?? null,
    };
  });
}

/** Linha da classificação (campeonato_classificacao), só o que o painel usa. */
export interface LinhaCampeonatoPainel {
  grupo: number; posicao: number; piloto_id: string; psn_id: string; pontos: number;
  etapas: Record<string, { pos: number | null; status: string; pts: number }>;
}

/** Célula de uma etapa: posição, DNS, DNF/DSQ, "—" (titular que faltou sem DNS) ou "" (etapa por vir). */
export function celulaEtapa(l: LinhaCampeonatoPainel, e: EtapaPainel): string {
  if (!e.feita) return '';
  const x = l.etapas[String(e.etapa)];
  if (!x) return '—';
  if (x.status === 'FIN' && x.pos) return String(x.pos);
  return x.status;
}

const correuEtapa = (l: LinhaCampeonatoPainel, e: EtapaPainel) => {
  const x = l.etapas[String(e.etapa)];
  return !!x && x.status !== 'DNS';
};

/** Números do alto do campeonato e os alertas. pontosDoPrimeiro = pontos[0] da tabela do campeonato. */
export function resumoCampeonato(
  linhas: LinhaCampeonatoPainel[], etapas: EtapaPainel[], pontosDoPrimeiro: number,
  titulares: { piloto_id: string; psn_id: string }[], membrosAtivos: { piloto_id: string; psn_id: string }[],
) {
  const feitas = etapas.filter((e) => e.feita);
  const tit = new Set(titulares.map((t) => t.piloto_id));
  const linhasTit = linhas.filter((l) => tit.has(l.piloto_id));
  const presentes = linhasTit.reduce((s, l) => s + feitas.filter((e) => correuEtapa(l, e)).length, 0);
  // Titular sem linha na classificação (nunca correu) conta como ausente em todas.
  const vagasPossiveis = titulares.length * feitas.length;
  const grupos = [...new Set(linhas.map((l) => l.grupo))].sort((a, b) => a - b);
  const vantagem = grupos.map((g) => {
    const doGrupo = linhas.filter((l) => l.grupo === g).sort((a, b) => a.posicao - b.posicao);
    return { grupo: g, pontos: doGrupo.length > 1 ? doGrupo[0].pontos - doGrupo[1].pontos : null };
  });
  const comLinha = new Map(linhas.map((l) => [l.piloto_id, l]));
  const faltosos = titulares
    .filter((t) => { const l = comLinha.get(t.piloto_id); return feitas.length - (l ? feitas.filter((e) => correuEtapa(l, e)).length : 0) >= 2; })
    .map((t) => t.psn_id);
  return {
    feitas: feitas.length,
    presenca: vagasPossiveis ? Math.round((100 * presentes) / vagasPossiveis) : null,
    dns: linhas.reduce((s, l) => s + Object.values(l.etapas).filter((x) => x.status === 'DNS').length, 0),
    vantagem,
    emJogo: pontosDoPrimeiro * (etapas.length - feitas.length),
    faltosos,
    foraDoCampeonato: membrosAtivos.filter((m) => !tit.has(m.piloto_id) && !linhas.some((l) => l.piloto_id === m.piloto_id)).map((m) => m.psn_id),
  };
}

/** Uma linha de painel_paddock_ritmo. */
export interface RitmoPainel {
  pista: string; categoria: string | null; piloto_id: string; psn_id: string; avatar_caminho: string | null;
  n: number; media_ms: number; melhor_ms: number;
}

/** Pistas (com a categoria) da mais corrida para a menos, cada uma com os pilotos do mais rápido ao mais lento. */
export function pistasDoRitmo(linhas: RitmoPainel[]) {
  const mapa = new Map<string, { pista: string; categoria: string | null; corridas: number; pilotos: RitmoPainel[] }>();
  for (const l of linhas) {
    const k = `${l.pista}|${l.categoria ?? ''}`;
    const g = mapa.get(k) ?? { pista: l.pista, categoria: l.categoria, corridas: 0, pilotos: [] };
    g.corridas = Math.max(g.corridas, l.n);
    g.pilotos.push(l);
    mapa.set(k, g);
  }
  return [...mapa.values()]
    .map((g) => ({ ...g, pilotos: g.pilotos.slice().sort((a, b) => a.media_ms - b.media_ms || a.psn_id.localeCompare(b.psn_id)) }))
    .sort((a, b) => b.pilotos.length - a.pilotos.length || b.corridas - a.corridas || a.pista.localeCompare(b.pista));
}

/** Corte sugerido em N lobbies (Ouro, Prata…): tamanhos o mais iguais possível, os maiores primeiro. */
export function corteDoRitmo(qtd: number, lobbies: number): number[] {
  const n = Math.max(1, Math.min(lobbies, qtd));
  return Array.from({ length: n }, (_, i) => Math.floor(qtd / n) + (i < qtd % n ? 1 : 0));
}
