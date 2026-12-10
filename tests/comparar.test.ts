import { describe, expect, it } from 'vitest';
import {
  compararIndicadores, contagemDeTitulos, placarDe, resumoDeTitulos, textoEmpates, totalDeTitulos, type LadoComparado,
} from '../src/lib/comparar';
import { MARCOS_PADRAO, type IndicadoresDoPerfil } from '../src/lib/selos';

// Números do esboço "Comparar (Elite)": GuiCurva × VelozBR.
const indicadores = (marcos: number[], titulos: Partial<IndicadoresDoPerfil['titulos']> = {}): IndicadoresDoPerfil => ({
  marcos: {
    largada: marcos[0], vencedor: marcos[1], podio: marcos[2], sequencia: marcos[3], volta: marcos[4],
    viajante: marcos[5], anfitriao: marcos[6], presenca: marcos[7], dupla: marcos[8],
  },
  titulos: { campeao: [], ignicao: [], zebra: 0, top1: [], progressao: [], ...titulos },
});
const campeao = { campeonato_id: 'c', nome: 'Copa', paddock_id: 'p', sigla: 'RIG', separacao: null, grupo: 1, encerrado_em: '' };
const lado = (psn: string, i: IndicadoresDoPerfil, eventos = 0): LadoComparado =>
  ({ id: psn, psn_id: psn, avatar_caminho: null, divisao: 'chama', pi: 1400, posicao: 5, eventos, indicadores: i });

const eu = indicadores([31, 6, 14, 9, 3, 11, 4, 58, 0], { campeao: [campeao], zebra: 2 });
const ele = indicadores([44, 17, 30, 22, 9, 11, 1, 49, 3], {
  campeao: [campeao], ignicao: [3, 2], top1: [{ divisao: 'ignicao', turnos: [3, 2] }],
});

describe('compararIndicadores', () => {
  const linhas = compararIndicadores(eu, ele, MARCOS_PADRAO);

  it('diz quem está na frente em cada indicador', () => {
    expect(linhas.map((l) => l.frente)).toEqual(['ele', 'ele', 'ele', 'ele', 'ele', 'empate', 'eu', 'eu', 'ele']);
  });

  it('traz o nível de cada lado', () => {
    expect(linhas[0].eu.nivel).toBe(1);   // 31 corridas: Prata
    expect(linhas[0].ele.nivel).toBe(1);  // 44 corridas: Prata
    expect(linhas[1].ele.nivel).toBe(2);  // 17 vitórias: Ouro
    expect(linhas[8].eu.nivel).toBe(-1);  // sem vitória em dupla
  });

  it('a barra divide pelo total; 0 × 0 fica meio a meio', () => {
    expect(linhas[5].fatiaEu).toBe(0.5); // 11 × 11
    expect(linhas[8].fatiaEu).toBe(0);   // 0 × 3
    expect(compararIndicadores(indicadores([0, 0, 0, 0, 0, 0, 0, 0, 0]), ele, MARCOS_PADRAO)[0].fatiaEu).toBe(0);
    expect(compararIndicadores(eu, indicadores([0, 0, 0, 0, 0, 0, 0, 0, 0]), MARCOS_PADRAO)[8].fatiaEu).toBe(0.5);
  });

  it('placar do esboço: 2 × 6, 1 empate', () => {
    expect(placarDe(linhas)).toEqual({ eu: 2, ele: 6, empates: 1 });
    expect(textoEmpates(1)).toBe('1 empate');
    expect(textoEmpates(0)).toBe('0 empates');
  });
});

describe('títulos', () => {
  const a = lado('GuiCurva', eu);
  const b = lado('VelozBR', ele, 1);

  it('soma todos os títulos, com o Top 1 de todas as divisões e os eventos', () => {
    expect(totalDeTitulos(a)).toBe(3); // Campeão 1 + Zebra 2
    expect(totalDeTitulos(b)).toBe(6); // Campeão 1 + Ignição 2 + Top 1 2 + Evento 1
    expect(contagemDeTitulos(b).find((t) => t.nome === 'Top 1')?.vezes).toBe(2);
  });

  it('resume os títulos que algum dos dois tem', () => {
    expect(resumoDeTitulos(a, b)).toBe('Campeão 1 × 1 · Ignição 0 × 2');
    expect(resumoDeTitulos(a, b, 3)).toBe('Campeão 1 × 1 · Ignição 0 × 2 · Top 1 0 × 2');
    const vazio = lado('x', indicadores([0, 0, 0, 0, 0, 0, 0, 0, 0]));
    expect(resumoDeTitulos(vazio, vazio)).toBe('');
  });

  it('aguenta o banco de antes dos títulos do turno (sem top1 nem progressão)', () => {
    const antigo = lado('x', { marcos: eu.marcos, titulos: { campeao: [], ignicao: [], zebra: 1 } });
    expect(totalDeTitulos(antigo)).toBe(1);
  });
});
