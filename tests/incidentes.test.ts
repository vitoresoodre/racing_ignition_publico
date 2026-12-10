import { describe, expect, it } from 'vitest';
import { VIDEO_TAMANHO_MAX, argumentosDaDecisao, extensaoDoVideo, mp4Inteiro, problemaDoVideo, textoDaDecisao, textoDoPlacar, textoDoVoto, precisaCortar, trechoDoCorte, taxaParaCaber, tempoCurto } from '../src/lib/incidentesRegras';

describe('vídeo do incidente', () => {
  it('reconhece o formato pelo tipo ou pelo nome', () => {
    expect(extensaoDoVideo('video/mp4', 'x')).toBe('mp4');
    expect(extensaoDoVideo('video/quicktime', 'IMG_1.MOV')).toBe('mov');
    expect(extensaoDoVideo('', 'clip.webm')).toBe('webm');
    expect(extensaoDoVideo('video/x-msvideo', 'a.avi')).toBeNull();
    expect(extensaoDoVideo('', 'a.mkv')).toBeNull();
  });

  it('confere tamanho e duração', () => {
    expect(problemaDoVideo({ ext: 'mp4', tamanho: 5e6, duracao: 10.3 }, 10)).toBeNull();
    expect(problemaDoVideo({ ext: 'mp4', tamanho: 5e6, duracao: 12 }, 10)).toBe('Corte o vídeo para até 10 segundos.');
    expect(problemaDoVideo({ ext: 'mp4', tamanho: VIDEO_TAMANHO_MAX + 1, duracao: 5 }, 10)).toMatch(/20 MB/);
    expect(problemaDoVideo({ ext: null, tamanho: 1, duracao: 1 }, 10)).toMatch(/MP4/);
    expect(problemaDoVideo({ ext: 'mov', tamanho: 1, duracao: null }, 10)).toBeNull();
    expect(problemaDoVideo({ ext: 'mp4', tamanho: 5e6, duracao: null, inteiro: false }, 10)).toMatch(/incompleto/);
  });

  it('confere se o MP4 está inteiro', () => {
    // índice no começo ou no fim
    expect(mp4Inteiro([{ tipo: 'ftyp', tamanho: 24 }, { tipo: 'moov', tamanho: 1000 }, { tipo: 'mdat', tamanho: 5000 }], 6024)).toBe(true);
    expect(mp4Inteiro([{ tipo: 'ftyp', tamanho: 24 }, { tipo: 'mdat', tamanho: 5000 }, { tipo: 'moov', tamanho: 1000 }], 6024)).toBe(true);
    // o caso de 21/10: mdat declara 19,25 MB, arquivo com 16,63 MB e sem moov
    expect(mp4Inteiro([{ tipo: 'ftyp', tamanho: 24 }, { tipo: 'mdat', tamanho: 19248785 }], 16627848)).toBe(false);
    // cortado só no fim do índice
    expect(mp4Inteiro([{ tipo: 'ftyp', tamanho: 24 }, { tipo: 'mdat', tamanho: 5000 }, { tipo: 'moov', tamanho: 1000 }], 5900)).toBe(false);
    // sem índice nenhum
    expect(mp4Inteiro([{ tipo: 'ftyp', tamanho: 24 }, { tipo: 'mdat', tamanho: 5000 }], 5024)).toBe(false);
    // caixa até o fim (tamanho 0) depois do índice
    expect(mp4Inteiro([{ tipo: 'ftyp', tamanho: 24 }, { tipo: 'moov', tamanho: 1000 }, { tipo: 'mdat', tamanho: 0 }], 9999)).toBe(true);
    expect(mp4Inteiro([{ tipo: 'ftyp', tamanho: 24 }, { tipo: 'mdat', tamanho: 0 }], 9999)).toBe(false);
  });
});

describe('decisão do comissário', () => {
  it('monta os argumentos', () => {
    expect(argumentosDaDecisao(false, 'dsq', '')).toEqual({ p_decisao: 'incidente_corrida' });
    expect(argumentosDaDecisao(true, 'advertencia', '9')).toEqual({ p_decisao: 'advertencia' });
    expect(argumentosDaDecisao(true, 'dsq', '')).toEqual({ p_decisao: 'dsq' });
    expect(argumentosDaDecisao(true, 'posicoes', '2')).toEqual({ p_decisao: 'penalidade', p_posicoes: 2 });
    expect(argumentosDaDecisao(true, 'posicoes', '1,5')).toBeNull();
    expect(argumentosDaDecisao(true, 'pontos', '7,5')).toEqual({ p_decisao: 'penalidade', p_pontos: 7.5 });
    expect(argumentosDaDecisao(true, 'pontos', '')).toBeNull();
    expect(argumentosDaDecisao(true, 'pontos', '-3')).toBeNull();
  });

  it('escreve a decisão', () => {
    expect(textoDaDecisao({ estado: 'penalidade', posicoes: 1, pontos_pi: null })).toBe('Procedente: perde 1 posição');
    expect(textoDaDecisao({ estado: 'penalidade', posicoes: null, pontos_pi: 7.5 })).toBe('Procedente: perde 7,5 PI');
    expect(textoDaDecisao({ estado: 'incidente_corrida', posicoes: null, pontos_pi: null })).toBe('Improcedente (incidente de corrida)');
  });
});

describe('votação dos comissários (seção 26.13)', () => {
  it('escreve o voto e o placar', () => {
    expect(textoDoVoto({ decisao: 'penalidade', posicoes: 2, pontos_pi: null })).toBe('Procedente: perde 2 posições');
    expect(textoDoVoto({ decisao: 'incidente_corrida', posicoes: null, pontos_pi: null })).toBe('Improcedente (incidente de corrida)');
    expect(textoDoPlacar({ a_favor: 3, contra: 1 })).toBe('Procedente por 3 a 1');
    expect(textoDoPlacar({ a_favor: 0, contra: 1 })).toBe('Improcedente por 1 a 0');
  });
});

describe('corte do vídeo do incidente (seção 26.8c)', () => {
  it('pede o corte quando passa do máximo ou de 20 MB, só com a duração lida', () => {
    expect(precisaCortar({ tamanho: 5e6, duracao: 10.4 }, 10)).toBe(false);
    expect(precisaCortar({ tamanho: 5e6, duracao: 10.6 }, 10)).toBe(true);
    expect(precisaCortar({ tamanho: 25 * 1024 * 1024, duracao: 8 }, 10)).toBe(true);
    expect(precisaCortar({ tamanho: 90e6, duracao: null }, 10)).toBe(false);
  });
  it('o trecho fica dentro do vídeo e dura até o máximo', () => {
    expect(trechoDoCorte(30, 5, 10)).toEqual({ inicio: 5, fim: 15 });
    expect(trechoDoCorte(30, 25, 10)).toEqual({ inicio: 20, fim: 30 });
    expect(trechoDoCorte(30, -3, 10)).toEqual({ inicio: 0, fim: 10 });
    expect(trechoDoCorte(8, 2, 10)).toEqual({ inicio: 0, fim: 8 });
  });
  it('a taxa da recodificação cabe nos 20 MB, entre 1 e 6 Mbps', () => {
    const t = taxaParaCaber(10);
    expect(t * 10 / 8).toBeLessThan(VIDEO_TAMANHO_MAX);
    expect(t).toBeLessThanOrEqual(6_000_000);
    expect(taxaParaCaber(1000)).toBe(1_000_000);
  });
  it('tempo curto', () => {
    expect(tempoCurto(7.9)).toBe('0:07');
    expect(tempoCurto(83)).toBe('1:23');
  });
});
