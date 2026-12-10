import { Link, useNavigate, useParams } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { useAcao, useDados } from '../lib/usarDados';
import { useSessao } from '../lib/sessao';
import { estiloDestaque, type VisualPaddock } from '../lib/paddock';
import type { LinkPaddock, ModoEntrada } from '../lib/tipos';
import { Carregando, Erro, Vazio } from '../componentes/comuns';
import { CapaPaddock, LinksPaddock } from '../componentes/CapaPaddock';

interface PaddockDoLink extends VisualPaddock {
  id: string;
  nome: string;
  sigla: string;
  escudo_caminho: string | null;
  descricao: string | null;
  lider_psn: string;
  membros: number;
  ja_membro: boolean;
  modo_entrada: ModoEntrada;
  links: LinkPaddock[];
}

/** Link de convite do paddock: mostra o paddock com o cabeçalho dele e entra direto. */
export function ConviteLink() {
  const { token = '' } = useParams();
  const navegar = useNavigate();
  const { recarregarPiloto } = useSessao();
  const acao = useAcao();
  const { dados: p, erro, carregando } = useDados(
    async () => ((dados(await supabase.rpc('paddock_do_link', { p_token: token })) ?? []) as PaddockDoLink[])[0] ?? null,
    [token],
  );

  if (carregando && !p) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!p) {
    return (
      <Vazio acao={<Link to="/paddocks" className="botao secundario">Ver paddocks</Link>}>
        Este link de convite não vale mais. Peça um novo ao líder do paddock.
      </Vazio>
    );
  }

  const entrar = async () => {
    let id = '';
    if (await acao.executar(async () => { id = await rpc<string>('entrar_por_link_paddock', { p_token: token }); })) {
      await recarregarPiloto();  // no teste fechado, quem entra passa a ver o Paddock
      navegar(`/paddock/${id}`, { replace: true });
    }
  };

  return (
    <div className="pagina-paddock" style={estiloDestaque(p)}>
      <CapaPaddock visual={p} escudo={p.escudo_caminho} sigla={p.sigla} nome={p.nome}
        linha={<span className="pd-linha-capa"><span>Líder {p.lider_psn} · {p.membros} membro{p.membros === 1 ? '' : 's'}</span></span>}>
        {p.descricao && <p className="descricao-paddock pd-desc-curta">{p.descricao}</p>}
        <LinksPaddock links={p.links} />
      </CapaPaddock>
      <div className="fundo-paddock">
        {/* Revisão de 15/11 (esboço docs/prototipo/paddock-revisao-2.html): caixa centrada, selo dourado e o botão dourado. */}
        <div className="pz-convite">
          <span className="pd-chip apo">★ Convite de apoiador</span>
          <h2>Você foi convidado</h2>
          <p>Entra no paddock e corre nos lobbies exclusivos.</p>
          {/* Quem já é membro também usa o link: vira apoiador (seção 60.7); líder e moderador não mudam. */}
          <button type="button" className="botao largo pd-ouro" disabled={acao.enviando} onClick={entrar}>
            {p.ja_membro ? 'Ficar como apoiador' : 'Entrar como apoiador'}
          </button>
          {acao.erro && <Erro>{acao.erro}</Erro>}
        </div>
      </div>
    </div>
  );
}
