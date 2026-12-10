import { describe, expect, it } from 'vitest';
import {
  distancia,
  formatarVolta,
  lerCsv,
  lerVolta,
  modeloComGrid,
  ordenarResultado,
  type PilotoDoGrid,
} from '../supabase/functions/_shared/csv.ts';

const GRID: PilotoDoGrid[] = [
  'Rafa_Kazuo', 'Carol_Apex', 'TNT_Lucas', 'Pedro_GT', 'Ferrugem', 'Bia_Oval', 'Zeca_Box',
].map((psnId, i) => ({ id: `id${i + 1}`, psnId }));

const COMPETITIVA = { competitiva: true, tolerancia: 2 };
const AMISTOSA = { competitiva: false, tolerancia: 2 };

// Exemplo da seção 8 da especificação
const EXEMPLO = `posicao;piloto;status;melhor_volta
1;Rafa_Kazuo;FIN;2:17.904
2;Carol_Apex;;2:17.655
3;TNT_Lucas;;
4;Pedro_GT;;2:18,341
5;Ferrugem;DNF;
6;Bia_Oval;DSQ;2:19.480
7;Zeca_Box;DNS;`;

describe('exemplo da especificação', () => {
  const { linhas, avisos } = lerCsv(EXEMPLO, GRID, COMPETITIVA);

  it('lê as 7 linhas sem avisos', () => {
    expect(avisos).toEqual([]);
    expect(linhas).toHaveLength(7);
  });

  it('status vazio = FIN; DNS sem posição', () => {
    expect(linhas[1]).toMatchObject({ nome: 'Carol_Apex', status: 'FIN', posicao: 2, pilotoId: 'id2' });
    expect(linhas[6]).toMatchObject({ status: 'DNS', posicao: null });
  });

  it('melhor volta com ponto ou vírgula', () => {
    expect(linhas[0].melhorVoltaMs).toBe(137904);
    expect(linhas[3].melhorVoltaMs).toBe(138341);
    expect(linhas[2].melhorVoltaMs).toBeNull();
  });
});

describe('separador e cabeçalho', () => {
  it('vírgula e tabulação', () => {
    expect(lerCsv('1,Rafa_Kazuo,,\n2,Carol_Apex,,', GRID.slice(0, 2), COMPETITIVA).linhas).toHaveLength(2);
    expect(lerCsv('1\tRafa_Kazuo\n2\tCarol_Apex', GRID.slice(0, 2), COMPETITIVA).linhas).toHaveLength(2);
  });

  it('sem cabeçalho usa a ordem padrão', () => {
    const { linhas } = lerCsv('1;Rafa_Kazuo;DNF;', GRID.slice(0, 1), COMPETITIVA);
    expect(linhas[0]).toMatchObject({ posicao: 1, status: 'DNF' });
  });

  it('cabeçalho em outra ordem e sem posição: vale a ordem das linhas', () => {
    const { linhas } = lerCsv('Piloto;Status\nCarol_Apex;\nRafa_Kazuo;', GRID.slice(0, 2), COMPETITIVA);
    expect(linhas.map((l) => [l.nome, l.posicao])).toEqual([['Carol_Apex', 1], ['Rafa_Kazuo', 2]]);
  });
});

describe('nomes', () => {
  it('sem diferenciar maiúsculas/minúsculas', () => {
    const { linhas, avisos } = lerCsv('1;rafa_kazuo;;', GRID.slice(0, 1), COMPETITIVA);
    expect(linhas[0].pilotoId).toBe('id1');
    expect(avisos).toEqual([]);
  });

  it('até 2 letras de diferença: corrigido com aviso', () => {
    const { linhas, avisos } = lerCsv('1;Rafa_Kazu;;', GRID.slice(0, 1), COMPETITIVA);
    expect(linhas[0]).toMatchObject({ pilotoId: 'id1', nome: 'Rafa_Kazuo', nomeOriginal: 'Rafa_Kazu' });
    expect(avisos[0]).toMatchObject({ bloqueia: false });
    expect(avisos[0].texto).toContain('corrigido');
  });

  it('fora do grid bloqueia em competitiva', () => {
    const { linhas, avisos } = lerCsv('1;Desconhecido;;', GRID.slice(0, 1), COMPETITIVA);
    expect(linhas[0].pilotoId).toBeNull();
    expect(avisos.some((a) => a.bloqueia && a.texto.includes('não está no grid'))).toBe(true);
  });

  it('fora do grid em amistosa vira piloto sem conta', () => {
    const { linhas, avisos } = lerCsv('1;Convidado;;', [], AMISTOSA);
    expect(linhas[0]).toMatchObject({ pilotoId: null, nome: 'Convidado' });
    expect(avisos.every((a) => !a.bloqueia)).toBe(true);
  });

  it('dois candidatos igualmente próximos: não corrige', () => {
    const grid = [{ id: 'a', psnId: 'Piloto_A' }, { id: 'b', psnId: 'Piloto_B' }];
    const { linhas } = lerCsv('1;Piloto_C;;', grid, AMISTOSA);
    expect(linhas[0].pilotoId).toBeNull();
  });
});

describe('nome no GT7', () => {
  const grid: PilotoDoGrid[] = [
    { id: 'a', psnId: 'vitorsoodre', nomeGt7: 'Vitão Ignição' },
    { id: 'b', psnId: 'dudutech', nomeGt7: 'Dudu' },
    { id: 'c', psnId: 'Carol_Apex', nomeGt7: null },
  ];

  it('reconhece pelo nome no GT7, sem acento nem maiúsculas, e guarda o ID da PSN', () => {
    const { linhas, avisos } = lerCsv('1;vitao  ignicao;;\n2;Dudu;;\n3;Carol_Apex;;', grid, COMPETITIVA);
    expect(avisos).toEqual([]);
    expect(linhas[0]).toMatchObject({ pilotoId: 'a', nome: 'vitorsoodre', nomeOriginal: 'vitao  ignicao' });
    expect(linhas[1]).toMatchObject({ pilotoId: 'b', nome: 'dudutech' });
  });

  it('o ID da PSN continua valendo', () => {
    expect(lerCsv('1;dudutech;;', grid.slice(1, 2), COMPETITIVA).linhas[0].pilotoId).toBe('b');
  });

  it('corrige erro de digitação no nome do GT7', () => {
    const { linhas, avisos } = lerCsv('1;Vitao Ignicoa;;', grid.slice(0, 1), COMPETITIVA);
    expect(linhas[0].pilotoId).toBe('a');
    expect(avisos[0].texto).toContain('corrigido para vitorsoodre');
  });

  it('nome que serve para dois pilotos bloqueia', () => {
    const repetido: PilotoDoGrid[] = [
      { id: 'a', psnId: 'Piloto_A', nomeGt7: 'Rápido' },
      { id: 'b', psnId: 'Piloto_B', nomeGt7: 'rapido' },
    ];
    const { avisos } = lerCsv('1;Rapido;;\n2;Piloto_B;;', repetido, COMPETITIVA);
    expect(avisos.some((a) => a.bloqueia && a.texto.includes('mais de um piloto'))).toBe(true);
  });

  it('modelo usa o nome no GT7 e, sem ele, o ID da PSN; relido não gera avisos', () => {
    expect(modeloComGrid(grid)).toBe('posicao;piloto;status;melhor_volta\n1;Vitão Ignição;;\n2;Dudu;;\n3;Carol_Apex;;');
    expect(lerCsv(modeloComGrid(grid), grid, COMPETITIVA).avisos).toEqual([]);
  });
});

describe('avisos', () => {
  it('piloto repetido bloqueia', () => {
    const { avisos } = lerCsv('1;Rafa_Kazuo;;\n2;Rafa_Kazuo;;', GRID.slice(0, 1), COMPETITIVA);
    expect(avisos.some((a) => a.bloqueia && a.texto.includes('repetido'))).toBe(true);
  });

  it('posição repetida bloqueia', () => {
    const { avisos } = lerCsv('1;Rafa_Kazuo;;\n1;Carol_Apex;;', GRID.slice(0, 2), COMPETITIVA);
    expect(avisos.some((a) => a.bloqueia && a.texto.includes('Posição 1 repetida'))).toBe(true);
  });

  it('volta fora do formato: aviso sem bloquear', () => {
    const { linhas, avisos } = lerCsv('1;Rafa_Kazuo;;2m17s', GRID.slice(0, 1), COMPETITIVA);
    expect(linhas[0].melhorVoltaMs).toBeNull();
    expect(avisos[0]).toMatchObject({ bloqueia: false });
  });

  it('status desconhecido bloqueia', () => {
    const { avisos } = lerCsv('1;Rafa_Kazuo;ABANDONOU;', GRID.slice(0, 1), COMPETITIVA);
    expect(avisos[0]).toMatchObject({ bloqueia: true });
  });

  it('piloto do grid ausente entra como DNS em competitiva', () => {
    const { linhas, avisos } = lerCsv('1;Rafa_Kazuo;;', GRID.slice(0, 2), COMPETITIVA);
    expect(linhas.find((l) => l.pilotoId === 'id2')).toMatchObject({ status: 'DNS' });
    expect(avisos.some((a) => a.texto.includes('Carol_Apex') && a.texto.includes('DNS'))).toBe(true);
  });

  it('CSV vazio bloqueia', () => {
    expect(lerCsv('  \n', GRID, COMPETITIVA).avisos[0]).toMatchObject({ bloqueia: true });
  });
});

describe('utilitários', () => {
  it('modelo com o grid', () => {
    expect(modeloComGrid(GRID.slice(0, 2))).toBe('posicao;piloto;status;melhor_volta\n1;Rafa_Kazuo;;\n2;Carol_Apex;;');
  });

  it('modelo relido não gera avisos', () => {
    expect(lerCsv(modeloComGrid(GRID), GRID, COMPETITIVA).avisos).toEqual([]);
  });

  it('distância de edição', () => {
    expect(distancia('Pedro_GT', 'pedro_gt')).toBe(0);
    expect(distancia('Pedro_GT', 'Pedro_G')).toBe(1);
    expect(distancia('Ferrugem', 'Ferugen')).toBe(2);
  });

  it('voltas', () => {
    expect(lerVolta('1:05.2')).toBe(65200);
    expect(lerVolta('2:61.000')).toBeNull();
    expect(formatarVolta(137904)).toBe('2:17.904');
  });

  it('ordena FIN → DNF → DSQ → DNS', () => {
    const { linhas } = lerCsv(EXEMPLO, GRID, COMPETITIVA);
    const embaralhadas = [...linhas].reverse();
    expect(ordenarResultado(embaralhadas).map((l) => l.status)).toEqual(['FIN', 'FIN', 'FIN', 'FIN', 'DNF', 'DSQ', 'DNS']);
  });
});
