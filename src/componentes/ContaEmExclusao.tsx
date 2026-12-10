import { useNavigate } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { useSessao } from '../lib/sessao';
import { useAcao } from '../lib/usarDados';
import { Erro } from './comuns';

/** Dia em que a conta é excluída de vez (seção 28.1). */
export function fimDaExclusao(pedidaEm: string, dias: number): Date {
  return new Date(new Date(pedidaEm).getTime() + dias * 86400000);
}

/**
 * Conta com a exclusão pedida (seção 28.1): no lugar de qualquer tela, até o prazo acabar.
 * O piloto reativa a conta ou sai.
 */
export function ContaEmExclusao() {
  const { piloto, parametros, recarregarPiloto, sair } = useSessao();
  const navegar = useNavigate();
  const reativar = useAcao();
  if (!piloto?.exclusao_pedida_em) return null;
  const fim = fimDaExclusao(piloto.exclusao_pedida_em, parametros.exclusaoContaDias);

  return (
    <div className="pilha" style={{ maxWidth: 440, margin: '0 auto' }}>
      <h1>Sua conta vai ser excluída</h1>
      <p className="fraco">
        Você pediu a exclusão da conta <b>{piloto.psn_id}</b>. Até{' '}
        <b>{fim.toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit', year: 'numeric' })}</b> dá para voltar atrás:
        é só reativar. Depois disso, a conta é excluída de vez.
      </p>
      {reativar.erro && <Erro>{reativar.erro}</Erro>}
      <button type="button" className="botao largo" disabled={reativar.enviando}
        onClick={async () => { if (await reativar.executar(() => rpc('reativar_conta'))) await recarregarPiloto(); }}>
        {reativar.enviando ? 'Reativando…' : 'Reativar minha conta'}
      </button>
      <button type="button" className="botao secundario largo" onClick={async () => { await sair(); navegar('/entrar', { replace: true }); }}>
        Sair
      </button>
    </div>
  );
}
