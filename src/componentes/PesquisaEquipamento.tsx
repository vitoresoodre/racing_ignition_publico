import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao } from '../lib/usarDados';
import { Erro } from './comuns';
import { RaposaJoinha } from './RaposaJoinha';

export type Equipamento = 'controle' | 'volante';
export const NOME_EQUIPAMENTO: Record<Equipamento, string> = { controle: 'Controle', volante: 'Volante' };

const CHAVE_DEPOIS = 'ri-pesquisa-equipamento-depois';

/** A pergunta abre para quem ainda não respondeu (seção 58), com a liberação ligada, e não pediu "Agora não" nesta visita. */
export function usePrecisaPesquisaEquipamento(): boolean {
  const { piloto, parametros } = useSessao();
  if (!piloto || piloto.equipamento) return false;
  if (!ehAdministrador(piloto) && parametros.moduloPesquisaEquipamento < 1) return false;
  try {
    return sessionStorage.getItem(CHAVE_DEPOIS) !== '1';
  } catch {
    return true;
  }
}

/**
 * Pesquisa controle ou volante (seção 58): por cima do app, com a raposa fazendo joinha.
 * Um toque grava a resposta no perfil. "Agora não" fecha até o app ser aberto de novo.
 * Com `previa` (`/admin/previa-pesquisa`, só o administrador), mostra a tela sem gravar nada.
 */
export function PesquisaEquipamento({ previa = false }: { previa?: boolean }) {
  const { piloto, recarregarPiloto } = useSessao();
  const acao = useAcao();
  const navegar = useNavigate();
  const [fechada, setFechada] = useState(false);

  // Trava a rolagem da página por baixo enquanto a tela estiver aberta.
  useEffect(() => {
    if (fechada) return;
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = antes; };
  }, [fechada]);

  if (previa && !ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;
  if (fechada) return null;

  const responder = async (valor: Equipamento) => {
    if (previa) { navegar('/'); return; }
    if (await acao.executar(() => rpc('definir_equipamento', { p_valor: valor }))) await recarregarPiloto();
  };
  const depois = () => {
    if (previa) { navegar('/'); return; }
    try { sessionStorage.setItem(CHAVE_DEPOIS, '1'); } catch { /* sem armazenamento: só fecha */ }
    setFechada(true);
  };

  return (
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="pesquisa-titulo">
      <div className="termos-caixa pesquisa-caixa">
        <RaposaJoinha />
        <span className="termos-selo">Pesquisa rápida</span>
        <h1 id="pesquisa-titulo">Você corre no controle ou no volante?</h1>
        <p className="fraco">É só um toque. A resposta fica no seu perfil, e dá para mudar depois em Editar perfil.</p>
        <div className="pesquisa-opcoes">
          <button type="button" className="pesquisa-opcao" disabled={acao.enviando} onClick={() => responder('controle')}>
            <svg viewBox="0 0 48 32" width="56" height="38" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinejoin="round" aria-hidden>
              <path d="M13 4h22c6 0 9 5 10 11l2 9c1 5-4 8-8 4l-5-5H14l-5 5c-4 4-9 1-8-4l2-9C4 9 7 4 13 4Z" />
              <path d="M13 11v8M9 15h8" strokeLinecap="round" />
              <circle cx="33" cy="12" r="1.6" fill="currentColor" stroke="none" />
              <circle cx="37" cy="16" r="1.6" fill="currentColor" stroke="none" />
            </svg>
            <b>Controle</b>
          </button>
          <button type="button" className="pesquisa-opcao" disabled={acao.enviando} onClick={() => responder('volante')}>
            <svg viewBox="0 0 40 40" width="44" height="44" fill="none" stroke="currentColor" strokeWidth="2.6" aria-hidden>
              <circle cx="20" cy="20" r="16" />
              <circle cx="20" cy="20" r="4" />
              <path d="M4.5 17h11M24.5 17h11M20 24v12" strokeLinecap="round" />
            </svg>
            <b>Volante</b>
          </button>
        </div>
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <button type="button" className="link-botao pesquisa-depois" disabled={acao.enviando} onClick={depois}>Agora não</button>
      </div>
    </div>
  );
}
