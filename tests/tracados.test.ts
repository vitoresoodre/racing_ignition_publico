import { describe, expect, it } from 'vitest';
import { tracadoDaPista } from '../src/componentes/TracadoPista';
import { existsSync } from 'node:fs';
import { chaveDaPista, FOTOS, fotoDaPista, nomeCurtoDaPista, PALETA_PADRAO, paletaDaPista } from '../src/lib/pistas';

describe('tracadoDaPista', () => {
  it('reconhece as pistas com traçado, sem diferenciar acento e maiúscula', () => {
    expect(tracadoDaPista('Autodromo de Interlagos')?.nome).toBe('Interlagos');
    expect(tracadoDaPista('autódromo josé carlos pace')?.nome).toBe('Interlagos');
    expect(tracadoDaPista('Autodromo Nazionale Monza')?.nome).toBe('Monza');
    expect(tracadoDaPista('Circuit de Spa-Francorchamps')?.nome).toBe('Spa-Francorchamps');
    expect(tracadoDaPista('Nürburgring')?.nome).toBe('Nürburgring GP');
    expect(tracadoDaPista('Nurburgring GP')?.nome).toBe('Nürburgring GP');
  });

  it('tem traçado nas pistas reais da lista e nas originais já desenhadas', () => {
    const comTracado: [string, string][] = [
      ['Nürburgring Nordschleife', 'Nordschleife'], ['Brands Hatch', 'Brands Hatch'],
      ['Circuit de Barcelona-Catalunya', 'Barcelona-Catalunya'], ['Circuit Gilles-Villeneuve', 'Gilles-Villeneuve'],
      ['Daytona International Speedway', 'Daytona'], ['Fuji International Speedway', 'Fuji'],
      ['Red Bull Ring', 'Red Bull Ring'], ['Tsukuba Circuit', 'Tsukuba'], ['Watkins Glen', 'Watkins Glen'],
      ['WeatherTech Raceway Laguna Seca', 'Laguna Seca'], ['Road Atlanta', 'Road Atlanta'], ['Autopolis', 'Autopolis'],
      ['Circuit de la Sarthe', 'Le Mans'], ['Mount Panorama', 'Mount Panorama'],
      ['Kyoto Driving Park', 'Kyoto Driving Park'], ['Deep Forest Raceway', 'Deep Forest'],
      ['Dragon Trail', 'Dragon Trail'], ['Trial Mountain Circuit', 'Trial Mountain'],
      ['Blue Moon Bay Speedway', 'Blue Moon Bay'],
      ['Suzuka Circuit', 'Suzuka'], ['Willow Springs', 'Willow Springs'], ['Yas Marina Circuit', 'Yas Marina'], ['Imola', 'Imola'],
    ];
    for (const [pista, nome] of comTracado) {
      const t = tracadoDaPista(pista);
      expect(t?.nome, pista).toBe(nome);
      expect(t?.d, pista).toMatch(/^M[\d. L]+Z$/);
    }
  });

  it('usa o desenho padrão quando não há traçado', () => {
    // Traçado do catálogo ainda sem desenho e pista fora do catálogo (02/11).
    expect(tracadoDaPista('Lago Maggiore · East End')).toBeNull();
    expect(tracadoDaPista('Eiger Nordwand')).toBeNull();
    // Os originais do GT7 ganharam desenho a partir dos mapas do jogo (02/11).
    expect(tracadoDaPista('Sardegna Road Track')?.nome).toBe('Sardegna · A');
    expect(tracadoDaPista('Special Stage Route X')?.nome).toBe('Route X');
  });
});

describe('chaveDaPista', () => {
  it('reconhece todas as pistas da lista do Criar lobby', () => {
    const esperado: [string, string][] = [
      ['Autodromo de Interlagos', 'interlagos'], ['Brands Hatch', 'brands_hatch'],
      ['Circuit de Barcelona-Catalunya', 'catalunya'], ['Circuit de Spa-Francorchamps', 'spa'],
      ['Circuit Gilles-Villeneuve', 'gilles_villeneuve'], ['Daytona International Speedway', 'daytona'],
      ['Autodromo Nazionale Monza', 'monza'], ['Fuji International Speedway', 'fuji'],
      ['Nürburgring', 'nurburgring_gp'], ['Red Bull Ring', 'red_bull_ring'], ['Suzuka Circuit', 'suzuka'],
      ['Tsukuba Circuit', 'tsukuba'], ['Watkins Glen', 'watkins_glen'], ['WeatherTech Raceway Laguna Seca', 'laguna_seca'],
      ['Willow Springs', 'willow_springs'], ['Road Atlanta', 'road_atlanta'], ['Autopolis', 'autopolis'],
      ['Kyoto Driving Park', 'kyoto'], ['Dragon Trail', 'dragon_trail'], ['Deep Forest Raceway', 'deep_forest'],
      ['Trial Mountain Circuit', 'trial_mountain'], ['Circuit de la Sarthe', 'le_mans'], ['Mount Panorama', 'mount_panorama'],
      ['Blue Moon Bay Speedway', 'blue_moon'],
      ['Yas Marina Circuit', 'yas_marina'], ['Sardegna Road Track', 'sardegna'], ['Circuit de Sainte-Croix', 'sainte_croix'],
      ['Grand Valley', 'grand_valley'], ['Sportsland SUGO', 'sugo'], ['Sugo', 'sugo'],
      // Como os pilotos já digitaram
      ['Yas Marina', 'yas_marina'], ['Imola', 'imola'], ['Sardegna', 'sardegna'], ['Sardegna Road Track A', 'sardegna'],
      ['St. Croix', 'sainte_croix'], ['ST. Croix - C', 'sainte_croix'], ['Gran Valley', 'grand_valley'],
    ];
    for (const [nome, chave] of esperado) expect(chaveDaPista(nome), nome).toBe(chave);
  });

  it('aceita variações digitadas, sem acento e maiúscula', () => {
    expect(chaveDaPista('nurburgring nordschleife')).toBe('nordschleife');
    expect(chaveDaPista('Nürburgring 24h')).toBe('nordschleife');
    expect(chaveDaPista('le mans')).toBe('le_mans');
    expect(chaveDaPista('Bathurst')).toBe('mount_panorama');
    expect(chaveDaPista('laguna seca')).toBe('laguna_seca');
    expect(chaveDaPista('Montreal')).toBe('gilles_villeneuve');
    expect(chaveDaPista('Special Stage Route X')).toBeNull();
  });

  it('dá nome curto, paleta e foto (a Nordschleife usa a do Nürburgring)', () => {
    expect(nomeCurtoDaPista('WeatherTech Raceway Laguna Seca')).toBe('Laguna Seca');
    expect(nomeCurtoDaPista('Pista inventada')).toBe('Pista inventada');
    expect(paletaDaPista('Dragon Trail')).toHaveLength(3);
    expect(paletaDaPista('Pista inventada')).toEqual(PALETA_PADRAO);
    expect(fotoDaPista('Nürburgring Nordschleife')).toEqual(fotoDaPista('Nürburgring'));
  });
});

describe('fotos das pistas', () => {
  it('cada foto da lista existe em public/pistas e tem crédito', () => {
    for (const [chave, f] of Object.entries(FOTOS)) {
      expect(existsSync(`public/pistas/${f!.arquivo}`), chave).toBe(true);
      expect(f!.autor && f!.licenca && (f!.ia || f!.fonte.startsWith('https://commons.wikimedia.org/')), chave).toBeTruthy();
    }
    expect(fotoDaPista('Autodromo de Interlagos')?.arquivo).toBe('interlagos.webp');
    expect(fotoDaPista('Nürburgring Nordschleife')?.arquivo).toBe('nurburgring.webp');
    expect(fotoDaPista('Special Stage Route X')).toBeNull();
    expect(fotoDaPista('Deep Forest Raceway')?.ia).toBe(true);
    expect(fotoDaPista('Blue Moon Bay Speedway')?.arquivo).toBe('blue_moon.webp');
  });
});
