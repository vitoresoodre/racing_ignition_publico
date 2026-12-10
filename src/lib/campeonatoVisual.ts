/**
 * Visual próprio de um campeonato nos lobbies das etapas (seção 38.15): contorno em neon no cartão da
 * lista e na página do lobby, para quem vê de fora saber que é do campeonato. O nome vai fixo aqui
 * porque quem não é do paddock não lê o campeonato.
 */
export interface VisualCampeonato {
  classe: string;
  nome: string;
}

const VISUAIS: Record<string, VisualCampeonato> = {
  // Copa GOJIRA (Judite racing team): neon verde, dourado e laranja.
  '785d7e23-ba86-427a-a094-e99d9ebcb3e3': { classe: 'cp-neon-gojira', nome: 'Copa GOJIRA' },
};

export const visualDoCampeonato = (id: string | null | undefined): VisualCampeonato | null => (id ? VISUAIS[id] ?? null : null);

/** Aviso para quem não é titular e quer entrar numa etapa: a inscrição é pelo paddock. */
export function avisoForaDoCampeonato(nome: string | null | undefined, reserva: boolean): string {
  const qual = nome ? `da ${nome}` : 'de um campeonato';
  return reserva
    ? `Este lobby é uma etapa ${qual}. Você está na reserva: se abrir uma vaga, você entra no grid de todas as etapas.`
    : `Este lobby é uma etapa ${qual}: só os inscritos correm. Inscreva-se pelo paddock e você já entra no grid de todas as etapas.`;
}
