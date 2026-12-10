/**
 * O troféu em 3D com o vórtice (seção 67), com Three.js. Só é carregado por import dinâmico
 * quando a pessoa abre um troféu na Sala de Troféus, para não pesar o resto do app.
 *
 * O troféu é o GLB feito no Blender (`public/trofeus/trofeu.glb`, docs/trofeus/trofeu.blend):
 * o metal troca por código (ouro, prata, bronze) e o nome vai na plaquinha por uma textura
 * desenhada na hora. Em volta, o vórtice na cor da divisão do piloto: três camadas de faixas em
 * espiral (shader), faíscas e fragmentos facetados subindo e, no topo, a raposa do símbolo feita
 * de energia. Arrastar gira; um toque libera a energia (o vórtice acelera e a raposa se forma).
 * Protótipo e decisões em docs/trofeus/vortice-modelo.html.
 */
import * as THREE from 'three';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { RoomEnvironment } from 'three/examples/jsm/environments/RoomEnvironment.js';
import { EffectComposer } from 'three/examples/jsm/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/examples/jsm/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/examples/jsm/postprocessing/UnrealBloomPass.js';
import { OutputPass } from 'three/examples/jsm/postprocessing/OutputPass.js';
import type { Metal } from './trofeus';

export interface OpcoesTrofeu3D {
  metal: Metal;
  /** Cor do vórtice (a divisão do piloto). */
  cor: string;
  nome: string;
  legenda: string;
}
export interface Trofeu3D { destruir: () => void }

const METAIS: Record<Metal, { cor: string; rug: number; forca: number }> = {
  ouro: { cor: '#FFD24A', rug: 0.2, forca: 1 },
  prata: { cor: '#E4E8EE', rug: 0.18, forca: 0.8 },
  bronze: { cor: '#D9824A', rug: 0.26, forca: 0.65 },
};

const RUIDO = `
  float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
  float noise(vec2 p){ vec2 i = floor(p), f = fract(p); vec2 u = f*f*(3.0-2.0*f);
    return mix(mix(hash(i), hash(i+vec2(1,0)), u.x), mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), u.x), u.y); }`;

interface Camada { rBase: number; rTopo: number; altura: number; y: number; voltas: number; vel: number; bracos: number; semente: number; forca: number }

function camadaVortice(c: Camada, cor: THREE.Color): THREE.Mesh<THREE.CylinderGeometry, THREE.ShaderMaterial> {
  const mat = new THREE.ShaderMaterial({
    transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, side: THREE.DoubleSide,
    uniforms: { uT: { value: 0 }, uCor: { value: cor }, uE: { value: 0 }, uForca: { value: c.forca } },
    vertexShader: `
      varying vec2 vUv; varying vec3 vN; varying vec3 vV;
      uniform float uT; uniform float uE;
      void main(){
        vUv = uv;
        vec3 p = position;
        float w = sin(uv.y*9.0 - uT*3.0 + uv.x*12.566) * 0.04 * (0.6 + uE);
        p.xz *= 1.0 + w + uE*0.12*uv.y;
        vec4 mv = modelViewMatrix * vec4(p, 1.0);
        vN = normalize(normalMatrix * normal); vV = normalize(-mv.xyz);
        gl_Position = projectionMatrix * mv;
      }`,
    fragmentShader: `
      ${RUIDO}
      varying vec2 vUv; varying vec3 vN; varying vec3 vV;
      uniform float uT; uniform vec3 uCor; uniform float uE; uniform float uForca;
      void main(){
        float a = vUv.x * 6.28318; float y = vUv.y;
        float vel = ${c.vel.toFixed(2)} * (1.0 + uE*1.8);
        float espiral = a*${c.bracos.toFixed(1)} + y*${c.voltas.toFixed(2)} - uT*vel;
        vec2 q = vec2(cos(a), sin(a)) * 1.7 + vec2(${c.semente.toFixed(2)}, y*3.2 - uT*1.1);
        float n = noise(q*1.6) * 0.65 + noise(q*4.0) * 0.35;
        float f = sin(espiral + n*2.6) * 0.5 + 0.5;
        float faixa = smoothstep(0.38, 0.9, f) * (0.7 + 0.6*n);
        float base = smoothstep(0.0, 0.18, y) * smoothstep(1.0, 0.55, y);
        float fres = pow(1.0 - abs(dot(normalize(vN), normalize(vV))), 1.3);
        float alfa = faixa * base * (0.2 + 0.8*pow(fres, 1.5)) * uForca * (0.75 + uE*0.7);
        vec3 quente = mix(uCor, vec3(1.0, 0.96, 0.88), smoothstep(0.82, 1.0, f) * 0.85);
        gl_FragColor = vec4(quente * alfa * 1.5, alfa);
      }`,
  });
  const m = new THREE.Mesh(new THREE.CylinderGeometry(c.rTopo, c.rBase, c.altura, 96, 48, true), mat);
  m.position.y = c.y + c.altura / 2; m.renderOrder = 2;
  return m;
}

/** A raposa do símbolo (docs/logo/racing-ignition-icone.svg) como máscara: a cabeça, o focinho mais forte e os recortes. */
function texturaRaposa(): THREE.CanvasTexture {
  const c = document.createElement('canvas'); c.width = c.height = 512;
  const g = c.getContext('2d')!; g.scale(2, 2); g.translate(0, 8);
  const poli = (s: string, cor: string, modo: GlobalCompositeOperation = 'source-over') => {
    const v = s.split(/[ ,]+/).map(Number); g.globalCompositeOperation = modo; g.fillStyle = cor; g.beginPath();
    for (let i = 0; i < v.length; i += 2) { if (i) g.lineTo(v[i], v[i + 1]); else g.moveTo(v[i], v[i + 1]); }
    g.closePath(); g.fill();
  };
  g.shadowColor = 'white'; g.shadowBlur = 18;
  poli('60,40 100,92 156,92 196,40 214,130 170,168 128,220 86,168 42,130', 'rgba(255,255,255,0.78)');
  g.shadowBlur = 0;
  poli('42,130 100,138 128,178 156,138 214,130 170,168 128,220 86,168', 'rgba(255,255,255,1)');
  for (const s of ['66,60 94,92 56,112', '190,60 162,92 200,112', '80,118 110,126 92,132', '176,118 146,126 164,132', '114,202 142,202 128,220']) {
    poli(s, '#000', 'destination-out');
  }
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace;
  return t;
}

/** A plaquinha com o nome: fundo escuro, nome em dourado (encolhe para caber) e a conquista em laranja. */
function texturaPlaqueta(nome: string, legenda: string): THREE.CanvasTexture {
  const W = 1200, H = 500;
  const c = document.createElement('canvas'); c.width = W; c.height = H;
  const g = c.getContext('2d')!;
  g.fillStyle = '#17110C'; g.fillRect(0, 0, W, H);
  g.strokeStyle = '#E9B640'; g.lineWidth = 8; g.strokeRect(18, 18, W - 36, H - 36);
  g.textAlign = 'center'; g.textBaseline = 'middle';
  const fonte = (px: number) => `italic 900 ${px}px 'Arial Black', 'Segoe UI Black', system-ui, sans-serif`;
  let tam = 160; g.font = fonte(tam);
  while (g.measureText(nome).width > W - 140 && tam > 60) { tam -= 6; g.font = fonte(tam); }
  const grad = g.createLinearGradient(0, 120, 0, 300); grad.addColorStop(0, '#FFE7A0'); grad.addColorStop(1, '#D9A030');
  g.fillStyle = grad; g.fillText(nome, W / 2, 205);
  let tl = 58; g.font = fonte(tl);
  const leg = legenda.toUpperCase();
  while (g.measureText(leg).width > W - 120 && tl > 30) { tl -= 4; g.font = fonte(tl); }
  g.fillStyle = '#EE8A2C'; g.fillText(leg, W / 2, 370);
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.flipY = false; t.anisotropy = 8;
  return t;
}

export function montarTrofeu(palco: HTMLElement, op: OpcoesTrofeu3D): Trofeu3D {
  const metal = METAIS[op.metal];
  const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
  renderer.toneMapping = THREE.ACESFilmicToneMapping; renderer.toneMappingExposure = 0.95;
  renderer.domElement.style.touchAction = 'none';
  palco.appendChild(renderer.domElement);

  const cena = new THREE.Scene();
  const pmrem = new THREE.PMREMGenerator(renderer);
  const ambiente = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
  cena.environment = ambiente; cena.environmentIntensity = 0.9;
  const camera = new THREE.PerspectiveCamera(35, 1, 0.1, 100);
  const ALVO = new THREE.Vector3(0, 1.75, 0);

  const corV = new THREE.Color(op.cor);
  const chave = new THREE.DirectionalLight('#fff3e0', 2.2); chave.position.set(3, 5, 5); cena.add(chave);
  const contra = new THREE.DirectionalLight('#ff9a4a', 2.0); contra.position.set(-4, 3, -4); cena.add(contra);
  const luzVortice = new THREE.PointLight(corV, 3, 6, 1.6); luzVortice.position.set(0, 0.9, 1.6); cena.add(luzVortice);
  const luzTopo = new THREE.PointLight(corV, 1.5, 5, 1.6); luzTopo.position.set(0, 3.0, 0.4); cena.add(luzTopo);

  const pivo = new THREE.Group(); cena.add(pivo);

  // vórtice
  const camadas = [
    camadaVortice({ rBase: 0.95, rTopo: 1.25, altura: 3.4, y: 0.05, voltas: 7.0, vel: 2.4, bracos: 2, semente: 0.0, forca: 1.0 }, corV),
    camadaVortice({ rBase: 1.18, rTopo: 1.5, altura: 3.0, y: 0.25, voltas: 5.0, vel: 1.7, bracos: 3, semente: 3.7, forca: 0.7 }, corV),
    camadaVortice({ rBase: 0.82, rTopo: 1.0, altura: 3.0, y: 0.3, voltas: 9.0, vel: 3.1, bracos: 1, semente: 7.1, forca: 0.45 }, corV),
  ];
  camadas.forEach((c) => pivo.add(c));

  // faíscas
  const NF = 520;
  const fg = new THREE.BufferGeometry();
  const sem = new Float32Array(NF * 4);
  for (let i = 0; i < NF; i++) {
    sem[i * 4] = Math.random() * Math.PI * 2; sem[i * 4 + 1] = 0.7 + Math.random() * 0.9;
    sem[i * 4 + 2] = Math.random(); sem[i * 4 + 3] = 0.5 + Math.random();
  }
  fg.setAttribute('position', new THREE.BufferAttribute(new Float32Array(NF * 3), 3));
  fg.setAttribute('aSem', new THREE.BufferAttribute(sem, 4));
  const matFaiscas = new THREE.ShaderMaterial({
    transparent: true, depthWrite: false, blending: THREE.AdditiveBlending,
    uniforms: { uT: { value: 0 }, uCor: { value: corV }, uE: { value: 0 }, uPx: { value: renderer.getPixelRatio() } },
    vertexShader: `
      attribute vec4 aSem; uniform float uT; uniform float uE; uniform float uPx; varying float vA;
      void main(){
        float h = fract(aSem.z + uT * 0.16 * aSem.w * (1.0 + uE*2.2));
        float y = h * 3.6;
        float ang = aSem.x + uT * (0.9 + uE) * aSem.w + y * 1.4;
        float r = aSem.y * (1.0 + h*0.35 + uE*0.25);
        vec4 mv = modelViewMatrix * vec4(cos(ang)*r, y, sin(ang)*r, 1.0);
        vA = smoothstep(0.0, 0.1, h) * (1.0 - smoothstep(0.7, 1.0, h));
        gl_PointSize = (18.0 + 26.0*uE) * aSem.w * uPx / -mv.z;
        gl_Position = projectionMatrix * mv;
      }`,
    fragmentShader: `
      uniform vec3 uCor; varying float vA;
      void main(){
        float d = length(gl_PointCoord - 0.5);
        float a = smoothstep(0.5, 0.0, d) * vA;
        gl_FragColor = vec4(mix(uCor, vec3(1.0), 0.45) * a * 0.9, a);
      }`,
  });
  const faiscas = new THREE.Points(fg, matFaiscas); faiscas.frustumCulled = false; pivo.add(faiscas);

  // fragmentos facetados
  const NP = 26;
  const matPedra = new THREE.MeshStandardMaterial({ color: '#2a1d14', roughness: 0.5, metalness: 0.3, emissive: '#000000', flatShading: true });
  const pedras = new THREE.InstancedMesh(new THREE.TetrahedronGeometry(0.05, 0), matPedra, NP);
  const pSem = Array.from({ length: NP }, () => ({ a: Math.random() * 6.28, r: 0.9 + Math.random() * 0.9, f: Math.random(), v: 0.4 + Math.random() * 0.7, s: 0.6 + Math.random() * 1.2, giro: Math.random() * 6 }));
  pivo.add(pedras);
  const tmp = new THREE.Object3D();

  // raposa de energia no topo
  const texRaposa = texturaRaposa();
  const matRaposa = new THREE.ShaderMaterial({
    transparent: true, depthWrite: false, blending: THREE.AdditiveBlending,
    uniforms: { uMapa: { value: texRaposa }, uCor: { value: corV }, uT: { value: 0 }, uE: { value: 0 } },
    vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }',
    fragmentShader: `
      ${RUIDO}
      uniform sampler2D uMapa; uniform vec3 uCor; uniform float uT; uniform float uE; varying vec2 vUv;
      void main(){
        vec2 uv = vUv;
        uv.x += (noise(vec2(uv.x*6.0, uv.y*4.0 - uT*2.5)) - 0.5) * 0.045 * (0.4 + uv.y);
        float a = texture2D(uMapa, uv).a;
        a *= 0.75 + noise(vec2(uv.x*10.0, uv.y*6.0 - uT*3.5))*0.5;
        float vis = 0.14 + uE * 0.9;
        vec3 c = mix(uCor, vec3(1.0, 0.97, 0.9), smoothstep(0.85, 1.0, a) * 0.6);
        gl_FragColor = vec4(c * a * vis * 1.2, a * vis);
      }`,
  });
  const raposa = new THREE.Mesh(new THREE.PlaneGeometry(1.7, 1.7), matRaposa);
  raposa.position.set(0, 3.55, 0); raposa.renderOrder = 3; cena.add(raposa);

  // o troféu
  const texPlaca = texturaPlaqueta(op.nome, op.legenda);
  let gltfCena: THREE.Object3D | null = null;
  let vivo = true;
  new GLTFLoader().load('/trofeus/trofeu.glb', (gltf) => {
    if (!vivo) return;
    gltfCena = gltf.scene; pivo.add(gltf.scene);
    gltf.scene.traverse((o) => {
      const m = (o as THREE.Mesh).isMesh ? (o as THREE.Mesh).material as THREE.MeshStandardMaterial : null;
      if (!m) return;
      m.flatShading = true; m.needsUpdate = true;
      if (m.name === 'ouro') { m.color.set(metal.cor); m.roughness = metal.rug; m.metalness = 1; m.envMapIntensity = 1.3; }
      if (m.name === 'plaqueta') {
        m.map = texPlaca; m.emissiveMap = texPlaca; m.emissive = new THREE.Color('#ffffff'); m.emissiveIntensity = 0.12;
        m.color.set('#ffffff'); m.metalness = 0; m.roughness = 0.35;
      }
      if (/^raposa_|^friso/.test(m.name)) m.emissiveIntensity = 0.35;
    });
  });

  // brilho
  const composer = new EffectComposer(renderer);
  composer.addPass(new RenderPass(cena, camera));
  const bloom = new UnrealBloomPass(new THREE.Vector2(1, 1), 0.45, 0.5, 0.82);
  composer.addPass(bloom); composer.addPass(new OutputPass());

  const ajustar = () => {
    const w = palco.clientWidth || 1, h = palco.clientHeight || 1, asp = w / h;
    renderer.setSize(w, h); composer.setSize(w, h); camera.aspect = asp;
    const t = Math.tan(THREE.MathUtils.degToRad(camera.fov / 2));
    const dist = Math.max(8.2, 1.75 / (t * asp));
    camera.position.set(0, ALVO.y + 0.9, dist); camera.lookAt(ALVO); camera.updateProjectionMatrix();
  };
  const obs = new ResizeObserver(ajustar); obs.observe(palco); ajustar();

  // interação: arrastar gira, tocar libera a energia
  const E = { energia: 0, alvo: 0, t: 0 };
  let arrastando = false, x0 = 0, xIni = 0, velGiro = 0, ultimoToque = 0;
  const tela = renderer.domElement;
  const liberar = () => { E.alvo = 1; E.t = performance.now(); };
  const aoBaixar = (e: PointerEvent) => { arrastando = true; x0 = xIni = e.clientX; velGiro = 0; tela.setPointerCapture(e.pointerId); ultimoToque = performance.now(); };
  const aoMover = (e: PointerEvent) => { if (!arrastando) return; const dx = e.clientX - x0; x0 = e.clientX; pivo.rotation.y += dx * 0.01; velGiro = dx * 0.01; };
  const aoSoltar = (e: PointerEvent) => { arrastando = false; if (Math.abs(e.clientX - xIni) < 6) liberar(); ultimoToque = performance.now(); };
  tela.addEventListener('pointerdown', aoBaixar);
  tela.addEventListener('pointermove', aoMover);
  tela.addEventListener('pointerup', aoSoltar);
  liberar(); // entra com a energia (a raposa se forma ao abrir)

  const relogio = new THREE.Clock();
  let quadro = 0;
  const animar = () => {
    if (!vivo) return;
    quadro = requestAnimationFrame(animar);
    if (document.hidden) return;
    const dt = Math.min(relogio.getDelta(), 0.05), t = relogio.elapsedTime;
    if (E.alvo > 0 && performance.now() - E.t > 1600) E.alvo = 0;
    E.energia += (E.alvo - E.energia) * (E.alvo > E.energia ? 0.12 : 0.025);
    const en = Math.max(0, E.energia * metal.forca + (metal.forca - 1) * 0.1);

    if (!arrastando) {
      velGiro *= 0.94;
      pivo.rotation.y += velGiro + (performance.now() - ultimoToque > 1500 ? dt * 0.25 : 0);
    }
    camadas.forEach((c, i) => {
      c.material.uniforms.uT.value = t; c.material.uniforms.uE.value = en;
      c.rotation.y += dt * (0.25 + i * 0.12) * (1 + en * 2);
    });
    matFaiscas.uniforms.uT.value = t; matFaiscas.uniforms.uE.value = en;
    pSem.forEach((p, i) => {
      const h = (p.f + t * 0.05 * p.v * (1 + en * 3)) % 1;
      const ang = p.a + t * 0.6 * p.v + h * 2.5;
      tmp.position.set(Math.cos(ang) * p.r, h * 3.4, Math.sin(ang) * p.r);
      tmp.rotation.set(t * p.v + p.giro, t * 0.7 * p.v, p.giro);
      tmp.scale.setScalar(Math.max(0.001, p.s * Math.sin(Math.PI * h)));
      tmp.updateMatrix(); pedras.setMatrixAt(i, tmp.matrix);
    });
    pedras.instanceMatrix.needsUpdate = true;
    matPedra.emissive.copy(corV).multiplyScalar(0.25 + en * 0.6);
    matRaposa.uniforms.uT.value = t; matRaposa.uniforms.uE.value = en;
    raposa.lookAt(camera.position);
    raposa.scale.setScalar(1 + en * 0.35 + Math.sin(t * 2.2) * 0.03);
    raposa.position.y = 3.55 + en * 0.25 + Math.sin(t * 1.3) * 0.05;
    luzVortice.intensity = 3 + en * 6 + Math.sin(t * 9) * 0.5;
    luzTopo.intensity = 1.5 + en * 5;
    bloom.strength = 0.4 + en * 0.3;
    composer.render();
  };
  animar();

  return {
    destruir: () => {
      vivo = false; cancelAnimationFrame(quadro); obs.disconnect();
      tela.removeEventListener('pointerdown', aoBaixar); tela.removeEventListener('pointermove', aoMover); tela.removeEventListener('pointerup', aoSoltar);
      cena.traverse((o) => {
        const m = o as THREE.Mesh;
        if (m.geometry) m.geometry.dispose();
        const mats = m.material ? (Array.isArray(m.material) ? m.material : [m.material]) : [];
        mats.forEach((x) => x.dispose());
      });
      if (gltfCena) pivo.remove(gltfCena);
      texRaposa.dispose(); texPlaca.dispose(); ambiente.dispose(); pmrem.dispose();
      composer.dispose(); renderer.dispose(); renderer.domElement.remove();
    },
  };
}
