import { describe, expect, it } from 'vitest';
import { CLASSES_ACC, carrosDoTexto, minutosDoCampo, textoMinutos } from '../src/lib/acc';
import { jogoDo } from '../src/lib/f1';

describe('lobby de ACC (seção 71)', () => {
  it('reconhece o jogo do lobby', () => {
    expect(jogoDo({ jogo: 'acc' })).toBe('acc');
    expect(jogoDo({ jogo: null })).toBe('gt7');
  });

  it('classes iguais às de acc_classes() no banco', () => {
    expect([...CLASSES_ACC]).toEqual(['GT3', 'GT4', 'GT2', 'Porsche Cup', 'Super Trofeo', 'Ferrari Challenge', 'BMW M2 (TCX)']);
  });

  it('lista de carros digitada: sem espaços sobrando nem repetição', () => {
    expect(carrosDoTexto('  Porsche 992  GT3 R \n\nporsche 992 gt3 r\nFerrari 296 GT3\n')).toEqual(['Porsche 992 GT3 R', 'Ferrari 296 GT3']);
    expect(carrosDoTexto('')).toEqual([]);
  });

  it('minutos digitados', () => {
    expect(minutosDoCampo('')).toBeNull();
    expect(minutosDoCampo(' 30 ')).toBe(30);
    expect(minutosDoCampo('3,5')).toBeNaN();
  });

  it('texto dos minutos', () => {
    expect(textoMinutos(45)).toBe('45 min');
    expect(textoMinutos(60)).toBe('1 h');
    expect(textoMinutos(90)).toBe('1 h 30');
  });
});

import { sessoesAcc } from '../src/lib/acc';

describe('sessões do ACC na tela', () => {
  it('na ordem do jogo, só o que foi informado', () => {
    expect(sessoesAcc({ acc_treino_min: 15, minutos: 90 })).toEqual([['Treino', '15 min'], ['Corrida', '1 h 30']]);
    expect(sessoesAcc({ qualificacao_min: 10, minutos: 30 })).toEqual([['Classificação', '10 min'], ['Corrida', '30 min']]);
  });
});
