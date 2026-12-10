import { describe, expect, it } from 'vitest';
import { ausentesDoRascunho, extrairLinhas, largadaDoPrint, rascunhoDoPrint, resultadoDoRascunho } from '../supabase/functions/_shared/leitura.ts';
import type { PilotoDoGrid } from '../supabase/functions/_shared/csv.ts';

const COMPETITIVA = { competitiva: true, tolerancia: 2 };

// Resposta real do Llama 4 Scout (01/10) para uma foto da TV com o lobby ainda correndo.
const SCOUT = '{"linhas":[{"posicao":1,"piloto":"Reni_Live","tempo":"49:25.182","status":"FIN"},{"posicao":2,"piloto":"Nogueira","tempo":"+13.380","status":"FIN"},{"posicao":3,"piloto":"Rob","tempo":"+23.915","status":"FIN"},{"posicao":4,"piloto":"Ivo Paddock","tempo":"+50.330","status":"FIN"},{"posicao":5,"piloto":"Rafa Bozzi","tempo":"+1:19.143","status":"FIN"},{"posicao":6,"piloto":"Sodre","tempo":"+1:30.765","status":"FIN"},{"posicao":7,"piloto":"Belchior","tempo":"Correndo...","status":"CORRENDO"},{"posicao":8,"piloto":"CarlosBraga","tempo":"Correndo...","status":"CORRENDO"}]}';

// No app, cada um tem um ID da PSN; o print mostra o nome no GT7.
const GRID: PilotoDoGrid[] = [
  { id: 'a', psnId: 'reni_live', nomeGt7: 'Reni_Live' },
  { id: 'b', psnId: 'nogueira_gt', nomeGt7: 'Nogueira' },
  { id: 'c', psnId: 'Rob_SP', nomeGt7: 'Rob' },
  { id: 'd', psnId: 'ivoracingofc', nomeGt7: 'Ivo Paddock' },
  { id: 'e', psnId: 'RafaBozzi', nomeGt7: 'Rafa Bozi' },          // 1 letra de diferença
  { id: 'f', psnId: 'vitorsoodre', nomeGt7: 'Sodre' },
  { id: 'g', psnId: 'Belchior77', nomeGt7: 'Belchior' },
  { id: 'h', psnId: 'CarlosBraga', nomeGt7: 'Carlos' },
  { id: 'i', psnId: 'Faltou_GT', nomeGt7: 'Faltou' },            // não aparece no print
];

describe('extrairLinhas', () => {
  it('lê a resposta real do Scout', () => {
    const l = extrairLinhas(SCOUT);
    expect(l).toHaveLength(8);
    expect(l[0]).toEqual({ posicao: 1, piloto: 'Reni_Live', status: 'FIN', melhorVolta: null });
    expect(l[3].piloto).toBe('Ivo Paddock');
    expect(l[6].status).toBe('INCERTO');
  });

  it('aceita cerca ```json e texto em volta (Mistral)', () => {
    const l = extrairLinhas('Aqui está:\n```json\n{"linhas":[{"posicao":1,"piloto":"A_B","tempo":"1:00.000","status":"FIN"}]}\n```');
    expect(l).toEqual([{ posicao: 1, piloto: 'A_B', status: 'FIN', melhorVolta: null }]);
  });

  it('aceita a lista solta e objeto já interpretado', () => {
    expect(extrairLinhas('[{"posicao":"2º","piloto":"X"}]')[0].posicao).toBe(2);
    expect(extrairLinhas({ linhas: [{ posicao: 1, piloto: 'Y', status: 'DNF' }] })[0].status).toBe('DNF');
  });

  it('deduz o status pelo tempo', () => {
    const l = extrairLinhas({ linhas: [
      { piloto: 'A', tempo: '+1 volta' },
      { piloto: 'B', tempo: 'DNF' },
      { piloto: 'C', tempo: 'Desclassificado' },
      { piloto: 'D', tempo: 'Correndo...', status: 'FIN' },
      { piloto: 'E', tempo: '', status: '' },
    ] });
    expect(l.map((x) => x.status)).toEqual(['FIN', 'DNF', 'DSQ', 'INCERTO', 'INCERTO']);
  });

  it('limpa nome com separador do CSV e ignora linha sem nome', () => {
    const l = extrairLinhas({ linhas: [{ posicao: 1, piloto: ' Ana;\nGT ' }, { posicao: 2, piloto: '' }, null, 'lixo'] });
    expect(l).toEqual([{ posicao: 1, piloto: 'Ana GT', status: 'INCERTO', melhorVolta: null }]);
  });

  it('melhor volta só no formato m:ss.mmm', () => {
    const l = extrairLinhas({ linhas: [
      { piloto: 'A', status: 'FIN', melhor_volta: '2:17.904' },
      { piloto: 'B', status: 'FIN', melhor_volta: '--:--.---' },
    ] });
    expect(l.map((x) => x.melhorVolta)).toEqual(['2:17.904', null]);
  });

  it.each([
    ['', 'não devolveu uma tabela'],
    ['Não consigo ler esta imagem.', 'não devolveu uma tabela'],
    ['{"linhas":[{"posicao":1,"piloto":"A"', 'não devolveu uma tabela'],
    ['{"linhas":[{"posicao":1,"piloto":"A"},]}', 'incompleta'],
    ['{"resultado":[]}', 'não devolveu uma tabela'],
    ['{"linhas":[]}', 'nenhum piloto'],
    [null, 'não devolveu uma tabela'],
    [42, 'não devolveu uma tabela'],
  ])('resposta malformada %j', (resposta, erro) => {
    expect(() => extrairLinhas(resposta)).toThrow(erro);
  });
});

describe('rascunhoDoPrint', () => {
  const r = rascunhoDoPrint(SCOUT, GRID, COMPETITIVA);

  it('uma linha por piloto lido, na ordem do print', () => {
    expect(r.map((l) => l.nomeLido)).toEqual(['Reni_Live', 'Nogueira', 'Rob', 'Ivo Paddock', 'Rafa Bozzi', 'Sodre', 'Belchior', 'CarlosBraga']);
  });

  it('reconhece pelo nome no GT7', () => {
    expect(r.slice(0, 4).map((l) => l.pilotoId)).toEqual(['a', 'b', 'c', 'd']);
  });

  it('corrige até 2 letras com aviso (mesma regra do CSV)', () => {
    expect(r[4]).toMatchObject({ pilotoId: 'e', aviso: '"Rafa Bozzi" corrigido para RafaBozzi.' });
  });

  it('reconhece pelo ID da PSN quando o print mostra o ID', () => {
    expect(r[7].pilotoId).toBe('h');
  });

  it('"Correndo…" fica sem status, para o host escolher', () => {
    expect(r.map((l) => l.status)).toEqual(['FIN', 'FIN', 'FIN', 'FIN', 'FIN', 'FIN', null, null]);
  });

  it('ordena pela posição lida', () => {
    const d = rascunhoDoPrint({ linhas: [{ posicao: 2, piloto: 'Rob', status: 'FIN' }, { posicao: 1, piloto: 'Sodre', status: 'FIN' }] }, GRID, COMPETITIVA);
    expect(d.map((l) => l.pilotoId)).toEqual(['f', 'c']);
  });

  it('nome fora do grid e nome ambíguo ficam sem piloto, com aviso', () => {
    const grid: PilotoDoGrid[] = [...GRID, { id: 'x', psnId: 'Rob_2', nomeGt7: 'Rob' }];
    const d = rascunhoDoPrint({ linhas: [
      { posicao: 1, piloto: 'Desconhecido_XYZ', status: 'FIN' },
      { posicao: 2, piloto: 'Rob', status: 'FIN' },
    ] }, grid, COMPETITIVA);
    expect(d[0]).toMatchObject({ pilotoId: null });
    expect(d[0].aviso).toContain('não está no grid');
    expect(d[1]).toMatchObject({ pilotoId: null });
    expect(d[1].aviso).toContain('mais de um piloto');
  });

  it('melhor volta vira milissegundos', () => {
    const d = rascunhoDoPrint({ linhas: [{ posicao: 1, piloto: 'Rob', status: 'FIN', melhor_volta: '2:17.904' }] }, GRID, COMPETITIVA);
    expect(d[0].melhorVoltaMs).toBe(137904);
  });
});

describe('resultadoDoRascunho', () => {
  const r = rascunhoDoPrint(SCOUT, GRID, COMPETITIVA);

  it('bloqueia enquanto houver "Correndo…" e piloto do grid fora do print', () => {
    const f = resultadoDoRascunho(r, GRID, COMPETITIVA);
    expect(f.avisos.filter((a) => a.bloqueia).map((a) => a.texto)).toEqual([
      'Belchior77 ainda aparecia correndo no print: escolha FIN ou DNF.',
      'CarlosBraga ainda aparecia correndo no print: escolha FIN ou DNF.',
      'Faltou_GT está no grid, mas não foi encontrado no print: inclua na ordem ou marque como DNS.',
    ]);
  });

  it('ausentes: pilotos do grid sem linha no rascunho', () => {
    expect(ausentesDoRascunho(r, GRID).map((g) => g.psnId)).toEqual(['Faltou_GT']);
  });

  it('com os status escolhidos e o ausente marcado DNS pelo host: posições e DNS', () => {
    const ajustado = [
      ...r.map((l, i) => (i === 6 ? { ...l, status: 'FIN' as const } : i === 7 ? { ...l, status: 'DNF' as const } : l)),
      { nomeLido: 'Faltou_GT', pilotoId: 'i', status: 'DNS' as const, melhorVoltaMs: null, aviso: null },
    ];
    const f = resultadoDoRascunho(ajustado, GRID, COMPETITIVA);
    expect(f.avisos.some((a) => a.bloqueia)).toBe(false);
    expect(f.linhas.map((l) => [l.nome, l.posicao, l.status])).toEqual([
      ['reni_live', 1, 'FIN'], ['nogueira_gt', 2, 'FIN'], ['Rob_SP', 3, 'FIN'], ['ivoracingofc', 4, 'FIN'],
      ['RafaBozzi', 5, 'FIN'], ['vitorsoodre', 6, 'FIN'], ['Belchior77', 7, 'FIN'], ['CarlosBraga', 8, 'DNF'],
      ['Faltou_GT', null, 'DNS'],
    ]);
    expect(f.linhas[3].nomeOriginal).toBe('Ivo Paddock');
  });

  it('linha sem piloto bloqueia até o host escolher', () => {
    const f = resultadoDoRascunho([{ nomeLido: 'Fulano', pilotoId: null, status: 'FIN', melhorVoltaMs: null, aviso: null }], GRID, COMPETITIVA);
    expect(f.avisos[0]).toMatchObject({ texto: '"Fulano": escolha quem é o piloto.', bloqueia: true });
  });

  it('nome fora do lobby não entra no resultado nem bloqueia, e não muda as posições', () => {
    const grid = GRID.filter((g) => g.id === 'c');
    const f = resultadoDoRascunho([
      { nomeLido: 'Intruso', pilotoId: null, foraDoLobby: true, status: 'FIN', melhorVoltaMs: null, aviso: null },
      { nomeLido: 'Rob', pilotoId: 'c', status: 'FIN', melhorVoltaMs: null, aviso: null },
    ], grid, COMPETITIVA);
    expect(f.linhas.map((l) => [l.nome, l.posicao])).toEqual([['Rob_SP', 1]]);
    expect(f.avisos.some((a) => a.bloqueia)).toBe(false);
  });

  it('piloto escolhido duas vezes bloqueia', () => {
    const l = { nomeLido: 'Rob', pilotoId: 'c', status: 'FIN' as const, melhorVoltaMs: null, aviso: null };
    const f = resultadoDoRascunho([l, { ...l, nomeLido: 'Robb' }], GRID, COMPETITIVA);
    expect(f.avisos.some((a) => a.bloqueia && a.texto.includes('repetido'))).toBe(true);
  });

  it('amistosa: sem conta entra, "deixar de fora" (DNS) não entra', () => {
    const amistosa = { competitiva: false, tolerancia: 2 };
    const grid = GRID.filter((g) => g.id === 'c');
    const f = resultadoDoRascunho([
      { nomeLido: 'Convidado', pilotoId: null, semConta: true, status: 'FIN', melhorVoltaMs: null, aviso: null },
      { nomeLido: 'Rob', pilotoId: 'c', status: 'DNS', melhorVoltaMs: null, aviso: null },
    ], grid, amistosa);
    expect(f.linhas).toEqual([{ pilotoId: null, nome: 'Convidado', nomeOriginal: 'Convidado', posicao: 1, status: 'FIN', melhorVoltaMs: null }]);
    expect(f.avisos.some((a) => a.bloqueia)).toBe(false);
  });

  it('amistosa: ausente do print também bloqueia até o host decidir', () => {
    const f = resultadoDoRascunho([], GRID.filter((g) => g.id === 'c'), { competitiva: false, tolerancia: 2 });
    expect(f.avisos).toEqual([{ linha: null, texto: 'Rob_SP está no grid, mas não foi encontrado no print: inclua na ordem ou deixe de fora.', bloqueia: true }]);
  });
});

// Print da classificação (seção 46.1a): a IA devolve a ordem do grid de largada.
describe('largadaDoPrint', () => {
  const GRID_LIDO = '```json\n{"linhas":[{"posicao":2,"piloto":"Nogueira","melhor_volta":"1:35.900"},{"posicao":1,"piloto":"Sodre","melhor_volta":"1:35.123"},'
    + '{"posicao":3,"piloto":"Rafa Bozzi","melhor_volta":""},{"posicao":4,"piloto":"Visitante_99","melhor_volta":""},{"posicao":5,"piloto":"Rob"},{"posicao":6,"piloto":"Rob"}]}\n```';

  it('devolve os pilotos do lobby na ordem do grid, com o tempo da pole', () => {
    const g = largadaDoPrint(GRID_LIDO, GRID, COMPETITIVA);
    expect(g.ordem).toEqual(['f', 'b', 'e', 'c']);
    expect(g.tempoPoleMs).toBe(95123);
  });

  it('nome de fora do lobby e nome repetido ficam de fora, para o host conferir', () => {
    expect(largadaDoPrint(GRID_LIDO, GRID, COMPETITIVA).naoReconhecidos).toEqual(['Visitante_99', 'Rob']);
  });

  it('sem o 1º reconhecido, não há tempo da pole', () => {
    const g = largadaDoPrint('{"linhas":[{"posicao":1,"piloto":"Visitante_99","melhor_volta":"1:30.000"},{"posicao":2,"piloto":"Rob","melhor_volta":"1:31.000"}]}', GRID, COMPETITIVA);
    expect(g.ordem).toEqual(['c']);
    expect(g.tempoPoleMs).toBeNull();
  });
});
