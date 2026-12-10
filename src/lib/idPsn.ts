/** Regras do ID da PSN (as mesmas do banco: `piloto_psn_id_check` e `trocar_id_psn`). */
export function requisitosPsn(id: string): { texto: string; ok: boolean }[] {
  return [
    { texto: 'De 3 a 16 caracteres', ok: id.length >= 3 && id.length <= 16 },
    { texto: 'Começa com uma letra', ok: /^[A-Za-z]/.test(id) },
    { texto: 'Só letras, números, - e _ (sem espaço)', ok: id.length > 0 && /^[A-Za-z0-9_-]*$/.test(id) },
  ];
}
