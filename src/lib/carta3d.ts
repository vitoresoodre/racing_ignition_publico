/**
 * A carta em escudo em 3D de verdade (Loja da carta, seção 73.8), com Three.js. Só é carregada
 * por import dinâmico quando aparece uma carta com layout de escudo, para não pesar o resto do app.
 *
 * O escudo é o contorno de `cartaEscudo.ts` extrudado (espessura e bisel, a borda de metal); a
 * frente e o verso são o desenho do canvas como textura, com verniz (clearcoat) que pega a luz.
 * Arrastar gira para os lados (e dá para ver o verso) e inclina um pouco para cima e para baixo;
 * solta, ela balança devagar de volta para a frente. Uma luz passa pela carta conforme o ângulo.
 * Com `holo` (seção 73.11), a frente ganha o brilho de tazo antigo: arco-íris holográfico com a
 * trama fina de prisma e pontinhos de brilho, que mudam de cor conforme o giro. Com `camada`, o
 * fundo fica atrás da frente (que tem a janela vazada) e desliza conforme o giro (lenticular).
 */
import * as THREE from 'three';
import { RoomEnvironment } from 'three/examples/jsm/environments/RoomEnvironment.js';
import { tracarEscudo } from './cartaEscudo';

export interface OpcoesCarta3D {
  frente: HTMLCanvasElement;
  verso: HTMLCanvasElement;
  /** Cor do metal da borda. */
  metal: string;
  /** Sem o balanço sozinho (reduzir movimento): só gira quando arrasta. */
  parada: boolean;
  /** Brilho holográfico de tazo antigo na frente. */
  holo?: boolean;
  /** Fundo que desliza por trás da frente vazada (lenticular). */
  camada?: HTMLCanvasElement | null;
}
export interface Carta3D { destruir: () => void }

const LARGURA = 2.6;
const ALTURA = 3.61;
const ESPESSURA = 0.05;
const BISEL = 0.035;

/** O contorno no plano da carta (centro na origem, y para cima). */
function formato(): THREE.Shape {
  const s = new THREE.Shape();
  tracarEscudo(s, (x, y) => [(x - 0.5) * LARGURA, (0.5 - y) * ALTURA]);
  s.closePath();
  return s;
}

/** O contorno com UV de 0 a 1 no retângulo da carta. */
function geometriaFace(): THREE.ShapeGeometry {
  const g = new THREE.ShapeGeometry(formato(), 32);
  const pos = g.getAttribute('position');
  const uv = g.getAttribute('uv');
  for (let i = 0; i < pos.count; i++) uv.setXY(i, pos.getX(i) / LARGURA + 0.5, pos.getY(i) / ALTURA + 0.5);
  uv.needsUpdate = true;
  return g;
}

/**
 * Brilho por cima da face: uma faixa de luz em diagonal que corre conforme o giro (uAng) e um
 * leve reflexo nas bordas. Somado (additive), sem apagar o desenho.
 */
function brilho(): THREE.ShaderMaterial {
  return new THREE.ShaderMaterial({
    transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, toneMapped: false,
    uniforms: { uAng: { value: 0 }, uIncl: { value: 0 }, uForca: { value: 1 } },
    vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }',
    fragmentShader: `
      varying vec2 vUv; uniform float uAng; uniform float uIncl; uniform float uForca;
      void main(){
        float d = vUv.x * 0.8 + vUv.y * 0.55;
        float centro = 0.7 + sin(uAng) * 1.1 + uIncl * 0.8;
        float faixa = exp(-pow((d - centro) * 6.0, 2.0)) * 0.45;
        float fina = exp(-pow((d - centro - 0.16) * 18.0, 2.0)) * 0.25;
        float borda = smoothstep(0.42, 0.5, max(abs(vUv.x - 0.5), abs(vUv.y - 0.5) * 0.95)) * 0.12;
        float a = (faixa + fina + borda) * uForca;
        gl_FragColor = vec4(vec3(1.0, 0.96, 0.88) * a, a);
      }`,
  });
}

/**
 * Holográfico de tazo antigo (seção 73.11): o arco-íris corre pela carta conforme o giro (uAng) e a
 * inclinação (uIncl), com a trama de prisma (anéis finos e linhas em diagonal) e pontinhos que
 * piscam. Mais forte numa faixa larga que acompanha a luz; somado, sem apagar o desenho.
 */
function holografico(): THREE.ShaderMaterial {
  return new THREE.ShaderMaterial({
    transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, toneMapped: false,
    uniforms: { uAng: { value: 0 }, uIncl: { value: 0 } },
    vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }',
    fragmentShader: `
      varying vec2 vUv; uniform float uAng; uniform float uIncl;
      vec3 arco(float h){ return clamp(abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0); }
      float sorteio(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
      void main(){
        vec2 uv = vec2(vUv.x, vUv.y * 1.39);
        float d = vUv.x * 0.75 + vUv.y * 0.6;
        float h = fract(d * 1.3 + uAng * 0.55 + uIncl * 0.9);
        vec3 cor = arco(h);
        vec2 c = vec2(0.5 + sin(uAng) * 0.6, 0.75 - uIncl);
        float aneis = 0.5 + 0.5 * sin(length(uv - c) * 160.0 - uAng * 9.0);
        float linhas = 0.5 + 0.5 * sin((vUv.x - vUv.y) * 260.0 + uAng * 4.0);
        float trama = mix(0.35, 1.0, aneis * 0.6 + linhas * 0.4);
        float centro = 0.65 + sin(uAng) * 1.2 + uIncl * 0.9;
        float faixa = exp(-pow((d - centro) * 2.4, 2.0));
        vec2 cel = floor(uv * 70.0), dentro = fract(uv * 70.0) - 0.5;
        float s = sorteio(cel);
        float ponto = smoothstep(0.22, 0.0, length(dentro));
        float pisca = step(0.993, s) * ponto * pow(max(0.0, sin(uAng * 7.0 + s * 40.0 + uIncl * 9.0)), 6.0);
        float a = (0.035 + 0.22 * faixa) * trama;
        vec3 rgb = cor * a + vec3(pisca * (0.4 + faixa));
        gl_FragColor = vec4(rgb, max(a, pisca));
      }`,
  });
}

/**
 * Fundo lenticular: a camada desliza pela janela da frente conforme o giro e a inclinação, como
 * se estivesse mais fundo na carta. A camada já vem ampliada, para a borda nunca aparecer.
 */
function lenticular(textura: THREE.Texture): THREE.ShaderMaterial {
  return new THREE.ShaderMaterial({
    toneMapped: false,
    uniforms: { uMapa: { value: textura }, uAng: { value: 0 }, uIncl: { value: 0 } },
    vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }',
    fragmentShader: `
      varying vec2 vUv; uniform sampler2D uMapa; uniform float uAng; uniform float uIncl;
      void main(){
        vec2 desvio = vec2(-sin(uAng) * 0.032, uIncl * 0.07);
        gl_FragColor = texture2D(uMapa, vUv + desvio);
        #include <colorspace_fragment>
      }`,
  });
}

/** Face plana: o desenho com as cores do canvas e o brilho por cima. */
function face(textura: THREE.Texture, z: number, verso: boolean, matBrilho: THREE.ShaderMaterial, matHolo?: THREE.ShaderMaterial, matFundo?: THREE.ShaderMaterial): THREE.Group {
  const grupo = new THREE.Group();
  const g = geometriaFace();
  if (matFundo) {
    const fundo = new THREE.Mesh(g, matFundo);
    fundo.position.z = -0.0005; fundo.renderOrder = 0;
    grupo.add(fundo);
  }
  const desenho = new THREE.Mesh(g, new THREE.MeshBasicMaterial({ map: textura, toneMapped: false, transparent: !!matFundo }));
  desenho.renderOrder = 1;
  grupo.add(desenho);
  const luz = new THREE.Mesh(g, matBrilho);
  luz.position.z = 0.001; luz.renderOrder = 2;
  grupo.add(luz);
  if (matHolo) {
    const holo = new THREE.Mesh(g, matHolo);
    holo.position.z = 0.0015; holo.renderOrder = 3;
    grupo.add(holo);
  }
  grupo.position.z = z;
  if (verso) grupo.rotation.y = Math.PI;
  return grupo;
}

export function montarCarta3D(palco: HTMLElement, op: OpcoesCarta3D): Carta3D {
  const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1;
  renderer.domElement.style.touchAction = 'pan-y';
  palco.appendChild(renderer.domElement);

  const cena = new THREE.Scene();
  const pmrem = new THREE.PMREMGenerator(renderer);
  const ambiente = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
  cena.environment = ambiente;

  const camera = new THREE.PerspectiveCamera(30, 1, 0.1, 50);

  const texFrente = new THREE.CanvasTexture(op.frente);
  const texVerso = new THREE.CanvasTexture(op.verso);
  for (const t of [texFrente, texVerso]) {
    t.colorSpace = THREE.SRGBColorSpace;
    t.anisotropy = renderer.capabilities.getMaxAnisotropy();
  }

  const pivo = new THREE.Group();
  cena.add(pivo);

  // Corpo: o escudo extrudado, de metal (a borda que aparece de lado).
  const corpoG = new THREE.ExtrudeGeometry(formato(), {
    depth: ESPESSURA, bevelEnabled: true, bevelThickness: BISEL, bevelSize: BISEL, bevelSegments: 4, curveSegments: 32,
  });
  corpoG.translate(0, 0, -ESPESSURA / 2);
  const metal = new THREE.MeshStandardMaterial({ color: op.metal, metalness: 1, roughness: 0.22, envMapIntensity: 1.2 });
  pivo.add(new THREE.Mesh(corpoG, metal));
  const z = ESPESSURA / 2 + BISEL + 0.002;
  const brilhoFrente = brilho(), brilhoVerso = brilho();
  brilhoVerso.uniforms.uForca.value = 0.6;
  const holo = op.holo ? holografico() : null;
  const texCamada = op.camada ? new THREE.CanvasTexture(op.camada) : null;
  if (texCamada) { texCamada.colorSpace = THREE.SRGBColorSpace; texCamada.anisotropy = renderer.capabilities.getMaxAnisotropy(); }
  const fundo = texCamada ? lenticular(texCamada) : null;
  pivo.add(face(texFrente, z, false, brilhoFrente, holo ?? undefined, fundo ?? undefined));
  pivo.add(face(texVerso, -z, true, brilhoVerso));

  // Luzes: a de frente e uma que passa pela carta conforme ela gira.
  cena.add(new THREE.AmbientLight('#ffffff', 0.9));
  const chave = new THREE.DirectionalLight('#fff4e4', 0.9);
  chave.position.set(2, 3, 5); cena.add(chave);
  const passa = new THREE.PointLight('#ffffff', 5, 9, 2);
  cena.add(passa);

  const ajustar = () => {
    const w = palco.clientWidth || 1, h = palco.clientHeight || 1;
    renderer.setSize(w, h);
    camera.aspect = w / h;
    const t = Math.tan(THREE.MathUtils.degToRad(camera.fov / 2));
    // Cabe a altura (e a largura, em tela estreita), com folga para girar.
    const dist = Math.max((ALTURA * 0.56) / t, (LARGURA * 0.62) / (t * camera.aspect));
    camera.position.set(0, 0, dist); camera.lookAt(0, 0, 0); camera.updateProjectionMatrix();
  };
  const obs = new ResizeObserver(ajustar); obs.observe(palco); ajustar();

  // Interação: arrastar gira (y livre, x até ±20°); solto, volta para a frente balançando.
  const g = { y: 0, x: 0, vy: 0, vx: 0 };
  let arrastando = false, px = 0, py = 0, ultimo = 0;
  const tela = renderer.domElement;
  const aoBaixar = (e: PointerEvent) => { arrastando = true; px = e.clientX; py = e.clientY; g.vy = g.vx = 0; tela.setPointerCapture(e.pointerId); };
  const aoMover = (e: PointerEvent) => {
    if (!arrastando) return;
    const dx = e.clientX - px, dy = e.clientY - py; px = e.clientX; py = e.clientY;
    g.vy = dx * 0.012; g.vx = dy * 0.006;
    g.y += g.vy; g.x = THREE.MathUtils.clamp(g.x + g.vx, -0.35, 0.35);
  };
  const aoSoltar = () => { arrastando = false; ultimo = performance.now(); };
  tela.addEventListener('pointerdown', aoBaixar);
  tela.addEventListener('pointermove', aoMover);
  tela.addEventListener('pointerup', aoSoltar);
  tela.addEventListener('pointercancel', aoSoltar);

  let vivo = true, quadro = 0;
  const relogio = new THREE.Clock();
  const animar = () => {
    if (!vivo) return;
    quadro = requestAnimationFrame(animar);
    if (document.hidden) return;
    const dt = Math.min(relogio.getDelta(), 0.05), t = relogio.elapsedTime;
    if (!arrastando) {
      g.y += g.vy; g.vy *= 0.93;
      g.x += g.vx; g.vx *= 0.85;
      const calmo = performance.now() - ultimo > 1200 && Math.abs(g.vy) < 0.002;
      if (calmo) {
        // Volta para a face mais perto (frente ou verso) e, sem "reduzir movimento", balança.
        const volta = Math.round(g.y / Math.PI) * Math.PI;
        const balanco = op.parada ? 0 : Math.sin(t * 0.8) * 0.28;
        g.y += (volta + balanco - g.y) * Math.min(1, dt * 2.2);
        g.x += ((op.parada ? 0 : Math.sin(t * 0.6) * 0.07) - g.x) * Math.min(1, dt * 2.2);
      }
    }
    pivo.rotation.set(g.x, g.y, 0);
    // A luz que passa: anda de um lado para o outro conforme o giro.
    passa.position.set(Math.sin(-g.y * 1.6) * 3.2, 1.2 - g.x * 4, 2.6);
    for (const b of [brilhoFrente, brilhoVerso, holo, fundo]) if (b) { b.uniforms.uAng.value = g.y; b.uniforms.uIncl.value = g.x; }
    renderer.render(cena, camera);
  };
  animar();

  return {
    destruir: () => {
      vivo = false; cancelAnimationFrame(quadro); obs.disconnect();
      tela.removeEventListener('pointerdown', aoBaixar); tela.removeEventListener('pointermove', aoMover);
      tela.removeEventListener('pointerup', aoSoltar); tela.removeEventListener('pointercancel', aoSoltar);
      cena.traverse((o) => {
        const m = o as THREE.Mesh;
        if (m.geometry) m.geometry.dispose();
        const mats = m.material ? (Array.isArray(m.material) ? m.material : [m.material]) : [];
        mats.forEach((x) => x.dispose());
      });
      texFrente.dispose(); texVerso.dispose(); texCamada?.dispose(); ambiente.dispose(); pmrem.dispose();
      renderer.dispose(); renderer.domElement.remove();
    },
  };
}
