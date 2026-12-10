// Exposição das pinturas (seção 79): regras puras, sem o banco (testadas em tests/pinturas.test.ts).

/**
 * Ordem dos stories durante a votação: sorteada, mas fixa para cada piloto (a mesma a cada vez que abre),
 * para a primeira pintura não levar vantagem. Fechada a votação, vale a ordem do placar.
 */
export function ordemDoPiloto<T extends { piloto_id: string }>(lista: T[], semente: string): T[] {
  const nota = (id: string) => {
    let h = 2166136261;
    for (const c of semente + id) h = Math.imul(h ^ c.charCodeAt(0), 16777619);
    return h >>> 0;
  };
  return [...lista].sort((a, b) => nota(a.piloto_id) - nota(b.piloto_id));
}
