import { describe, expect, it } from 'vitest';
import {
  CHAVES_F1, EQUIPES_F1, F1_CORRIDAS_MAX, PISTAS_F1, corridasDoLobby, QUALIFICACAO_F1, QUALIFICACAO_F1_MIN, VAGAS_MAX,
  erroDoEaId, especificacoesF1, gamertagValida, jogoDo, normalizarEaId, normalizarGamertag, requisitosGamertag, textoDistancia,
} from '../src/lib/f1';
import { chaveDaPista, fotoDaPista, nomeCurtoDaPista } from '../src/lib/pistas';
import { tracadoDaPista } from '../src/componentes/TracadoPista';
import { carrosDaCategoria, carrosPermitidos } from '../src/lib/carros';
import { extrairLinhas, PROMPT_LEITURA_F1 } from '../supabase/functions/_shared/leitura';

// Lobby de F1 (seção 62 da especificação).
describe('lobby de F1', () => {
  it('lobby sem jogo é do GT7', () => {
    expect(jogoDo({})).toBe('gt7');
    expect(jogoDo({ jogo: 'f1' })).toBe('f1');
    expect(VAGAS_MAX).toEqual({ gt7: 16, f1: 20, acc: 30 });
  });

  it('todo circuito do F1 25 tem chave, foto e traçado; os do GT7 usam os de lá', () => {
    const chave = (trecho: string) => chaveDaPista(PISTAS_F1.find((p) => p.includes(trecho))!);
    expect(chave('Interlagos')).toBe('interlagos');
    expect(chave('Spa')).toBe('spa');
    expect(chave('Monza')).toBe('monza');
    expect(chave('Suzuka')).toBe('suzuka');
    expect(chave('Imola')).toBe('imola');
    expect(chave('Yas Marina')).toBe('yas_marina');
    expect(chave('Barcelona')).toBe('catalunya');
    expect(chave('Gilles')).toBe('gilles_villeneuve');
    expect(chave('Monaco')).toBe('monaco');
    expect(chave('Americas')).toBe('cota');
    expect(chave('Hermanos')).toBe('hermanos_rodriguez');
    expect(chave('Lusail')).toBe('lusail');
    for (const p of PISTAS_F1) {
      expect(fotoDaPista(p), p).not.toBeNull();
      expect(tracadoDaPista(p), p).not.toBeNull();
    }
    expect(new Set(PISTAS_F1.filter((p) => !p.includes('invertida')).map(chaveDaPista)).size).toBe(24);
  });

  it('traçado invertido usa a foto e o traçado da pista, com "invertida" no nome', () => {
    expect(chaveDaPista('Red Bull Ring invertida')).toBe('red_bull_ring');
    expect(chaveDaPista('Silverstone invertida')).toBe('silverstone');
    expect(chaveDaPista('Zandvoort reverse')).toBe('zandvoort');
    expect(nomeCurtoDaPista('Red Bull Ring invertida')).toBe('Red Bull Ring invertida');
    expect(nomeCurtoDaPista('Red Bull Ring (Áustria)')).toBe('Red Bull Ring');
    expect(nomeCurtoDaPista('Circuit de Monaco')).toBe('Mônaco');
  });

  it('mais de uma corrida: a 1 é a pista do lobby; as outras vêm da configuração (seção 62.10)', () => {
    const cfg = { f1_distancia: '50%', f1_corridas: [{ pista: 'Circuit de Monaco', distancia: '25%' }, { pista: 'Monza' }] };
    expect(corridasDoLobby({ pista: 'Interlagos', jogo: 'f1', configuracoes: cfg })).toEqual([
      { numero: 1, pista: 'Interlagos', distancia: '50%' },
      { numero: 2, pista: 'Circuit de Monaco', distancia: '25%' },
      { numero: 3, pista: 'Monza', distancia: null },
    ]);
    // No GT7 a lista não vale (o banco também tira a chave)
    expect(corridasDoLobby({ pista: 'Spa', jogo: 'gt7', configuracoes: cfg })).toHaveLength(1);
    expect(corridasDoLobby({ pista: 'Spa', configuracoes: null })).toEqual([{ numero: 1, pista: 'Spa', distancia: null }]);
    expect(F1_CORRIDAS_MAX).toBe(3);
    expect(CHAVES_F1).toContain('f1_corridas');
    const { principais } = especificacoesF1(cfg);
    expect(principais).toContainEqual(['Corridas', '2ª Mônaco (25%) · 3ª Monza']);
    expect(principais).toContainEqual(['Distância da 1ª', '50% da distância']);
    expect(especificacoesF1({ f1_distancia: '50%' }).principais).toContainEqual(['Distância', '50% da distância']);
  });

  it('cada qualificação tem os minutos da Agenda (sem qualificação, nenhum)', () => {
    for (const q of QUALIFICACAO_F1) expect(q in QUALIFICACAO_F1_MIN).toBe(true);
    expect(QUALIFICACAO_F1_MIN['Sem qualificação']).toBeNull();
    expect(QUALIFICACAO_F1_MIN.Curta).toBe(18);
  });

  it('distância em texto', () => {
    expect(textoDistancia('50%')).toBe('50% da distância');
    expect(textoDistancia('5 voltas')).toBe('5 voltas');
    expect(textoDistancia(undefined)).toBeNull();
  });

  it('configuração na página do lobby: só o que foi informado, na ordem', () => {
    const e = especificacoesF1({ f1_distancia: '25%', crossplay: true, f1_parc_ferme: false, dano: 'Padrão', clima: 'Chuva' });
    expect(e.principais).toEqual([['Distância', '25% da distância'], ['Clima', 'Chuva'], ['Crossplay', 'Ligado (PS5, Xbox e PC)']]);
    expect(e.outras).toEqual([['Danos', 'Padrão'], ['Parc fermé', 'Não']]);
    expect(especificacoesF1({})).toEqual({ principais: [], outras: [] });
  });

  it('o formulário conhece as chaves que manda (as outras ficam ao editar)', () => {
    for (const c of ['f1_qualificacao', 'f1_distancia', 'crossplay', 'carros_permitidos', 'regras_host', 'discord']) {
      expect(CHAVES_F1).toContain(c);
    }
    expect(CHAVES_F1).not.toContain('exclusivo');
  });

  it('EA ID: a mesma regra do banco', () => {
    expect(normalizarEaId('  Piloto  F1_um ')).toBe('Piloto F1_um');
    expect(erroDoEaId('')).toBeNull();
    expect(erroDoEaId('ab')).toBeNull();
    expect(erroDoEaId('a')).toMatch(/2 a 30/);
    expect(erroDoEaId('x'.repeat(31))).toMatch(/2 a 30/);
    expect(erroDoEaId('a,b')).toMatch(/vírgula/);
  });

  it('Gamertag do Xbox: nome, espaço e o número depois do #; vírgula não', () => {
    for (const g of ['Major Nelson#881', 'Vitor', 'abc123', 'Nome Com Quinze', 'Jogador#1234']) expect(gamertagValida(g), g).toBe(true);
    for (const g of ['', ' #12', 'Com,Virgula', 'NomeComDezesseis', 'Nome#', 'Nome#12a', ' espaco no fim ' + '#x']) expect(gamertagValida(g), g).toBe(false);
    expect(normalizarGamertag('  Major   Nelson#881 ')).toBe('Major Nelson#881');
    expect(requisitosGamertag('Major Nelson#881').every((r) => r.ok)).toBe(true);
  });

  it('na dupla da F1, o "carro" é a equipe', () => {
    expect(carrosDaCategoria('F1')).toEqual(EQUIPES_F1);
    expect(carrosDaCategoria('F2')).toBeNull();
    expect(carrosPermitidos('F1', ['Ferrari', 'McLaren'])).toEqual(['Ferrari', 'McLaren']);
  });

  it('leitura do print da F1: mesmo formato de resposta, "+1 Lap" conta como terminou', () => {
    expect(PROMPT_LEITURA_F1).toContain('F1 25');
    const linhas = extrairLinhas('{"linhas":[{"posicao":1,"piloto":"Vitor_F1","tempo":"1:24:05.182","status":"FIN","melhor_volta":"1:27.904"},'
      + '{"posicao":2,"piloto":"Outro","tempo":"+1 Lap","status":""},{"posicao":3,"piloto":"Terceiro","tempo":"DNF","status":"DNF"}]}');
    expect(linhas.map((l) => l.status)).toEqual(['FIN', 'FIN', 'DNF']);
    expect(linhas[0].melhorVolta).toBe('1:27.904');
  });
});
