import type { Requisito } from '../componentes/Senha';

// Nome do piloto no GT7 (o que aparece na tela de resultado do jogo).
// Mesmas regras do banco (definir_nome_gt7): até 30 caracteres, sem ; nem vírgula.

export const NOME_GT7_MAX = 30;

/** Espaços repetidos viram um; pontas aparadas. */
export function normalizarNomeGt7(nome: string): string {
  return nome.replace(/\s+/g, ' ').trim();
}

export function requisitosNomeGt7(nome: string): Requisito[] {
  const n = normalizarNomeGt7(nome);
  return [
    { texto: `De 1 a ${NOME_GT7_MAX} caracteres`, ok: n.length >= 1 && n.length <= NOME_GT7_MAX },
    { texto: 'Sem ponto e vírgula nem vírgula', ok: n.length > 0 && !/[;,]/.test(n) },
  ];
}
