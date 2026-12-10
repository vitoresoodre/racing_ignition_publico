import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { dados, mensagemDeErro, rpc, supabase } from '../lib/supabase';
import { useDados } from '../lib/usarDados';
import { tempoRelativo } from '../lib/formato';
import type { Notificacao } from '../lib/tipos';
import { Carregando, Erro, Vazio } from '../componentes/comuns';
import { AtivarPush } from '../componentes/AtivarPush';
import { useSessao } from '../lib/sessao';

export function Avisos() {
  const { dados: avisos, erro, carregando } = useDados(
    async () => dados(await supabase.from('notificacao').select('*').order('criada_em', { ascending: false }).limit(60)) as Notificacao[],
    [],
  );

  // Abrir a lista marca tudo como lido (o destaque continua até sair da página).
  useEffect(() => {
    if (avisos?.some((a) => !a.lida_em)) {
      rpc('marcar_notificacoes_lidas')
        .then(() => window.dispatchEvent(new Event('avisos-lidos')))
        .catch(() => undefined);
    }
  }, [avisos]);

  if (carregando && !avisos) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;

  return (
    <>
      <div className="cabeca"><h1>Avisos</h1></div>
      <AtivarPush />
      <AvisoLobbyNovo />
      {!avisos?.length ? <Vazio>Nenhum aviso por enquanto.</Vazio> : (
        <ul className="quadro">
          {avisos.map((a) => {
            const conteudo = (
              <div className="info" style={{ gridColumn: '1 / -1' }}>
                <span style={{ fontWeight: a.lida_em ? 400 : 700 }}>{a.texto}</span>
                <span className="linha muito-fraco">{tempoRelativo(a.criada_em)}</span>
              </div>
            );
            return (
              <li key={a.id}>
                {a.url
                  ? <Link to={a.url}>{conteudo}</Link>
                  : a.tipo === 'turno_fechado' || a.tipo === 'pi_inicial'
                  ? <Link to="/ranking">{conteudo}</Link>
                  : a.tipo === 'plano'
                  ? <Link to="/planos">{conteudo}</Link>
                  : a.tipo === 'turno_lider'
                  ? <Link to="/lideres">{conteudo}</Link>
                  : a.tipo === 'evento_selo'
                  ? <Link to="/perfil">{conteudo}</Link>
                  : a.lobby_id || a.paddock_id
                  ? <Link to={a.tipo === 'contestacao_nova' ? '/comissario' : a.lobby_id ? `/lobby/${a.lobby_id}` : `/paddock/${a.paddock_id}${a.tipo === 'campeonato' ? '?aba=campeonato' : ''}`}>{conteudo}</Link>
                  : <div style={{ display: 'grid', padding: '.9rem 0', borderBottom: '1px solid var(--linha)' }}>{conteudo}</div>}
              </li>
            );
          })}
        </ul>
      )}
    </>
  );
}

/** Chave do aviso de lobby público novo (seção 6.3); some enquanto o banco não tem a coluna. */
function AvisoLobbyNovo() {
  const { piloto } = useSessao();
  const [ligado, setLigado] = useState<boolean | undefined>(piloto?.aviso_lobby_novo);
  const [enviando, setEnviando] = useState(false);
  const [erro, setErro] = useState<string | null>(null);
  useEffect(() => { setLigado(piloto?.aviso_lobby_novo); }, [piloto?.aviso_lobby_novo]);
  if (ligado === undefined) return null;

  const trocar = async (valor: boolean) => {
    setEnviando(true);
    setErro(null);
    setLigado(valor);
    try {
      await rpc('definir_aviso_lobby_novo', { p_ligado: valor });
    } catch (e) {
      setLigado(!valor);
      setErro(mensagemDeErro(e));
    } finally {
      setEnviando(false);
    }
  };

  return (
    <div style={{ marginBottom: '1.25rem' }}>
      <label className="ep-reverso">
        <span><b>Lobby novo</b><small>Aviso de cada lobby público criado</small></span>
        <input type="checkbox" role="switch" className="interruptor" checked={ligado} disabled={enviando}
          onChange={(e) => trocar(e.target.checked)} />
      </label>
      {erro && <Erro>{erro}</Erro>}
    </div>
  );
}
