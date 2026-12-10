/**
 * Ficha de conduta (seções 26.3 e 26.10): faixa pelos incidentes procedentes ÷ corridas nos últimos
 * 60 dias, calculada no banco (`ficha_conduta`). Aqui só os nomes e o texto. Testada em
 * `tests/conduta.test.ts`.
 */

export type FaixaConduta = 'poucas' | 'limpo' | 'bom' | 'atencao' | 'risco';

/** Suspensão de competitivas em vigor (seção 26.11). */
export type SuspensaoEmVigor = { id: string; fim: string; motivo: string; automatica: boolean };

/** O que o banco devolve: completo para o próprio piloto e os comissários; os outros só o selo. */
export type FichaConduta =
  | { completo: true; faixa: FaixaConduta; corridas: number; com_culpa: number; indice: number | null;
      janela_dias: number; min_corridas: number; piloto_limpo: boolean; suspensao?: SuspensaoEmVigor | null }
  | { completo: false; piloto_limpo: boolean };

export const NOME_FAIXA: Record<FaixaConduta, string> = {
  poucas: 'Poucas corridas',
  limpo: 'Limpo',
  bom: 'Bom',
  atencao: 'Atenção',
  risco: 'Risco',
};

const plural = (n: number, um: string, varios: string) => `${n} ${n === 1 ? um : varios}`;

/** "1 incidente procedente em 12 corridas nos últimos 60 dias (8,3%)." */
export function textoDaFicha(f: Extract<FichaConduta, { completo: true }>): string {
  if (f.faixa === 'poucas') {
    return `${plural(f.corridas, 'corrida', 'corridas')} nos últimos ${f.janela_dias} dias; a faixa aparece a partir de ${f.min_corridas}.`;
  }
  const indice = f.com_culpa > 0 && f.indice !== null ? ` (${String(f.indice).replace('.', ',')}%)` : '';
  return `${plural(f.com_culpa, 'incidente procedente', 'incidentes procedentes')} em ${plural(f.corridas, 'corrida', 'corridas')} nos últimos ${f.janela_dias} dias${indice}.`;
}
