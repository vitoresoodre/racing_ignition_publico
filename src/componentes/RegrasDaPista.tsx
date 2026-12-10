import { useEffect, useRef } from 'react';
import { LINK_REGRAS } from '../lib/punicoes';

/** Resumo de bolso das Regras de ultrapassagem (versão de 11/11/2026, seção 11 do documento). */
const RESUMO = [
  'Os dois carros terminam a ultrapassagem na pista.',
  'Por dentro: eixo dianteiro na altura do retrovisor do rival até a tangente.',
  'Por fora: eixo com eixo na tangente e na saída.',
  'Quem está ao lado tem direito à largura de um carro até o fim da saída. Perdeu aderência por dentro e levou o outro? A culpa é sua.',
  'Defesa: um movimento só. Sem zigue-zague e sem mudar de linha na frenagem.',
  'Nada de mergulho tardio, empurrão ou freada de propósito.',
  'Ganhou posição no contato ou cortando a pista? Devolva, em qualquer volta, antes da bandeirada.',
  'Primeira curva: freie mais cedo e mantenha a sua faixa.',
  'Retardatário facilita na reta. Quem volta à pista espera ter espaço.',
  'Reclamação é com vídeo para o comissário, pelo app, e não no chat da sala.',
];

/** Quem responde pelo contato (seção 6 do documento). */
const CONTATO: [string, string][] = [
  ['Batida na traseira na frenagem', 'Quem vinha atrás'],
  ['Mergulho tardio que acerta o carro da frente', 'O atacante'],
  ['Fechada sobre quem já estava ao lado', 'Quem fechou'],
  ['Carro de dentro perde aderência e leva o de fora para fora da pista', 'Quem estava por dentro'],
  ['Carro perde o controle (escorrega ou roda) e acerta outro', 'Quem perdeu o controle'],
  ['Freada de propósito fora do ponto', 'Quem freou'],
  ['Lado a lado, cada um na sua faixa, se tocam', 'Ninguém: incidente de corrida'],
];

/**
 * Passo antes do formulário do incidente (seção 26.8a): o piloto lê as regras de ultrapassagem e
 * confere se o lance quebrou alguma antes de apontar o outro piloto.
 */
export function RegrasDaPista({ onContinuar, onVoltar, rolar = true }: { onContinuar: () => void; onVoltar: () => void; rolar?: boolean }) {
  const topo = useRef<HTMLDivElement>(null);
  // Na folha do "Relatar um problema" (rolar = false), a própria folha volta ao topo.
  useEffect(() => { if (rolar) topo.current?.scrollIntoView({ block: 'start', behavior: 'smooth' }); }, [rolar]);

  return (
    <div ref={topo} className="pilha contestar-form regras-pista">
      <span className="rotulo-campo">Antes de apontar o lance: as regras de ultrapassagem</span>
      <p className="regras-pista-ouro">Ultrapassagem boa é a que os dois carros terminam na pista.</p>
      <ol className="regras-pista-lista">
        {RESUMO.map((r) => <li key={r}>{r}</li>)}
      </ol>
      <span className="rotulo-campo">Quem responde pelo contato</span>
      <dl className="regras-pista-contato">
        {CONTATO.map(([o, q]) => (
          <div key={o}><dt>{o}</dt><dd>{q}</dd></div>
        ))}
      </dl>
      <small className="fraco">
        Toque leve de lado numa disputa justa é incidente de corrida e não tem culpado. Contato que tira o outro da pista, faz rodar ou rende posição tem um responsável.
      </small>
      <a className="pequeno" href={LINK_REGRAS} target="_blank" rel="noopener">Regras completas e a tabela de punições ↗</a>
      <div className="linha-acoes">
        <button type="button" className="botao" onClick={onContinuar}>Li as regras, continuar</button>
        <button type="button" className="botao secundario" onClick={onVoltar}>Voltar</button>
      </div>
    </div>
  );
}
