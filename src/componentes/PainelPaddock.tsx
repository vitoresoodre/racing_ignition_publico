// Aba Painel do paddock (seção 78; esboço docs/prototipo/paddock-painel.html): visões Geral e Campeonatos, o
// Ritmo por pista e a ficha do membro, para o líder e o moderador com a permissão "painel".
// Regras puras em src/lib/painelPaddock.ts; Campeonatos e Ritmo em PainelCampeonatos.tsx.

import { useState, type CSSProperties } from 'react';
import { Link } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { useDados } from '../lib/usarDados';
import { formatarDia } from '../lib/formato';
import { NOME_DIVISAO } from '../lib/lideres';
import {
  NOME_FILTRO, NOME_METRICA, NOME_ORIGEM, NOME_PERIODO, MENOR_E_MELHOR, alertas, ativo, diasSemCorrer, filtrar,
  formatarPosicao, formatarVolta, hostDe, numerosDe, ordenar, planilha, posicaoMedia, presenca, resumo, valorMetrica,
  type FichaPainel, type FiltroPainel, type MembroPainel, type MetricaPainel, type OrigemPainel, type PainelPaddock,
  type PeriodoPainel,
} from '../lib/painelPaddock';
import { Avatar } from './Avatar';
import { BotaoConfirmar, Carregando, Erro } from './comuns';
import { FolhaPaddock } from './FolhaPaddock';
import { PainelCampeonatos, PainelRitmo } from './PainelCampeonatos';

type Destaque = 'sumidos' | 'dnsAlto' | 'novos' | null;

function Pilulas<T extends string>({ opcoes, atual, onEscolher, rotulo }: {
  opcoes: Record<T, string>; atual: T; onEscolher: (v: T) => void; rotulo: string;
}) {
  return (
    <div className="pp-pilulas" role="group" aria-label={rotulo}>
      {(Object.keys(opcoes) as T[]).map((k) => (
        <button key={k} type="button" aria-pressed={k === atual} onClick={() => onEscolher(k)}>{opcoes[k]}</button>
      ))}
    </div>
  );
}

const corDivisao = (m: MembroPainel): CSSProperties =>
  ({ '--pp-div': m.divisao ? `var(--div-${m.divisao})` : 'var(--borda, #3a2b1f)' }) as CSSProperties;

const dias = (d: number | null) => d === null ? 'nunca correu' : d <= 0 ? 'hoje' : d === 1 ? 'ontem' : `há ${d} d`;

export function PainelDoPaddock({ paddockId, paddockNome, podeApoiador, executar }: {
  paddockId: string;
  paddockNome: string;
  podeApoiador: boolean;
  executar: (fn: () => Promise<unknown>, sucesso?: string) => Promise<boolean>;
}) {
  const [periodo, setPeriodo] = useState<PeriodoPainel>('30d');
  const [origem, setOrigem] = useState<OrigemPainel>('tudo');
  const [metrica, setMetrica] = useState<MetricaPainel>('freq');
  const [filtro, setFiltro] = useState<FiltroPainel>('todos');
  const [destaque, setDestaque] = useState<Destaque>(null);
  const [aberto, setAberto] = useState<MembroPainel | null>(null);
  const [visao, setVisao] = useState<'geral' | 'camp' | 'ritmo'>('geral');
  const { dados: p, erro, carregando, recarregar } = useDados(
    () => rpc<PainelPaddock>('painel_paddock', { p_paddock: paddockId, p_periodo: periodo }), [paddockId, periodo]);

  if (erro) return <Erro>{erro}</Erro>;
  if (!p || carregando) return <Carregando />;

  const abrirPorId = (id: string) => { const m = p.membros.find((x) => x.piloto_id === id); if (m) setAberto(m); };
  const ficha = aberto && (
    <FolhaPaddock titulo={aberto.psn_id} onFechar={() => setAberto(null)}>
      <FichaDoMembro paddockId={paddockId} m={aberto} periodo={periodo} podeApoiador={podeApoiador}
        onApoiador={async (sim) => {
          if (await executar(() => rpc('definir_apoiador', { p_paddock: paddockId, p_piloto: aberto.piloto_id, p_apoiador: sim }),
            sim ? `${aberto.psn_id} agora é apoiador.` : `${aberto.psn_id} não é mais apoiador.`)) {
            setAberto(null);
            recarregar(true);
          }
        }} />
    </FolhaPaddock>
  );
  const seletor = (
    <div className="pp-visao" role="group" aria-label="Visão">
      <button type="button" aria-pressed={visao === 'geral'} onClick={() => setVisao('geral')}>Geral</button>
      <button type="button" aria-pressed={visao !== 'geral'} onClick={() => setVisao('camp')}>Campeonatos</button>
    </div>
  );
  if (visao !== 'geral') {
    return (
      <div className="pp">
        {seletor}
        {visao === 'camp' ? (
          <PainelCampeonatos paddockId={paddockId} ativos={p.membros.filter((m) => ativo(m))} onAbrir={abrirPorId} onRitmo={() => setVisao('ritmo')} />
        ) : (
          <>
            <Pilulas rotulo="Período" opcoes={NOME_PERIODO} atual={periodo} onEscolher={setPeriodo} />
            <PainelRitmo paddockId={paddockId} periodo={periodo} onVoltar={() => setVisao('camp')} onAbrir={abrirPorId} />
          </>
        )}
        {ficha}
      </div>
    );
  }

  const r = resumo(p, origem);
  const al = alertas(p, origem);
  const maxSemana = Math.max(1, ...p.semanas.map((s) => s.priv + s.lid));
  const base = destaque ? al[destaque] : filtrar(p.membros, filtro);
  const lista = ordenar(base, metrica, origem);
  const topo = Math.max(1, ...lista.map((m) => valorMetrica(m, metrica, origem) ?? 0));
  const trocarOrigem = (o: 'priv' | 'lid') => setOrigem(origem === o ? 'tudo' : o);

  const baixar = () => {
    const blob = new Blob(['﻿' + planilha(lista, origem)], { type: 'text/csv;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `painel-${paddockNome.toLowerCase().replace(/[^a-z0-9]+/g, '-')}-${periodo}.csv`;
    a.click();
    URL.revokeObjectURL(url);
  };

  const sub = (m: MembroPainel) => {
    const n = numerosDe(m, origem);
    switch (metrica) {
      case 'freq': return `${numerosDe(m, 'priv').corridas} paddock · ${numerosDe(m, 'lid').corridas} líder · ${dias(diasSemCorrer(m))}`;
      case 'pres': return `${n.dns} DNS · ${n.saiu} saída${n.saiu === 1 ? '' : 's'}`;
      case 'pos': return `${n.vitorias} vit · ${n.podios} pód`;
      case 'pi': return m.divisao ? NOME_DIVISAO[m.divisao] : 'Sem divisão';
      case 'cond': return m.procedentes ? 'procedentes' : 'limpo';
      case 'host': return 'lobbies criados';
    }
  };
  const mostra = (m: MembroPainel) => {
    const v = valorMetrica(m, metrica, origem);
    if (v === null) return '—';
    if (metrica === 'pres') return `${v}%`;
    if (metrica === 'pos') return formatarPosicao(v);
    if (metrica === 'pi') return v.toFixed(0);
    if (metrica === 'cond') return v ? String(v) : '✓';
    return String(v);
  };

  return (
    <div className="pp">
      {seletor}
      <Pilulas rotulo="Período" opcoes={NOME_PERIODO} atual={periodo} onEscolher={setPeriodo} />

      <div className="pp-origem">
        {(['priv', 'lid'] as const).map((o) => (
          <button key={o} type="button" aria-pressed={origem === o} onClick={() => trocarOrigem(o)} className={o}>
            <small>{NOME_ORIGEM[o]}</small><b>{p.lobbies[o]}</b><i>lobbies</i>
          </button>
        ))}
      </div>

      <div className="pp-kpis">
        <div><small>Membros ativos</small><b>{r.ativos}<i>/ {r.membros}</i></b></div>
        <div><small>Lobbies</small><b>{r.lobbies}{r.variacao !== null && r.variacao !== 0 && (
          <i className={r.variacao > 0 ? 'sobe' : 'desce'}>{r.variacao > 0 ? '▲' : '▼'} {Math.abs(r.variacao)}%</i>)}</b></div>
        <div><small>Presença</small><b>{r.presenca === null ? '—' : `${r.presenca}%`}</b></div>
        <div><small>Corridas por ativo</small><b>{r.porAtivo === null ? '—' : r.porAtivo.toFixed(1).replace('.', ',')}</b></div>
      </div>

      <div className="pp-cartao">
        <span className="pd-rotulo">Lobbies por semana</span>
        <div className="pp-barras">
          {p.semanas.map((s) => {
            const priv = origem === 'lid' ? 0 : s.priv, lid = origem === 'priv' ? 0 : s.lid;
            return (
              <div key={s.inicio}>
                <strong>{priv + lid || ''}</strong>
                <span className="pp-pilha">
                  <span className="lid" style={{ height: `${(100 * lid) / maxSemana}%` }} />
                  <span className="priv" style={{ height: `${(100 * priv) / maxSemana}%` }} />
                </span>
                <em>{new Date(s.inicio).toLocaleDateString('pt-BR', { day: 'numeric', month: 'numeric' })}</em>
              </div>
            );
          })}
        </div>
        <div className="pp-legenda"><span className="priv">Do paddock</span><span className="lid">Do líder</span></div>
      </div>

      <span className="pd-rotulo">Atenção</span>
      <div className="pp-alertas">
        {([
          ['sumidos', '⏸', `Sem correr há ${14}+ dias`, 'ruim'],
          ['dnsAlto', '!', 'DNS em alta', 'ruim'],
          ['novos', '+', 'Entraram no período', 'bom'],
        ] as const).map(([k, ic, titulo, cls]) => (
          <button key={k} type="button" className={cls} aria-pressed={destaque === k}
            onClick={() => setDestaque(destaque === k ? null : k)} disabled={!al[k].length}>
            <span className="ic" aria-hidden>{ic}</span>
            <span><b>{titulo}</b><small>{al[k].slice(0, 3).map((m) => m.psn_id).join(', ') || 'ninguém'}{al[k].length > 3 ? '…' : ''}</small></span>
            <span className="n">{al[k].length}</span>
          </button>
        ))}
      </div>

      <span className="pd-rotulo">Membros{destaque && <> · <button type="button" className="pp-link" onClick={() => setDestaque(null)}>ver todos</button></>}</span>
      <Pilulas rotulo="Ordenar por" opcoes={NOME_METRICA} atual={metrica} onEscolher={setMetrica} />
      {!destaque && <Pilulas rotulo="Filtro" opcoes={NOME_FILTRO} atual={filtro} onEscolher={setFiltro} />}
      <div className="pp-cartao pp-rank">
        {lista.map((m, i) => {
          const v = valorMetrica(m, metrica, origem);
          return (
            <button key={m.piloto_id} type="button" className="pp-rk" style={corDivisao(m)} onClick={() => setAberto(m)}>
              <span className="pos">{i + 1}</span>
              <span className="pp-av"><Avatar caminho={m.avatar_caminho} nome={m.psn_id} tamanho={32} /></span>
              <span className="nome"><b>{m.psn_id}{m.apoiador && <span className="estrela"> ★</span>}</b><small>{sub(m)}</small></span>
              <span className="val">
                <b>{mostra(m)}</b>
                {!MENOR_E_MELHOR[metrica] && metrica !== 'pi' && v !== null && (
                  <span className="pp-medidor"><i style={{ width: `${(100 * v) / topo}%` }} /></span>
                )}
              </span>
            </button>
          );
        })}
        {!lista.length && <p className="fraco">Ninguém aqui.</p>}
      </div>
      <div className="pp-fim"><button type="button" className="pp-link" onClick={baixar}>Baixar planilha ↓</button></div>

      {ficha}
    </div>
  );
}

const NOME_PAPEL = { lider: 'Líder', moderador: 'Moderador', membro: 'Piloto' } as const;

function FichaDoMembro({ paddockId, m, periodo, podeApoiador, onApoiador }: {
  paddockId: string; m: MembroPainel; periodo: PeriodoPainel; podeApoiador: boolean; onApoiador: (sim: boolean) => void;
}) {
  const { dados: f, erro } = useDados(
    () => rpc<FichaPainel>('painel_paddock_membro', { p_paddock: paddockId, p_piloto: m.piloto_id, p_periodo: periodo }),
    [paddockId, m.piloto_id, periodo]);
  const n = numerosDe(m, 'tudo');
  const fin = n.corridas - n.dnf;
  const total = n.grid || 1;
  const pres = presenca(n);
  const maxSem = f ? Math.max(1, ...f.semanas) : 1;

  return (
    <div className="pp-ficha" style={corDivisao(m)}>
      <div className="pp-chips">
        {m.divisao && <span className="pp-chip div">{NOME_DIVISAO[m.divisao]}</span>}
        <span className={`pp-chip ${m.apoiador ? 'apo' : ''}`}>{m.apoiador ? '★ Apoiador' : NOME_PAPEL[m.papel]}</span>
        {m.equipamento && <span className="pp-chip">{m.equipamento === 'volante' ? 'Volante' : 'Controle'}</span>}
        <span className="muito-fraco">{NOME_PERIODO[periodo]}</span>
      </div>

      <div className="pp-trio">
        <div><small>Corridas</small><b>{n.corridas}</b></div>
        <div><small>Presença</small><b>{pres === null ? '—' : `${pres}%`}</b></div>
        <div><small>Pos. média</small><b>{formatarPosicao(posicaoMedia(n))}</b></div>
      </div>

      <div className="pp-cartao">
        <span className="pd-rotulo">Frequência · {ativo(m) ? 'ativo' : 'parado'} · {dias(diasSemCorrer(m))}</span>
        {f ? (
          <>
            <div className="pp-semanas">{f.semanas.map((q, i) => (
              <i key={i} style={{ opacity: q ? 0.3 + (0.7 * q) / maxSem : 1 }} className={q ? 'tem' : ''} title={`${q} corrida${q === 1 ? '' : 's'}`} />
            ))}</div>
            <div className="pp-legenda-sem"><span>12 semanas atrás</span><span>esta semana</span></div>
          </>
        ) : erro ? <Erro>{erro}</Erro> : <Carregando />}
      </div>

      <div className="pp-cartao">
        <span className="pd-rotulo">Assiduidade · {n.grid} no grid</span>
        <div className="pp-assid">
          <i className="fin" style={{ width: `${(100 * fin) / total}%` }} />
          <i className="dnf" style={{ width: `${(100 * n.dnf) / total}%` }} />
          <i className="saiu" style={{ width: `${(100 * n.saiu) / total}%` }} />
          <i className="dns" style={{ width: `${(100 * n.dns) / total}%` }} />
        </div>
        <div className="pp-assid-leg">
          <span className="fin">Correu {fin}</span><span className="dnf">DNF/DSQ {n.dnf}</span>
          <span className="saiu">Saiu antes {n.saiu}</span><span className="dns">DNS {n.dns}</span>
        </div>
      </div>

      {f && f.ultimas.length > 0 && (
        <div className="pp-cartao">
          <span className="pd-rotulo">Últimas corridas</span>
          <div className="pp-forma">
            {f.ultimas.map((u) => {
              const t = u.status === 'DNS' ? 'DNS' : u.status === 'DNF' || u.status === 'DSQ' ? u.status : u.posicao ? String(u.posicao) : '✓';
              const cls = u.posicao === 1 ? 'p1' : u.posicao && u.posicao <= 3 ? 'pod' : u.status && u.status !== 'FIN' ? 'ruim' : '';
              return <Link key={u.lobby_id} to={`/lobby/${u.lobby_id}`} className={cls} title={`${u.nome} · ${formatarDia(u.largada)}`}>{t}</Link>;
            })}
          </div>
        </div>
      )}

      <dl className="pp-dados">
        <div><dt>Lobbies do paddock · do líder</dt><dd>{numerosDe(m, 'priv').corridas} · {numerosDe(m, 'lid').corridas}</dd></div>
        <div><dt>Vitórias · pódios</dt><dd>{n.vitorias} · {n.podios}</dd></div>
        <div><dt>PI</dt><dd>{m.pi === null ? '—' : m.pi.toFixed(2).replace('.', ',')}</dd></div>
        {f?.ritmo && (
          <div><dt>Melhor volta média · {f.ritmo.pista}{f.ritmo.categoria ? ` (${f.ritmo.categoria})` : ''}</dt>
            <dd className="roxo">{formatarVolta(f.ritmo.media_ms)}</dd></div>
        )}
        <div><dt>Confirma presença</dt><dd>{m.confirma_min === null ? '—' : `${m.confirma_min} min antes`}</dd></div>
        <div><dt>Lobbies criados</dt><dd>{hostDe(m, 'tudo')}</dd></div>
        <div><dt>Conduta</dt><dd>{m.procedentes ? `${m.procedentes} procedente${m.procedentes > 1 ? 's' : ''}` : 'limpo ✓'}</dd></div>
        <div><dt>No paddock desde</dt><dd>{new Date(m.entrou_em).toLocaleDateString('pt-BR')}</dd></div>
      </dl>

      <div className="pp-acoes">
        <Link to={`/piloto/${m.piloto_id}`} className="botao secundario">Ver perfil</Link>
        {podeApoiador && m.papel === 'membro' && (m.apoiador ? (
          <BotaoConfirmar classe="botao secundario" confirmar="Tirar (sai dos exclusivos)" onConfirmar={() => onApoiador(false)}>
            Tirar de apoiador
          </BotaoConfirmar>
        ) : (
          <button type="button" className="botao" onClick={() => onApoiador(true)}>★ Apoiador</button>
        ))}
      </div>
    </div>
  );
}
