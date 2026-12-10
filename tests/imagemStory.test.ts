import { describe, expect, it } from 'vitest';
import { nomeArquivoStory, TEXTO_COMPARTILHAR_RETROSPECTIVA } from '../src/lib/imagemStory';

describe('imagem do cartão da retrospectiva (seção 69.5)', () => {
  it('nome do arquivo só com letras, números, - e _', () => {
    expect(nomeArquivoStory('vitorsoodre', 1, 'final')).toBe('retrospectiva-vitorsoodre-turno1-final.png');
    expect(nomeArquivoStory('FDT-Márcio Sandes', 2, 'rival')).toBe('retrospectiva-fdt-marcio-sandes-turno2-rival.png');
    expect(nomeArquivoStory('***', 1, '')).toBe('retrospectiva-piloto-turno1-cartao.png');
  });
  it('texto do compartilhar com o turno e o site', () => {
    expect(TEXTO_COMPARTILHAR_RETROSPECTIVA(1)).toContain('Turno 1');
    expect(TEXTO_COMPARTILHAR_RETROSPECTIVA(1)).toContain('racingignition.com.br');
  });
});
