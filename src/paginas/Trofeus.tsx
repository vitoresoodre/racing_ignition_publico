import { useCallback, useState, type CSSProperties } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { dados, supabase } from '../lib/supabase';
import { useSessao } from '../lib/sessao';
import { useDados } from '../lib/usarDados';
import {
  CATEGORIAS, COR_DIVISAO, contarMetais, ICONE_EVENTO, METAL_DA_POSICAO, ordenarVitrine, podiosDoTurno, turnosComTrofeu, vagasVazias, valorTrofeu,
  type Trofeu,
} from '../lib/trofeus';
import type { Divisao } from '../lib/tipos';
import { Carregando, Erro } from '../componentes/comuns';
import { corDoTrofeu, DetalheTrofeu, ImagemTrofeu, placaCurta, VagaTrofeu } from '../componentes/Trofeus';

/**
 * Sala de Troféus (seção 67): abas Hall do turno (o pódio de cada divisão e das Corujas, com a aura
 * na cor da divisão) e os troféus de um piloto (prateleira com os espaços vazios). Tocar num troféu
 * abre o 3D com o vórtice. `?piloto=<id>` abre a aba do piloto (sem ele, a do próprio usuário).
 */

type TurnoInfo = { numero: number; inicio: string; fim: string; fechado_em: string | null };

async function carregar() {
  const [trofeus, turnos] = await Promise.all([
    supabase.from('trofeu').select('*, piloto:piloto_id(psn_id, divisao)').order('turno_numero', { ascending: false }),
    supabase.from('turno').select('numero, inicio, fim, fechado_em').gte('numero', 1).order('numero', { ascending: false }),
  ]);
  return { trofeus: dados(trofeus) as unknown as Trofeu[], turnos: dados(turnos) as TurnoInfo[] };
}

const dataCurta = (iso: string) => new Date(iso).toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit', timeZone: 'America/Sao_Paulo' });
const horaCurta = (iso: string) => new Date(iso).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit', timeZone: 'America/Sao_Paulo' });

export function Trofeus() {
  const { piloto: eu } = useSessao();
  const [params, setParams] = useSearchParams();
  const navigate = useNavigate();
  const pilotoId = params.get('piloto') ?? eu?.id ?? '';
  const [aba, setAba] = useState<'hall' | 'piloto'>(params.get('piloto') ? 'piloto' : 'hall');
  const [turnoEscolhido, setTurnoEscolhido] = useState<number | null>(null);
  const [aberto, setAberto] = useState<Trofeu | null>(null);
  const fechar = useCallback(() => setAberto(null), []);
  const { dados: d, erro, carregando } = useDados(carregar, []);
  const { dados: dono } = useDados(
    async () => (pilotoId ? (dados(await supabase.from('piloto').select('id, psn_id').eq('id', pilotoId).maybeSingle()) as { id: string; psn_id: string } | null) : null),
    [pilotoId],
  );

  if (carregando && !d) return <Carregando />;
  if (erro || !d) return <Erro>{erro ?? 'Não foi possível abrir a Sala de Troféus.'}</Erro>;

  const souEu = pilotoId === eu?.id;
  const nomeAba = souEu ? 'Meus troféus' : `Troféus de ${dono?.psn_id ?? 'piloto'}`;
  const turnosFechados = d.turnos.filter((t) => t.fechado_em);
  const turnosHall = [...new Set([...turnosComTrofeu(d.trofeus), ...turnosFechados.map((t) => t.numero)])].sort((a, b) => b - a);
  const turnoHall = turnoEscolhido ?? turnosHall[0] ?? null;
  const aberto_ = d.turnos.find((t) => !t.fechado_em) ?? null;
  const podios = turnoHall !== null ? podiosDoTurno(d.trofeus, turnoHall) : [];
  const doPiloto = ordenarVitrine(d.trofeus.filter((t) => t.piloto_id === pilotoId));
  const metais = contarMetais(doPiloto);

  const trocarAba = (a: 'hall' | 'piloto') => {
    setAba(a);
    if (a === 'hall' && params.get('piloto')) { params.delete('piloto'); setParams(params, { replace: true }); }
  };

  return (
    <div className="tf-tela">
      <div className="tf-barra">
        <button type="button" className="tf-voltar" aria-label="Voltar" onClick={() => navigate(-1)}>‹</button>
      </div>
      <header className="tf-titulo">
        <h1>Sala de Troféus</h1>
        <p>Os campeões de cada turno, para sempre na vitrine</p>
      </header>

      <div className="tf-abas" role="group" aria-label="Aba">
        <button type="button" aria-pressed={aba === 'hall'} onClick={() => trocarAba('hall')}>Hall do turno</button>
        <button type="button" aria-pressed={aba === 'piloto'} onClick={() => trocarAba('piloto')}>{nomeAba}</button>
      </div>

      {aba === 'hall' && (
        <section>
          {(turnosHall.length > 0 || aberto_) && (
            <div className="tf-turnos">
              {turnosHall.map((n) => {
                const t = d.turnos.find((x) => x.numero === n);
                return (
                  <button key={n} type="button" aria-pressed={n === turnoHall} onClick={() => setTurnoEscolhido(n)}>
                    Turno {n}{t ? ` · ${dataCurta(t.inicio)} a ${dataCurta(t.fim)}` : ''}
                  </button>
                );
              })}
              {aberto_ && <button type="button" disabled>Turno {aberto_.numero} · em andamento</button>}
            </div>
          )}

          {podios.length === 0 && (
            <p className="tf-aviso">
              {aberto_
                ? <>O <b>Turno {aberto_.numero}</b> fecha em <b>{dataCurta(aberto_.fim)} às {horaCurta(aberto_.fim)}</b>. Os três primeiros de cada divisão sobem ao pódio aqui, com o troféu de ouro, prata ou bronze.</>
                : <>Os três primeiros de cada divisão sobem ao pódio aqui no fechamento do turno.</>}
            </p>
          )}

          {(podios.length > 0 ? podios : CATEGORIAS.map((c) => ({ categoria: c.id, nome: c.nome, evento: c.evento, lugares: [null, null, null] as (Trofeu | null)[] })))
            .map((p) => (
              <article key={p.categoria} className={`tf-categoria${podios.length === 0 ? ' vazia' : ''}`}
                style={{ '--cor': COR_DIVISAO[p.evento ? 'chama' : (p.categoria as Divisao)] } as CSSProperties}>
                <div className="tf-cab">
                  <b>{p.evento ? `${ICONE_EVENTO[p.categoria] ?? '🏆'} ` : ''}{p.nome}</b>
                  <small>{p.evento ? 'Evento' : 'Divisão'}{turnoHall !== null && podios.length > 0 ? ` · Turno ${turnoHall}` : ''}</small>
                </div>
                <div className="tf-podio">
                  {([1, 0, 2] as const).map((i) => {
                    const t = p.lugares[i];
                    const pos = (i + 1) as 1 | 2 | 3;
                    if (!t) {
                      return (
                        <div key={i} className={`tf-lugar p${pos} vazio`}>
                          <span className="tf-vitrine"><span className="tf-silhueta">?</span></span>
                          <span className="tf-degrau"><span className="tf-pos">{pos}º</span><span className="tf-nome">a conquistar</span></span>
                        </div>
                      );
                    }
                    return (
                      <button key={i} type="button" className={`tf-lugar p${pos}${t.piloto_id === eu?.id ? ' eu' : ''}`} style={corDoTrofeu(t)}
                        onClick={() => setAberto(t)} aria-label={`${pos}º ${p.nome}: ${t.piloto?.psn_id ?? ''}`}>
                        <span className="tf-vitrine"><ImagemTrofeu metal={METAL_DA_POSICAO[pos]} /></span>
                        <span className="tf-degrau">
                          <span className="tf-pos">{pos}º</span>
                          <span className="tf-nome">{(t.piloto?.psn_id ?? '—').replace(/_/g, '_​')}</span>
                          <span className="tf-info">{valorTrofeu(t)}</span>
                        </span>
                      </button>
                    );
                  })}
                </div>
              </article>
            ))}
        </section>
      )}

      {aba === 'piloto' && (
        <section>
          <div className="tf-resumo">
            <div className="o"><b>{metais.ouro}</b><small>Ouro</small></div>
            <div className="p"><b>{metais.prata}</b><small>Prata</small></div>
            <div className="b"><b>{metais.bronze}</b><small>Bronze</small></div>
          </div>
          <div className="tf-prateleira">
            <div className="tf-itens">
              {doPiloto.map((t) => (
                <button key={t.id} type="button" className="tf-item" style={corDoTrofeu(t)} onClick={() => setAberto(t)}>
                  <ImagemTrofeu metal={METAL_DA_POSICAO[t.posicao]} />
                  <span className="tf-placa">{placaCurta(t)}</span>
                  <small>Turno {t.turno_numero}</small>
                </button>
              ))}
              {Array.from({ length: vagasVazias(doPiloto.length) }, (_, i) => <VagaTrofeu key={`v${i}`} />)}
            </div>
            <div className="tf-tabua" />
          </div>
          <p className="tf-meta">
            {souEu
              ? <>Próximo troféu: termine o {aberto_ ? <b>Turno {aberto_.numero}</b> : 'turno'} no <b>Top 3 da sua divisão</b>.</>
              : doPiloto.length ? <>{doPiloto.length} troféu{doPiloto.length === 1 ? '' : 's'} na vitrine.</> : <>Ainda sem troféus na vitrine.</>}
          </p>
        </section>
      )}

      {aberto && <DetalheTrofeu trofeu={aberto} onFechar={fechar} />}
    </div>
  );
}
