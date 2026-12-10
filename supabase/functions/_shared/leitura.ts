// Leitura do print do resultado por IA (especificação, seção 20.2).
//
// Funções puras: a Edge Function ler-print usa o prompt e a extração da resposta;
// o site monta um rascunho linha a linha, reconhecendo cada nome pela mesma regra
// do CSV (lerCsv), e o host ajusta o que a IA não decidiu ("Correndo…") antes de publicar.

import { lerCsv, type Aviso, type LeituraCsv, type LinhaResultado, type OpcoesCsv, type PilotoDoGrid } from './csv.ts';
import type { StatusResultado } from './pi.ts';

/** Instrução enviada ao modelo de visão junto com o(s) print(s). */
export const PROMPT_LEITURA = `Esta é a tela de resultado de uma corrida online do Gran Turismo 7.
Se houver mais de uma imagem, são partes da mesma tabela, em ordem.
Leia TODAS as linhas da tabela, de cima para baixo, e responda SOMENTE com JSON, sem texto antes ou depois:
{"linhas":[{"posicao":1,"piloto":"nome exatamente como aparece","tempo":"texto da coluna de tempo","status":"FIN"}]}
Regras:
- "piloto": copie o nome do piloto letra por letra (maiúsculas, pontos, hífens, sublinhados, espaços). Não confunda com o nome do carro.
- "tempo": copie o texto da coluna de tempo como aparece (ex.: "49:25.182", "+13.380", "+1 volta", "Correndo...", "DNF"). Vazio se não houver.
- "status": "FIN" se tem tempo, diferença ou voltas a menos; "DNF" se aparece DNF ou abandono; "DSQ" se aparece desclassificado; "CORRENDO" se ainda está correndo; "?" se não der para saber.
- Se houver coluna de melhor volta, inclua "melhor_volta" (ex.: "2:17.904").`;

/** A mesma instrução para a tela de resultado do F1 25 (seção 62): o mesmo JSON de volta. */
export const PROMPT_LEITURA_F1 = `Esta é a tela de resultado de uma corrida online do F1 25 (EA Sports F1).
Se houver mais de uma imagem, são partes da mesma tabela, em ordem.
Leia TODAS as linhas da tabela, de cima para baixo, e responda SOMENTE com JSON, sem texto antes ou depois:
{"linhas":[{"posicao":1,"piloto":"nome exatamente como aparece","tempo":"texto da coluna de tempo","status":"FIN"}]}
Regras:
- "piloto": copie o nome do piloto letra por letra (maiúsculas, pontos, hífens, sublinhados, espaços). Não confunda com o nome da equipe (McLaren, Ferrari, Red Bull Racing...).
- "tempo": copie o texto da coluna de tempo total ou diferença como aparece (ex.: "1:24:05.182", "+13.380", "+1 volta", "+1 Lap", "DNF"). Vazio se não houver.
- "status": "FIN" se tem tempo, diferença ou voltas a menos; "DNF" se aparece DNF ou abandono; "DSQ" se aparece DSQ ou desclassificado; "?" se não der para saber.
- Se houver coluna de melhor volta, inclua "melhor_volta" (ex.: "1:27.904"). Ignore as colunas de pontos, paradas e pneus.`;

/** Uma linha como a IA devolveu, já limpa. */
export interface LinhaLida {
  posicao: number | null;
  piloto: string;
  status: 'FIN' | 'DNF' | 'DSQ' | 'INCERTO';
  melhorVolta: string | null;
}

/**
 * Tira o JSON da resposta do modelo (aceita cercas ```json e texto em volta) e
 * devolve as linhas limpas. Lança erro com mensagem para o host se não der.
 */
export function extrairLinhas(resposta: unknown): LinhaLida[] {
  let dados: unknown = resposta;
  if (typeof resposta === 'string') {
    const texto = resposta.replace(/```(?:json)?/gi, '').trim();
    const inicio = texto.search(/[[{]/);
    const fim = Math.max(texto.lastIndexOf('}'), texto.lastIndexOf(']'));
    if (inicio < 0 || fim < inicio) throw new Error('A leitura não devolveu uma tabela.');
    try {
      dados = JSON.parse(texto.slice(inicio, fim + 1));
    } catch {
      throw new Error('A leitura devolveu uma tabela incompleta.');
    }
  }
  const lista = Array.isArray(dados) ? dados : (dados as { linhas?: unknown })?.linhas;
  if (!Array.isArray(lista)) throw new Error('A leitura não devolveu uma tabela.');

  const linhas: LinhaLida[] = [];
  for (const item of lista) {
    if (!item || typeof item !== 'object') continue;
    const o = item as Record<string, unknown>;
    // Nome sem separadores do CSV nem quebras de linha.
    const piloto = String(o.piloto ?? o.nome ?? '').replace(/[;,\t\r\n]+/g, ' ').replace(/\s+/g, ' ').trim();
    if (!piloto) continue;
    const n = Number(String(o.posicao ?? '').replace(/º|°|\./g, ''));
    const tempo = String(o.tempo ?? '').trim();
    const volta = String(o.melhor_volta ?? '').trim();
    linhas.push({
      posicao: Number.isInteger(n) && n > 0 ? n : null,
      piloto,
      status: statusDaLinha(String(o.status ?? ''), tempo),
      melhorVolta: /^\d+:\d{2}[.,]\d{1,3}$/.test(volta) ? volta : null,
    });
  }
  if (linhas.length === 0) throw new Error('A leitura não encontrou nenhum piloto no print.');
  return linhas;
}

function statusDaLinha(status: string, tempo: string): LinhaLida['status'] {
  const s = status.trim().toUpperCase();
  const t = tempo.trim().toUpperCase();
  if (s === 'DSQ' || /DESCLASS|\bDSQ\b|\bDQ\b/.test(t)) return 'DSQ';
  if (s === 'DNF' || /\bDNF\b|ABANDON/.test(t)) return 'DNF';
  if (s === 'CORRENDO' || s === '?' || /CORRENDO|RACING/.test(t)) return 'INCERTO';
  if (s === 'FIN' || /\d/.test(t)) return 'FIN';
  return 'INCERTO';
}

/** Uma linha do rascunho, na ordem do print, para o host conferir e ajustar. */
export interface LinhaRascunho {
  /** Nome como a IA leu. */
  nomeLido: string;
  /** Piloto do grid reconhecido (null = não reconhecido ou ambíguo). */
  pilotoId: string | null;
  /** null = a IA não decidiu ("Correndo…"): o host escolhe. */
  status: StatusResultado | null;
  melhorVoltaMs: number | null;
  /** Aviso do reconhecimento (correção de letras, ambíguo, fora do grid). */
  aviso: string | null;
}

/**
 * Rascunho a partir da resposta da IA, uma linha por piloto lido, na ordem de
 * chegada. Cada nome passa pela mesma regra do CSV (seção 8): nome no GT7 ou ID
 * da PSN, até `tolerancia` letras de diferença, nome que serve para dois bloqueia.
 */
export function rascunhoDoPrint(resposta: unknown, grid: PilotoDoGrid[], opcoes: OpcoesCsv): LinhaRascunho[] {
  const lidas = extrairLinhas(resposta)
    .map((l, i) => ({ l, ordem: l.posicao ?? i + 1, i }))
    .sort((a, b) => a.ordem - b.ordem || a.i - b.i)
    .map((x) => x.l);
  return lidas.map((l) => {
    // Uma linha de CSV por vez: mesma validação, sem os DNS automáticos.
    const r = lerCsv(`1;${l.piloto};;${l.melhorVolta ?? ''}`, grid, { ...opcoes, competitiva: true });
    // Só a linha do próprio nome (o lerCsv acrescenta os DNS do grid depois dela).
    const linha = r.linhas.find((x) => x.nomeOriginal === l.piloto && x.status !== 'DNS');
    const avisoNome = r.avisos.find((a) => a.linha === 1 && !/^Melhor volta/.test(a.texto));
    return {
      nomeLido: l.piloto,
      pilotoId: linha?.pilotoId ?? null,
      status: l.status === 'INCERTO' ? null : l.status,
      melhorVoltaMs: linha?.melhorVoltaMs ?? null,
      aviso: avisoNome?.texto ?? null,
    };
  });
}

/** Pilotos do grid que não estão em nenhuma linha do rascunho (não encontrados no print). */
export function ausentesDoRascunho(rascunho: LinhaRascunho[], grid: PilotoDoGrid[]): PilotoDoGrid[] {
  const usados = new Set(rascunho.map((r) => r.pilotoId).filter(Boolean));
  return grid.filter((g) => !usados.has(g.id));
}

/**
 * Resultado final do rascunho (depois dos ajustes do host), no mesmo formato da
 * leitura do CSV: posições pela ordem (DNS sem posição), e o que falta resolver
 * bloqueia a publicação. Diferente do CSV, piloto do grid que não foi encontrado
 * no print não vira DNS sozinho: o host inclui na ordem ou marca DNS (seção 20.2).
 * Na amistosa, linha com DNS fica fora do resultado.
 * `semConta`: na amistosa, linhas não reconhecidas que entram como piloto sem conta.
 * `foraDoLobby`: nome do print que não estava no lobby; fica fora do resultado e do PI.
 */
export function resultadoDoRascunho(
  rascunho: (LinhaRascunho & { semConta?: boolean; foraDoLobby?: boolean })[],
  grid: PilotoDoGrid[],
  opcoes: OpcoesCsv,
): LeituraCsv {
  const linhas: LinhaResultado[] = [];
  const avisos: Aviso[] = [];
  const usados = new Map<string, number>();
  let posicao = 0;

  rascunho.forEach((r, i) => {
    const numero = i + 1;
    if (r.foraDoLobby) return;
    const piloto = grid.find((g) => g.id === r.pilotoId);
    if (!piloto && !(r.semConta && !opcoes.competitiva)) {
      avisos.push({ linha: numero, texto: `"${r.nomeLido}": escolha quem é o piloto.`, bloqueia: true });
      return;
    }
    if (piloto) {
      const anterior = usados.get(piloto.id);
      if (anterior !== undefined) {
        avisos.push({ linha: numero, texto: `${piloto.psnId} repetido (já está na linha ${anterior}).`, bloqueia: true });
        return;
      }
      usados.set(piloto.id, numero);
    }
    if (r.status === null) {
      avisos.push({ linha: numero, texto: `${piloto?.psnId ?? r.nomeLido} ainda aparecia correndo no print: escolha FIN ou DNF.`, bloqueia: true });
    }
    const status = r.status ?? 'FIN';
    if (status === 'DNS' && !opcoes.competitiva) return;
    linhas.push({
      pilotoId: piloto?.id ?? null,
      nome: piloto?.psnId ?? r.nomeLido,
      nomeOriginal: r.nomeLido,
      posicao: status === 'DNS' ? null : ++posicao,
      status,
      melhorVoltaMs: r.melhorVoltaMs,
    });
  });

  for (const p of ausentesDoRascunho(rascunho, grid)) {
    avisos.push({
      linha: null,
      texto: opcoes.competitiva
        ? `${p.psnId} está no grid, mas não foi encontrado no print: inclua na ordem ou marque como DNS.`
        : `${p.psnId} está no grid, mas não foi encontrado no print: inclua na ordem ou deixe de fora.`,
      bloqueia: true,
    });
  }
  return { linhas, avisos };
}

// ---------------------------------------------------------------------------
// Print da classificação (seção 46.1a): a IA lê a ordem de largada
// ---------------------------------------------------------------------------

/** Instrução para o print da tela de classificação (o grid de largada). */
export const PROMPT_CLASSIFICACAO = `Esta é a tela de classificação (grid de largada) de uma corrida online do Gran Turismo 7.
Se houver mais de uma imagem, são partes da mesma tabela, em ordem.
Leia TODAS as linhas da tabela, de cima para baixo, e responda SOMENTE com JSON, sem texto antes ou depois:
{"linhas":[{"posicao":1,"piloto":"nome exatamente como aparece","melhor_volta":"1:35.123"}]}
Regras:
- "posicao": a posição no grid de largada, como aparece na tabela.
- "piloto": copie o nome do piloto letra por letra (maiúsculas, pontos, hífens, sublinhados, espaços). Não confunda com o nome do carro.
- "melhor_volta": o tempo de volta da classificação desse piloto, no formato minutos:segundos.milésimos (ex.: "1:35.123"). Se a linha mostra só a diferença para o primeiro (ex.: "+0.412") ou não tem tempo, deixe vazio.`;

/** Grid de largada lido do print, para o host conferir e arrastar o que faltar. */
export interface LargadaLida {
  /** Pilotos do lobby reconhecidos, na ordem de largada do print. */
  ordem: string[];
  /** Nomes do print que não deu para ligar a ninguém do lobby (não reconhecidos, ambíguos ou repetidos). */
  naoReconhecidos: string[];
  /** Tempo do 1º do grid, quando o print traz. */
  tempoPoleMs: number | null;
}

/**
 * Ordem de largada a partir da resposta da IA. Cada nome passa pela mesma regra do
 * print do resultado; o que não for reconhecido fica de fora (o host arrasta na mão).
 */
export function largadaDoPrint(resposta: unknown, grid: PilotoDoGrid[], opcoes: OpcoesCsv): LargadaLida {
  const rascunho = rascunhoDoPrint(resposta, grid, opcoes);
  const ordem: string[] = [];
  const naoReconhecidos: string[] = [];
  for (const l of rascunho) {
    if (l.pilotoId && !ordem.includes(l.pilotoId)) ordem.push(l.pilotoId);
    else naoReconhecidos.push(l.nomeLido);
  }
  const primeiro = rascunho[0];
  return {
    ordem,
    naoReconhecidos,
    tempoPoleMs: primeiro?.pilotoId && primeiro.pilotoId === ordem[0] ? primeiro.melhorVoltaMs : null,
  };
}
