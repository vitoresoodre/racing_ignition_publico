import { describe, expect, it } from 'vitest';
import {
  CARTA_ALTURA, CARTA_LARGURA, CORES_MATERIAL, FORMATOS_CARTA, corDivisaoCarta, layoutImagemCarta, nomeArquivoCarta, pontasDegrade,
} from '../src/lib/imagemCartaLayout';

describe('Imagem da carta para compartilhar (seção 49)', () => {
  it('tamanhos por formato: Stories 1080 × 1920 e Feed 1080 × 1350 (4:5)', () => {
    expect(FORMATOS_CARTA.stories).toMatchObject({ largura: 1080, altura: 1920 });
    expect(FORMATOS_CARTA.feed).toMatchObject({ largura: 1080, altura: 1350 });
    expect(FORMATOS_CARTA.feed.largura / FORMATOS_CARTA.feed.altura).toBeCloseTo(4 / 5);
  });

  it.each(['stories', 'feed'] as const)('%s: a carta fica centralizada, inteira e na proporção do perfil', (f) => {
    const l = layoutImagemCarta(f);
    const c = l.carta;
    expect(l.largura).toBe(FORMATOS_CARTA[f].largura);
    expect(l.altura).toBe(FORMATOS_CARTA[f].altura);
    expect(c.largura).toBe(Math.round(CARTA_LARGURA * c.escala));
    expect(c.altura).toBe(Math.round(CARTA_ALTURA * c.escala));
    expect(Math.abs(c.x - (l.largura - c.x - c.largura))).toBeLessThanOrEqual(1);
    expect(c.x).toBeGreaterThanOrEqual(60);
    expect(c.y).toBeGreaterThan(l.marcaY);
    expect(c.y + c.altura).toBeLessThan(l.siteY);
    expect(l.siteY).toBeLessThan(l.altura);
    expect(l.marcaY).toBeGreaterThan(0);
  });

  it('Stories: marca e site fora das bordas que o Instagram cobre (topo e base)', () => {
    const l = layoutImagemCarta('stories');
    expect(l.marcaY).toBeGreaterThan(250);
    expect(l.siteY).toBeLessThan(1920 - 250);
    expect(l.carta.y + l.carta.altura / 2).toBeCloseTo(1920 / 2, -1);
  });

  it('nome do arquivo: carta-<psn>-stories.png / -feed.png, só caracteres seguros', () => {
    expect(nomeArquivoCarta('vitorsoodre', 'stories')).toBe('carta-vitorsoodre-stories.png');
    expect(nomeArquivoCarta('Torcedor-3', 'feed')).toBe('carta-torcedor-3-feed.png');
    expect(nomeArquivoCarta('r_Campos', 'feed')).toBe('carta-r_campos-feed.png');
    expect(nomeArquivoCarta('João Ação.', 'stories')).toBe('carta-joao-acao-stories.png');
    expect(nomeArquivoCarta('???', 'feed')).toBe('carta-piloto-feed.png');
  });

  it('os cinco materiais têm as cores do perfil, com a borda crescendo por plano', () => {
    expect(Object.keys(CORES_MATERIAL)).toEqual(['piloto', 'plus', 'elite', 'lider', 'lider_plus']);
    expect(CORES_MATERIAL.lider_plus.borda).toBe(5);
    expect([CORES_MATERIAL.piloto, CORES_MATERIAL.plus, CORES_MATERIAL.elite, CORES_MATERIAL.lider].map((c) => c.borda)).toEqual([2, 3, 4, 5]);
    expect(CORES_MATERIAL.piloto.chip).toBeNull();
  });

  it('cor da divisão; fora do ranking, a cor apagada do material', () => {
    expect(corDivisaoCarta('chama', '#000')).toEqual({ cor: '#EE8A2C', px: 21 });
    expect(corDivisaoCarta(null, '#8F7F6D')).toEqual({ cor: '#8F7F6D', px: 13 });
  });

  it('degradê do CSS: 180° vai de cima para baixo; 90° da esquerda para a direita', () => {
    const [x0, y0, x1, y1] = pontasDegrade(180, 0, 0, 100, 200);
    expect([x0, y0, x1, y1].map((v) => Math.round(v))).toEqual([50, 0, 50, 200]);
    const h = pontasDegrade(90, 0, 0, 100, 200).map((v) => Math.round(v) + 0);
    expect(h).toEqual([0, 100, 100, 100]);
  });
});
