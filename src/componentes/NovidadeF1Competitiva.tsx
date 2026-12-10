import { useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { ehAdministrador, usePodeCompetitivaF1, useSessao } from '../lib/sessao';
import { useAcao } from '../lib/usarDados';
import { Erro } from './comuns';
import { RaposaF1 } from './RaposaF1';

/** Fim do evento "Semana da F1" (seção 42.6): competitivas de F1 com largada até 04/11, 23:59 de Brasília, valem 2×. */
const FIM_SEMANA_F1 = new Date('2026-11-04T23:59:59-03:00').getTime();

/** A competitiva de F1 está liberada para o piloto e ele ainda não viu a novidade (seção 62.11). */
export function usePrecisaNovidadeF1Competitiva(): boolean {
  const { piloto } = useSessao();
  const pode = usePodeCompetitivaF1();
  return pode && !!piloto && !piloto.novidade_f1_competitiva_vista_em;
}

/**
 * Novidade da competitiva de F1 (seção 62.11): uma vez, por cima do app, com a raposa no carro de
 * Fórmula (como a novidade da F1, seção 62.9). Os botões levam ao Criar lobby da F1 já na competitiva
 * ou ao EA ID; qualquer um marca como vista. Com `previa` (`/admin/previa-novidade-f1-competitiva`,
 * só o administrador), mostra sem gravar nada.
 */
export function NovidadeF1Competitiva({ previa = false }: { previa?: boolean }) {
  const { piloto, parametros, recarregarPiloto } = useSessao();
  const acao = useAcao();
  const navegar = useNavigate();
  const temEaId = !!piloto?.ea_id;

  // Trava a rolagem da página por baixo enquanto a tela estiver aberta.
  useEffect(() => {
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = antes; };
  }, []);

  if (previa && !ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;

  const fechar = async (destino?: string) => {
    if (!previa && !(await acao.executar(() => rpc('marcar_novidade_f1_competitiva_vista')))) return;
    if (!previa) await recarregarPiloto();
    if (destino) navegar(destino);
    else if (previa) navegar('/');
  };

  return (
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="f1c-titulo">
      <div className="termos-caixa novidade-f1">
        <RaposaF1 tamanho={250} />
        <div className="termos-cabeca">
          <span className="termos-selo">Novidade</span>
          <h1 id="f1c-titulo">A F1 agora vale PI!</h1>
        </div>
        <ul className="plus-lista">
          <li>No Criar lobby de F1, escolha <b>Competitiva</b>: vale o <b>mesmo PI</b> do GT7, no mesmo ranking e nas mesmas divisões.</li>
          <li>Carros da <b>F1 ou da F2</b> com performance igual, qualificação obrigatória e uma corrida só.</li>
          <li>Mínimo de {parametros.minimoPilotosCompetitiva} pilotos no grid, print do resultado e contestação, como na competitiva do GT7.</li>
          {Date.now() <= FIM_SEMANA_F1 && (
            <li><b>Semana da F1:</b> toda competitiva de F1 até <b>04/11</b> vale <b>pontos em dobro</b>. Quem somar mais leva o selo do evento.</li>
          )}
        </ul>
        {!temEaId && (
          <p className="fraco pequeno">Para entrar num lobby de F1, informe o seu EA ID em Editar perfil.</p>
        )}
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <div className="pilha" style={{ gap: '.5rem' }}>
          {temEaId || previa ? (
            <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar('/lobbies/novo?jogo=f1&tipo=competitiva')}>
              Criar competitiva de F1
            </button>
          ) : (
            <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar(`/piloto/${piloto?.id}/editar?secao=ea`)}>
              Informar meu EA ID
            </button>
          )}
          <button type="button" className="botao secundario largo" disabled={acao.enviando} onClick={() => fechar()}>
            Agora não
          </button>
        </div>
      </div>
    </div>
  );
}
