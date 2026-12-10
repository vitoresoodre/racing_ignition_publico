import { useEffect, useState } from 'react';

/**
 * Aviso da Copa GOJIRA no Início, para todos (pedido do Vitor, 14/11): só nos dias de etapa, sem toque
 * no cartão; o único toque é o botão da live na Twitch, que fica aceso ("AO VIVO") de 15 min antes da
 * primeira largada até 22:30. Horários de Brasília, conferidos no banco (etapas 1 a 3: Prata 20:00, Ouro 21:00;
 * etapa 4 mudou em 30/11 para quarta, 02/12: Prata 19:00, Ouro 20:00).
 */
const TWITCH = 'https://www.twitch.tv/tiovitoor/';

const ETAPAS = [
  { n: 1, dia: '2026-11-14', pista: 'Suzuka', prata: '20:00', ouro: '21:00', live: '19:45' },
  { n: 2, dia: '2026-11-21', pista: 'Interlagos', prata: '20:00', ouro: '21:00', live: '19:45' },
  { n: 3, dia: '2026-11-28', pista: 'Le Mans', prata: '20:00', ouro: '21:00', live: '19:45' },
  { n: 4, dia: '2026-12-02', pista: 'Laguna Seca', prata: '19:00', ouro: '20:00', live: '18:45' },
] as const;

const em = (dia: string, hora: string) => new Date(`${dia}T${hora}:00-03:00`).getTime();

/** A etapa de hoje (dia de Brasília) e se a live está na hora. */
export function copaGojiraHoje(agora: number) {
  const etapa = ETAPAS.find((e) => agora >= em(e.dia, '00:00') && agora < em(e.dia, '23:59'));
  if (!etapa) return null;
  return { etapa, aoVivo: agora >= em(etapa.dia, etapa.live) && agora < em(etapa.dia, '22:30') };
}

export function CartaoCopaGojira() {
  const [agora, setAgora] = useState(() => Date.now());
  useEffect(() => {
    const t = window.setInterval(() => setAgora(Date.now()), 60_000);
    return () => window.clearInterval(t);
  }, []);

  const hoje = copaGojiraHoje(agora);
  if (!hoje) return null;
  const { etapa, aoVivo } = hoje;

  return (
    <section className={`cg-cartao${aoVivo ? ' ao-vivo' : ''}`} aria-label="Copa GOJIRA hoje">
      <img className="cg-capa" src="/copa-gojira/duelo.webp" alt="" />
      <div className="cg-texto">
        <span className="cg-selo">Hoje</span>
        <b>Copa GOJIRA · Etapa {etapa.n}</b>
        <span>{etapa.pista} · Prata {etapa.prata} · Ouro {etapa.ouro}</span>
      </div>
      <a className="cg-twitch" href={TWITCH} target="_blank" rel="noopener noreferrer">
        {aoVivo ? <><i className="cg-ponto" aria-hidden />AO VIVO · Assistir na Twitch</> : `Live na Twitch às ${etapa.prata}`}
      </a>
    </section>
  );
}
