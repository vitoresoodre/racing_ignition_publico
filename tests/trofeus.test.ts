import { describe, expect, it } from 'vitest';
import {
  contarMetais, divisaoDoVortice, legendaTrofeu, ordenarVitrine, podiosDoTurno, turnosComTrofeu, vagasVazias, valorTrofeu,
  type Trofeu,
} from '../src/lib/trofeus';

let n = 0;
const t = (categoria: Trofeu['categoria'], posicao: 1 | 2 | 3, turno = 1, extra: Partial<Trofeu> = {}): Trofeu => ({
  id: ++n, piloto_id: `p${n}`, turno_numero: turno, categoria, posicao, divisao: null, valor: null, ...extra,
});

describe('Hall do turno', () => {
  it('pódios na ordem das divisões, com o evento no fim, e só as categorias com troféu', () => {
    const lista = [t('corujas', 1), t('chama', 2), t('ignicao', 1), t('chama', 1), t('ignicao', 3, 2)];
    const p = podiosDoTurno(lista, 1);
    expect(p.map((x) => x.categoria)).toEqual(['ignicao', 'chama', 'corujas']);
    expect(p[1].lugares.map((l) => l?.posicao ?? null)).toEqual([1, 2, null]);
    expect(p[0].lugares[2]).toBeNull(); // o bronze da Ignição é do turno 2
  });

  it('turnos do mais novo para o mais antigo', () => {
    expect(turnosComTrofeu([t('chama', 1, 1), t('chama', 1, 3), t('faisca', 2, 1)])).toEqual([3, 1]);
  });
});

describe('textos', () => {
  it('legenda e valor', () => {
    expect(legendaTrofeu(t('corujas', 1))).toBe('Campeão · Corujas · Turno 1');
    expect(legendaTrofeu(t('faisca', 3, 2))).toBe('3º lugar · Faísca · Turno 2');
    expect(valorTrofeu(t('ignicao', 1, 1, { valor: 2127.6 }))).toBe('2128 PI');
    expect(valorTrofeu(t('corujas', 2, 1, { valor: 93.75 }))).toBe('93,75 pts');
    expect(valorTrofeu(t('corujas', 1))).toBe('');
  });
});

describe('vórtice', () => {
  it('segue a divisão de hoje; sem ela, a da entrega; sem nenhuma, a Chama', () => {
    expect(divisaoDoVortice({ divisao: 'faisca', piloto: { psn_id: 'a', divisao: 'ignicao' } })).toBe('ignicao');
    expect(divisaoDoVortice({ divisao: 'faisca', piloto: { psn_id: 'a', divisao: null } })).toBe('faisca');
    expect(divisaoDoVortice({ divisao: null, piloto: null })).toBe('chama');
  });
});

describe('vitrine do piloto', () => {
  it('conta os metais e ordena do turno mais novo, melhor metal primeiro', () => {
    const lista = [t('chama', 3, 1), t('corujas', 1, 1), t('chama', 2, 2), t('ignicao', 1, 1)];
    expect(contarMetais(lista)).toEqual({ ouro: 2, prata: 1, bronze: 1 });
    expect(ordenarVitrine(lista).map((x) => `${x.turno_numero}${x.categoria}${x.posicao}`))
      .toEqual(['2chama2', '1ignicao1', '1corujas1', '1chama3']);
  });

  it('espaços vazios completam a fileira de 3; sem troféu, uma fileira inteira vazia', () => {
    expect([0, 1, 2, 3, 4].map((q) => vagasVazias(q))).toEqual([3, 2, 1, 0, 2]);
  });
});

describe('Copa Stock', () => {
  it('é evento: vem depois das Corujas e mostra pontos', async () => {
    const { CATEGORIAS, ehEvento, valorTrofeu, legendaTrofeu } = await import('../src/lib/trofeus');
    expect(CATEGORIAS.map((c) => c.id).slice(-2)).toEqual(['corujas', 'copa_stock']);
    expect(ehEvento('copa_stock')).toBe(true);
    expect(ehEvento('chama')).toBe(false);
    expect(valorTrofeu({ categoria: 'copa_stock', valor: 116.4 })).toBe('116,4 pts');
    expect(legendaTrofeu({ categoria: 'copa_stock', posicao: 1, turno_numero: 1 })).toBe('Campeão · Copa Stock · Turno 1');
  });
});
