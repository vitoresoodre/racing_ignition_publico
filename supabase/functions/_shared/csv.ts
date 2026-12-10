// Leitura do resultado em CSV (especificação, seção 8).
//
// Funções puras, usadas no site para a conferência antes de publicar.
// O servidor (publicar_resultado) valida de novo o que for enviado.

import type { StatusResultado } from './pi.ts';

export interface PilotoDoGrid {
  id: string;
  psnId: string;
  /** Nome que aparece no GT7 (pode ser diferente do ID da PSN e repetir entre contas). */
  nomeGt7?: string | null;
}

export interface LinhaResultado {
  /** null = nome não encontrado entre os pilotos do grid (sem conta). */
  pilotoId: string | null;
  /** Nome final (o ID da PSN do grid quando reconhecido). */
  nome: string;
  /** Como veio no CSV. */
  nomeOriginal: string;
  posicao: number | null;
  status: StatusResultado;
  melhorVoltaMs: number | null;
}

export interface Aviso {
  /** Linha do texto (1 = primeira), quando se aplica. */
  linha: number | null;
  texto: string;
  /** Impede a publicação até ser resolvido. */
  bloqueia: boolean;
}

export interface LeituraCsv {
  linhas: LinhaResultado[];
  avisos: Aviso[];
}

export interface OpcoesCsv {
  competitiva: boolean;
  /** Letras de diferença aceitas para corrigir um nome (parâmetro tolerancia_csv_letras). */
  tolerancia: number;
}

const STATUS_VALIDOS: StatusResultado[] = ['FIN', 'DNF', 'DSQ', 'DNS'];
const COLUNAS_PADRAO = ['posicao', 'piloto', 'status', 'melhor_volta'] as const;
type Coluna = (typeof COLUNAS_PADRAO)[number];

/** Distância de edição (Levenshtein), sem diferenciar maiúsculas/minúsculas. */
export function distancia(a: string, b: string): number {
  const x = a.toLowerCase();
  const y = b.toLowerCase();
  let anterior = Array.from({ length: y.length + 1 }, (_, j) => j);
  for (let i = 1; i <= x.length; i++) {
    const atual = [i];
    for (let j = 1; j <= y.length; j++) {
      const custo = x[i - 1] === y[j - 1] ? 0 : 1;
      atual[j] = Math.min(anterior[j] + 1, atual[j - 1] + 1, anterior[j - 1] + custo);
    }
    anterior = atual;
  }
  return anterior[y.length];
}

/** `m:ss.mmm` com ponto ou vírgula → milissegundos. null se fora do formato. */
export function lerVolta(texto: string): number | null {
  const m = /^(\d{1,2}):([0-5]\d)[.,](\d{1,3})$/.exec(texto.trim());
  if (!m) return null;
  const milesimos = Number(m[3].padEnd(3, '0'));
  return (Number(m[1]) * 60 + Number(m[2])) * 1000 + milesimos;
}

export function formatarVolta(ms: number): string {
  const minutos = Math.floor(ms / 60000);
  const segundos = Math.floor((ms % 60000) / 1000);
  return `${minutos}:${String(segundos).padStart(2, '0')}.${String(ms % 1000).padStart(3, '0')}`;
}

function detectarSeparador(primeiraLinha: string): string {
  if (primeiraLinha.includes(';')) return ';';
  if (primeiraLinha.includes('\t')) return '\t';
  return ',';
}

function normalizarCabecalho(celula: string): string {
  return celula
    .trim()
    .toLowerCase()
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .replace(/\s+/g, '_');
}

/** Se a linha for um cabeçalho reconhecido, devolve a coluna de cada posição. */
function lerCabecalho(celulas: string[]): Coluna[] | null {
  const nomes = celulas.map(normalizarCabecalho);
  if (!nomes.includes('piloto')) return null;
  return nomes.map((n) => (COLUNAS_PADRAO as readonly string[]).includes(n) ? (n as Coluna) : ('' as Coluna));
}

/** Nome para comparar: sem acentos, sem diferenciar maiúsculas, espaços únicos. */
function chaveNome(nome: string): string {
  return nome.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/\s+/g, ' ').trim();
}

/** Nomes pelos quais o piloto é reconhecido no CSV: ID da PSN e nome no GT7. */
function nomesDoPiloto(p: PilotoDoGrid): string[] {
  return p.nomeGt7 ? [p.psnId, p.nomeGt7] : [p.psnId];
}

/** Modelo pré-preenchido com os inscritos ("Copiar modelo com o grid"), pelo nome no GT7. */
export function modeloComGrid(grid: PilotoDoGrid[]): string {
  const linhas = grid.map((p, i) => `${i + 1};${p.nomeGt7 || p.psnId};;`);
  return ['posicao;piloto;status;melhor_volta', ...linhas].join('\n');
}

export function lerCsv(texto: string, grid: PilotoDoGrid[], opcoes: OpcoesCsv): LeituraCsv {
  const avisos: Aviso[] = [];
  const brutas = texto.replace(/^﻿/, '').split(/\r?\n/);
  const comNumero = brutas
    .map((conteudo, i) => ({ conteudo, numero: i + 1 }))
    .filter((l) => l.conteudo.trim() !== '');

  if (comNumero.length === 0) {
    return { linhas: [], avisos: [{ linha: null, texto: 'O CSV está vazio.', bloqueia: true }] };
  }

  const separador = detectarSeparador(comNumero[0].conteudo);
  let colunas: Coluna[] = [...COLUNAS_PADRAO];
  const cabecalho = lerCabecalho(comNumero[0].conteudo.split(separador));
  const dados = cabecalho ? comNumero.slice(1) : comNumero;
  if (cabecalho) colunas = cabecalho;

  const linhas: LinhaResultado[] = [];
  const usados = new Map<string, number>(); // pilotoId → linha do texto
  const posicoesFin = new Map<number, number>(); // posição → linha do texto

  dados.forEach(({ conteudo, numero }, indice) => {
    const celulas = conteudo.split(separador);
    const valor = (coluna: Coluna): string => {
      const i = colunas.indexOf(coluna);
      return i >= 0 ? (celulas[i] ?? '').trim() : '';
    };

    const nomeOriginal = valor('piloto');
    if (!nomeOriginal) {
      avisos.push({ linha: numero, texto: 'Linha sem piloto: ignorada.', bloqueia: false });
      return;
    }

    // Status (vazio = FIN)
    const statusTexto = valor('status').toUpperCase();
    let status: StatusResultado = 'FIN';
    if (statusTexto) {
      if ((STATUS_VALIDOS as string[]).includes(statusTexto)) {
        status = statusTexto as StatusResultado;
      } else {
        avisos.push({ linha: numero, texto: `Status "${valor('status')}" desconhecido. Use FIN, DNF, DSQ ou DNS.`, bloqueia: true });
      }
    }
    if (status === 'DNS' && !opcoes.competitiva) {
      avisos.push({ linha: numero, texto: `${nomeOriginal}: DNS não vale em amistosa.`, bloqueia: false });
    }

    // Posição (ausente = ordem das linhas)
    const posicaoTexto = valor('posicao');
    let posicao: number | null = indice + 1;
    if (posicaoTexto) {
      const n = Number(posicaoTexto.replace(/º|°|\./g, ''));
      if (Number.isInteger(n) && n > 0) {
        posicao = n;
      } else {
        avisos.push({ linha: numero, texto: `Posição "${posicaoTexto}" inválida; usada a ordem da linha (${indice + 1}).`, bloqueia: false });
      }
    }
    if (status === 'DNS') posicao = null;

    // Melhor volta (opcional, só histórico)
    const voltaTexto = valor('melhor_volta');
    let melhorVoltaMs: number | null = null;
    if (voltaTexto) {
      melhorVoltaMs = lerVolta(voltaTexto);
      if (melhorVoltaMs === null) {
        avisos.push({ linha: numero, texto: `Melhor volta "${voltaTexto}" fora do formato m:ss.mmm; ignorada.`, bloqueia: false });
      }
    }

    // Piloto, pelo ID da PSN ou pelo nome no GT7: exato (sem diferenciar maiúsculas
    // nem acentos) → aproximado → fora do grid. Nome que serve para dois pilotos bloqueia.
    const chave = chaveNome(nomeOriginal);
    const exatos = grid.filter((p) => nomesDoPiloto(p).some((n) => chaveNome(n) === chave));
    let piloto: PilotoDoGrid | null = exatos.length === 1 ? exatos[0] : null;
    if (exatos.length > 1) {
      avisos.push({
        linha: numero,
        texto: `"${nomeOriginal}" serve para mais de um piloto (${exatos.map((p) => p.psnId).join(', ')}). Use o ID da PSN.`,
        bloqueia: true,
      });
      return;
    }
    if (!piloto) {
      const candidatos = grid
        .map((p) => ({ p, d: Math.min(...nomesDoPiloto(p).map((n) => distancia(chaveNome(n), chave))) }))
        .filter((c) => c.d <= opcoes.tolerancia)
        .sort((a, b) => a.d - b.d);
      const empatados = candidatos.filter((c) => c.d === candidatos[0]?.d);
      if (empatados.length === 1) {
        piloto = empatados[0].p;
        avisos.push({ linha: numero, texto: `"${nomeOriginal}" corrigido para ${piloto.psnId}.`, bloqueia: false });
      } else {
        avisos.push({
          linha: numero,
          texto: opcoes.competitiva
            ? `"${nomeOriginal}" não está no grid. Em competitiva, corrija o nome para publicar.`
            : `"${nomeOriginal}" não está no grid; entra como piloto sem conta.`,
          bloqueia: opcoes.competitiva,
        });
      }
    }

    if (piloto) {
      const anterior = usados.get(piloto.id);
      if (anterior !== undefined) {
        avisos.push({ linha: numero, texto: `${piloto.psnId} repetido (já está na linha ${anterior}).`, bloqueia: true });
        return;
      }
      usados.set(piloto.id, numero);
    }

    if (status === 'FIN' && posicao !== null) {
      const anterior = posicoesFin.get(posicao);
      if (anterior !== undefined) {
        avisos.push({ linha: numero, texto: `Posição ${posicao} repetida (já está na linha ${anterior}).`, bloqueia: true });
      } else {
        posicoesFin.set(posicao, numero);
      }
    }

    linhas.push({
      pilotoId: piloto?.id ?? null,
      nome: piloto?.psnId ?? nomeOriginal,
      nomeOriginal,
      posicao,
      status,
      melhorVoltaMs,
    });
  });

  // Piloto do grid ausente no CSV entra como DNS (só em competitiva).
  for (const p of grid) {
    if (usados.has(p.id)) continue;
    if (opcoes.competitiva) {
      linhas.push({ pilotoId: p.id, nome: p.psnId, nomeOriginal: p.psnId, posicao: null, status: 'DNS', melhorVoltaMs: null });
      avisos.push({ linha: null, texto: `${p.psnId} não está no CSV: entra como DNS.`, bloqueia: false });
    } else {
      avisos.push({ linha: null, texto: `${p.psnId} não está no CSV: fica fora do resultado.`, bloqueia: false });
    }
  }

  return { linhas, avisos };
}

/** Ordem de exibição: FIN pela posição → DNF → DSQ → DNS. */
export function ordenarResultado(linhas: LinhaResultado[]): LinhaResultado[] {
  const peso = (l: LinhaResultado) =>
    l.status === 'FIN' ? (l.posicao ?? 0) : l.status === 'DNF' ? 1e6 : l.status === 'DSQ' ? 2e6 : 3e6;
  return [...linhas].sort((a, b) => peso(a) - peso(b));
}
