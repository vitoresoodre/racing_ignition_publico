import { describe, expect, it } from 'vitest';
import { CARROS_GR3, CARRO_LIVRE_VAZIO, carrosDaCategoria, carrosPermitidos, conferirCarroLivre, etiquetasCarroLivre, itensCarroLivre, marcaDoCarro, motivosDsq, sugestoesDigitadas, modelosDigitados, textoCarroLivre, textosDoCarroLivre } from '../src/lib/carros';

describe('carros Gr.3', () => {
  it('tem os 52 da lista, sem repetir e cabendo no banco (até 80 caracteres)', () => {
    expect(CARROS_GR3).toHaveLength(52);
    expect(new Set(CARROS_GR3).size).toBe(52);
    expect(CARROS_GR3.every((c) => c.length <= 80)).toBe(true);
  });

  it('lista da categoria só para Gr.3', () => {
    expect(carrosDaCategoria('Gr.3')).toBe(CARROS_GR3);
    expect(carrosDaCategoria('Gr.4')).toBeNull();
    expect(carrosDaCategoria(null)).toBeNull();
  });

  it('permitidos: a lista do host ou, sem ela, a categoria inteira', () => {
    expect(carrosPermitidos('Gr.3', ['Honda NSX Gr.3'])).toEqual(['Honda NSX Gr.3']);
    expect(carrosPermitidos('Gr.3', undefined)).toBe(CARROS_GR3);
    expect(carrosPermitidos(null, undefined)).toBeNull();
    // Categoria sem lista no app: vale a lista digitada pelo host (seção 41).
    expect(carrosPermitidos('Gr.4', ['McLaren 650S Gr.4'])).toEqual(['McLaren 650S Gr.4']);
  });

  it('modelos digitados: um por linha, sem espaços sobrando, vazias nem repetição', () => {
    expect(modelosDigitados("  McLaren  650S Gr.4 \n\nPorsche Cayman GT4 Clubsport '16\nMcLaren 650S Gr.4\n"))
      .toEqual(['McLaren 650S Gr.4', "Porsche Cayman GT4 Clubsport '16"]);
    expect(modelosDigitados('  \n ')).toEqual([]);
  });

  it('agrupa os Mercedes numa marca só', () => {
    expect(marcaDoCarro("Mercedes-AMG GT3 '20")).toBe('Mercedes');
    expect(marcaDoCarro("Mercedes-Benz SLS AMG GT3 '11")).toBe('Mercedes');
    expect(marcaDoCarro("Porsche 911 RSR (991) '17")).toBe('Porsche');
  });
});

describe('competitiva com carro livre (seção 75)', () => {
  const t = { peso_min: '1.100', pp_max: '600', potencia_max: '400', ano_de: '1990', ano_ate: '2005' };
  it('aceita os quatro limites e escreve o resumo', () => {
    const r = conferirCarroLivre(t);
    expect(r.erro).toBeNull();
    expect(r.valor).toEqual({ peso_min: 1100, pp_max: 600, potencia_max: 400, ano_de: 1990, ano_ate: 2005 });
    expect(textoCarroLivre(r.valor!)).toBe('até 600 PP · até 400 cv · mín. 1.100 kg · 1990 a 2005');
    expect(textoCarroLivre({ ...r.valor!, ano_ate: 1990 })).toContain('· 1990');
  });
  it('tudo em branco = vazio; faltando um, fora do limite ou período invertido = erro', () => {
    expect(conferirCarroLivre(CARRO_LIVRE_VAZIO).vazio).toBe(true);
    expect(conferirCarroLivre({ ...t, potencia_max: '' }).erro).toMatch(/potência/);
    expect(conferirCarroLivre({ ...t, pp_max: '50' }).erro).toMatch(/PP máximo/);
    expect(conferirCarroLivre({ ...t, peso_min: '1100,5' }).erro).toMatch(/Peso/);
    expect(conferirCarroLivre({ ...t, ano_de: '2010' }).erro).toMatch(/ano inicial/);
  });
  it('blocos da aba Configuração', () => {
    expect(itensCarroLivre({ peso_min: 1100, pp_max: 600, potencia_max: 1250, ano_de: 1990, ano_ate: 2005 })).toEqual([
      ['PP máximo', '600 PP'], ['Potência máxima', '1.250 cv'], ['Peso mínimo', '1.100 kg'], ['Período', '1990 a 2005'],
    ]);
  });
  it('etiquetas, sugestões e motivos do DSQ', () => {
    expect(etiquetasCarroLivre({ peso_min: 1100, pp_max: 600, potencia_max: 400, ano_de: 1990, ano_ate: 2005 }))
      .toEqual(['1990 a 2005', 'até 600 PP', 'até 400 cv', 'mín. 1.100 kg']);
    expect(sugestoesDigitadas(' Mazda  MX-5 \n\nMazda MX-5\nHonda NSX')).toEqual(['Mazda MX-5', 'Honda NSX']);
    expect(motivosDsq(false)).toEqual(['Regra do host']);
    expect(motivosDsq(true)).toHaveLength(5);
  });
  it('volta para o formulário', () => {
    expect(textosDoCarroLivre({ peso_min: 1100, pp_max: 600, potencia_max: 400, ano_de: 1990, ano_ate: 2005 }).peso_min).toBe('1100');
    expect(textosDoCarroLivre(undefined)).toEqual(CARRO_LIVRE_VAZIO);
  });
});
