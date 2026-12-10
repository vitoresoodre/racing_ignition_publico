import { describe, expect, it } from 'vitest';
import { normalizarDiscord, textoDiscord } from '../src/lib/discord';

describe('link do Discord', () => {
  it('completa e limpa o convite', () => {
    expect(normalizarDiscord('  discord.gg/AbC-123/ ')).toBe('https://discord.gg/AbC-123');
    expect(normalizarDiscord('https://www.discord.com/invite/grupo?event=1')).toBe('https://discord.com/invite/grupo');
    expect(normalizarDiscord('http://discordapp.com/invite/xyz')).toBe('https://discord.com/invite/xyz');
  });
  it('vazio é vazio', () => {
    expect(normalizarDiscord('   ')).toBe('');
  });
  it('recusa outros sites', () => {
    expect(normalizarDiscord('https://discord.gg.golpe.com/x')).toBeNull();
    expect(normalizarDiscord('https://exemplo.com/discord.gg/x')).toBeNull();
    expect(normalizarDiscord('javascript:alert(1)')).toBeNull();
    expect(normalizarDiscord('discord.com/channels/1/2')).toBeNull();
  });
  it('texto do botão sem https', () => {
    expect(textoDiscord('https://discord.gg/abc')).toBe('discord.gg/abc');
  });
});
