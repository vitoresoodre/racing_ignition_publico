/**
 * Regras puras do incidente de corrida (seção 26), sem acesso ao banco: nomes, formato e
 * conferência do vídeo. Testadas em `tests/incidentes.test.ts`; o resto fica em `incidentes.ts`.
 */
export type TipoIncidente = 'batida_intencional' | 'empurrao' | 'corte' | 'bloqueio' | 'regra_host' | 'antidesportiva' | 'outro';
export type EstadoIncidente = 'aberto' | 'incidente_corrida' | 'advertencia' | 'penalidade' | 'dsq';

export interface Incidente {
  id: string;
  lobby_id: string;
  autor_id: string;
  apontado_id: string;
  tipo: TipoIncidente;
  volta: string | null;
  descricao: string;
  prova_caminho: string;
  prova_apagada_em: string | null;
  criada_em: string;
  estado: EstadoIncidente;
  /** Penalidade (seção 26.9): posições perdidas ou pontos de PI tirados (um dos dois). */
  posicoes: number | null;
  pontos_pi: number | null;
  decidido_por: string | null;
  decidido_em: string | null;
  resposta: string | null;
  /** Como saiu a decisão (seção 26.13): comissário sozinho (antes de 31/10), administrador ou votação. */
  decisao_origem?: 'comissario' | 'administrador' | 'votacao' | null;
}

/** Um voto da votação do incidente (seção 26.13); `votante` vem vazio para os pilotos. */
export interface VotoIncidente {
  votante: string | null;
  decisao: Exclude<EstadoIncidente, 'aberto'>;
  posicoes: number | null;
  pontos_pi: number | null;
  /** Tabela padrão de punições (seção 26.14): o nível escolhido e como chegou na punição. */
  nivel?: string | null;
  explicacao?: string | null;
  justificativa: string;
}

/** O que `incidente_votacao` devolve: placar, se eu posso votar e os votos que eu posso ver. */
export interface VotacaoIncidente {
  aptos: number;
  maioria: number;
  votos: number;
  a_favor: number;
  contra: number;
  eu_votei: boolean;
  posso_votar: boolean;
  prazo: string;
  erro: string | null;
  origem: Incidente['decisao_origem'];
  lista: VotoIncidente[];
}

/** O voto por extenso: "Procedente: perde 2 posições", "Improcedente (incidente de corrida)". */
export function textoDoVoto(v: Pick<VotoIncidente, 'decisao' | 'posicoes' | 'pontos_pi'>): string {
  return textoDaDecisao({ estado: v.decisao, posicoes: v.posicoes, pontos_pi: v.pontos_pi });
}

/** O placar da votação: "Procedente por 3 a 1", "Improcedente por 2 a 0". */
export function textoDoPlacar(v: Pick<VotacaoIncidente, 'a_favor' | 'contra'>): string {
  const procede = v.a_favor > v.contra;
  return `${procede ? 'Procedente' : 'Improcedente'} por ${Math.max(v.a_favor, v.contra)} a ${Math.min(v.a_favor, v.contra)}`;
}

export const NOME_TIPO_INCIDENTE: Record<TipoIncidente, string> = {
  batida_intencional: 'Batida intencional',
  empurrao: 'Empurrão para fora',
  corte: 'Corte de pista',
  bloqueio: 'Bloqueio perigoso',
  regra_host: 'Regra do host desrespeitada',
  antidesportiva: 'Conduta antidesportiva',
  outro: 'Outro',
};

export const NOME_ESTADO_INCIDENTE: Record<EstadoIncidente, string> = {
  aberto: 'Aguardando o comissário',
  incidente_corrida: 'Improcedente (incidente de corrida)',
  advertencia: 'Procedente: advertência',
  penalidade: 'Procedente: penalidade',
  dsq: 'Procedente: DSQ',
};

/** Decisões com culpa do apontado (contam na ficha; não gastam a cota de quem abriu). */
export const COM_CULPA: EstadoIncidente[] = ['advertencia', 'penalidade', 'dsq'];

/**
 * Punição de um incidente procedente (seção 26.9), escolhida livremente pelo comissário:
 * só advertência, pontos de PI, posições ou DSQ. Todas contam como "com culpa".
 */
export type Punicao = 'advertencia' | 'pontos' | 'posicoes' | 'dsq';

export const NOME_PUNICAO: Record<Punicao, string> = {
  advertencia: 'Só advertência',
  pontos: 'Perde pontos de PI',
  posicoes: 'Perde posições',
  dsq: 'DSQ',
};

/** Argumentos de `decidir_incidente` para a escolha do comissário; null = falta o valor. */
export function argumentosDaDecisao(procedente: boolean, punicao: Punicao, valor: string):
  { p_decisao: EstadoIncidente; p_posicoes?: number; p_pontos?: number } | null {
  if (!procedente) return { p_decisao: 'incidente_corrida' };
  if (punicao === 'advertencia') return { p_decisao: 'advertencia' };
  if (punicao === 'dsq') return { p_decisao: 'dsq' };
  const n = Number(valor.replace(',', '.'));
  if (!Number.isFinite(n) || n <= 0) return null;
  if (punicao === 'posicoes') return Number.isInteger(n) ? { p_decisao: 'penalidade', p_posicoes: n } : null;
  return { p_decisao: 'penalidade', p_pontos: Math.round(n * 100) / 100 };
}

/** A decisão por extenso: "Procedente: perde 2 posições", "Procedente: perde 5 PI". */
export function textoDaDecisao(k: Pick<Incidente, 'estado' | 'posicoes' | 'pontos_pi'>): string {
  if (k.estado !== 'penalidade') return NOME_ESTADO_INCIDENTE[k.estado];
  if (k.posicoes) return `Procedente: perde ${k.posicoes} ${k.posicoes === 1 ? 'posição' : 'posições'}`;
  if (k.pontos_pi) return `Procedente: perde ${String(Number(k.pontos_pi)).replace('.', ',')} PI`;
  return NOME_ESTADO_INCIDENTE.penalidade;
}

/** E-mail do recurso contra punição (seção 26.2a). */
export const EMAIL_RECURSO = 'ignitionracing769@gmail.com';

/** Limite do espaço no Storage (20 MB, decidido em 15/10). */
export const VIDEO_TAMANHO_MAX = 20 * 1024 * 1024;

/** Extensão aceita pelo banco a partir do tipo do arquivo (ou do nome, quando o aparelho não diz o tipo). */
export function extensaoDoVideo(tipo: string, nome: string): 'mp4' | 'webm' | 'mov' | null {
  const t = tipo.toLowerCase();
  if (t === 'video/mp4') return 'mp4';
  if (t === 'video/webm') return 'webm';
  if (t === 'video/quicktime') return 'mov';
  if (t && t.startsWith('video/')) return null;
  const ext = nome.toLowerCase().split('.').pop();
  return ext === 'mp4' || ext === 'webm' || ext === 'mov' ? ext : null;
}

/** Cabeçalho de uma caixa do MP4/MOV: tipo e tamanho declarado (0 = vai até o fim do arquivo). */
export type CaixaMp4 = { tipo: string; tamanho: number };

/**
 * Confere se o MP4/MOV está inteiro pelas caixas do primeiro nível, lidas em ordem desde o começo:
 * nenhuma pode passar do fim do arquivo e o índice (`moov`) tem de existir. Download interrompido
 * deixa o arquivo sem o fim e sem o índice, e nenhum aparelho toca (incidente de 21/10). Não
 * depende do codec, então não barra o vídeo bom que o navegador do piloto não sabe abrir.
 */
export function mp4Inteiro(caixas: CaixaMp4[], tamanhoArquivo: number): boolean {
  let pos = 0;
  let temIndice = false;
  for (const c of caixas) {
    if (c.tipo === 'moov') temIndice = true;
    if (c.tamanho === 0) return temIndice || c.tipo === 'moov';
    if (c.tamanho < 8 || pos + c.tamanho > tamanhoArquivo) return false;
    pos += c.tamanho;
  }
  return temIndice;
}

/**
 * Confere o vídeo antes de enviar: formato, se está inteiro, tamanho e duração (até `maxSegundos`,
 * com meio segundo de folga). Se o aparelho não consegue ler a duração (formato que o navegador não
 * abre), deixa passar: o tamanho continua limitado pelo Storage.
 */
export function problemaDoVideo(
  v: { ext: string | null; tamanho: number; duracao: number | null; inteiro?: boolean }, maxSegundos: number,
): string | null {
  if (!v.ext) return 'Envie o vídeo em MP4, WebM ou MOV.';
  if (v.inteiro === false) return 'Este vídeo está incompleto (faltou o fim do arquivo, comum quando o download para no meio). Baixe de novo e escolha outra vez.';
  if (v.tamanho > VIDEO_TAMANHO_MAX) return 'O vídeo passa de 20 MB. Corte para até 10 segundos ou baixe em qualidade menor.';
  if (v.duracao !== null && v.duracao > maxSegundos + 0.5) return `Corte o vídeo para até ${maxSegundos} segundos.`;
  return null;
}


/**
 * O vídeo precisa passar pelo corte antes de enviar (seção 26.8c): duração lida e acima do máximo
 * (com meio segundo de folga), ou acima de 20 MB com a duração lida.
 */
export function precisaCortar(v: { tamanho: number; duracao: number | null }, maxSegundos: number): boolean {
  if (v.duracao === null) return false;
  return v.duracao > maxSegundos + 0.5 || v.tamanho > VIDEO_TAMANHO_MAX;
}

/** Trecho do corte: começa em `inicio` (limitado ao vídeo) e dura até `maxSegundos`. */
export function trechoDoCorte(duracao: number, inicio: number, maxSegundos: number): { inicio: number; fim: number } {
  const ultimo = Math.max(0, duracao - maxSegundos);
  const i = Math.min(Math.max(0, inicio), ultimo);
  return { inicio: i, fim: Math.min(duracao, i + maxSegundos) };
}

/**
 * Taxa do vídeo (bits por segundo) para o trecho caber nos 20 MB quando é preciso recodificar:
 * 60% do espaço para o vídeo (o resto para o áudio e a folga do codificador), entre 1 e 6 Mbps.
 */
export function taxaParaCaber(segundos: number): number {
  const bits = VIDEO_TAMANHO_MAX * 8 * 0.6;
  return Math.round(Math.min(6_000_000, Math.max(1_000_000, bits / Math.max(1, segundos))));
}

/** Tempo no formato 0:07 / 1:23. */
export function tempoCurto(segundos: number): string {
  const s = Math.max(0, Math.floor(segundos));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
}
