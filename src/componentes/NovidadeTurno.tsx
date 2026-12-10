import { useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { NOVIDADE_FIM_TURNO_1, NOVIDADE_RETROSPECTIVA_1, NUMEROS_TURNO_1, precisaNovidade, type Novidade } from '../lib/novidades';
import { ehAdministrador, useSessao, useVerRetrospectiva } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { Erro } from './comuns';

/** Fim do Turno 1: para quem já tinha conta no fechamento. */
export function usePrecisaNovidadeFimTurno(): boolean {
  const { piloto } = useSessao();
  return precisaNovidade(piloto, NOVIDADE_FIM_TURNO_1);
}

/** Retrospectiva do Turno 1: com o módulo ligado, para quem correu (está na classificação do turno). */
export function usePrecisaNovidadeRetrospectiva(): boolean {
  const { piloto } = useSessao();
  const ver = useVerRetrospectiva();
  const pode = ver && precisaNovidade(piloto, NOVIDADE_RETROSPECTIVA_1);
  const idPiloto = piloto?.id ?? null;
  const { dados: correu } = useDados(async () => {
    if (!pode || !idPiloto) return false;
    const r = dados(await supabase.from('turno_classificacao').select('piloto_id')
      .eq('turno_numero', 1).eq('piloto_id', idPiloto).limit(1));
    return r.length > 0;
  }, [pode, idPiloto]);
  return pode && !!correu;
}

/** Trava a rolagem e devolve o fechar (marca como vista; na prévia, não grava). */
function useFecharNovidade(n: Novidade, previa: boolean) {
  const { recarregarPiloto } = useSessao();
  const acao = useAcao();
  const navegar = useNavigate();
  useEffect(() => {
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = antes; };
  }, []);
  const fechar = async (destino?: string) => {
    if (!previa && !(await acao.executar(() => rpc('marcar_novidade_vista', { p_chave: n.chave })))) return;
    if (!previa) await recarregarPiloto();
    if (destino) navegar(destino);
    else if (previa) navegar('/');
  };
  return { acao, fechar };
}

/**
 * Fim do Turno 1 (seção 6.2): uma vez, por cima do app. Parabéns a todos, os números do turno, os
 * troféus e o Turno 2 começando. Com `previa` (`/admin/previa-fim-turno`), mostra sem gravar.
 */
export function NovidadeFimTurno({ previa = false }: { previa?: boolean }) {
  const { piloto } = useSessao();
  const { acao, fechar } = useFecharNovidade(NOVIDADE_FIM_TURNO_1, previa);
  if (previa && !ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;
  const n = NUMEROS_TURNO_1;
  return (
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="nft-titulo">
      <div className="termos-caixa novidade-f1 novidade-turno">
        <img className="nturno-raposa" src="/retrospectiva/comemora.webp" alt="" />
        <div className="termos-cabeca">
          <span className="termos-selo">Turno 1 encerrado</span>
          <h1 id="nft-titulo">Parabéns, pilotos!</h1>
        </div>
        <p className="nturno-texto">O primeiro turno do Racing Ignition acabou, e foi graças a cada um de vocês que entrou no grid. Obrigado por correr com a gente!</p>
        <div className="nturno-numeros">
          <span><b>{n.competitivas}</b>competitivas</span>
          <span><b>{n.largadas.toLocaleString('pt-BR')}</b>largadas</span>
          <span><b>{n.pilotos}</b>pilotos no ranking</span>
        </div>
        <ul className="plus-lista">
          <li>Os campeões de cada divisão, das <b>Corujas</b> e da <b>Copa Stock</b> já receberam os troféus na <b>Sala de Troféus</b>.</li>
          <li>O <b>Turno 2</b> já começou: o PI de todos chegou mais perto de 1300, na mesma ordem, e a disputa recomeça.</li>
        </ul>
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <div className="pilha" style={{ gap: '.5rem' }}>
          <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar('/trofeus')}>
            Ver os campeões
          </button>
          <button type="button" className="botao secundario largo" disabled={acao.enviando} onClick={() => fechar()}>
            Continuar
          </button>
        </div>
      </div>
    </div>
  );
}

/**
 * Retrospectiva do Turno 1 (seções 6.2 e 69.3): uma vez, para quem correu. Com `previa`
 * (`/admin/previa-novidade-retrospectiva`), mostra sem gravar.
 */
export function NovidadeRetrospectiva({ previa = false }: { previa?: boolean }) {
  const { piloto } = useSessao();
  const { acao, fechar } = useFecharNovidade(NOVIDADE_RETROSPECTIVA_1, previa);
  if (previa && !ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;
  return (
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="nrt-titulo">
      <div className="termos-caixa novidade-f1 novidade-turno">
        <img className="nturno-raposa" src="/retrospectiva/apresentando.webp" alt="" />
        <div className="termos-cabeca">
          <span className="termos-selo">Novidade</span>
          <h1 id="nrt-titulo">A sua retrospectiva do Turno 1 está pronta</h1>
        </div>
        <p className="nturno-texto">O seu turno inteiro em cartões, como stories: toque para avançar.</p>
        <ul className="plus-lista">
          <li>Quantas corridas você fez, a sua <b>pista favorita</b> e os dias e horários em que mais correu.</li>
          <li>O seu <b>rival</b>, a <b>melhor corrida</b> e a <b>jornada do PI</b> do começo ao fim do turno.</li>
          <li>O seu <b>arquétipo de piloto</b>: Caçador de pole, Escalador, Coruja, Maratonista...</li>
          <li>Presente do primeiro turno: a do Turno 1 é de <b>todos que correram</b>, em qualquer plano.</li>
        </ul>
        {acao.erro && <Erro>{acao.erro}</Erro>}
        <div className="pilha" style={{ gap: '.5rem' }}>
          <button type="button" className="botao largo" disabled={acao.enviando} onClick={() => fechar('/retrospectiva')}>
            Ver a minha retrospectiva
          </button>
          <button type="button" className="botao secundario largo" disabled={acao.enviando} onClick={() => fechar()}>
            Depois
          </button>
        </div>
        <p className="nturno-nota">Ela também fica no Início.</p>
      </div>
    </div>
  );
}
