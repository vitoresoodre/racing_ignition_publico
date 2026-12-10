import { describe, expect, it } from 'vitest';
import { copaGojiraHoje } from '../src/componentes/CartaoCopaGojira';

const t = (s: string) => new Date(s).getTime();

describe('Copa GOJIRA no Início', () => {
  it('só aparece nos dias de etapa (dia de Brasília)', () => {
    expect(copaGojiraHoje(t('2026-11-14T02:59:00Z'))).toBeNull(); // 13/11 23:59 em Brasília
    expect(copaGojiraHoje(t('2026-11-14T03:00:00Z'))?.etapa.n).toBe(1);
    expect(copaGojiraHoje(t('2026-11-15T12:00:00Z'))).toBeNull();
    expect(copaGojiraHoje(t('2026-11-21T15:00:00Z'))?.etapa.n).toBe(2);
    expect(copaGojiraHoje(t('2026-12-02T15:00:00Z'))?.etapa.n).toBe(4);
    expect(copaGojiraHoje(t('2026-12-03T12:00:00Z'))).toBeNull();
    expect(copaGojiraHoje(t('2026-12-05T15:00:00Z'))).toBeNull();
  });
  it('live acesa de 19:45 a 22:30', () => {
    expect(copaGojiraHoje(t('2026-11-14T22:44:00Z'))?.aoVivo).toBe(false);
    expect(copaGojiraHoje(t('2026-11-14T22:45:00Z'))?.aoVivo).toBe(true);
    expect(copaGojiraHoje(t('2026-11-15T01:29:00Z'))?.aoVivo).toBe(true);
    expect(copaGojiraHoje(t('2026-11-15T01:30:00Z'))?.aoVivo).toBe(false);
    // Etapa 4 (02/12): live a partir das 18:45 de Brasília.
    expect(copaGojiraHoje(t('2026-12-02T21:44:00Z'))?.aoVivo).toBe(false);
    expect(copaGojiraHoje(t('2026-12-02T21:45:00Z'))?.aoVivo).toBe(true);
  });
});
