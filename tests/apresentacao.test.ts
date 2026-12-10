import { describe, expect, it } from 'vitest';
import {
  ALTO_MAX_CELULAR, aproximarPose, comprimentoDoRisco, forcaDosRaios, forcaDosRiscos, fracaoNoTempo, PONTOS_CHAVE,
  poseNaRolagem, poseNaTela, poseParada, progressoDaRolagem, qualidade, suavizar, velocidadeDoQuadro, velocidadeSuave,
  VELOCIDADE_DOS_RAIOS,
} from '../src/lib/apresentacao';

describe('apresentação: pontos-chave da rolagem', () => {
  it('progresso vai de 0 a 1 e não passa dos limites', () => {
    expect(progressoDaRolagem(0, 5000, 800)).toBe(0);
    expect(progressoDaRolagem(4200, 5000, 800)).toBe(1);
    expect(progressoDaRolagem(2100, 5000, 800)).toBeCloseTo(0.5);
    expect(progressoDaRolagem(-50, 5000, 800)).toBe(0);
    expect(progressoDaRolagem(9999, 5000, 800)).toBe(1);
    expect(progressoDaRolagem(0, 600, 800)).toBe(0); // página menor que a janela
  });

  it('em cada ponto-chave, a pose é a do ponto', () => {
    for (const { progresso, ...pose } of PONTOS_CHAVE) {
      const p = poseNaRolagem(progresso);
      for (const [campo, valor] of Object.entries(pose)) expect(p[campo as keyof typeof p]).toBeCloseTo(valor);
    }
  });

  it('entre dois pontos, fica no meio do caminho (curva suave)', () => {
    const [a, b] = PONTOS_CHAVE;
    const meio = poseNaRolagem((a.progresso + b.progresso) / 2);
    expect(meio.x).toBeCloseTo((a.x + b.x) / 2);
    expect(meio.giroY).toBeCloseTo((a.giroY + b.giroY) / 2);
    // perto do ponto, anda pouco (começa devagar)
    const perto = poseNaRolagem(a.progresso + 0.01);
    expect(Math.abs(perto.x - a.x)).toBeLessThan(Math.abs(b.x - a.x) * 0.01);
  });

  it('fora de 0 a 1, fica na primeira ou na última pose', () => {
    expect(poseNaRolagem(-1).x).toBeCloseTo(PONTOS_CHAVE[0].x);
    expect(poseNaRolagem(2).y).toBeCloseTo(PONTOS_CHAVE[PONTOS_CHAVE.length - 1].y);
  });

  it('nas seções 01 a 04, o capacete troca de lado a cada seção', () => {
    const lados = PONTOS_CHAVE.slice(1, 5).map((c) => Math.sign(c.x));
    expect(lados).toEqual([1, -1, 1, -1]);
    // e fica virado para o meio da tela
    for (const c of PONTOS_CHAVE.slice(1, 5)) expect(Math.sign(c.giroY)).toBe(-Math.sign(c.x));
  });

  it('suavizar começa e termina parado', () => {
    expect(suavizar(0)).toBe(0);
    expect(suavizar(1)).toBe(1);
    expect(suavizar(0.5)).toBeCloseTo(0.5);
    expect(suavizar(2)).toBe(1);
  });

  it('no celular, o capacete fica menor, mais perto do centro e no alto, sem passar do topo', () => {
    const pose = poseNaRolagem(0.2);
    const cel = poseNaTela(pose, true);
    expect(cel.escala).toBeLessThan(pose.escala);
    expect(Math.abs(cel.x)).toBeLessThan(Math.abs(pose.x));
    expect(cel.y).toBeGreaterThan(pose.y);
    for (const c of PONTOS_CHAVE) {
      const p = poseNaTela(c, true);
      expect(p.y + p.escala * 1.25).toBeLessThanOrEqual(ALTO_MAX_CELULAR + 1e-9);
    }
    expect(poseNaTela(pose, false)).toBe(pose);
  });

  it('a pose se aproxima do alvo e para', () => {
    const a = poseNaRolagem(0), b = poseNaRolagem(1);
    let p = a;
    for (let i = 0; i < 400; i++) p = aproximarPose(p, b, 0.07);
    expect(poseParada(p, b)).toBe(true);
    expect(poseParada(a, b)).toBe(false);
  });
});

describe('apresentação: força do efeito pela velocidade', () => {
  it('parado, sem riscos nem raios', () => {
    expect(velocidadeDoQuadro(0, 0)).toBe(0);
    expect(forcaDosRiscos(0)).toBe(0);
    expect(forcaDosRaios(0)).toBe(0);
  });

  it('a velocidade cresce com o deslocamento e o giro, até 1', () => {
    expect(velocidadeDoQuadro(0.01, 0)).toBeGreaterThan(velocidadeDoQuadro(0.005, 0));
    expect(velocidadeDoQuadro(0, 0.1)).toBeGreaterThan(0);
    expect(velocidadeDoQuadro(0, -0.1)).toBe(velocidadeDoQuadro(0, 0.1));
    expect(velocidadeDoQuadro(1, 1)).toBe(1);
  });

  it('riscos mais fortes e mais longos quanto mais rápido', () => {
    expect(forcaDosRiscos(0.3)).toBeGreaterThan(forcaDosRiscos(0.1));
    expect(forcaDosRiscos(1)).toBe(1);
    expect(comprimentoDoRisco(1, 0.8, 1)).toBeGreaterThan(comprimentoDoRisco(1, 0.2, 1));
    expect(comprimentoDoRisco(1, 0.5, 0.5)).toBeCloseTo(comprimentoDoRisco(1, 0.5, 1) / 2);
  });

  it('raios só acima da velocidade dos raios', () => {
    expect(forcaDosRaios(VELOCIDADE_DOS_RAIOS)).toBe(0);
    expect(forcaDosRaios(VELOCIDADE_DOS_RAIOS - 0.05)).toBe(0);
    expect(forcaDosRaios(VELOCIDADE_DOS_RAIOS + 0.1)).toBeGreaterThan(0);
    expect(forcaDosRaios(1)).toBe(1);
    // os riscos aparecem antes dos raios
    expect(forcaDosRiscos(VELOCIDADE_DOS_RAIOS)).toBeGreaterThan(0);
  });

  it('a velocidade sentida sobe rápido e desce devagar', () => {
    const sobe = velocidadeSuave(0, 1);
    const desce = 1 - velocidadeSuave(1, 0);
    expect(sobe).toBeGreaterThan(desce);
  });

  it('em aparelho lento (menos quadros), anda o mesmo no mesmo tempo', () => {
    // 2 quadros de 60/s = 1 quadro de 30/s
    const k60 = fracaoNoTempo(0.07, 1000 / 60);
    expect(k60).toBeCloseTo(0.07);
    const duasVezes = 1 - (1 - k60) * (1 - k60);
    expect(fracaoNoTempo(0.07, 2000 / 60)).toBeCloseTo(duasVezes);
    expect(fracaoNoTempo(0.07, 0)).toBe(0);
  });

  it('celular desenha menos', () => {
    const cel = qualidade(true), pc = qualidade(false);
    expect(cel.riscos).toBeLessThan(pc.riscos);
    expect(cel.raios).toBeLessThan(pc.raios);
    expect(cel.textura).toBeLessThan(pc.textura);
    expect(cel.segmentos[0]).toBeLessThan(pc.segmentos[0]);
    expect(cel.pixelRatioMax).toBeLessThanOrEqual(1.5);
  });
});
