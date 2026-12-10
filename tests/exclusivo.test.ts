import { describe, expect, it } from 'vitest';
import { bloqueioDoLobby, podeCorrerExclusivo } from '../src/lib/exclusivo';

describe('lobby exclusivo (seção 60)', () => {
  it('quem corre no exclusivo', () => {
    expect(podeCorrerExclusivo({ papel: 'lider', apoiador_em: null })).toBe(true);
    expect(podeCorrerExclusivo({ papel: 'moderador', apoiador_em: null })).toBe(true);
    expect(podeCorrerExclusivo({ papel: 'membro', apoiador_em: '2026-10-22T18:00:00Z' })).toBe(true);
    expect(podeCorrerExclusivo({ papel: 'membro', apoiador_em: null })).toBe(false);
    expect(podeCorrerExclusivo(null)).toBe(false);
  });

  it('de fora do paddock: primeiro entrar no paddock', () => {
    expect(bloqueioDoLobby({ exclusivo: false, souMembro: false, paddockAberto: true, linkApoio: null, sigla: 'ABC' }))
      .toEqual({ acao: 'entrar_paddock_aberto', texto: 'Entrar no paddock',
        nota: 'Lobby privado do paddock ABC: só os membros participam. O paddock é aberto: entre e já pode correr.' });
    expect(bloqueioDoLobby({ exclusivo: false, souMembro: false, paddockAberto: false, linkApoio: null, sigla: 'ABC' }).acao)
      .toBe('ver_paddock');
    const excl = bloqueioDoLobby({ exclusivo: true, souMembro: false, paddockAberto: true, linkApoio: 'https://x.com/j', sigla: 'ABC' });
    expect(excl.acao).toBe('entrar_paddock_aberto');
    expect(excl.nota).toBe('Lobby exclusivo do paddock ABC: só os pilotos apoiadores participam. Entre no paddock e torne-se apoiador para correr.');
  });

  it('membro que não é apoiador: link de apoio ou falar com o líder', () => {
    expect(bloqueioDoLobby({ exclusivo: true, souMembro: true, paddockAberto: false, linkApoio: 'https://youtube.com/@c/join', sigla: 'ABC' }))
      .toEqual({ acao: 'link_apoio', texto: 'Para correr, torne-se apoiador do canal', nota: 'Lobby exclusivo para os pilotos apoiadores do paddock ABC.' });
    expect(bloqueioDoLobby({ exclusivo: true, souMembro: true, paddockAberto: false, linkApoio: null, sigla: 'ABC' }))
      .toEqual({ acao: 'ver_paddock', texto: 'Ver o paddock',
        nota: 'Lobby exclusivo para os pilotos apoiadores do paddock ABC. Fale com o líder para virar apoiador.' });
  });
});
