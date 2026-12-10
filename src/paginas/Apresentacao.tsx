import { useEffect, useRef, useState, type CSSProperties } from 'react';
import { Link } from 'react-router-dom';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useApresentacaoPublica } from '../lib/apresentacaoPublica';
import { Erro } from '../componentes/comuns';

/*
 * Exemplos fixos, só ilustração (não são números de uso do app): os lobbies, o tamanho das
 * barras das divisões e a carta com a nota 86. As porcentagens das divisões são a regra
 * (seção 30: top 10% Ignição, 20% Combustão, 30% Chama, 40% Faísca).
 */
const EXEMPLO_LOBBIES = [
  { nome: 'Interlagos · Gr.3', tipo: 'Competitiva', quando: 'hoje às 21:30 · BoP ligado', vagas: '4 vagas', fila: false },
  { nome: 'Spa-Francorchamps · Gr.4', tipo: 'Amistosa', quando: 'amanhã às 20:00', vagas: 'Fila: 2', fila: true },
  { nome: 'Monza · F1 25', tipo: 'Amistosa', quando: 'sábado às 19:00 · crossplay', vagas: '12 vagas', fila: false },
];
const EXEMPLO_DIVISOES = [
  { nome: 'Ignição', cor: 'var(--div-ignicao)', barra: 22, regra: '10%' },
  { nome: 'Combustão', cor: 'var(--div-combustao)', barra: 42, regra: '20%' },
  { nome: 'Chama', cor: 'var(--div-chama)', barra: 64, regra: '30%' },
  { nome: 'Faísca', cor: 'var(--div-faisca)', barra: 86, regra: '40%' },
];
const EXEMPLO_CARTA = { nota: 86, divisao: 'Chama', nome: 'Você', pilares: [['99', 'POS'], ['81', 'VEL'], ['92', 'SEG'], ['64', 'EXP']] };

const CADASTRO = '/entrar?cadastro=1';

/** A raposa parada: no lugar do capacete sem WebGL ou com "reduzir movimento". */
function RaposaParada({ className }: { className?: string }) {
  return (
    <svg className={className} viewBox="36 34 184 192" aria-hidden="true">
      <polygon points="60,40 100,92 156,92 196,40 214,130 170,168 128,220 86,168 42,130" fill="#EE8A2C" />
      <polygon points="66,60 94,92 56,112" fill="#17110C" /><polygon points="190,60 162,92 200,112" fill="#17110C" />
      <polygon points="42,130 100,138 128,178 156,138 214,130 170,168 128,220 86,168" fill="#F6EEE3" />
      <polygon points="80,118 110,126 92,132" fill="#17110C" /><polygon points="176,118 146,126 164,132" fill="#17110C" />
      <polygon points="114,202 142,202 128,220" fill="#17110C" />
    </svg>
  );
}

/**
 * Página de apresentação antes do login (seção 64): quem abre "/" sem estar logado, com
 * `modulo_apresentacao` = 1. Com `previa` (`/admin/previa-apresentacao`), o administrador a vê logado.
 */
export function Apresentacao({ previa = false }: { previa?: boolean }) {
  const { piloto } = useSessao();
  const publica = useApresentacaoPublica();
  const raiz = useRef<HTMLDivElement>(null);
  const palco = useRef<HTMLDivElement>(null);
  const carta = useRef<HTMLDivElement>(null);
  const [calmo] = useState(() => window.matchMedia?.('(prefers-reduced-motion: reduce)').matches ?? false);
  const [sem3d, setSem3d] = useState(calmo);

  // Capacete 3D: Three.js só aqui, por import dinâmico. Sem WebGL, fica a raposa parada.
  useEffect(() => {
    if (calmo || !palco.current) return;
    let destruir: (() => void) | null = null, vivo = true;
    import('../lib/capacete3d')
      .then(({ montarCapacete }) => { if (vivo && palco.current) destruir = montarCapacete(palco.current).destruir; })
      .catch(() => { if (vivo) setSem3d(true); });
    return () => { vivo = false; destruir?.(); };
  }, [calmo]);

  // Revelar ao rolar (parte de um estado já visível, só desliza) e a carta inclinando com o dedo/mouse.
  useEffect(() => {
    const el = raiz.current;
    if (!el || calmo) return;
    const alvos = el.querySelectorAll('.apr-rev');
    const io = new IntersectionObserver((es) => es.forEach((e) => { if (e.isIntersecting) e.target.classList.add('visivel'); }), { threshold: 0.25 });
    alvos.forEach((a) => io.observe(a));
    el.classList.add('apr-anima');
    const aoMover = (e: PointerEvent) => {
      const r = carta.current?.getBoundingClientRect();
      if (r) carta.current!.style.setProperty('--ry', `${(((e.clientX - (r.left + r.width / 2)) / window.innerWidth) * 40).toFixed(1)}deg`);
    };
    window.addEventListener('pointermove', aoMover, { passive: true });
    return () => { io.disconnect(); window.removeEventListener('pointermove', aoMover); };
  }, [calmo]);

  if (previa && !ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;

  const comoFunciona = () => document.getElementById('apr-lobbies')?.scrollIntoView({ behavior: calmo ? 'auto' : 'smooth' });
  const dias = publica?.testePlusDias ?? 0;

  return (
    <div className="apresentacao" ref={raiz}>
      <div className="apr-palco" ref={palco} aria-hidden="true" />
      {sem3d && <RaposaParada className="apr-raposa" />}
      <div className="apr-faixa" aria-hidden="true" />

      <header className="apr-topo">
        <span className="apr-marca"><img src="/icons/simbolo.svg" alt="" />Racing <b>Ignition</b></span>
        <Link to="/entrar" className="apr-entrar">Entrar</Link>
      </header>

      <main className="apr-main">
        <section className="apr-secao apr-abertura">
          <div className="apr-miolo">
            <span className="apr-rotulo">Lobbies de Gran Turismo 7 e F1 25</span>
            <h1><span className="apr-contorno">Nos vemos</span><br /><span className="apr-lar">na pista!</span></h1>
            <p className="apr-lead">Lobbies de Gran Turismo 7 e F1 25 organizados, ranking de verdade e regras que valem pra todo mundo.</p>
            <div className="apr-botoes">
              <Link className="apr-bt cheio" to={CADASTRO}>Criar conta grátis</Link>
              <button type="button" className="apr-bt vazio" onClick={comoFunciona}>Como funciona</button>
            </div>
            <div className="apr-desce">Role para baixo ↓</div>
          </div>
        </section>

        <section className="apr-secao" id="apr-lobbies">
          <div className="apr-miolo"><div className="apr-lado apr-rev">
            <span className="apr-rotulo">01 · Lobbies</span>
            <h2>Corrida com <em>hora marcada</em></h2>
            <p className="apr-lead">Gran Turismo 7 ou F1 25: escolha a pista, o carro e o horário. Meia hora antes, confirme presença
              (no GT7, o código da sala aparece para quem está no grid). Lotou? Você entra na fila.</p>
            <div className="apr-lobbies">
              {EXEMPLO_LOBBIES.map((l) => (
                <div className="apr-cartao apr-lobby" key={l.nome}>
                  <b>{l.nome}</b>
                  <span className={`apr-vagas${l.fila ? ' fila' : ''}`}>{l.vagas}</span>
                  <small><span className="apr-etiqueta">{l.tipo}</span> · {l.quando}</small>
                </div>
              ))}
            </div>
          </div></div>
        </section>

        <section className="apr-secao">
          <div className="apr-miolo"><div className="apr-lado dir apr-rev">
            <span className="apr-rotulo">02 · Ranking</span>
            <h2>Suba de <em>divisão</em></h2>
            <p className="apr-lead">Cada competitiva de Gran Turismo 7 ou de F1 25 vale PI, os Pontos Ignition, no mesmo ranking. Turnos de 30 dias e
              quatro divisões, da Faísca até a Ignição. A amistosa corre sem mexer no PI.</p>
            <div className="apr-divisoes apr-rev">
              {EXEMPLO_DIVISOES.map((d) => (
                <div className="apr-div" key={d.nome}>
                  <span style={{ color: d.cor }}>{d.nome}</span>
                  <span className="apr-barra"><i style={{ '--w': `${d.barra}%`, '--c': d.cor } as CSSProperties} /></span>
                  <span>{d.regra}</span>
                </div>
              ))}
            </div>
          </div></div>
        </section>

        <section className="apr-secao">
          <div className="apr-miolo"><div className="apr-lado apr-rev">
            <span className="apr-rotulo">03 · Conduta</span>
            <h2>Bateu? <em>Tem consequência</em></h2>
            <p className="apr-lead">Na competitiva, mande o vídeo do lance, até 10 segundos, em até 24 horas. O comissário julga e, se
              for procedente, aplica a punição.</p>
            <div className="apr-cartao apr-incidente apr-rev">
              <div className="apr-video">
                <span className="apr-play" aria-hidden="true"><svg width="20" height="20" viewBox="0 0 24 24"><path d="M8 5l11 7-11 7z" fill="#0E0A07" /></svg></span>
              </div>
              <div className="apr-linha"><span>Volta 3 · curva 1</span><span>Incidente de corrida</span></div>
              <div className="apr-carimbo">Procedente</div>
            </div>
          </div></div>
        </section>

        <section className="apr-secao">
          <div className="apr-miolo"><div className="apr-lado dir apr-rev">
            <span className="apr-rotulo">04 · Sua carta</span>
            <h2>Mostre quem <em>você é</em></h2>
            <p className="apr-lead">Sua carta de piloto com a nota de 40 a 99: posição, velocidade, segurança e experiência. Compartilhe
              com a galera.</p>
            <div className="apr-carta" ref={carta} aria-label={`Exemplo de carta: nota ${EXEMPLO_CARTA.nota}`}>
              <div className="dentro">
                <div className="nota">{EXEMPLO_CARTA.nota}<small>{EXEMPLO_CARTA.divisao}</small></div>
                <svg viewBox="36 34 184 192" aria-hidden="true">
                  <polygon points="60,40 100,92 156,92 196,40 214,130 170,168 128,220 86,168 42,130" fill="#9FD8FF" opacity=".55" />
                  <polygon points="42,130 100,138 128,178 156,138 214,130 170,168 128,220 86,168" fill="#F6EEE3" opacity=".6" />
                </svg>
                <div>
                  <div className="nome">{EXEMPLO_CARTA.nome}</div>
                  <div className="pilares">{EXEMPLO_CARTA.pilares.map(([n, p]) => <span key={p}><b>{n}</b>{p}</span>)}</div>
                </div>
              </div>
            </div>
          </div></div>
        </section>

        <section className="apr-secao apr-final">
          <div className="apr-miolo apr-rev">
            <span className="apr-rotulo">Bora pra pista</span>
            <h2>Corrida limpa.<br /><em>Ranking de verdade.</em></h2>
            <p className="apr-lead">
              {dias > 0 ? `Crie sua conta grátis e ganhe ${dias} dias de Piloto Plus.` : 'Crie sua conta grátis.'}
            </p>
            <div className="apr-botoes">
              <Link className="apr-bt cheio" to={CADASTRO}>Criar conta grátis</Link>
              <Link className="apr-bt vazio" to="/entrar">Já tenho conta</Link>
            </div>
            <p className="apr-aviso">Depois do cadastro, confirme o e-mail. Ele pode cair no spam.</p>
            <p className="apr-aviso">🔒 Conexão criptografada (SSL/TLS) do seu aparelho até o banco de dados.</p>
          </div>
        </section>
      </main>

      <footer className="apr-rodape">
        <a href="https://www.instagram.com/racingignition/" target="_blank" rel="noopener">@racingignition</a>
        <Link to="/termos">Termos de uso</Link>
        <Link to="/privacidade">Privacidade</Link>
      </footer>
    </div>
  );
}
