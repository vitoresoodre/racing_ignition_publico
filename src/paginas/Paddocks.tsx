import { useMemo, useState } from 'react';
import { Link, useSearchParams } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { formatarDia, formatarHora } from '../lib/formato';
import { NOME_MODO_ENTRADA, NOME_PAPEL_PADDOCK } from '../lib/paddock';
import type { ConvitePaddock, MeuPaddock, PaddockExplorar } from '../lib/tipos';
import { Carregando, Erro, Vazio } from '../componentes/comuns';
import { Escudo } from '../componentes/Escudo';

type Aba = 'meus' | 'explorar';

async function carregar() {
  const [meus, convites] = await Promise.all([
    supabase.rpc('meus_paddocks'),
    supabase.rpc('meus_convites_paddock'),
  ]);
  return { meus: (dados(meus) ?? []) as MeuPaddock[], convites: (dados(convites) ?? []) as ConvitePaddock[] };
}

/** Menu Paddock: Meus paddocks, Convites (com contador) e Explorar. */
export function Paddocks() {
  const { piloto } = useSessao();
  const [params, setParams] = useSearchParams();
  const { dados: d, erro, carregando, recarregar } = useDados(carregar, []);
  // Revisão de 15/11 (esboço docs/prototipo/paddock-revisao.html): duas abas, Meus e Explorar; os convites
  // ficam no topo de Meus (o endereço antigo ?aba=convites cai em Meus). Sem ?aba, abre Meus para quem já
  // é membro de algum ou tem convite e Explorar para os outros.
  const pedida = params.get('aba');
  const aba: Aba = pedida === 'explorar' ? 'explorar' : pedida === 'meus' || pedida === 'convites' ? 'meus'
    : d && d.meus.length === 0 && d.convites.length === 0 ? 'explorar' : 'meus';
  const irPara = (a: Aba) => setParams({ aba: a }, { replace: true });

  if (carregando && !d) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!d || !piloto) return null;

  const admin = piloto.papel === 'administrador';
  const souLiderDeAlgum = d.meus.some((m) => m.papel === 'lider');
  const podeCriar = admin || (piloto.lider_paddock && !souLiderDeAlgum);

  return (
    <>
      <div className="cabeca">
        <h1>Paddock</h1>
        <div className="linha-acoes">
          {admin && <Link to="/admin/paddocks" className="botao secundario">Todos os paddocks</Link>}
          {podeCriar && <Link to="/paddocks/novo" className="botao">Criar paddock</Link>}
        </div>
      </div>

      {/* Abas placar, como na página do paddock (seção 18.15) */}
      <div className="pd-seg pdl-seg" role="tablist" aria-label="Paddocks">
        {([
          { id: 'meus', rotulo: 'Meus', resumo: [d.meus.length ? `${d.meus.length} paddock${d.meus.length === 1 ? '' : 's'}` : 'nenhum',
            d.convites.length ? `${d.convites.length} convite${d.convites.length === 1 ? '' : 's'}` : ''].filter(Boolean).join(' · ') },
          { id: 'explorar', rotulo: 'Explorar', resumo: 'encontrar' },
        ] as { id: Aba; rotulo: string; resumo: string }[]).map((a) => (
          <button key={a.id} type="button" role="tab" aria-selected={aba === a.id} onClick={() => irPara(a.id)}>
            {a.id === 'meus' && d.convites.length > 0 && <span className="pd-bolinha" aria-hidden>{d.convites.length}</span>}
            {a.rotulo}<small>{a.resumo}</small>
          </button>
        ))}
      </div>

      {aba === 'meus' && (
        <div className="pilha">
          {d.convites.length > 0 && <Convites convites={d.convites} onMudou={() => recarregar(true)} />}
          {(d.meus.length > 0 || d.convites.length === 0) && <MeusPaddocks meus={d.meus} podeCriar={podeCriar} />}
        </div>
      )}
      {aba === 'explorar' && <Explorar />}
    </>
  );
}

function MeusPaddocks({ meus, podeCriar }: { meus: MeuPaddock[]; podeCriar: boolean }) {
  if (meus.length === 0) {
    return (
      <Vazio acao={podeCriar
        ? <Link to="/paddocks/novo" className="botao">Criar paddock</Link>
        : <Link to="/paddocks?aba=explorar" className="botao secundario">Explorar paddocks</Link>}>
        Você ainda não faz parte de nenhum paddock.
      </Vazio>
    );
  }
  return (
    <ul className="pdl-cartoes">
      {meus.map((m) => {
        const indisponivel = m.estado !== 'ativo';
        return (
          <li key={m.id}>
            <Link to={`/paddock/${m.id}`} className={`pdl-cartao papel-${m.papel}${indisponivel ? ' indisponivel' : ''}`}>
              <Escudo caminho={m.escudo_caminho} sigla={m.sigla} tamanho={48} />
              <span className="pdl-texto">
                <span className="pdl-nome"><b>{m.nome}</b><span className="pdl-sigla">{m.sigla}</span></span>
                <span className="pdl-selos">
                  <span className="pdl-papel">{NOME_PAPEL_PADDOCK[m.papel]}</span>
                  {m.silenciado && <span className="pdl-chip" title="Sem avisos de lobby novo e de recado">Silenciado</span>}
                </span>
                {indisponivel ? (
                  <small className="alerta">
                    Paddock indisponível no momento{m.motivo_suspensao ? `. Motivo: ${m.motivo_suspensao}` : '.'}
                  </small>
                ) : (
                  <span className="pdl-info">
                    <span>{m.membros} membro{m.membros === 1 ? '' : 's'}</span>
                    {m.proximo_lobby_em && <span className="pdl-proximo">Próximo {formatarDia(m.proximo_lobby_em).toLowerCase()} {formatarHora(m.proximo_lobby_em)}</span>}
                  </span>
                )}
              </span>
              <span className="seta" aria-hidden>›</span>
            </Link>
          </li>
        );
      })}
    </ul>
  );
}

function Convites({ convites, onMudou }: { convites: ConvitePaddock[]; onMudou: () => void }) {
  const acao = useAcao();
  const responder = async (id: string, aceitar: boolean) => {
    if (await acao.executar(() => rpc('responder_convite_paddock', { p_convite: id, p_aceitar: aceitar }))) onMudou();
  };
  return (
    <>
      {acao.erro && <div style={{ marginBottom: '1rem' }}><Erro>{acao.erro}</Erro></div>}
      <ul className="pdl-cartoes">
        {convites.map((c) => (
          <li key={c.id}>
            <div className="pdl-cartao convite">
              <Link to={`/paddock/${c.paddock_id}`} className="pdl-quem">
                <Escudo caminho={c.escudo_caminho} sigla={c.sigla} tamanho={48} />
                <span className="pdl-texto">
                  <span className="pdl-nome"><b>{c.nome}</b><span className="pdl-sigla">{c.sigla}</span></span>
                  <span className="pdl-selos"><span className="pdl-papel apoiador">★ Convite</span></span>
                  <span className="pdl-info"><span>De {c.convidado_por} · vence {formatarDia(c.vence_em).toLowerCase()}</span></span>
                </span>
              </Link>
              <span className="pdl-acoes">
                <button type="button" className="botao pequeno pd-ouro" disabled={acao.enviando} onClick={() => responder(c.id, true)}>Aceitar como apoiador</button>
                <button type="button" className="botao secundario pequeno" disabled={acao.enviando} onClick={() => responder(c.id, false)}>Recusar</button>
              </span>
            </div>
          </li>
        ))}
      </ul>
    </>
  );
}

function Explorar() {
  const { dados: lista, erro, carregando } = useDados(
    async () => (dados(await supabase.rpc('explorar_paddocks')) ?? []) as PaddockExplorar[],
    [],
  );
  const [busca, setBusca] = useState('');
  const filtrados = useMemo(() => {
    const termo = busca.trim().toLowerCase();
    return (lista ?? []).filter((p) => !termo || [p.nome, p.sigla, p.lider_psn].some((t) => t.toLowerCase().includes(termo)));
  }, [lista, busca]);

  if (carregando && !lista) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  return (
    <>
      <input type="search" className="pdl-busca" placeholder="Buscar por nome, sigla ou líder" value={busca} onChange={(e) => setBusca(e.target.value)}
        aria-label="Buscar paddocks" />
      {filtrados.length === 0 ? <Vazio>{lista?.length ? 'Nenhum paddock com essa busca.' : 'Nenhum paddock criado ainda.'}</Vazio> : (
        <ul className="pdl-cartoes">
          {filtrados.map((p) => (
            <li key={p.id}>
              <Link to={`/paddock/${p.id}`} className="pdl-cartao">
                <Escudo caminho={p.escudo_caminho} sigla={p.sigla} tamanho={48} />
                <span className="pdl-texto">
                  <span className="pdl-nome"><b>{p.nome}</b><span className="pdl-sigla">{p.sigla}</span></span>
                  <span className="pdl-selos">
                    {p.relacao === 'membro'
                      ? <span className="pdl-papel">Você é membro</span>
                      : <span className={`pdl-chip${p.modo_entrada !== 'convite' ? ' aberto' : ''}`}>{NOME_MODO_ENTRADA[p.modo_entrada]}</span>}
                  </span>
                  {p.descricao && <small className="pdl-descricao pdl-uma-linha">{p.descricao}</small>}
                  <span className="pdl-info"><span>Líder {p.lider_psn}</span><span>{p.membros} membro{p.membros === 1 ? '' : 's'}</span></span>
                </span>
                <span className="seta" aria-hidden>›</span>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}
