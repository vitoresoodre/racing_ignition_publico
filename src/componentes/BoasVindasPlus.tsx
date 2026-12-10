import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { rpc, supabase } from '../lib/supabase';
import { ehAdministrador, usePodeIncidente, useSessao } from '../lib/sessao';
import { useAcao } from '../lib/usarDados';
import { beneficiosDoPlano } from '../lib/planos';
import { Erro } from './comuns';

/** A conta está no teste grátis do Plus e ainda não viu a tela de boas-vindas (seção 29.7). */
export function precisaBoasVindasPlus(p: { teste_plus_ate?: string | null; teste_plus_visto_em?: string | null } | null): boolean {
  return !!p?.teste_plus_ate && !p.teste_plus_visto_em && new Date(p.teste_plus_ate).getTime() > Date.now();
}

/**
 * Tela de boas-vindas do teste grátis do Piloto Plus (seção 29.7): no primeiro acesso da
 * conta nova, por cima de tudo, com o que o Plus traz e até quando. Sem cartão nem
 * pagamento; no fim, volta ao Piloto e o piloto decide se assina. Com `previa`
 * (`/admin/previa-teste-plus`, só o administrador), mostra a tela sem gravar nada.
 */
export function BoasVindasPlus({ previa = false }: { previa?: boolean }) {
  const { piloto, recarregarPiloto } = useSessao();
  const verIncidente = usePodeIncidente();
  const acao = useAcao();
  const navegar = useNavigate();
  const [cotas, setCotas] = useState<Record<string, number>>({});

  useEffect(() => {
    supabase.from('parametros').select('chave, valor').then(({ data }) => {
      if (data) setCotas(Object.fromEntries(data.map((p) => [p.chave, Number(p.valor)])));
    });
  }, []);

  // Trava a rolagem da página por baixo enquanto a tela estiver aberta.
  useEffect(() => {
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = antes; };
  }, []);

  if (previa && !ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;

  const dias = cotas.teste_plus_dias ?? 30;
  const ate = previa || !piloto?.teste_plus_ate ? new Date(Date.now() + dias * 86400_000) : new Date(piloto.teste_plus_ate);
  const fim = ate.toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit', year: 'numeric' });

  const comecar = async () => {
    if (previa) { navegar('/'); return; }
    if (await acao.executar(() => rpc('marcar_teste_plus_visto'))) await recarregarPiloto();
  };

  return (
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="plus-titulo">
      <div className="termos-caixa">
        <div className="termos-cabeca">
          <span className="termos-selo">Presente de boas-vindas</span>
          <h1 id="plus-titulo">{dias} dias de Piloto Plus, grátis</h1>
        </div>
        <p className="fraco">
          Olá, <b>{piloto?.psn_id}</b>! Sua conta começa no <b>Piloto Plus</b> até <b>{fim}</b>.
          Não precisa de cartão nem de pagamento: é só aproveitar.
        </p>
        <ul className="plus-lista">
          {beneficiosDoPlano('plus', cotas, verIncidente).map((t) => <li key={t}>{t}</li>)}
        </ul>
        <p className="fraco pequeno">
          Em {fim}, sua conta volta ao plano Piloto, que é grátis, sem nenhuma cobrança. Se quiser continuar no Plus,
          você decide e assina em Configurações → Planos.
        </p>
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <button type="button" className="botao largo" disabled={acao.enviando} onClick={comecar}>
          {acao.enviando ? 'Aguarde…' : 'Começar a correr'}
        </button>
      </div>
    </div>
  );
}
