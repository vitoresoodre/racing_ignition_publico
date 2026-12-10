import { describe, expect, it } from 'vitest';
import { botaoOnde, etiquetaOnde, modoDoLobby, rotuloOnde, textoOnde } from '../src/lib/ondeLobby';

describe('onde é o lobby (seção 60.6)', () => {
  it('modo pelo paddock e pelo exclusivo', () => {
    expect(modoDoLobby({ paddock_id: null })).toBe('publico');
    expect(modoDoLobby({ paddock_id: 'p', configuracoes: {} })).toBe('privado');
    expect(modoDoLobby({ paddock_id: 'p', configuracoes: { exclusivo: true } })).toBe('exclusivo');
  });

  it('rótulos, etiquetas e botão', () => {
    expect(rotuloOnde('publico', 'VITU')).toBe('🌐 PÚBLICO');
    expect(rotuloOnde('privado', 'VITU')).toBe('🔒 PRIVADO · VITU');
    expect(rotuloOnde('exclusivo', 'VITU')).toBe('★ EXCLUSIVO · VITU');
    expect(rotuloOnde('privado')).toBe('🔒 PRIVADO');
    expect(etiquetaOnde('privado', 'MAND')).toBe('🔒 MAND');
    expect(etiquetaOnde('exclusivo', 'MAND')).toBe('★ Exclusivo · MAND');
    expect(botaoOnde('publico')).toBe('Criar lobby público');
    expect(botaoOnde('exclusivo')).toBe('Criar lobby exclusivo');
  });

  it('texto da faixa', () => {
    expect(textoOnde('privado', 'DOVITU')).toBe('Só os membros do DOVITU entram no grid. Os outros veem e podem entrar no paddock.');
    expect(textoOnde('privado', null)).toBe('Escolha acima em qual paddock vai ser o lobby.');
    expect(textoOnde('exclusivo', 'DOVITU')).toContain('Só os apoiadores do DOVITU, os moderadores e você correm.');
  });
});
