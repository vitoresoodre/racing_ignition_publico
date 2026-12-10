/**
 * Página de apresentação antes do login (seção 64): a parte pura do capacete 3D.
 * A rolagem decide o lado que aparece (pontos-chave por seção) e a velocidade do
 * deslocamento decide a força dos riscos de luz e dos raios. Sem Three.js aqui, para
 * dar para testar (tests/apresentacao.test.ts) e para o resto do app não carregar nada disso.
 */

/** Abaixo desta largura (px): capacete menor e no alto, texto embaixo, menos efeito. */
export const LARGURA_ESTREITA = 720;

/** Pose do capacete: posição (x, y), escala, giro em torno do eixo vertical e inclinação para a frente. */
export interface Pose { x: number; y: number; escala: number; giroY: number; inclinaX: number }

/** Ponto-chave: a pose quando a rolagem está em `progresso` (0 = topo da página, 1 = fim). */
export interface PontoChave extends Pose { progresso: number }

/**
 * Um ponto por seção: abertura de 3/4; Lobbies mostra uma lateral com a raposa; Ranking a
 * outra; Conduta quase de frente; Carta de 3/4; o fechamento de frente, no alto.
 * Nas seções 01 a 04 o capacete fica do lado oposto ao texto, virado para o meio (no protótipo
 * ficava do mesmo lado e o texto cobria o capacete no computador; giro e lado espelhados).
 */
export const PONTOS_CHAVE: readonly PontoChave[] = [
  { progresso: 0, x: 1.05, y: 0.3, escala: 0.82, giroY: -0.55, inclinaX: 0.1 },
  { progresso: 0.2, x: 1.3, y: 0.1, escala: 0.7, giroY: -1.35, inclinaX: 0.05 },
  { progresso: 0.4, x: -1.35, y: 0.1, escala: 0.7, giroY: 1.45, inclinaX: 0.05 },
  { progresso: 0.6, x: 1.3, y: 0.1, escala: 0.7, giroY: -0.25, inclinaX: 0.18 },
  { progresso: 0.8, x: -1.3, y: 0.15, escala: 0.7, giroY: 0.7, inclinaX: 0.08 },
  { progresso: 1, x: 0, y: 0.9, escala: 0.64, giroY: 0, inclinaX: 0.12 },
];

const CAMPOS = ['x', 'y', 'escala', 'giroY', 'inclinaX'] as const;

export function limitar(v: number, min = 0, max = 1): number {
  return Math.min(max, Math.max(min, v));
}

/** Curva suave entre 0 e 1 (começa e termina devagar). */
export function suavizar(t: number): number {
  const u = limitar(t);
  return u * u * (3 - 2 * u);
}

/** Quanto da página já rolou, de 0 a 1. */
export function progressoDaRolagem(rolado: number, alturaPagina: number, alturaJanela: number): number {
  return limitar(rolado / Math.max(1, alturaPagina - alturaJanela));
}

/** Pose para um ponto da rolagem: entre dois pontos-chave, com a curva suave. */
export function poseNaRolagem(progresso: number, chaves: readonly PontoChave[] = PONTOS_CHAVE): Pose {
  const p = limitar(progresso);
  for (let i = 0; i < chaves.length - 1; i++) {
    const a = chaves[i], b = chaves[i + 1];
    if (p <= b.progresso) {
      const t = suavizar((p - a.progresso) / (b.progresso - a.progresso));
      const pose = {} as Pose;
      for (const c of CAMPOS) pose[c] = a[c] + (b[c] - a[c]) * t;
      return pose;
    }
  }
  const { progresso: _, ...ultima } = chaves[chaves.length - 1];
  return ultima;
}

/** No celular, até onde o centro do capacete sobe: com as orelhas, ele fica abaixo do topo da página. */
export const ALTO_MAX_CELULAR = 1.6;

/** No celular, o capacete fica mais perto do centro, no alto e menor (o texto vai embaixo). */
export function poseNaTela(pose: Pose, estreito: boolean): Pose {
  if (!estreito) return pose;
  const escala = pose.escala * 0.6;
  return { ...pose, x: pose.x * 0.3, y: Math.min(pose.y + 1.05, ALTO_MAX_CELULAR - escala * 1.25), escala };
}

/** Aproxima a pose atual da pose alvo (fração `k` por quadro). */
export function aproximarPose(atual: Pose, alvo: Pose, k: number): Pose {
  const nova = {} as Pose;
  for (const c of CAMPOS) nova[c] = atual[c] + (alvo[c] - atual[c]) * k;
  return nova;
}

/** A pose atual já chegou ao alvo (dá para parar de redesenhar). */
export function poseParada(atual: Pose, alvo: Pose, tolerancia = 0.0005): boolean {
  return CAMPOS.every((c) => Math.abs(alvo[c] - atual[c]) < tolerancia);
}

/**
 * Velocidade do capacete num quadro, de 0 a 1: o deslocamento na tela (`desloc`) e o
 * quanto ele girou (`giro`, em radianos).
 */
export function velocidadeDoQuadro(desloc: number, giro: number): number {
  return limitar(desloc * 14 + Math.abs(giro) * 2.5);
}

/** Duração de um quadro a 60 por segundo: as frações por quadro valem para ela. */
export const QUADRO_MS = 1000 / 60;

/**
 * Fração por quadro ajustada ao tempo que passou de fato (`ms`): num aparelho lento, com
 * menos quadros por segundo, o capacete chega ao alvo no mesmo tempo.
 */
export function fracaoNoTempo(fracao: number, ms: number): number {
  return 1 - Math.pow(1 - fracao, limitar(ms, 0, 250) / QUADRO_MS);
}

/** A velocidade sentida sobe rápido e desce devagar (o rastro não some de uma vez). */
export function velocidadeSuave(atual: number, doQuadro: number, ms = QUADRO_MS): number {
  return atual + (doQuadro - atual) * fracaoNoTempo(doQuadro > atual ? 0.25 : 0.06, ms);
}

/** Força dos riscos de luz (0 = parado, sem riscos). */
export function forcaDosRiscos(velocidade: number): number {
  return limitar((velocidade - 0.03) * 1.8);
}

/** Acima desta velocidade aparecem os raios azuis. */
export const VELOCIDADE_DOS_RAIOS = 0.15;

/** Força dos raios azuis (0 abaixo de VELOCIDADE_DOS_RAIOS). */
export function forcaDosRaios(velocidade: number): number {
  return limitar((velocidade - VELOCIDADE_DOS_RAIOS) * 2);
}

/** Comprimento de um risco: cresce com a velocidade. */
export function comprimentoDoRisco(tamanho: number, velocidade: number, escala: number): number {
  return tamanho * (0.35 + velocidade * 2.2) * escala;
}

/** Quanto desenhar: no celular, menos de tudo (geometria, textura, pixels, riscos e raios). */
export function qualidade(estreito: boolean) {
  return estreito
    ? { segmentos: [64, 48] as const, textura: 1024, pixelRatioMax: 1.5, riscos: 16, raios: 2 }
    : { segmentos: [128, 96] as const, textura: 2048, pixelRatioMax: 2, riscos: 30, raios: 4 };
}
