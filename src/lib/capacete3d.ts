/**
 * Capacete 3D da página de apresentação (seção 64), com Three.js. Só é carregado por
 * import dinâmico na página (Apresentacao.tsx), para não pesar o resto do app.
 *
 * O capacete não gira sozinho: a rolagem decide o lado que aparece (PONTOS_CHAVE em
 * apresentacao.ts), com um balanço leve e uma inclinação pequena seguindo o mouse ou o dedo.
 * Quando ele se desloca, riscos de luz saem de trás dele no sentido oposto ao movimento e,
 * acima de uma velocidade, raios azuis. Redesenha só quando algo muda; parado, só o balanço,
 * num ritmo menor; com a página escondida, para.
 */
import * as THREE from 'three';
import {
  aproximarPose, comprimentoDoRisco, forcaDosRaios, forcaDosRiscos, fracaoNoTempo, LARGURA_ESTREITA, poseNaRolagem,
  poseNaTela, poseParada, progressoDaRolagem, QUADRO_MS, qualidade, velocidadeDoQuadro, velocidadeSuave, type Pose,
} from './apresentacao';

const LARANJA = '#EE8A2C', CREME = '#F6EEE3', PRETO = '#17110C';
/** Parado, o balanço redesenha a cada tantos ms (no lugar de 60 vezes por segundo). */
const INTERVALO_PARADO = 66;

/** Pintura: topo laranja, faixa creme da frente à nuca com filetes, saia preta em flecha e a raposa nas laterais. */
function pintura(lado: number): THREE.CanvasTexture {
  // Mapa da esfera: u = .25 é a frente (viseira), .75 a nuca, 0/.5 as laterais; v vai do topo (0) à borda (1).
  const W = lado, H = lado / 2, k = lado / 2048;
  const c = document.createElement('canvas');
  c.width = W; c.height = H;
  const x = c.getContext('2d')!;
  x.fillStyle = LARANJA; x.fillRect(0, 0, W, H);
  const g = x.createLinearGradient(0, 0, 0, H * 0.5);
  g.addColorStop(0, '#F59A3E'); g.addColorStop(1, 'rgba(238,138,44,0)');
  x.fillStyle = g; x.fillRect(0, 0, W, H * 0.5);

  // Saia preta: mais baixa na frente, sobe em direção à nuca, com filete creme.
  const saia = (desloc: number, cor: string) => {
    x.fillStyle = cor; x.beginPath(); x.moveTo(0, H);
    for (let i = 0; i <= 64; i++) {
      const u = i / 64, d = Math.abs(((u - 0.25 + 1) % 1) - 0.5) * 2; // 0 na nuca, 1 na frente
      x.lineTo(u * W, H * (0.56 + 0.2 * d) + desloc * k);
    }
    x.lineTo(W, H); x.closePath(); x.fill();
  };
  saia(-18, CREME); saia(0, PRETO);

  // Faixa creme por cima (frente até a nuca), com filetes pretos e o fio laranja no meio.
  const faixa = (u: number, ate: number) => {
    x.fillStyle = PRETO; x.fillRect(u * W - 100 * k, 0, 200 * k, H * ate);
    x.fillStyle = CREME; x.fillRect(u * W - 86 * k, 0, 172 * k, H * ate);
    x.fillStyle = LARANJA; x.fillRect(u * W - 14 * k, 0, 28 * k, H * ate);
  };
  faixa(0.25, 0.5); faixa(0.75, 0.6);

  // Raposa nas laterais (u = 0 e .5; a de u = 0 aparece também em u = 1, onde a textura emenda).
  const raposa = (cx: number, cy: number, esc: number) => {
    const P = (pts: number[][], cor: string) => {
      x.fillStyle = cor; x.beginPath();
      pts.forEach(([a, b], i) => {
        const px = cx + (a - 128) * esc, py = cy + (b - 130) * esc;
        if (i) x.lineTo(px, py); else x.moveTo(px, py);
      });
      x.closePath(); x.fill();
    };
    P([[60, 40], [100, 92], [156, 92], [196, 40], [214, 130], [170, 168], [128, 220], [86, 168], [42, 130]], PRETO);
    P([[42, 130], [100, 138], [128, 178], [156, 138], [214, 130], [170, 168], [128, 220], [86, 168]], CREME);
    P([[66, 60], [94, 92], [56, 112]], LARANJA); P([[190, 60], [162, 92], [200, 112]], LARANJA);
    P([[80, 118], [110, 126], [92, 132]], LARANJA); P([[176, 118], [146, 126], [164, 132]], LARANJA);
  };
  for (const cx of [W * 0.5, 0, W]) raposa(cx, H * 0.42, 1.25 * k);

  const t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace;
  t.anisotropy = 8;
  return t;
}

function suave(a: number, b: number, v: number) {
  const t = Math.min(1, Math.max(0, (v - a) / (b - a)));
  return t * t * (3 - 2 * t);
}

/** Esfera deformada em capacete: queixeira para a frente, nuca alongada, base achatada. */
function deformar(geo: THREE.BufferGeometry, s: number): THREE.BufferGeometry {
  const p = geo.attributes.position, v = new THREE.Vector3();
  for (let i = 0; i < p.count; i++) {
    v.fromBufferAttribute(p, i).divideScalar(s);
    const frente = suave(0.1, 0.7, v.z), baixo = suave(-0.05, -0.55, v.y), nuca = suave(-0.2, -0.8, v.z);
    v.z *= 1 + 0.34 * frente * baixo; // queixeira projetada
    v.y *= 1 - 0.08 * baixo; // base mais curta
    v.z *= 1 + 0.1 * nuca; // nuca alongada
    v.x *= 1 - 0.1 * frente * baixo - 0.05 * baixo; // queixo mais estreito
    if (v.y > 0.55) v.y = 0.55 + (v.y - 0.55) * 0.9; // topo um pouco mais baixo
    v.multiplyScalar(s);
    p.setXYZ(i, v.x, v.y, v.z);
  }
  geo.computeVertexNormals();
  return geo;
}

export interface Capacete { destruir: () => void }

/**
 * Monta o capacete dentro de `palco` (ocupa a tela inteira, atrás do texto).
 * Lança erro se o aparelho não tiver WebGL (a página mostra a raposa parada).
 */
export function montarCapacete(palco: HTMLElement): Capacete {
  const estreito = window.innerWidth < LARGURA_ESTREITA;
  const q = qualidade(estreito);
  const renderer = new THREE.WebGLRenderer({ antialias: !estreito, alpha: true, powerPreference: 'low-power' });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, q.pixelRatioMax));
  renderer.toneMapping = THREE.NoToneMapping;
  palco.appendChild(renderer.domElement);

  const cena = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(30, 1, 0.1, 50);
  camera.position.set(0, 0, 7);

  // Estúdio só para os reflexos (painéis de luz em volta), gerado uma vez.
  const estudio = new THREE.Scene();
  estudio.background = new THREE.Color(0.01, 0.008, 0.006);
  const luzEstudio = (r: number, g: number, b: number, w: number, h: number, px: number, py: number, pz: number) => {
    const m = new THREE.Mesh(new THREE.PlaneGeometry(w, h), new THREE.MeshBasicMaterial({ side: THREE.DoubleSide }));
    m.material.color.setRGB(r, g, b);
    m.position.set(px, py, pz); m.lookAt(0, 0, 0); estudio.add(m);
  };
  luzEstudio(2.4, 2.25, 2.1, 1, 8, -5, 1, 3); luzEstudio(1.6, 1.5, 1.4, 0.7, 8, 5.5, 1, 2);
  luzEstudio(0.35, 0.32, 0.3, 3, 1.2, 0, 7, 0); luzEstudio(2.2, 1.0, 0.3, 7, 2, 0, -3, -5);
  const pmrem = new THREE.PMREMGenerator(renderer);
  const ambiente = pmrem.fromScene(estudio, 0.02).texture;
  cena.environment = ambiente;
  // Intensidades × π: o Three.js atual não multiplica mais as luzes por π (o protótipo usava a versão antiga).
  const chave = new THREE.DirectionalLight('#fff3e0', 1.6 * Math.PI); chave.position.set(3, 4, 5); cena.add(chave);
  const contra = new THREE.DirectionalLight('#ff9a4a', 1.4 * Math.PI); contra.position.set(-4, 2, -4); cena.add(contra);

  // ---------- Capacete ----------
  const capacete = new THREE.Group();
  capacete.rotation.order = 'YXZ';
  cena.add(capacete);
  const ESCALA = new THREE.Vector3(0.95, 0.98, 1.12);
  const BASE = Math.PI * 0.8;
  const [seg, anel] = q.segmentos;
  const peca = (geo: THREE.BufferGeometry, mat: THREE.Material) => {
    const m = new THREE.Mesh(geo, mat); m.scale.copy(ESCALA); capacete.add(m); return m;
  };
  const verniz = { metalness: 0.05, roughness: 0.38, clearcoat: 0.7, clearcoatRoughness: 0.1, envMapIntensity: 0.55 };
  const textura = pintura(q.textura);
  peca(deformar(new THREE.SphereGeometry(1, seg, anel, 0, Math.PI * 2, 0, BASE), 1),
    new THREE.MeshPhysicalMaterial({ map: textura, ...verniz }));
  peca(deformar(new THREE.SphereGeometry(0.96, seg / 2, anel / 2, 0, Math.PI * 2, 0, BASE), 0.96),
    new THREE.MeshStandardMaterial({ color: '#0b0806', side: THREE.BackSide, roughness: 0.9 }));
  // Abertura do rosto: moldura preta e viseira fumê espelhada.
  const JANELA = [Math.PI * 0.5 - 0.78, 1.56, Math.PI * 0.39, Math.PI * 0.16];
  peca(deformar(new THREE.SphereGeometry(1.012, seg * 0.75, 24, JANELA[0] - 0.06, JANELA[1] + 0.12, JANELA[2] - 0.03, JANELA[3] + 0.06), 1.012),
    new THREE.MeshStandardMaterial({ color: PRETO, roughness: 0.5 }));
  peca(deformar(new THREE.SphereGeometry(1.03, seg * 0.75, 24, JANELA[0], JANELA[1], JANELA[2], JANELA[3]), 1.03),
    new THREE.MeshPhysicalMaterial({ color: '#160b04', metalness: 0.95, roughness: 0.05, clearcoat: 1, clearcoatRoughness: 0.02, transparent: true, opacity: 0.96 }));
  // Botões da viseira nas laterais.
  const matBotao = new THREE.MeshPhysicalMaterial({ color: PRETO, metalness: 0.4, roughness: 0.3, clearcoat: 1 });
  for (const l of [-1, 1]) {
    const b = new THREE.Mesh(new THREE.CylinderGeometry(0.07, 0.07, 0.04, 24), matBotao);
    b.rotation.z = Math.PI / 2; b.position.set(l * 0.93, 0.05, 0.32); capacete.add(b);
  }
  // Aerofólio na nuca.
  const aero = new THREE.Mesh(new THREE.BoxGeometry(0.62, 0.05, 0.26), new THREE.MeshPhysicalMaterial({ color: PRETO, roughness: 0.35, clearcoat: 1 }));
  aero.position.set(0, 0.5, -1.0); aero.rotation.x = -0.5; capacete.add(aero);
  // Entradas de ar na testa.
  const matAr = new THREE.MeshStandardMaterial({ color: PRETO, roughness: 0.4 });
  for (const dx of [-0.16, 0.16]) {
    const e = new THREE.Mesh(new THREE.BoxGeometry(0.12, 0.045, 0.08), matAr);
    e.position.set(dx, 0.66, 0.74); e.rotation.x = -0.75; capacete.add(e);
  }
  // Orelhas de raposa no topo (pirâmides facetadas: laranja por fora, preto por dentro).
  const orelhaFora = new THREE.MeshPhysicalMaterial({ color: LARANJA, flatShading: true, ...verniz });
  const orelhaDentro = new THREE.MeshStandardMaterial({ color: PRETO, flatShading: true, roughness: 0.5 });
  for (const l of [-1, 1]) {
    const g = new THREE.Group();
    const fora = new THREE.Mesh(new THREE.ConeGeometry(0.33, 0.52, 4), orelhaFora);
    fora.rotation.y = Math.PI / 4; fora.scale.set(1, 1, 0.7);
    const dentro = new THREE.Mesh(new THREE.ConeGeometry(0.19, 0.34, 3), orelhaDentro);
    dentro.position.set(0, -0.04, 0.14); dentro.scale.set(1, 1, 0.45);
    const ponta = new THREE.Mesh(new THREE.ConeGeometry(0.06, 0.12, 4), orelhaDentro);
    ponta.rotation.y = Math.PI / 4; ponta.position.y = 0.23; ponta.scale.set(1, 1, 0.6);
    g.add(fora, dentro, ponta);
    g.position.set(l * 0.44, 0.95, 0); g.rotation.set(-0.12, 0, -l * 0.42);
    capacete.add(g);
  }

  // ---------- Riscos de luz (mistura aditiva), que saem de trás do capacete ----------
  const vento = new THREE.Group(); cena.add(vento);
  const CORES = [LARANJA, CREME, '#E0452B', '#F59A3E'];
  const riscos: THREE.Mesh<THREE.PlaneGeometry, THREE.MeshBasicMaterial>[] = [];
  const dadosRisco: { lado: number; ritmo: number; fase: number; tam: number; forca: number; prof: number }[] = [];
  for (let i = 0; i < q.riscos; i++) {
    const r = new THREE.Mesh(new THREE.PlaneGeometry(1, 0.018 + Math.random() * 0.035),
      new THREE.MeshBasicMaterial({ color: CORES[i % 4], transparent: true, opacity: 0, blending: THREE.AdditiveBlending, depthWrite: false }));
    r.visible = false;
    vento.add(r); riscos.push(r);
    dadosRisco.push({ lado: Math.random() * 2 - 1, ritmo: 0.4 + Math.random() * 0.9, fase: Math.random(),
      tam: 0.35 + Math.random() * 0.9, forca: 0.35 + Math.random() * 0.6, prof: Math.random() * 0.8 - 0.5 });
  }

  // ---------- Raios azuis em zigue-zague (núcleo branco-azulado e brilho azul), acima de uma velocidade ----------
  type Raio = { nucleo: THREE.Mesh<THREE.BufferGeometry, THREE.MeshBasicMaterial>; brilho: THREE.Mesh<THREE.BufferGeometry, THREE.MeshBasicMaterial>; proximo: number };
  const raios: Raio[] = [];
  for (let i = 0; i < q.raios; i++) {
    const mat = (cor: string) => new THREE.MeshBasicMaterial({ color: cor, transparent: true, opacity: 0, blending: THREE.AdditiveBlending, depthWrite: false });
    const nucleo = new THREE.Mesh(new THREE.BufferGeometry(), mat('#E8F7FF'));
    const brilho = new THREE.Mesh(new THREE.BufferGeometry(), mat('#4FC3FF'));
    nucleo.visible = brilho.visible = false;
    vento.add(brilho, nucleo);
    raios.push({ nucleo, brilho, proximo: 0 });
  }
  const desenharRaio = (raio: Raio, pos: THREE.Vector3, esc: number, dir: THREE.Vector2) => {
    const px = -dir.y, py = dir.x;
    const lado = (Math.random() * 2 - 1) * 0.7 * esc;
    const x0 = pos.x - dir.x * 0.55 * esc + px * lado, y0 = pos.y - dir.y * 0.55 * esc + py * lado;
    const comp = (0.7 + Math.random() * 1.3) * esc, n = 9;
    const curva = new THREE.CurvePath<THREE.Vector3>();
    let antes: THREE.Vector3 | null = null;
    for (let i = 0; i <= n; i++) {
      const t = i / n, tremor = i === 0 ? 0 : (Math.random() * 2 - 1) * 0.16 * esc;
      const p = new THREE.Vector3(x0 - dir.x * comp * t + px * tremor, y0 - dir.y * comp * t + py * tremor, 0.35 + Math.random() * 0.1);
      if (antes) curva.add(new THREE.LineCurve3(antes, p));
      antes = p;
    }
    raio.nucleo.geometry.dispose(); raio.brilho.geometry.dispose();
    raio.nucleo.geometry = new THREE.TubeGeometry(curva, 54, 0.01 * esc, 3, false);
    raio.brilho.geometry = new THREE.TubeGeometry(curva, 54, 0.04 * esc, 5, false);
  };

  // ---------- Movimento ----------
  let estreitoAgora = estreito;
  let atual: Pose = poseNaTela(poseNaRolagem(0), estreito);
  // Para a velocidade conta a pose da rolagem e o mouse; o balanço não (parado, nada de rastro).
  const anterior = { x: atual.x, y: atual.y, giro: atual.giroY, ms: 0 };
  let velocidade = 0;
  const direcao = new THREE.Vector2(1, 0), passo = new THREE.Vector2();
  const alvoMouse = { x: 0, y: 0 }, mouse = { x: 0, y: 0 };

  const quadro = (ms: number) => {
    const doc = document.documentElement;
    const dt = anterior.ms ? Math.min(250, ms - anterior.ms) : QUADRO_MS;
    const fator = dt / QUADRO_MS; // quadros de 60 por segundo que se passaram
    const alvo = poseNaTela(poseNaRolagem(progressoDaRolagem(window.scrollY, doc.scrollHeight, window.innerHeight)), estreitoAgora);
    atual = aproximarPose(atual, alvo, fracaoNoTempo(0.07, dt));
    const km = fracaoNoTempo(0.05, dt);
    mouse.x += (alvoMouse.x - mouse.x) * km; mouse.y += (alvoMouse.y - mouse.y) * km;
    const balanco = Math.sin(ms / 1800) * 0.06; // respiração leve, sem girar
    const giroPose = atual.giroY + mouse.x * 0.45;
    capacete.position.set(atual.x, atual.y + Math.sin(ms / 1300) * 0.04, 0);
    capacete.scale.setScalar(atual.escala);
    capacete.rotation.y = giroPose + balanco;
    capacete.rotation.x = atual.inclinaX + mouse.y * 0.2;

    // Velocidade: deslocamento e giro desde o quadro anterior, em "por quadro de 60 por segundo".
    const vx = (atual.x - anterior.x) / fator, vy = (atual.y - anterior.y) / fator, giro = (giroPose - anterior.giro) / fator;
    anterior.x = atual.x; anterior.y = atual.y; anterior.giro = giroPose; anterior.ms = ms;
    const desloc = Math.hypot(vx, vy);
    velocidade = velocidadeSuave(velocidade, velocidadeDoQuadro(desloc, giro), dt);
    if (desloc > 0.0015) direcao.lerp(passo.set(vx, vy).normalize(), fracaoNoTempo(0.2, dt));
    else if (Math.abs(giro) > 0.002) direcao.lerp(passo.set(giro > 0 ? -1 : 1, 0), fracaoNoTempo(0.1, dt));
    direcao.normalize();
    // Inclina para dentro do movimento.
    capacete.rotation.z += (-vx * 6 - capacete.rotation.z) * fracaoNoTempo(0.1, dt);

    const pos = capacete.position, esc = capacete.scale.x;
    const ang = Math.atan2(direcao.y, direcao.x), px = -direcao.y, py = direcao.x;
    const forcaRiscos = forcaDosRiscos(velocidade);
    riscos.forEach((r, i) => {
      const u = dadosRisco[i];
      if (forcaRiscos <= 0) { r.visible = false; return; }
      const curso = (u.fase + ms * 0.0011 * u.ritmo) % 1; // de trás do capacete para longe
      const comp = comprimentoDoRisco(u.tam, velocidade, esc);
      const dist = (0.75 + curso * 2.2) * esc;
      r.position.set(pos.x - direcao.x * (dist + comp / 2) + px * u.lado * 0.95 * esc,
        pos.y - direcao.y * (dist + comp / 2) + py * u.lado * 0.95 * esc, u.prof);
      r.rotation.z = ang;
      r.scale.x = comp;
      r.material.opacity = forcaRiscos * (1 - curso) * u.forca;
      r.visible = r.material.opacity > 0.01;
    });
    const forcaRaios = forcaDosRaios(velocidade);
    for (const raio of raios) {
      if (forcaRaios <= 0) { raio.nucleo.visible = raio.brilho.visible = false; continue; }
      if (ms > raio.proximo) { desenharRaio(raio, pos, esc, direcao); raio.proximo = ms + 60 + Math.random() * 90; }
      const pisca = Math.random() < 0.25 ? 0.25 : 1;
      raio.nucleo.material.opacity = forcaRaios * pisca;
      raio.brilho.material.opacity = Math.min(0.75, forcaRaios * 0.6) * pisca;
      raio.nucleo.visible = raio.brilho.visible = true;
    }

    renderer.render(cena, camera);
    // Parado (pose no alvo, mouse quieto, sem rastro): só o balanço, num ritmo menor.
    return !(poseParada(atual, alvo) && velocidade < 0.01
      && Math.abs(alvoMouse.x - mouse.x) < 0.001 && Math.abs(alvoMouse.y - mouse.y) < 0.001);
  };

  // ---------- Laço: redesenha só quando precisa ----------
  let pedido = 0, ultimo = 0, emMovimento = true;
  const laco = (ms: number) => {
    pedido = 0;
    if (document.hidden) return; // volta em visibilitychange
    if (emMovimento || ms - ultimo >= INTERVALO_PARADO) {
      ultimo = ms;
      emMovimento = quadro(ms);
    }
    pedido = requestAnimationFrame(laco);
  };
  const acordar = () => {
    emMovimento = true;
    if (!pedido && !document.hidden) pedido = requestAnimationFrame(laco);
  };
  const aoMover = (e: PointerEvent) => {
    alvoMouse.x = e.clientX / window.innerWidth - 0.5;
    alvoMouse.y = e.clientY / window.innerHeight - 0.5;
    acordar();
  };
  const ajustar = () => {
    estreitoAgora = window.innerWidth < LARGURA_ESTREITA; // girou o celular, por exemplo
    renderer.setSize(window.innerWidth, window.innerHeight, false);
    camera.aspect = window.innerWidth / window.innerHeight;
    camera.updateProjectionMatrix();
    acordar();
  };
  const aoVoltar = () => { if (!document.hidden) acordar(); };
  window.addEventListener('scroll', acordar, { passive: true });
  window.addEventListener('pointermove', aoMover, { passive: true });
  window.addEventListener('resize', ajustar);
  document.addEventListener('visibilitychange', aoVoltar);
  ajustar();

  return {
    destruir() {
      if (pedido) cancelAnimationFrame(pedido);
      window.removeEventListener('scroll', acordar);
      window.removeEventListener('pointermove', aoMover);
      window.removeEventListener('resize', ajustar);
      document.removeEventListener('visibilitychange', aoVoltar);
      cena.traverse((o) => {
        if (o instanceof THREE.Mesh) {
          o.geometry.dispose();
          for (const m of [o.material].flat()) m.dispose();
        }
      });
      estudio.traverse((o) => { if (o instanceof THREE.Mesh) { o.geometry.dispose(); o.material.dispose(); } });
      textura.dispose(); ambiente.dispose(); pmrem.dispose();
      renderer.dispose();
      renderer.domElement.remove();
    },
  };
}
