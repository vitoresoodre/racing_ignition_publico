import { describe, expect, it } from 'vitest';
import { mascararDocumento, mascararEmail } from '../supabase/functions/_mercadopago/mascara';

// Registro dos pagamentos (seção 33.7): o que fica guardado do pagador.
describe('mascarar os dados do pagador', () => {
  it('e-mail: 2 primeiras letras e o domínio', () => {
    expect(mascararEmail('vitorsodre@gmail.com')).toBe('vi***@gmail.com');
    expect(mascararEmail('a@b.com')).toBe('a***@b.com');
    expect(mascararEmail('sem-arroba')).toBe('***');
    expect(mascararEmail(null)).toBeNull();
  });

  it('CPF como o Mercado Pago mostra; outro documento, os 4 últimos', () => {
    expect(mascararDocumento('123.456.789-01')).toBe('***.456.789-**');
    expect(mascararDocumento('12345678901')).toBe('***.456.789-**');
    expect(mascararDocumento('12345678000199')).toBe('***0199');
    expect(mascararDocumento('')).toBeNull();
    expect(mascararDocumento(undefined)).toBeNull();
  });
});
