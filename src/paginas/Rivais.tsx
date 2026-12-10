import { useState } from 'react';
import { Link, useSearchParams } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useDados } from '../lib/usarDados';
import { Carregando, Erro } from '../componentes/comuns';

/**
 * Rivais (seção 70): o cara a cara do piloto com todos que dividiram o grid com ele. Rival e freguês
 * em destaque, a lista com o placar (quem chegou na frente), e tocar abre as corridas dos dois.
 * Filtro turno atual / desde sempre. Só do Piloto Plus para cima (o banco confere); no plano
 * Piloto, o convite. O administrador vê a de outro piloto com `?piloto=<PSN>`.
 */

type Status = 'FIN' | 'DNF' | 'DSQ' | 'DNS';
interface Duelo { lobby_id: string; nome: string; pista: string; horario: string; minha: number | null; meu_status: Status; dele: number | null; status_dele: Status }
interface Adversario { piloto_id: string; psn: string; n: number; eu: number; ele: number; ultimo?: Duelo }
interface DadosRivais { bloqueado: boolean; psn?: string; corridas?: number; rival?: Adversario | null; fregues?: Adversario | null; lista?: Adversario[] }

const dataCurta = (iso: string) => new Date(iso).toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit', timeZone: 'America/Sao_Paulo' });
const chegada = (pos: number | null, st: Status) => (st === 'FIN' && pos ? `${pos}º` : st);

async function idDoPsn(psn: string | null): Promise<string | null> {
  if (!psn) return null;
  const r = dados(await supabase.from('piloto').select('id').ilike('psn_id', psn).maybeSingle()) as { id: string } | null;
  if (!r) throw new Error(`Piloto ${psn} não encontrado.`);
  return r.id;
}

export function Rivais() {
  const { piloto } = useSessao();
  const [params] = useSearchParams();
  const psn = ehAdministrador(piloto) ? params.get('piloto') : null;
  const [periodo, setPeriodo] = useState<'turno' | 'sempre'>('turno');
  const { dados: turno } = useDados(async () => {
    const t = dados(await supabase.from('turno').select('numero').is('fechado_em', null).order('numero', { ascending: false }).limit(1).maybeSingle()) as { numero: number } | null;
    return t?.numero ?? null;
  }, []);
  const p_turno = periodo === 'turno' ? turno ?? null : null;
  const { dados: d, erro, carregando } = useDados(async () => {
    const id = await idDoPsn(psn);
    return { id, r: await rpc<DadosRivais>('rivais', { p_turno, p_piloto: id }) };
  }, [psn, p_turno]);

  if (carregando && !d) return <Carregando />;
  if (erro || !d) return <Erro>{erro ?? 'Não deu para abrir os rivais.'}</Erro>;
  if (d.r.bloqueado) {
    return (
      <div className="rt-sozinho">
        <img src="/retrospectiva/duelo.webp" alt="" className="rv-convite" />
        <h1>Quem é o seu rival?</h1>
        <p>O cara a cara com todos que dividiram o grid com você: o seu rival, o seu freguês e o placar de cada duelo. É do Piloto Plus para cima.</p>
        <Link to="/planos" className="botao">Conhecer o Piloto Plus</Link>
      </div>
    );
  }
  const r = d.r;
  const lista = r.lista ?? [];
  return (
    <div className="rv">
      <header className="rv-topo">
        <h1>Rivais{psn ? ` · ${r.psn}` : ''}</h1>
        <div className="rv-filtro" role="tablist" aria-label="Período">
          <button type="button" role="tab" aria-selected={periodo === 'turno'} className={periodo === 'turno' ? 'ativo' : ''} onClick={() => setPeriodo('turno')}>
            {turno ? `Turno ${turno}` : 'Turno atual'}
          </button>
          <button type="button" role="tab" aria-selected={periodo === 'sempre'} className={periodo === 'sempre' ? 'ativo' : ''} onClick={() => setPeriodo('sempre')}>Desde sempre</button>
        </div>
      </header>

      {lista.length === 0 ? (
        <p className="fraco">{periodo === 'turno' ? 'Você ainda não dividiu o grid com ninguém neste turno.' : 'Você ainda não dividiu o grid com ninguém.'}</p>
      ) : (
        <>
          <div className="rv-destaques">
            {r.rival && <Destaque tipo="rival" a={r.rival} />}
            {r.fregues && <Destaque tipo="fregues" a={r.fregues} />}
          </div>
          <p className="rv-explica fraco">Placar: quantas vezes cada um chegou na frente do outro nas corridas em que os dois largaram (na mesma classe). Toque num piloto para ver as corridas.</p>
          <ul className="rv-lista">
            {lista.map((a) => <Linha key={a.piloto_id} a={a} turno={p_turno} piloto={d.id} />)}
          </ul>
        </>
      )}
    </div>
  );
}

function Destaque({ tipo, a }: { tipo: 'rival' | 'fregues'; a: Adversario }) {
  return (
    <Link to={`/piloto/${a.piloto_id}`} className={`rv-destaque ${tipo}`}>
      {tipo === 'rival' && <img src="/retrospectiva/duelo.webp" alt="" aria-hidden />}
      <span className="rv-rotulo">{tipo === 'rival' ? 'O seu rival' : 'O seu freguês'}</span>
      <b className="rv-nome">{a.psn}</b>
      <span className="rv-placar"><b>{a.eu}</b> × <b>{a.ele}</b></span>
      <span className="rv-n">{a.n} corridas juntos</span>
    </Link>
  );
}

function Linha({ a, turno, piloto }: { a: Adversario; turno: number | null; piloto: string | null }) {
  const [aberto, setAberto] = useState(false);
  const saldo = a.eu - a.ele;
  return (
    <li className={`rv-linha${aberto ? ' aberta' : ''}`}>
      <button type="button" className="rv-linha-topo" aria-expanded={aberto} onClick={() => setAberto(!aberto)}>
        <span className="rv-linha-nome">{a.psn}</span>
        <span className={`rv-linha-placar ${saldo > 0 ? 'ganha' : saldo < 0 ? 'perde' : ''}`}>{a.eu} × {a.ele}</span>
        <span className="rv-linha-n">{a.n} {a.n === 1 ? 'corrida' : 'corridas'}</span>
        {a.ultimo && (
          <span className="rv-linha-ultimo">Último: {a.ultimo.nome} · {dataCurta(a.ultimo.horario)} · você {chegada(a.ultimo.minha, a.ultimo.meu_status)}, ele {chegada(a.ultimo.dele, a.ultimo.status_dele)}</span>
        )}
      </button>
      {aberto && <Corridas outro={a.piloto_id} psn={a.psn} turno={turno} piloto={piloto} />}
    </li>
  );
}

function Corridas({ outro, psn, turno, piloto }: { outro: string; psn: string; turno: number | null; piloto: string | null }) {
  const { dados: d, erro, carregando } = useDados(
    () => rpc<{ bloqueado: boolean; corridas?: Duelo[] }>('duelos_com', { p_outro: outro, p_turno: turno, p_piloto: piloto }), [outro, turno, piloto]);
  if (carregando) return <p className="fraco pequeno">Carregando…</p>;
  if (erro || !d) return <p className="aviso erro">{erro}</p>;
  return (
    <div className="rv-corridas">
      <Link to={`/piloto/${outro}`} className="pequeno">Ver o perfil de {psn}</Link>
      <ol>
        {(d.corridas ?? []).map((c) => {
          const ganhei = c.meu_status === 'FIN' && (c.status_dele !== 'FIN' || (c.minha ?? 99) < (c.dele ?? 99));
          return (
            <li key={c.lobby_id}>
              <Link to={`/lobby/${c.lobby_id}`}>
                <span className="rv-c-nome">{c.nome}</span>
                <span className="rv-c-info">{c.pista} · {dataCurta(c.horario)}</span>
                <span className={`rv-c-pos ${ganhei ? 'ganha' : 'perde'}`}>{chegada(c.minha, c.meu_status)} × {chegada(c.dele, c.status_dele)}</span>
              </Link>
            </li>
          );
        })}
      </ol>
    </div>
  );
}
