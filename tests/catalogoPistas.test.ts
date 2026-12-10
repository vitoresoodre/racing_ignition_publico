import { describe, expect, it } from 'vitest';
import {
  CATALOGO, buscarPistas, desenhoDaPista, escolhaDoNome, escolhaProvavel, nomeDaEscolha, nomesDoCatalogo,
} from '../src/lib/catalogoPistas';
import { PISTAS_F1 } from '../src/lib/f1';
import { chaveDaPista, nomeCurtoDaPista } from '../src/lib/pistas';
import { TRACADOS } from '../src/lib/tracados';

const todas = (['gt7', 'f1'] as const).flatMap((j) => CATALOGO[j]);
const escolhas = todas.flatMap((pista) => pista.tracados.flatMap((tracado) =>
  (tracado.reverso ? [false, true] : [false]).map((reverso) => ({ pista, tracado, reverso }))));

describe('catálogo de pistas (seção 66)', () => {
  it('todo desenho apontado existe em TRACADOS', () => {
    for (const p of todas) for (const t of p.tracados) if (t.desenho) expect(TRACADOS[t.desenho], `${p.id}/${t.id}`).toBeTruthy();
  });

  it('ids únicos por jogo e traçados únicos por pista', () => {
    for (const j of ['gt7', 'f1'] as const) {
      const ids = CATALOGO[j].map((p) => p.id);
      expect(new Set(ids).size).toBe(ids.length);
    }
    for (const p of todas) expect(new Set(p.tracados.map((t) => t.id)).size).toBe(p.tracados.length);
  });

  it('cada nome gravado é único e volta para a mesma escolha', () => {
    const nomes = escolhas.map(nomeDaEscolha);
    expect(new Set(nomes).size).toBe(nomes.length);
    for (const e of escolhas) {
      const volta = escolhaDoNome(nomeDaEscolha(e), e.pista.jogo);
      expect(volta?.pista).toBe(e.pista);
      expect(volta?.tracado).toBe(e.tracado);
      expect(volta?.reverso).toBe(e.reverso);
    }
  });

  it('o nome gravado continua com a chave da pista (foto e volta de referência da Agenda)', () => {
    for (const e of escolhas) {
      if (!e.pista.chave) continue;
      const chave = chaveDaPista(nomeDaEscolha(e));
      // A Nordschleife (e o 24h, que a inclui) têm a chave própria, como antes.
      const esperadas = e.pista.id === 'nurburgring' ? ['nurburgring_gp', 'nordschleife'] : [e.pista.chave];
      expect(esperadas, nomeDaEscolha(e)).toContain(chave);
    }
  });

  it('F1: os nomes são os de antes do catálogo, invertidas incluídas', () => {
    expect(new Set(escolhas.filter((e) => e.pista.jogo === 'f1').map(nomeDaEscolha))).toEqual(new Set(PISTAS_F1));
    expect(nomeCurtoDaPista('Silverstone invertida')).toBe('Silverstone invertida');
    expect(nomeCurtoDaPista('Circuit de Spa-Francorchamps (Bélgica)')).toBe('Spa-Francorchamps');
  });

  it('nome montado: traçado só quando há mais de um; reverso só onde existe', () => {
    const nurb = CATALOGO.gt7.find((p) => p.id === 'nurburgring')!;
    expect(nomeDaEscolha({ pista: nurb, tracado: nurb.tracados[2], reverso: true })).toBe('Nürburgring · 24h');
    const kyoto = CATALOGO.gt7.find((p) => p.id === 'kyoto')!;
    expect(nomeDaEscolha({ pista: kyoto, tracado: kyoto.tracados[2], reverso: true })).toBe('Kyoto Driving Park · Miyabi · reverso');
    const deep = CATALOGO.gt7.find((p) => p.id === 'deep_forest')!;
    expect(nomeDaEscolha({ pista: deep, tracado: deep.tracados[0], reverso: true })).toBe('Deep Forest Raceway · reverso');
    expect(nomeCurtoDaPista('Kyoto Driving Park · Miyabi · reverso')).toBe('Kyoto · Miyabi · reverso');
  });

  // Nomes digitados de verdade nos lobbies (até 02/11/2026): o desenho certo, ou o neutro, nunca o de outro traçado.
  it.each([
    ['Daytona Tri-Oval', 'daytona_oval'],
    ['Daytona International Speedway', 'daytona'],
    ['Brands Hatch Indy Circuit', 'brands_hatch_indy'],
    ['Brands Hatch', 'brands_hatch'],
    ['La sarthe sem chicanes', 'le_mans'],
    ['Nürburgring 24h', 'nurburgring_24h'],
    ['NURBURGRING RESISTÊNCIA', 'nurburgring_24h'],
    ['Nürburgring Sprint', 'nurburgring_sprint'],
    ['Nordschleife Endurance', 'nurburgring_endurance'],
    ['Nordschleife tourist', 'nordschleife'],
    ['Nordschleife', 'nordschleife'],
    ['Nürburgring', 'nurburgring_gp'],
    ['Nürburgring GP', 'nurburgring_gp'],
    ['Kyoto Driving Park Yamagina + Miyabi', 'kyoto'],
    ['Watkins Glen Long Course', 'watkins_glen'],
    ['Sainte-Croix - Traçado B', 'sainte_croix_b'],
    ['Sardegna Road Track C reverso', 'sardegna_c'],
    ['Kyoto Driving Park Miyabi', 'kyoto_miyabi'],
    ['Lago Maggiore West End', null],
    ['Lago Maggiore West', 'lago_maggiore_west'],
    ['High Speed Ring', 'high_speed_ring'],
    ['Monza sem chicane', 'monza_sem_chicane'],
    ['Watkins Glen Short', 'watkins_glen_short'],
    ['Sugo', 'sugo'],
    ['Suzuka Circuit', 'suzuka'],
    ['Circuit de Spa-Francorchamps (Bélgica)', 'spa'],
    ['Silverstone invertida', 'silverstone'],
    ['Tokyo expressway', 'tokyo_central'],
    ['Tokyo Expressway South', 'tokyo_south'],
    ['DRAGON TRIAL', null],
  ])('%s → %s', (texto, desenho) => {
    expect(desenhoDaPista(texto)).toBe(desenho);
  });

  it('traçado reconhecido no nome digitado aparece no nome curto; sem reconhecer, só a pista', () => {
    expect(nomeCurtoDaPista('Nürburgring 24h')).toBe('Nürburgring · 24h');
    expect(nomeCurtoDaPista('Daytona Tri-Oval')).toBe('Daytona · Tri-Oval');
    expect(nomeCurtoDaPista('St. CROIX-C')).toBe('Sainte-Croix · C');
    expect(nomeCurtoDaPista('Kyoto Driving Park pista Vermelha')).toBe('Kyoto Driving Park');
    expect(escolhaProvavel('Dragon Trail Seaside reverso')?.reverso).toBe(true);
  });

  it('busca sem acento, pelo nome ou pelo traçado', () => {
    expect(buscarPistas('gt7', 'nurbur').map((p) => p.id)).toEqual(['nurburgring']);
    expect(buscarPistas('gt7', 'miyabi').map((p) => p.id)).toEqual(['kyoto']);
    expect(buscarPistas('gt7', '').length).toBe(CATALOGO.gt7.length);
    expect(nomesDoCatalogo('gt7')).toContain('Nürburgring · 24h');
  });
});
