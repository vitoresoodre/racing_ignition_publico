import { useEffect, useState } from 'react';
import { Link, useLocation } from 'react-router-dom';
import { supabase } from '../lib/supabase';
import { usePodePagar, useSessao } from '../lib/sessao';
import { NOME_PLANO } from '../lib/planos';

const CHAVE_DISPENSADO = 'aviso-vencimento-dispensado';

/**
 * Faixa "Seu plano vence em N dias" (seção 33.2): plano pago que não renova sozinho
 * (Pix, ou cartão com a renovação cancelada) a `pagamento_faixa_dias` do fim. O ✕
 * esconde até o dia seguinte. Não aparece na própria tela Planos.
 */
export function AvisoVencimento() {
  const { piloto, parametros } = useSessao();
  const podePagar = usePodePagar();
  const { pathname } = useLocation();
  const [renovaSozinho, setRenovaSozinho] = useState<boolean | null>(null);
  const [dispensado, setDispensado] = useState(() => {
    try { return localStorage.getItem(CHAVE_DISPENSADO) === new Date().toDateString(); } catch { return false; }
  });

  const fim = piloto?.plano !== 'piloto' && piloto?.plano_ate ? new Date(piloto.plano_ate) : null;
  const dias = fim ? Math.ceil((fim.getTime() - Date.now()) / 86_400_000) : null;
  const perto = dias !== null && dias > 0 && dias <= parametros.pagamentoFaixaDias;

  useEffect(() => {
    if (!perto || !piloto) return;
    supabase.from('assinatura').select('id', { count: 'exact', head: true })
      .eq('piloto_id', piloto.id).eq('meio', 'cartao').eq('status', 'ativa')
      .then(({ count }) => setRenovaSozinho((count ?? 0) > 0));
  }, [perto, piloto]);

  if (!piloto || !podePagar || !perto || renovaSozinho !== false || dispensado || pathname === '/planos') return null;

  const fechar = () => {
    try { localStorage.setItem(CHAVE_DISPENSADO, new Date().toDateString()); } catch { /* sem armazenamento: só nesta tela */ }
    setDispensado(true);
  };

  return (
    <div className="aviso-vencimento" role="status">
      <span>
        Seu plano <b>{NOME_PLANO[piloto.plano]}</b> {dias === 1 ? 'vence amanhã' : `vence em ${dias} dias`} ({fim!.toLocaleDateString('pt-BR')}).
      </span>
      <Link to="/planos" className="botao pequeno">Renovar</Link>
      <button type="button" className="fechar" aria-label="Lembrar amanhã" onClick={fechar}>✕</button>
    </div>
  );
}
