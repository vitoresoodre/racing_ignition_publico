/**
 * Nota da carta (seção 51.2): as regras, puras, nas mesmas contas da função `nota_carta` do banco
 * (que é quem calcula o que a carta mostra). Servem de referência e de casos de teste.
 * Cada pilar vai de 40 a 99; a nota é a média ponderada, também de 40 a 99.
 */

/** Parâmetros da nota (tabela `parametros`, chaves `nota_*`); os valores de 16/10. */
export interface ParametrosNota {
  pesoPosicao: number;
  pesoVelocidade: number;
  pesoSeguranca: number;
  pesoExperiencia: number;
  minima: number;
  maxima: number;
  velocidadeVoltasMin: number;
  velocidadeCorridasMin: number;
  velocidadeTetoPct: number;
  velocidadeNeutra: number;
  segurancaDnf: number;
  segurancaIncidente: number;
  segurancaCorridasMin: number;
  expCorridas: number;
  expCategorias: number;
  expPistas: number;
  expPesoCorridas: number;
  expPesoCategorias: number;
  expPesoPistas: number;
}

export const PARAMETROS_NOTA: ParametrosNota = {
  pesoPosicao: 40, pesoVelocidade: 30, pesoSeguranca: 20, pesoExperiencia: 10,
  minima: 40, maxima: 99,
  velocidadeVoltasMin: 3, velocidadeCorridasMin: 3, velocidadeTetoPct: 15, velocidadeNeutra: 70,
  segurancaDnf: 15, segurancaIncidente: 25, segurancaCorridasMin: 10,
  expCorridas: 50, expCategorias: 5, expPistas: 15,
  expPesoCorridas: 40, expPesoCategorias: 30, expPesoPistas: 30,
};

/**
 * Percentil do piloto no grupo (os outros do ranking): (outros abaixo + metade dos empatados) ÷ outros.
 * `melhorEMaior` diz o sentido (PI: maior é melhor; distância da volta: menor é melhor). Sem outros, 0,5.
 */
export function percentil(valor: number, outros: number[], melhorEMaior = true): number {
  if (outros.length === 0) return 0.5;
  const abaixo = outros.filter((o) => (melhorEMaior ? o < valor : o > valor)).length;
  const empatados = outros.filter((o) => o === valor).length;
  return (abaixo + 0.5 * empatados) / outros.length;
}

/** Pilar a partir de uma fração de 0 a 1: 40 + 59 × fração. */
export function pilarDaFracao(fracao: number, p: ParametrosNota = PARAMETROS_NOTA): number {
  return p.minima + (p.maxima - p.minima) * Math.min(1, Math.max(0, fracao));
}

/** Distância (%) da melhor volta do piloto até a melhor volta da corrida, com teto. */
export function distanciaDaVolta(voltaMs: number, melhorMs: number, p: ParametrosNota = PARAMETROS_NOTA): number {
  return Math.min(p.velocidadeTetoPct, (100 * (voltaMs - melhorMs)) / melhorMs);
}

/** Velocidade: com menos corridas com volta que o mínimo, o valor neutro; senão, o percentil da distância média. */
export function pilarVelocidade(distanciaMedia: number | null, corridasComVolta: number, outros: number[],
                                p: ParametrosNota = PARAMETROS_NOTA): number {
  if (distanciaMedia === null || corridasComVolta < p.velocidadeCorridasMin) return p.velocidadeNeutra;
  return pilarDaFracao(percentil(distanciaMedia, outros, false), p);
}

/** Segurança: escala fixa; perde por DNF/DSQ e por incidente procedente a cada 10 corridas (piso de corridas no divisor). */
export function pilarSeguranca(corridas: number, dnfDsq: number, incidentes: number,
                               p: ParametrosNota = PARAMETROS_NOTA): number {
  const base = Math.max(corridas, p.segurancaCorridasMin);
  return Math.max(p.minima, p.maxima - (p.segurancaDnf * 10 * dnfDsq) / base - (p.segurancaIncidente * 10 * incidentes) / base);
}

/** Experiência: corridas, categorias e pistas, cada parte com teto 1. */
export function pilarExperiencia(corridas: number, categorias: number, pistas: number,
                                 p: ParametrosNota = PARAMETROS_NOTA): number {
  const soma = p.expPesoCorridas * Math.min(1, corridas / p.expCorridas)
    + p.expPesoCategorias * Math.min(1, categorias / p.expCategorias)
    + p.expPesoPistas * Math.min(1, pistas / p.expPistas);
  return pilarDaFracao(soma / (p.expPesoCorridas + p.expPesoCategorias + p.expPesoPistas), p);
}

/** A nota: média ponderada dos 4 pilares (sem arredondar), arredondada no fim. */
export function notaPonderada(pilares: { posicao: number; velocidade: number; seguranca: number; experiencia: number },
                              p: ParametrosNota = PARAMETROS_NOTA): number {
  const pesos = p.pesoPosicao + p.pesoVelocidade + p.pesoSeguranca + p.pesoExperiencia;
  return Math.round((p.pesoPosicao * pilares.posicao + p.pesoVelocidade * pilares.velocidade
    + p.pesoSeguranca * pilares.seguranca + p.pesoExperiencia * pilares.experiencia) / pesos);
}
