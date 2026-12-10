import { describe, expect, it } from 'vitest';
import {
  MARCOS_PADRAO, SELOS, divisaoDoCampeao, indicadorDe, indicadoresDe, marcosDosParametros, nivelDe, nomeDoNivel,
  resumoDosNiveis, selosEmDestaque, textoFalta, unidadeDe, type TituloCampeao,
} from '../src/lib/selos';

// Marcos da seção 40.2 da especificação.
const LARGADA = MARCOS_PADRAO.largada; // 5, 25, 75, 200

describe('nivelDe', () => {
  it('sobe no número exato de cada nível', () => {
    expect(nivelDe(0, LARGADA)).toBe(-1);
    expect(nivelDe(4, LARGADA)).toBe(-1);
    expect(nivelDe(5, LARGADA)).toBe(0);
    expect(nivelDe(24, LARGADA)).toBe(0);
    expect(nivelDe(25, LARGADA)).toBe(1);
    expect(nivelDe(75, LARGADA)).toBe(2);
    expect(nivelDe(200, LARGADA)).toBe(3);
    expect(nivelDe(999, LARGADA)).toBe(3);
  });

  it('tem nome para cada nível', () => {
    expect([-1, 0, 1, 2, 3].map((n) => nomeDoNivel(n as -1))).toEqual(['Sem insígnia', 'Bronze', 'Prata', 'Ouro', 'Lenda']);
  });
});

describe('indicadorDe', () => {
  it('sem selo: caminha de 0 até o Bronze', () => {
    const i = indicadorDe('largada', 2, LARGADA);
    expect(i).toMatchObject({ nivel: -1, proximo: 5, faltam: 3, percentual: 40 });
    expect(textoFalta(i)).toBe('Faltam 3 para Bronze');
  });

  it('no meio de um nível: a barra parte do marco já conquistado', () => {
    // exemplo do esboço: 31 corridas = Prata, faltam 44 para Ouro
    const i = indicadorDe('largada', 31, LARGADA);
    expect(i).toMatchObject({ nivel: 1, proximo: 75, faltam: 44, percentual: 12 });
    expect(textoFalta(i)).toBe('Faltam 44 para Ouro');
  });

  it('falta 1 no singular e nível máximo sem próximo', () => {
    expect(textoFalta(indicadorDe('vencedor', 4, MARCOS_PADRAO.vencedor))).toBe('Falta 1 para Prata');
    const lenda = indicadorDe('vencedor', 40, MARCOS_PADRAO.vencedor);
    expect(lenda).toMatchObject({ nivel: 3, proximo: null, faltam: null, percentual: 100 });
    expect(textoFalta(lenda)).toBe('Nível máximo');
  });

  it('unidade no singular com 1', () => {
    expect(unidadeDe(indicadorDe('vencedor', 1, MARCOS_PADRAO.vencedor))).toBe('vitória');
    expect(unidadeDe(indicadorDe('vencedor', 6, MARCOS_PADRAO.vencedor))).toBe('vitórias');
  });
});

describe('indicadoresDe, destaque e resumo', () => {
  // números do esboço "Meu perfil"
  const lista = indicadoresDe(
    { largada: 31, vencedor: 6, podio: 14, sequencia: 9, volta: 3, viajante: 11, anfitriao: 4, presenca: 58, dupla: 0 },
    MARCOS_PADRAO,
  );

  it('devolve os 9, na ordem da especificação', () => {
    expect(lista.map((i) => i.selo)).toEqual([...SELOS]);
    expect(lista.map((i) => i.nivel)).toEqual([1, 1, 0, 0, 0, 1, 0, 1, -1]);
  });

  it('destaca os 3 de maior nível; no empate, o mais perto do próximo', () => {
    // Prata: largada 12%, vencedor 10%, viajante 20%, presença 8%
    expect(selosEmDestaque(lista).map((i) => i.selo)).toEqual(['viajante', 'largada', 'vencedor']);
  });

  it('não destaca selo que ainda não foi conquistado', () => {
    const novato = indicadoresDe({ vencedor: 1 }, MARCOS_PADRAO);
    expect(selosEmDestaque(novato).map((i) => i.selo)).toEqual(['vencedor']);
    expect(selosEmDestaque(indicadoresDe({}, MARCOS_PADRAO))).toEqual([]);
  });

  it('resume os níveis do maior para o menor', () => {
    expect(resumoDosNiveis(lista)).toBe('4 prata · 4 bronze');
    expect(resumoDosNiveis(indicadoresDe({}, MARCOS_PADRAO))).toBe('');
  });
});

describe('marcosDosParametros', () => {
  it('lê selo_<selo>_<nivel> e completa o que faltar com o padrão', () => {
    const marcos = marcosDosParametros({ selo_largada_bronze: 3, selo_largada_lenda: 150, selo_dupla_prata: 4 });
    expect(marcos.largada).toEqual([3, 25, 75, 150]);
    expect(marcos.dupla).toEqual([1, 4, 15, 40]);
    expect(marcos.podio).toEqual(MARCOS_PADRAO.podio);
  });
});

describe('divisaoDoCampeao', () => {
  const titulo = (separacao: string | null, grupo: number): TituloCampeao =>
    ({ campeonato_id: 'c', nome: 'Copa', paddock_id: 'p', sigla: 'RIG', separacao, grupo, encerrado_em: '2026-10-10' });

  it('só o campeonato separado por PI tem divisão', () => {
    expect(divisaoDoCampeao(titulo('pi', 1))).toBe('divisão Ouro');
    expect(divisaoDoCampeao(titulo('pi', 2))).toBe('divisão Prata');
    expect(divisaoDoCampeao(titulo('pi', 4))).toBe('divisão Cobre');
    expect(divisaoDoCampeao(titulo('inscricao', 1))).toBeNull();
    expect(divisaoDoCampeao(titulo(null, 1))).toBeNull();
  });
});
