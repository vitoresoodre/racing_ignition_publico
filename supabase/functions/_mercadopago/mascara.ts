// Mascarar os dados do pagador antes de guardar no registro dos pagamentos (seção 33.7).
// Puro: usado pelas Edge Functions e testado em tests/mascara.test.ts.

/** "vitor@gmail.com" → "vi***@gmail.com". */
export function mascararEmail(email?: string | null): string | null {
  if (!email) return null;
  const [nome, dominio] = email.split('@');
  return dominio ? `${nome.slice(0, 2)}***@${dominio}` : '***';
}

/** CPF "12345678901" → "***.456.789-**" (como o Mercado Pago mostra); outro documento, só os 4 últimos. */
export function mascararDocumento(numero?: string | null): string | null {
  const d = (numero ?? '').replace(/\D/g, '');
  if (!d) return null;
  return d.length === 11 ? `***.${d.slice(3, 6)}.${d.slice(6, 9)}-**` : `***${d.slice(-4)}`;
}
