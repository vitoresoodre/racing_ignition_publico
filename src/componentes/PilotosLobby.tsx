import { useEffect, useRef, useState, type ReactNode } from 'react';
import { createPortal } from 'react-dom';
import { Link } from 'react-router-dom';
import { supabase } from '../lib/supabase';
import { divisaoDaCarta, type CartaDoPiloto, type CartaMini } from '../lib/carta';
import { emAvaliacao } from '../lib/avaliacao';
import { formatarPI } from '../lib/formato';
import type { Inscricao } from '../lib/tipos';
import { MicroCarta } from './MicroCarta';
import { SeloPlano } from './comuns';

/**
 * Pilotos do lobby no menu lateral (seção 82; esboço `docs/prototipo/lobby-lateral-tela.html`):
 * a lista abre pela direita, como a lista de membros do Discord, em grupos (host, confirmados,
 * sem confirmar, fila); tocar num piloto abre o cartão dele por cima, com as ações do host.
 */
export interface GrupoPilotos {
  titulo: string;
  itens: Inscricao[];
  fila?: boolean;
}

/** Botão da capa: as três primeiras bolinhas do grid na cor da divisão e "N de M". */
export function BotaoPilotos({ grid, total, cartas, onAbrir }: {
  grid: Inscricao[];
  total: number;
  cartas: Map<string, CartaMini>;
  onAbrir: () => void;
}) {
  return (
    <button type="button" className="lp-botao" onClick={onAbrir} aria-label={`Pilotos do lobby: ${grid.length} de ${total}`}>
      <span className="lp-pilha" aria-hidden>
        {grid.slice(0, 3).map((i) => (
          <span key={i.id} className={`lp-bola ${divisaoDaCarta(cartas.get(i.piloto_id)?.divisao).classe}`} />
        ))}
      </span>
      <span>{grid.length} de {total}</span>
      <span className="lp-seta" aria-hidden>›</span>
    </button>
  );
}

export function PilotosLobby({ aberto, onAbrir, onFechar, grupos, resumo, vagas, cartas, hostId, meuId, verPi, mostrarPresenca, detalhe, acoes }: {
  aberto: boolean;
  onAbrir: () => void;
  onFechar: () => void;
  grupos: GrupoPilotos[];
  resumo: string;
  /** Barrinha das vagas: confirmados, no grid e o total. */
  vagas: { confirmados: number; ocupadas: number; total: number };
  cartas: Map<string, CartaMini>;
  hostId: string;
  meuId?: string;
  verPi: boolean;
  /** A bolinha verde de presença só faz sentido com a confirmação aberta. */
  mostrarPresenca: boolean;
  /** Linha de baixo de cada piloto (nome no GT7, EA ID, dupla…). */
  detalhe: (i: Inscricao, naFila: boolean) => ReactNode;
  /** Ações do host no cartão (confirmar, remover…); null para quem não gerencia. */
  acoes: (i: Inscricao, naFila: boolean) => ReactNode;
}) {
  const [busca, setBusca] = useState('');
  const [aberta, setAberta] = useState<{ i: Inscricao; fila: boolean } | null>(null);
  const painel = useRef<HTMLElement>(null);

  const cartaoAberto = useRef(false);
  cartaoAberto.current = !!aberta;

  // Fecha com Esc (primeiro o cartão, depois o menu); o foco vai para o menu ao abrir.
  useEffect(() => {
    if (!aberto) { setAberta(null); setBusca(''); return; }
    painel.current?.focus();
    const tecla = (e: KeyboardEvent) => {
      if (e.key !== 'Escape') return;
      if (cartaoAberto.current) setAberta(null);
      else onFechar();
    };
    window.addEventListener('keydown', tecla);
    return () => window.removeEventListener('keydown', tecla);
  }, [aberto, onFechar]);

  // Arrastar da borda direita para a esquerda abre o menu, como no Discord.
  useEffect(() => {
    if (aberto) return;
    let x0: number | null = null, y0 = 0;
    const comeca = (e: TouchEvent) => {
      const t = e.touches[0];
      x0 = t && window.innerWidth - t.clientX < 24 ? t.clientX : null;
      y0 = t?.clientY ?? 0;
    };
    const termina = (e: TouchEvent) => {
      const t = e.changedTouches[0];
      if (x0 !== null && t && x0 - t.clientX > 50 && Math.abs(t.clientY - y0) < 60) onAbrir();
      x0 = null;
    };
    window.addEventListener('touchstart', comeca, { passive: true });
    window.addEventListener('touchend', termina, { passive: true });
    return () => { window.removeEventListener('touchstart', comeca); window.removeEventListener('touchend', termina); };
  }, [aberto, onAbrir]);

  const termo = busca.trim().toLowerCase();
  const filtrar = (lista: Inscricao[]) => termo ? lista.filter((i) => i.piloto.psn_id.toLowerCase().includes(termo)) : lista;

  return createPortal(
    <div className={aberto ? 'lp aberto' : 'lp'} aria-hidden={!aberto} inert={!aberto}>
      <div className="lp-veu" onClick={() => (aberta ? setAberta(null) : onFechar())} />
      <aside className="lp-lateral" ref={painel} tabIndex={-1} role="dialog" aria-modal="true" aria-label="Pilotos do lobby">
        <header className="lp-cab">
          <div className="lp-cab-linha">
            <b>Pilotos</b>
            <button type="button" className="lp-fechar" onClick={onFechar} aria-label="Fechar">✕</button>
          </div>
          <small>{resumo}</small>
          {vagas.total > 0 && vagas.total <= 40 && (
            <div className="lp-vagas" aria-hidden>
              {Array.from({ length: vagas.total }, (_, n) => (
                <i key={n} className={n < vagas.confirmados ? 'ok' : n < vagas.ocupadas ? 'esp' : undefined} />
              ))}
            </div>
          )}
          <input className="lp-busca" type="search" placeholder="Buscar piloto" value={busca} onChange={(e) => setBusca(e.target.value)} />
        </header>
        <div className="lp-lista">
          {grupos.map((g) => {
            const itens = filtrar(g.itens);
            if (!itens.length) return null;
            return (
              <section key={g.titulo}>
                <h3 className="lp-grupo">{g.titulo} — {itens.length}</h3>
                {itens.map((i, n) => {
                  const carta = cartas.get(i.piloto_id);
                  const ok = i.piloto_id === hostId || !!i.presenca_confirmada_em;
                  return (
                    <button key={i.id} type="button"
                      className={`lp-piloto${g.fila ? ' fila' : ''}${aberta?.i.id === i.id ? ' ativo' : ''}${i.piloto_id === meuId ? ' eu' : ''}`}
                      onClick={() => setAberta({ i, fila: !!g.fila })}>
                      <span className="lp-av">
                        <MicroCarta pilotoId={null} psnId={i.piloto.psn_id} carta={carta} avatarCaminho={i.piloto.avatar_caminho} />
                        {!g.fila && mostrarPresenca && <span className={ok ? 'lp-pres ok' : 'lp-pres'} />}
                      </span>
                      <span className="lp-nome">
                        <b>{g.fila && <span className="lp-pos">{n + 1}º </span>}{i.piloto.psn_id}{i.piloto_id === hostId && <span className="lp-host"> ♛ host</span>}</b>
                        <small>{detalhe(i, !!g.fila)}</small>
                      </span>
                      {verPi && <span className="lp-pi">{emAvaliacao(i.piloto) ? '—' : formatarPI(i.piloto.pi)}</span>}
                    </button>
                  );
                })}
              </section>
            );
          })}
          {grupos.every((g) => !filtrar(g.itens).length) && <p className="fraco pequeno lp-vazio">{termo ? 'Ninguém com esse nome.' : 'Ninguém no grid ainda.'}</p>}
        </div>
      </aside>
      {aberta && (
        <CartaoPiloto key={aberta.i.id} i={aberta.i} naFila={aberta.fila} mini={cartas.get(aberta.i.piloto_id)}
          ehHost={aberta.i.piloto_id === hostId} souEu={aberta.i.piloto_id === meuId} verPi={verPi}
          mostrarPresenca={mostrarPresenca} acoes={acoes(aberta.i, aberta.fila)} onFechar={() => setAberta(null)} />
      )}
    </div>,
    document.body,
  );
}

/** Cartão do piloto: lê a carta (`carta_piloto`) ao abrir, para os números e o paddock. */
function CartaoPiloto({ i, naFila, mini, ehHost, souEu, verPi, mostrarPresenca, acoes, onFechar }: {
  i: Inscricao;
  naFila: boolean;
  mini: CartaMini | undefined;
  ehHost: boolean;
  souEu: boolean;
  verPi: boolean;
  mostrarPresenca: boolean;
  acoes: ReactNode;
  onFechar: () => void;
}) {
  const [carta, setCarta] = useState<CartaDoPiloto | null | undefined>(undefined);
  useEffect(() => {
    let vivo = true;
    supabase.rpc('carta_piloto', { p_piloto: i.piloto_id }).then(({ data, error }) => {
      if (vivo) setCarta(error ? null : (data as CartaDoPiloto | null));
    });
    return () => { vivo = false; };
  }, [i.piloto_id]);

  const aval = emAvaliacao(i.piloto);
  const div = divisaoDaCarta(mini?.divisao ?? carta?.divisao, aval);
  const num = carta?.numeros;
  const ok = ehHost || !!i.presenca_confirmada_em;
  return (
    <section className={`lp-cartao ${div.classe}`} role="dialog" aria-label={`Cartão de ${i.piloto.psn_id}`}>
      <div className="lp-cartao-faixa">
        <button type="button" className="lp-fechar" onClick={onFechar} aria-label="Fechar o cartão">✕</button>
        <span className="lp-div">{div.nome}</span>
      </div>
      <div className="lp-cartao-corpo">
        <div className="lp-cabeca">
          <span className="lp-carta">
            <MicroCarta pilotoId={null} psnId={i.piloto.psn_id} carta={mini} avatarCaminho={i.piloto.avatar_caminho} />
          </span>
          <span className="lp-quem">
            <b>{i.piloto.psn_id} <SeloPlano piloto={i.piloto} /></b>
            <small>
              {verPi && (aval ? 'Em avaliação' : `${formatarPI(i.piloto.pi)} PI`)}
              {ehHost && `${verPi ? ' · ' : ''}host do lobby`}
            </small>
          </span>
        </div>
        <div className="lp-chips">
          {naFila
            ? <span className="lp-chip">Na fila</span>
            : mostrarPresenca && <span className={ok ? 'lp-chip ok' : 'lp-chip'}>{ok ? '● Confirmado' : '○ Sem confirmar'}</span>}
          {i.nao_pontua && <span className="lp-chip">Não pontua</span>}
          {carta?.paddock && <Link to={`/paddock/${carta.paddock.id}`} className="lp-chip paddock">⛨ {carta.paddock.sigla || carta.paddock.nome}</Link>}
        </div>
        <div className="lp-numeros">
          {[['corridas', num?.corridas], ['vitórias', num?.vitorias], ['pódios', num?.podios], ['poles', num?.poles]].map(([r, v]) => (
            <div key={r as string}><b>{carta === undefined ? '…' : v ?? '—'}</b><small>{r}</small></div>
          ))}
        </div>
        <div className="lp-acoes">
          <Link to={`/piloto/${i.piloto_id}`} className="botao pequeno">Ver perfil</Link>
          {!souEu && <Link to={`/comparar/${i.piloto_id}`} className="botao secundario pequeno">⇅ Comparar comigo</Link>}
          {acoes && <div className="lp-acoes-host">{acoes}</div>}
        </div>
      </div>
    </section>
  );
}
