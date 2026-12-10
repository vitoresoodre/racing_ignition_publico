// Painel do paddock, etapa 2 (seção 78.5 e 78.6): visão Campeonatos e Ritmo por pista.
// Regras puras em src/lib/painelPaddock.ts; a classificação vem de campeonato_classificacao (seção 38).

import { useState, type CSSProperties } from 'react';
import { Link } from 'react-router-dom';
import { rpc, supabase, dados } from '../lib/supabase';
import { useDados } from '../lib/usarDados';
import { formatarDataHora } from '../lib/formato';
import { campeonatosDoPaddock, nomeDoLobby, situacaoCampeonato, type Campeonato } from '../lib/campeonato';
import {
  celulaEtapa, corteDoRitmo, etapasDoCampeonato, formatarVolta, pistasDoRitmo, resumoCampeonato,
  type LinhaCampeonatoPainel, type PeriodoPainel, type RitmoPainel,
} from '../lib/painelPaddock';
import { Carregando, Erro } from './comuns';

type MembroCurto = { piloto_id: string; psn_id: string };

export function PainelCampeonatos({ paddockId, ativos, onAbrir, onRitmo }: {
  paddockId: string;
  ativos: MembroCurto[];
  onAbrir: (pilotoId: string) => void;
  onRitmo: () => void;
}) {
  const lista = useDados(() => campeonatosDoPaddock(paddockId), [paddockId]);
  const [escolhido, setEscolhido] = useState<string | null>(null);
  if (lista.erro) return <Erro>{lista.erro}</Erro>;
  if (!lista.dados) return <Carregando />;
  const publicados = lista.dados.filter((c) => c.publicado_em);
  if (!publicados.length) {
    return (
      <>
        <p className="fraco">Nenhum campeonato publicado ainda.</p>
        <BotaoRitmo onRitmo={onRitmo} />
      </>
    );
  }
  // O atual (sem encerrar) primeiro, depois os encerrados, do mais novo ao mais velho.
  const ordem = publicados.slice().sort((a, b) =>
    Number(!!a.encerrado_em) - Number(!!b.encerrado_em) || (b.publicado_em ?? '').localeCompare(a.publicado_em ?? ''));
  const c = ordem.find((x) => x.id === escolhido) ?? ordem[0];
  return (
    <>
      {ordem.length > 1 && (
        <div className="pp-pilulas" role="group" aria-label="Campeonato">
          {ordem.map((x) => (
            <button key={x.id} type="button" aria-pressed={x.id === c.id} onClick={() => setEscolhido(x.id)}>{x.nome}</button>
          ))}
        </div>
      )}
      <UmCampeonato key={c.id} c={c} ativos={ativos} onAbrir={onAbrir} />
      <BotaoRitmo onRitmo={onRitmo} />
    </>
  );
}

function BotaoRitmo({ onRitmo }: { onRitmo: () => void }) {
  return (
    <button type="button" className="pp-entrada" onClick={onRitmo}>
      <span><b>Ritmo por pista</b><small>Melhor volta média e o corte Ouro / Prata</small></span>
      <span aria-hidden>›</span>
    </button>
  );
}

interface LobbyEtapa { etapa: number; numero: number; lobby: { pista: string; horario_largada: string; estado: string; encerrado_em: string | null } | null }
interface Inscrito { piloto_id: string; reserva: boolean; piloto: { psn_id: string } | null }

function UmCampeonato({ c, ativos, onAbrir }: { c: Campeonato; ativos: MembroCurto[]; onAbrir: (id: string) => void }) {
  const { dados: d, erro } = useDados(async () => {
    const [classificacao, lobbies, inscritos] = await Promise.all([
      rpc<LinhaCampeonatoPainel[]>('campeonato_classificacao', { p_campeonato: c.id }),
      supabase.from('campeonato_lobby').select('etapa, numero, lobby:lobby_id(pista, horario_largada, estado, encerrado_em)').eq('campeonato_id', c.id),
      supabase.from('campeonato_inscricao').select('piloto_id, reserva, piloto:piloto_id(psn_id)').eq('campeonato_id', c.id),
    ]);
    return {
      classificacao: classificacao ?? [],
      lobbies: (dados(lobbies) as unknown as LobbyEtapa[]).filter((l) => l.lobby) as (LobbyEtapa & { lobby: NonNullable<LobbyEtapa['lobby']> })[],
      inscritos: dados(inscritos) as unknown as Inscrito[],
    };
  }, [c.id]);
  if (erro) return <Erro>{erro}</Erro>;
  if (!d) return <Carregando />;

  const etapas = etapasDoCampeonato(c.etapas, d.lobbies);
  const titulares = d.inscritos.filter((i) => !i.reserva).map((i) => ({ piloto_id: i.piloto_id, psn_id: i.piloto?.psn_id ?? '?' }));
  const r = resumoCampeonato(d.classificacao, etapas, c.pontos[0] ?? 0, titulares, ativos);
  const proxima = etapas.find((e) => !e.feita);
  const grupos = [...new Set(d.classificacao.map((l) => l.grupo))].sort((a, b) => a - b);
  const situacao = situacaoCampeonato(c);
  const info = c.encerrado_em ? `Encerrado · ${c.etapas} etapas`
    : proxima?.inicio ? `Etapa ${proxima.etapa} de ${c.etapas} · ${formatarDataHora(proxima.inicio).toLowerCase()}`
    : situacao === 'inscricoes' ? 'Inscrições abertas' : `${r.feitas} de ${c.etapas} etapas`;
  const estiloColunas = { '--pp-etapas': c.etapas } as CSSProperties;

  return (
    <>
      <Link to={`/campeonato/${c.id}`} className="pp-camp-cab">
        <span>
          <b>{c.nome}</b>
          <small>{c.categoria} · {info} · {titulares.length} inscritos</small>
          <span className="pp-etapas" style={estiloColunas}>
            {etapas.map((e) => <i key={e.etapa} className={e.feita ? 'feita' : e === proxima ? 'prox' : ''} />)}
          </span>
        </span>
        <span aria-hidden>›</span>
      </Link>

      <div className="pp-kpis">
        <div><small>Presença nas etapas</small><b>{r.presenca === null ? '—' : `${r.presenca}%`}</b></div>
        <div><small>DNS no campeonato</small><b>{r.dns}</b></div>
        <div><small>Vantagem do 1º</small><b>{r.vantagem[0]?.pontos ?? '—'}<i>pts</i></b></div>
        <div><small>Pontos em jogo</small><b>{r.emJogo}<i>pts</i></b></div>
      </div>

      {grupos.map((g) => {
        const linhas = d.classificacao.filter((l) => l.grupo === g).sort((a, b) => a.posicao - b.posicao);
        const nome = grupos.length > 1 ? nomeDoLobby(c.separacao, g) : null;
        return (
          <div key={g} className="pp-bloco-camp">
            <span className="pd-rotulo">Classificação{nome ? ` · ${nome}` : ''}</span>
            <div className="pp-cartao pp-tabela-rola">
              <div className="pp-tc cab" style={estiloColunas}>
                <span /><span>Piloto</span>{etapas.map((e) => <span key={e.etapa}>E{e.etapa}</span>)}<span className="pts">Pts</span>
              </div>
              {linhas.map((l) => (
                <button key={l.piloto_id} type="button" className="pp-tc" style={estiloColunas} onClick={() => onAbrir(l.piloto_id)}>
                  <span className="pos">{l.posicao}</span>
                  <b>{l.psn_id}</b>
                  {etapas.map((e) => {
                    const t = celulaEtapa(l, e);
                    const cls = !t ? 'vaz' : t === '1' ? 'p1' : t === '2' || t === '3' ? 'pod' : t === 'DNS' || t === 'DNF' || t === 'DSQ' ? 'ruim' : '';
                    return <i key={e.etapa} className={cls}>{t}</i>;
                  })}
                  <span className="pts">{l.pontos}</span>
                </button>
              ))}
              {!linhas.length && <p className="fraco">Sem resultado ainda.</p>}
            </div>
          </div>
        );
      })}
      {!grupos.length && <p className="fraco">Sem resultado ainda.</p>}

      {!c.encerrado_em && (
        <>
          <span className="pd-rotulo">Atenção</span>
          <div className="pp-alertas">
            <div className="ruim pp-alerta-fixo">
              <span className="ic" aria-hidden>!</span>
              <span><b>Faltaram a 2+ etapas</b><small>{r.faltosos.join(', ') || 'ninguém'}</small></span>
              <span className="n">{r.faltosos.length}</span>
            </div>
            <div className="bom pp-alerta-fixo">
              <span className="ic" aria-hidden>+</span>
              <span><b>Ativos fora do campeonato</b><small>{r.foraDoCampeonato.slice(0, 4).join(', ') || 'ninguém'}{r.foraDoCampeonato.length > 4 ? '…' : ''}</small></span>
              <span className="n">{r.foraDoCampeonato.length}</span>
            </div>
          </div>
        </>
      )}
    </>
  );
}

export function PainelRitmo({ paddockId, periodo, onVoltar, onAbrir }: {
  paddockId: string; periodo: PeriodoPainel; onVoltar: () => void; onAbrir: (pilotoId: string) => void;
}) {
  const { dados: linhas, erro } = useDados(
    () => rpc<RitmoPainel[]>('painel_paddock_ritmo', { p_paddock: paddockId, p_periodo: periodo }), [paddockId, periodo]);
  const [escolha, setEscolha] = useState(0);
  const [lobbies, setLobbies] = useState(2);
  if (erro) return <Erro>{erro}</Erro>;
  if (!linhas) return <Carregando />;
  const pistas = pistasDoRitmo(linhas);
  const voltar = <button type="button" className="pp-link" onClick={onVoltar}>‹ Campeonatos</button>;
  if (!pistas.length) return <>{voltar}<p className="fraco">Nenhuma volta registrada no período.</p></>;
  const g = pistas[Math.min(escolha, pistas.length - 1)];
  const melhor = g.pilotos[0].media_ms, pior = g.pilotos[g.pilotos.length - 1].media_ms;
  const corte = corteDoRitmo(g.pilotos.length, lobbies);
  const inicioDe = corte.map((_, i) => corte.slice(0, i).reduce((s, n) => s + n, 0));

  return (
    <>
      {voltar}
      <label className="pp-sel-pista">
        <span className="pd-rotulo">Pista</span>
        <select value={Math.min(escolha, pistas.length - 1)} onChange={(e) => setEscolha(Number(e.target.value))}>
          {pistas.map((x, i) => (
            <option key={`${x.pista}|${x.categoria}`} value={i}>{x.pista}{x.categoria ? ` · ${x.categoria}` : ''} ({x.pilotos.length})</option>
          ))}
        </select>
      </label>
      <div className="pp-kpis">
        <div><small>Melhor média</small><b className="roxo">{formatarVolta(melhor)}</b></div>
        <div><small>Do 1º ao último</small><b>+{((pior - melhor) / 1000).toFixed(1).replace('.', ',')}s</b></div>
      </div>
      <div className="pp-pilulas" role="group" aria-label="Lobbies no corte">
        {[1, 2, 3, 4].map((n) => (
          <button key={n} type="button" aria-pressed={lobbies === n} onClick={() => setLobbies(n)}>
            {n === 1 ? 'Sem corte' : `${n} lobbies`}
          </button>
        ))}
      </div>
      <div className="pp-cartao pp-ritmo">
        {g.pilotos.map((p, i) => {
          const grupo = inicioDe.indexOf(i);
          return (
            <div key={p.piloto_id} className="pp-rt-bloco">
              {lobbies > 1 && grupo >= 0 && (
                <div className={`pp-corte g${grupo + 1}`}>{nomeDoLobby('pi', grupo + 1)} · {corte[grupo]}</div>
              )}
              <button type="button" className={`pp-rt ${i === 0 ? 'melhor' : ''}`} onClick={() => onAbrir(p.piloto_id)}>
                <span className="pos">{i + 1}</span>
                <span className="nome">
                  <b>{p.psn_id}</b>
                  <span className="pp-gap"><i style={{ width: `${Math.max(6, 100 - (100 * (p.media_ms - melhor)) / (pior - melhor || 1))}%` }} /></span>
                </span>
                <span className="tempo">
                  {formatarVolta(p.media_ms)}
                  <small>{i ? `+${((p.media_ms - melhor) / 1000).toFixed(3).replace('.', ',')}` : `${p.n} corrida${p.n === 1 ? '' : 's'}`}</small>
                </span>
              </button>
            </div>
          );
        })}
      </div>
    </>
  );
}
