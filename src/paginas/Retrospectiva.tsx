import { useCallback, useEffect, useMemo, useRef, useState, type CSSProperties, type ReactNode } from 'react';
import { Link, useSearchParams } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { ehAdministrador, useSessao, useVerCarta, useVerSelos } from '../lib/sessao';
import { carregarIndicadores } from '../lib/indicadores';
import { indicadoresDe, selosEmDestaque } from '../lib/selos';
import type { CartaDoPiloto } from '../lib/carta';
import { CartaPiloto } from '../componentes/CartaPiloto';
import { CompartilharStory } from '../componentes/CompartilharStory';
import { SetaCompartilhar } from '../componentes/CompartilharCarta';
import { useDados } from '../lib/usarDados';
import { Carregando, Erro } from '../componentes/comuns';
import { tracadoDaPista, PADRAO } from '../componentes/TracadoPista';
import {
  apelidoDoHorario, DIAS, DIAS_CURTOS, arquetipoDoPiloto, formatarTempoPista, indiceDoMaior, NOME_DIVISAO, numeroBr, pontosDaCurva,
  type RetrospectivaDados,
} from '../lib/retrospectiva';

/**
 * Retrospectiva do turno (seção 69): cartões em pé, como stories, com a raposa. Toque à direita
 * avança, à esquerda volta. O banco confere quem vê (Plus para cima, depois do fechamento);
 * no plano Piloto, só o convite. O administrador vê a de outro piloto com `?piloto=<PSN>`.
 */

const IMG = '/retrospectiva';
const DURACAO = 7000;

async function carregar(psn: string | null): Promise<{ d: RetrospectivaDados; id: string | null }> {
  let piloto: string | null = null;
  if (psn) {
    const r = dados(await supabase.from('piloto').select('id').ilike('psn_id', psn).maybeSingle()) as { id: string } | null;
    if (!r) throw new Error(`Piloto ${psn} não encontrado.`);
    piloto = r.id;
  }
  return { d: await rpc<RetrospectivaDados>('retrospectiva', { p_turno: null, p_piloto: piloto }), id: piloto };
}

export function Retrospectiva() {
  const { piloto } = useSessao();
  const [params] = useSearchParams();
  const psn = ehAdministrador(piloto) ? params.get('piloto') : null;
  const { dados: r, erro, carregando } = useDados(() => carregar(psn), [psn]);
  const d = r?.d ?? null;
  if (carregando) return <Carregando />;
  if (erro || !d) return <Erro>{erro ?? 'Não deu para abrir a retrospectiva.'}</Erro>;
  if (d.bloqueado) return <Convite d={d} />;
  if (!d.corridas) {
    return (
      <div className="rt-sozinho">
        <img src={`${IMG}/apresentando.webp`} alt="" />
        <h1>Turno {d.turno}</h1>
        <p>Você não correu neste turno. No próximo, a sua retrospectiva sai aqui.</p>
        <Link to="/lobbies" className="botao">Ver lobbies</Link>
      </div>
    );
  }
  return <Stories d={d} pilotoId={r?.id ?? piloto?.id ?? null} />;
}

function Convite({ d }: { d: RetrospectivaDados }) {
  return (
    <div className="rt-sozinho">
      <img src={`${IMG}/apresentando.webp`} alt="A raposa do Racing Ignition" />
      <p className="rt-olho">Turno {d.turno}</p>
      <h1>A sua retrospectiva está pronta, {d.psn}.</h1>
      <p>{d.corridas > 0 ? `${d.corridas} ${d.corridas === 1 ? 'corrida' : 'corridas'}, a sua pista, o seu rival, a melhor corrida e a jornada do PI.` : 'A história do turno, em cartões.'} A retrospectiva é do Piloto Plus para cima.</p>
      <Link to="/planos" className="botao">Conhecer o Piloto Plus</Link>
    </div>
  );
}

// ---------- Peças da raposa (cabeça do símbolo) ----------

function DefsRaposa() {
  return (
    <svg width="0" height="0" style={{ position: 'absolute' }} aria-hidden="true">
      <defs>
        <g id="rt-base">
          <polygon points="60,40 100,92 156,92 196,40 214,130 170,168 128,220 86,168 42,130" fill="#EE8A2C" />
          <polygon points="128,92 156,92 196,40 214,130 170,150 128,140" fill="#D9731A" />
          <polygon points="100,92 128,92 128,140 86,130" fill="#F4A04E" />
          <polygon points="66,60 94,92 56,112" fill="#17110C" />
          <polygon points="190,60 162,92 200,112" fill="#17110C" />
          <polygon points="42,130 100,138 128,178 156,138 214,130 170,168 128,220 86,168" fill="#F6EEE3" />
          <polygon points="128,178 156,138 214,130 170,168 128,220" fill="#E8DCCB" />
          <polygon points="114,202 142,202 128,220" fill="#17110C" />
        </g>
      </defs>
      <symbol id="rt-feliz" viewBox="36 34 184 192">
        <use href="#rt-base" />
        <path d="M78,126 Q93,110 108,126 M148,126 Q163,110 178,126" fill="none" stroke="#17110C" strokeWidth="7" strokeLinecap="round" />
        <path d="M106,174 Q128,204 150,174 Q128,182 106,174 Z" fill="#17110C" />
      </symbol>
      <symbol id="rt-foco" viewBox="36 34 184 192">
        <use href="#rt-base" />
        <polygon points="76,114 112,126 92,134" fill="#17110C" /><polygon points="180,114 144,126 164,134" fill="#17110C" />
        <path d="M112,182 Q128,192 146,178" fill="none" stroke="#17110C" strokeWidth="6" strokeLinecap="round" />
      </symbol>
    </svg>
  );
}

// ---------- Cartões ----------

type Cartao = { chave: string; cor: string; classe?: string; conteudo: ReactNode };

/** A Carta do Piloto do último cartão (seção 69.5), com as insígnias em destaque, como no perfil. */
function useCartaDoPiloto(pilotoId: string | null) {
  const verCarta = useVerCarta();
  const verSelos = useVerSelos();
  const { parametros } = useSessao();
  const { dados: r } = useDados(async () => {
    if (!pilotoId || !verCarta) return null;
    const [carta, pil, ind] = await Promise.all([
      supabase.rpc('carta_piloto', { p_piloto: pilotoId }),
      supabase.from('piloto').select('psn_id, avatar_caminho').eq('id', pilotoId).maybeSingle(),
      verSelos ? carregarIndicadores(pilotoId).catch(() => null) : Promise.resolve(null),
    ]);
    if (carta.error || !carta.data || !pil.data) return null;
    return { carta: carta.data as CartaDoPiloto, piloto: pil.data as { psn_id: string; avatar_caminho: string | null }, ind };
  }, [pilotoId, verCarta, verSelos]);
  return useMemo(() => {
    if (!r) return null;
    const insignias = r.ind ? selosEmDestaque(indicadoresDe(r.ind.marcos, parametros.selos)) : [];
    return <CartaPiloto psnId={r.piloto.psn_id} avatarCaminho={r.piloto.avatar_caminho} carta={r.carta} insignias={insignias} />;
  }, [r, parametros.selos]);
}

function Stories({ d, pilotoId }: { d: RetrospectivaDados; pilotoId: string | null }) {
  return <PalcoStories d={d} carta={useCartaDoPiloto(pilotoId)} />;
}

/** Os cartões, sem a sessão (a carta vem pronta). */
export function PalcoStories({ d, carta }: { d: RetrospectivaDados; carta: ReactNode }) {
  const cartoes = useMemo(() => montarCartoes(d, carta), [d, carta]);
  const [compartilhando, setCompartilhando] = useState(false);
  const [atual, setAtual] = useState(0);
  const [pausado, setPausado] = useState(() => matchMedia('(prefers-reduced-motion: reduce)').matches);
  const barra = useRef<HTMLElement[]>([]);
  const palco = useRef<HTMLDivElement>(null);
  const inicio = useRef(performance.now());
  const decorrido = useRef(0);

  const ir = useCallback((i: number) => {
    setAtual(Math.max(0, Math.min(cartoes.length - 1, i)));
    decorrido.current = 0;
    inicio.current = performance.now();
  }, [cartoes.length]);

  // Recomeça as animações SVG (a raposa no traçado e na curva) ao mostrar o cartão.
  useEffect(() => {
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    palco.current?.querySelectorAll<SVGAnimationElement>('.rt-ativo .rt-smil').forEach((a) => { try { a.beginElement(); } catch { /* sem SMIL */ } });
  }, [atual]);

  useEffect(() => {
    let raf = 0;
    const passo = (t: number) => {
      if (!pausado) {
        const p = Math.min(1, (decorrido.current + t - inicio.current) / DURACAO);
        const b = barra.current[atual];
        if (b) b.style.width = `${p * 100}%`;
        if (p >= 1) {
          if (atual < cartoes.length - 1) ir(atual + 1);
          else setPausado(true);
        }
      }
      raf = requestAnimationFrame(passo);
    };
    raf = requestAnimationFrame(passo);
    return () => cancelAnimationFrame(raf);
  }, [atual, pausado, cartoes.length, ir]);

  const alternarPausa = () => {
    if (!pausado) decorrido.current += performance.now() - inicio.current;
    else inicio.current = performance.now();
    setPausado(!pausado);
  };

  // Compartilhar o cartão da tela: pausa (o cartão não troca enquanto a imagem é feita).
  const abrirCompartilhar = () => {
    if (!pausado) { decorrido.current += performance.now() - inicio.current; setPausado(true); }
    setCompartilhando(true);
  };
  const fecharCompartilhar = useCallback(() => setCompartilhando(false), []);

  useEffect(() => {
    const tecla = (e: KeyboardEvent) => {
      if (e.key === 'ArrowRight') ir(atual + 1);
      else if (e.key === 'ArrowLeft') ir(atual - 1);
    };
    addEventListener('keydown', tecla);
    return () => removeEventListener('keydown', tecla);
  }, [atual, ir]);

  return (
    <div className="rt">
      <div className="rt-story" ref={palco} aria-roledescription="carrossel" aria-label={`Retrospectiva do Turno ${d.turno}`}>
        {/* Os símbolos da raposa ficam dentro do palco, para entrarem na imagem de compartilhar */}
        <DefsRaposa />
        <div className="rt-barras">
          {cartoes.map((c, i) => (
            <span key={c.chave}><i ref={(el) => { if (el) barra.current[i] = el; }} style={{ width: i < atual ? '100%' : '0' }} /></span>
          ))}
        </div>
        <div className="rt-topo">
          <span><b>Racing Ignition</b> · Turno {d.turno}</span>
          <button type="button" onClick={alternarPausa} aria-label={pausado ? 'Continuar' : 'Pausar'}>{pausado ? '▶' : '❚❚'}</button>
        </div>
        {cartoes.map((c, i) => (
          <section key={c.chave} className={`rt-cartao${i === atual ? ' rt-ativo' : ''}${c.classe ? ` ${c.classe}` : ''}`} style={{ '--cor': c.cor } as CSSProperties} hidden={i !== atual}>
            {c.conteudo}
          </section>
        ))}
        <button type="button" className="rt-toque esq" aria-label="Cartão anterior" onClick={() => ir(atual - 1)} />
        <button type="button" className="rt-toque dir" aria-label="Próximo cartão" onClick={() => ir(atual + 1)} />
      </div>
      <div className="rt-nav">
        <button type="button" onClick={() => ir(atual - 1)} disabled={atual === 0}>Anterior</button>
        <span>{atual + 1} de {cartoes.length}</span>
        <button type="button" onClick={() => ir(atual + 1)} disabled={atual === cartoes.length - 1}>Próximo</button>
      </div>
      <button type="button" className="botao rt-compartilhar" onClick={abrirCompartilhar}>
        <SetaCompartilhar />Compartilhar este cartão
      </button>
      {compartilhando && palco.current && (
        <CompartilharStory palco={palco.current} psn={d.psn} turno={d.turno} cartao={cartoes[atual]?.chave ?? 'cartao'} onFechar={fecharCompartilhar} />
      )}
    </div>
  );
}

const LARANJA = 'var(--laranja)', AMARELO = 'var(--amarelo)', ROXO = 'var(--roxo)', VERMELHO = 'var(--vermelho)', CREME = '#fff4e4';

function Raposa({ src, alt, classe }: { src: string; alt: string; classe?: string }) {
  return <div className={`rt-raposa${classe ? ` ${classe}` : ''}`}><img src={`${IMG}/${src}.webp`} alt={alt} /></div>;
}

function montarCartoes(d: RetrospectivaDados, carta: ReactNode): Cartao[] {
  const c: Cartao[] = [];
  const tempo = formatarTempoPista(d.minutos);
  const pct = d.pct;
  const arquetipo = arquetipoDoPiloto(d);
  const com = d.comunidade;

  c.push({ chave: 'abertura', cor: LARANJA, conteudo: <>
    <p className="rt-olho">Turno {d.turno}</p>
    <h1 className="rt-titulo grande">O seu Turno {d.turno}, {d.psn}.</h1>
    <div className="rt-cena">
      <div className="rt-holo" aria-hidden="true">
        <span className="rt-holo-topo">Turno {d.turno} · {d.psn}</span>
        <span className="rt-holo-linha"><b>{d.corridas}</b> corridas</span>
        <span className="rt-holo-linha"><b>{numeroBr(d.voltas ?? 0)}</b> voltas</span>
        <span className="rt-holo-linha"><b>{numeroBr(d.pi_turno ?? 0, 0, true)}</b> PI</span>
      </div>
      <Raposa src="apresentando" alt="A raposa apresentando os seus números" classe="direita" />
    </div>
    <p className="rt-texto">{com?.corridas ?? 0} corridas no site e você em <em>{d.corridas}</em>. Bora ver como foi.</p>
    <p className="rt-nota">Toque para avançar</p>
  </> });

  c.push({ chave: 'tempo', cor: LARANJA, conteudo: <>
    <p className="rt-olho">Tempo na pista</p>
    <div className="rt-numero">{tempo.horas}<small>h</small>{String(tempo.minutos).padStart(2, '0')}<small>min</small></div>
    <p className="rt-texto">Correndo de verdade, sem contar qualificação e sala. Foram <em>{numeroBr(d.voltas ?? 0)} voltas</em> completas.</p>
    {pct && pct.voltas > 0 && <span className="rt-selo">Mais voltas que {pct.voltas}% dos pilotos</span>}
    <div className="rt-cena"><span className="rt-pulso" /><span className="rt-pulso p2" /><Raposa src="cronometro" alt="A raposa mostrando o cronômetro" /></div>
  </> });

  if (d.pista) {
    const tr = tracadoDaPista(d.pista.pista);
    const caminho = tr?.d ?? PADRAO;
    c.push({ chave: 'pista', cor: AMARELO, classe: 'rt-com-foto', conteudo: <>
      <div className="rt-foto" aria-hidden="true"><img src={`${IMG}/carro.webp`} alt="" /></div>
      <p className="rt-olho">A sua pista do turno</p>
      <h2 className="rt-titulo">{d.pista.pista}</h2>
      <div className="rt-cena rt-desce">
        <svg viewBox="0 0 100 100" aria-hidden="true">
          <path id="rt-pista" d={caminho} fill="none" stroke="rgb(246 238 227 / .14)" strokeWidth="5" strokeLinejoin="round" />
          <path className="rt-risco" pathLength={600} d={caminho} fill="none" stroke="#F2C230" strokeWidth="2" strokeLinejoin="round" strokeLinecap="round" />
          <g>
            <animateMotion className="rt-smil" dur="7s" repeatCount="indefinite" begin="indefinite"><mpath href="#rt-pista" /></animateMotion>
            <circle r="7" fill="#17110C" stroke="#F2C230" strokeWidth="1" />
            <use href="#rt-foco" x="-6" y="-6.3" width="12" height="12.6" />
          </g>
        </svg>
      </div>
      <p className="rt-texto">Você correu lá <em>{d.pista.n} {d.pista.n === 1 ? 'vez' : 'vezes'}</em>{d.pista.melhor ? `, melhor chegada em ${d.pista.melhor}º` : ''}.
        {com?.pista && com.pista.nome === d.pista.pista ? ` Também foi a pista mais corrida do site, com ${com.pista.n} lobbies.` : ''}</p>
    </> });
  }

  const semana = d.semana ?? [];
  const iDia = indiceDoMaior(semana);
  const iHora = indiceDoMaior(d.hora ?? []);
  if (iDia >= 0 && iHora >= 0) {
    const maxDia = semana[iDia];
    c.push({ chave: 'horario', cor: ROXO, classe: 'rt-com-foto', conteudo: <>
      <div className="rt-foto" aria-hidden="true"><img src={`${IMG}/simulador.webp`} alt="" /></div>
      <p className="rt-olho">O seu horário</p>
      <h2 className="rt-titulo">{DIAS[iDia][0].toUpperCase() + DIAS[iDia].slice(1)}, {iHora}h.</h2>
      <div className="rt-espaco"><span className="rt-relogio">{String(iHora).padStart(2, '0')}:00</span></div>
      <div className="rt-semana">
        {semana.map((v, i) => (
          <div key={i} className={i === iDia ? 'top' : undefined}>
            <i style={{ height: `${Math.round((v / maxDia) * 100)}%` }} /><b>{v}</b><span>{DIAS_CURTOS[i]}</span>
          </div>
        ))}
      </div>
      <p className="rt-texto">{apelidoDoHorario(iHora)}: {maxDia} {maxDia === 1 ? 'corrida' : 'corridas'} no {DIAS[iDia]} e {(d.hora ?? [])[iHora]} largadas às {iHora}h.</p>
    </> });
  }

  if (d.rival) {
    const r = d.rival;
    c.push({ chave: 'rival', cor: VERMELHO, classe: 'rt-com-foto alta', conteudo: <>
      <div className="rt-foto" aria-hidden="true"><img src={`${IMG}/duelo.webp`} alt="" /></div>
      <p className="rt-olho">O seu rival</p>
      <h2 className="rt-titulo">{r.psn}</h2>
      <div className="rt-espaco"><span className="rt-faisca" aria-hidden="true" /></div>
      <div className="rt-placar">
        <div className="eu"><b>{r.eu}</b><span>{d.psn}</span></div>
        <div className="x">×</div>
        <div><b>{r.ele}</b><span>{r.psn}</span></div>
      </div>
      <p className="rt-texto">{r.n} corridas no mesmo grid. Conta quem chegou na frente do outro.</p>
      {d.fregues && (
        <div className="rt-bloco"><span>E o seu freguês</span><b className="nome">{d.fregues.psn}</b><span>{d.fregues.n} corridas juntos, {d.fregues.eu} vezes você na frente.</span></div>
      )}
    </> });
  }

  if (d.melhor_corrida) {
    const m = d.melhor_corrida;
    const quando = new Date(m.horario).toLocaleString('pt-BR', { day: '2-digit', month: '2-digit', hour: '2-digit', timeZone: 'America/Sao_Paulo' }).replace(',', ',');
    c.push({ chave: 'melhor', cor: LARANJA, conteudo: <>
      <p className="rt-olho">A sua melhor corrida</p>
      <h2 className="rt-titulo">{m.nome}</h2>
      <p className="rt-nota">{m.pista} · {quando}h · {m.grid} no grid</p>
      <div className="rt-numero">{numeroBr(m.delta_total, 0, true)}<small>PI</small></div>
      <div className="rt-cena"><Raposa src="bandeira" alt="A raposa com a bandeira quadriculada" classe="balanca" /></div>
      <p className="rt-texto">{m.status === 'FIN' && m.posicao ? (m.largada ? `Largou em ${m.largada}º e chegou em ${m.posicao}º.` : `Chegou em ${m.posicao}º.`) : ''} O maior ganho de PI seu numa corrida no turno.</p>
    </> });
  }

  if (d.escalada && (d.posicoes_ganhas ?? 0) > 0) {
    const e = d.escalada;
    const passos = Math.min(5, e.largada - e.posicao);
    const rotulos = Array.from({ length: passos + 1 }, (_, i) => Math.round(e.largada - ((e.largada - e.posicao) * i) / passos));
    const w = 288 / (passos + 1), dx = w, dy = 120 / passos, fimX = passos * w;
    const quadros = rotulos.map((_, i) => `${(i * 80) / passos}% { transform: translate(${i * dx}px, ${-i * dy}px); }`)
      .concat(rotulos.slice(1).map((_, i) => `${((i + 0.5) * 80) / passos}% { transform: translate(${(i + 0.5) * dx}px, ${-(i + 0.5) * dy - 14}px); }`));
    c.push({ chave: 'escalada', cor: AMARELO, conteudo: <>
      <p className="rt-olho">Ultrapassagens</p>
      <div className="rt-numero">{d.posicoes_ganhas}</div>
      <p className="rt-texto">posições ganhas entre a largada e a chegada, somando as corridas com o grid informado.</p>
      <div className="rt-cena">
        <style>{`@keyframes rt-sobe { ${quadros.join(' ')} 88%, 100% { transform: translate(${fimX}px, -120px); opacity: 0; } }`}</style>
        <svg viewBox="0 0 320 210" aria-hidden="true">
          <g fontFamily="Saira, system-ui, sans-serif" fontWeight="800" fontStyle="italic" fontSize="13" textAnchor="middle">
            {rotulos.map((r, i) => {
              const x = 20 + i * w, y = 176 - i * (120 / passos);
              const topo = i === passos;
              return (
                <g key={i}>
                  <rect className={topo ? 'rt-degrau-top' : undefined} x={x} y={y} width={w} height={210 - y} fill="#3a2b1f" />
                  <text x={x + w / 2} y={y + 22} fill={topo ? '#17110C' : '#c9bba8'}>{r}º</text>
                </g>
              );
            })}
          </g>
          <g className="rt-sobe"><use href="#rt-feliz" x="22" y="132" width="44" height="46" /></g>
          <image className="rt-comemora" href={`${IMG}/comemora.webp`} x={20 + fimX + w / 2 - 34} y="-40" width="68" height="100" />
        </svg>
      </div>
      <div className="rt-bloco forte"><span>A maior escalada</span><b>{e.largada}º → {e.posicao}º</b><span>{e.pista}</span></div>
    </> });
  }

  const curva = d.pi?.curva ?? [];
  if (curva.length >= 2 && d.pi?.inicio != null) {
    const valores = [d.pi.inicio, ...curva];
    const { pontos, lo, hi } = pontosDaCurva(valores, 300, 150);
    const linhas = [];
    for (let v = lo; v <= hi; v += 100) linhas.push(v);
    const y = (v: number) => 22 + ((hi - v) * (150 - 22 - 10)) / (hi - lo || 1);
    const iMax = valores.indexOf(Math.max(...valores));
    const ult = pontos[pontos.length - 1];
    const dCurva = `M${pontos.map((p) => `${p.x.toFixed(1)},${p.y.toFixed(1)}`).join(' L')}`;
    c.push({ chave: 'jornada', cor: LARANJA, conteudo: <>
      <p className="rt-olho">A sua jornada</p>
      <div className="rt-numero medio">{numeroBr(d.pi_turno ?? 0, 2, true)}<small>PI</small></div>
      <div className="rt-cena">
        <svg className="rt-curva" viewBox="0 0 300 150" role="img" aria-label={`PI no turno: de ${numeroBr(valores[0], 2)} a ${numeroBr(valores[valores.length - 1], 2)}`}>
          <defs><linearGradient id="rt-g" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stopColor="#ee8a2c" stopOpacity=".35" /><stop offset="1" stopColor="#ee8a2c" stopOpacity="0" /></linearGradient></defs>
          {linhas.map((v) => <g key={v}><line x1="4" x2="260" y1={y(v)} y2={y(v)} stroke="#f6eee3" strokeOpacity=".08" /><text x="264" y={y(v) + 3}>{numeroBr(v)}</text></g>)}
          <polygon points={`4,${y(lo)} ${pontos.map((p) => `${p.x},${p.y}`).join(' ')} ${ult.x},${y(lo)}`} fill="url(#rt-g)" />
          <path id="rt-linha-pi" className="rt-risco" pathLength={600} d={dCurva} fill="none" stroke="#ee8a2c" strokeWidth="2.2" strokeLinejoin="round" />
          <circle cx={pontos[0].x} cy={pontos[0].y} r="3" fill="#f6eee3" />
          <text className="forte" x={pontos[0].x + 2} y={pontos[0].y + 16}>{numeroBr(valores[0])}</text>
          <circle cx={pontos[iMax].x} cy={pontos[iMax].y} r="3" fill="#f2c230" />
          <text className="forte" x={Math.max(4, pontos[iMax].x - 58)} y={pontos[iMax].y - 4}>pico {numeroBr(valores[iMax])}</text>
          <g>
            <animateMotion className="rt-smil" dur="2.6s" begin="indefinite" fill="freeze"><mpath href="#rt-linha-pi" /></animateMotion>
            <use href="#rt-feliz" x="-13" y="-30" width="26" height="27" />
            <circle r="3.5" fill="#ee8a2c" stroke="#17110c" strokeWidth="1.5" />
          </g>
        </svg>
      </div>
      {d.divisao_inicio && d.divisao_fim && (
        <div className="rt-virada"><span className={`rt-div ${d.divisao_inicio}`}>{NOME_DIVISAO[d.divisao_inicio]}</span><span className="rt-nota">→</span><span className={`rt-div ${d.divisao_fim}`}>{NOME_DIVISAO[d.divisao_fim]}</span></div>
      )}
      {d.fechamento && <p className="rt-nota">No fechamento: {d.fechamento.posicao}º de {d.fechamento.total}, Top {d.fechamento.percentual}%.</p>}
    </> });
  }

  c.push({ chave: 'numeros', cor: LARANJA, conteudo: <>
    <p className="rt-olho">Os números</p>
    <div className="rt-grade">
      <div className="rt-bloco forte"><b>{d.corridas}</b><span>corridas{pct ? ` · ${pct.pos_corridas}º do turno` : ''}</span></div>
      <div className="rt-bloco"><b>{d.vitorias ?? 0}</b><span>{d.vitoria ? `vitória${(d.vitorias ?? 0) > 1 ? 's' : ''} · a 1ª em ${d.vitoria.pista}${d.vitoria.da_pole ? ', da pole' : ''}` : 'vitórias'}</span></div>
      <div className="rt-bloco"><b>{d.podios ?? 0}</b><span>pódios</span></div>
      <div className="rt-bloco forte"><b>{d.poles ?? 0}</b><span>poles{pct && (d.poles ?? 0) > 0 ? ` · ${pct.pos_poles}º do turno` : ''}</span></div>
      <div className="rt-bloco"><b className="roxo">{d.voltas_mais_rapidas ?? 0}</b><span>voltas mais rápidas</span></div>
      <div className="rt-bloco"><b>{d.media_posicao != null ? numeroBr(Number(d.media_posicao), 2) : '–'}</b><span>chegada média</span></div>
    </div>
    <div className="rt-cena"><Raposa src="podio" alt="A raposa no pódio com o troféu" classe="pula" /></div>
  </> });

  if (d.host && d.host.n > 0) {
    c.push({ chave: 'host', cor: CREME, conteudo: <>
      <p className="rt-olho">Dono da sala</p>
      <div className="rt-numero">{d.host.n}</div>
      <p className="rt-texto">{d.host.n === 1 ? 'lobby aberto' : 'lobbies abertos'} por você. {d.host.pos === 1 ? 'Ninguém abriu mais sala.' : `${d.host.pos}º que mais abriu sala no turno.`}</p>
      <div className="rt-cena"><Raposa src="joinha" alt="A raposa fazendo joinha" classe="balanca" /></div>
      <ol className="rt-linhas">
        {d.host.top.map((h, i) => <li key={h.psn}><span className="pos">{i + 1}</span><span className="nome">{h.psn}</span><span className="val">{h.n}</span></li>)}
      </ol>
    </> });
  }

  c.push({ chave: 'arquetipo', cor: AMARELO, conteudo: <>
    <p className="rt-olho">O seu arquétipo de piloto</p>
    <h2 className="rt-titulo grande">{arquetipo.nome}</h2>
    <div className="rt-cena">
      <svg viewBox="0 0 240 220" aria-hidden="true">
        <g className="rt-mira" fill="none" stroke="#F2C230" strokeWidth="3">
          <circle cx="120" cy="110" r="96" strokeDasharray="14 10" />
          <path d="M120,4 V30 M120,190 V216 M14,110 H40 M200,110 H226" strokeLinecap="round" />
        </g>
        <image href={`${IMG}/capacete.webp`} x="38" y="12" width="164" height="208" />
      </svg>
    </div>
    <p className="rt-texto">{arquetipo.texto}</p>
  </> });

  if (com) {
    c.push({ chave: 'comunidade', cor: LARANJA, conteudo: <>
      <p className="rt-olho">O Turno {d.turno} de todo mundo</p>
      <div className="rt-cena baixa"><Matilha n={com.pilotos} /></div>
      <div className="rt-grade">
        <div className="rt-bloco forte"><b>{com.corridas}</b><span>corridas</span></div>
        <div className="rt-bloco"><b>{com.pilotos}</b><span>pilotos na pista</span></div>
        <div className="rt-bloco"><b>{numeroBr(com.voltas ?? 0)}</b><span>voltas</span></div>
        <div className="rt-bloco"><b>{Math.round((com.minutos ?? 0) / 60)}h</b><span>de corrida</span></div>
      </div>
      <ol className="rt-linhas">
        {com.mais_corridas && <li><span className="pos">⚑</span><span className="nome">Mais corridas: {com.mais_corridas.psn}</span><span className="val">{com.mais_corridas.n}</span></li>}
        {com.rei_vmr && <li><span className="pos roxo">◆</span><span className="nome">Rei da volta rápida: {com.rei_vmr.psn}</span><span className="val">{com.rei_vmr.n}</span></li>}
        {com.escalada && <li><span className="pos">↑</span><span className="nome">Escalada: {com.escalada.psn}</span><span className="val">{com.escalada.largada}º→{com.escalada.posicao}º</span></li>}
        {com.duelo && <li><span className="pos">×</span><span className="nome">Duelo: {com.duelo.a} × {com.duelo.b}</span><span className="val">{com.duelo.n}</span></li>}
      </ol>
    </> });
  }

  const t = formatarTempoPista(d.minutos);
  c.push({ chave: 'final', cor: LARANJA, conteudo: <>
    <p className="rt-olho">Até o Turno {d.turno + 1}!</p>
    <div className="rt-cena"><Confete />{carta
      ? <div className="rt-carta"><div className="rt-carta-escala">{carta}</div></div>
      : <Raposa src="acenando" alt="A raposa dando tchau" classe="centro" />}</div>
    <div className="rt-ficha">
      <header><b>{d.psn}</b><span>Turno {d.turno}</span></header>
      <dl>
        <div><dt>Corridas</dt><dd>{d.corridas}</dd></div>
        <div><dt>Na pista</dt><dd>{t.horas}h{String(t.minutos).padStart(2, '0')}</dd></div>
        {d.pista && <div><dt>Pista</dt><dd>{d.pista.pista}</dd></div>}
        {d.rival && <div><dt>Rival</dt><dd>{d.rival.psn} {d.rival.eu}×{d.rival.ele}</dd></div>}
        <div><dt>PI no turno</dt><dd>{numeroBr(d.pi_turno ?? 0, 2, true)}</dd></div>
        <div><dt>Arquétipo</dt><dd>{arquetipo.nome}</dd></div>
      </dl>
    </div>
  </> });
  return c;
}

function Matilha({ n }: { n: number }) {
  const total = Math.min(n, 120), colunas = 17;
  const linhas = Math.ceil(total / colunas);
  return (
    <svg viewBox={`0 0 170 ${linhas * 10.4}`} role="img" aria-label={`${n} pilotos correram no turno`}>
      {Array.from({ length: total }, (_, i) => (
        <use key={i} href="#rt-feliz" className="rt-aparece" style={{ animationDelay: `${i * 18}ms` }}
          x={(i % colunas) * 10} y={Math.floor(i / colunas) * 10.4} width="9.4" height="9.8" />
      ))}
    </svg>
  );
}

function Confete() {
  const cores = ['#EE8A2C', '#F2C230', '#F6EEE3', '#E0452B', '#A57CFF'];
  return (
    <svg className="rt-chuva" viewBox="30 0 360 520" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
      {Array.from({ length: 26 }, (_, i) => (
        <rect key={i} className="rt-confete" x={40 + (i * 53) % 340} y={(i * 37) % 120} width="9" height="14" rx="2" fill={cores[i % cores.length]}
          style={{ animationDelay: `${-((i * 0.29) % 3.2)}s`, animationDuration: `${2.6 + (i % 5) * 0.35}s` }} />
      ))}
    </svg>
  );
}
