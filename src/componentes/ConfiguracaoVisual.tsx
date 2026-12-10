import type { ReactNode } from 'react';
import { COR_PNEU, posicoesDasParadas, type EstadoPneu, type LinhaPneus } from '../lib/configuracaoVisual';

/**
 * Peças visuais da aba Configuração do lobby no GT7 (seção 52.1a): pneu desenhado com a cor do composto,
 * a corrida numa linha (qualificação → corrida com as paradas), medidores e blocos com ícone. Tudo em SVG.
 */

/** Pneu visto de frente: borracha, faixa do composto na lateral e o aro. */
export function PneuIlustrado({ cor, tamanho }: { cor: string; tamanho?: number }) {
  return (
    <svg viewBox="0 0 80 80" width={tamanho} height={tamanho} aria-hidden="true" className="ld-pneu-svg" style={{ color: cor }}>
      <circle cx="40" cy="40" r="38" fill="#1c1917" />
      <circle cx="40" cy="40" r="38" fill="none" stroke="#3a3532" strokeWidth="1.5" />
      <circle cx="40" cy="40" r="35.5" fill="none" stroke="#000" strokeOpacity=".55" strokeWidth="2.5" strokeDasharray="2 4" />
      <circle cx="40" cy="40" r="29" fill="none" stroke="currentColor" strokeWidth="3.2" />
      <circle cx="40" cy="40" r="22" fill="#6b655f" />
      <circle cx="40" cy="40" r="22" fill="none" stroke="#9b9590" strokeOpacity=".6" strokeWidth="1.5" />
      <g stroke="#1a1715" strokeWidth="3.4" strokeLinecap="round">
        <line x1="40" y1="22" x2="40" y2="30" /><line x1="57.1" y1="34.4" x2="49.5" y2="36.9" />
        <line x1="50.6" y1="54.6" x2="45.9" y2="48.1" /><line x1="29.4" y1="54.6" x2="34.1" y2="48.1" />
        <line x1="22.9" y1="34.4" x2="30.5" y2="36.9" />
      </g>
      <circle cx="40" cy="40" r="10" fill="#1a1715" />
      <path d="M12 30 A30 30 0 0 1 34 9" fill="none" stroke="#fff" strokeOpacity=".14" strokeWidth="3" strokeLinecap="round" />
    </svg>
  );
}

function Pneu({ tipo, estado }: { tipo: string; estado: EstadoPneu }) {
  const rotulo = estado === 'obrigatorio' ? `${tipo}, obrigatório` : estado === 'fora' ? `${tipo}, não vale` : tipo;
  return (
    <div className={`ld-pneuvis ${estado}`} role="listitem" aria-label={rotulo}>
      {estado === 'obrigatorio' && <span className="ld-pneuvis-selo">Obrig.</span>}
      <PneuIlustrado cor={COR_PNEU[tipo] ?? '#c2b3a1'} />
      <b>{tipo}</b>
    </div>
  );
}

/** Cartão dos pneus: uma linha por grupo; os sempre liberados embaixo. */
export function CartaoPneus({ linhas, trocaComposto }: { linhas: LinhaPneus[]; trocaComposto?: boolean }) {
  const umaLinha = linhas.length === 1 && linhas[0].grupo === null;
  return (
    <div className="ld-cartao">
      <div className="ld-cartao-cab">
        <small>{umaLinha ? 'Pneus · Corrida' : 'Pneus'}</small>
        {trocaComposto != null && <em>{trocaComposto ? 'Trocar de composto' : 'Sem troca de composto'}</em>}
      </div>
      {linhas.map((l) => (
        <div key={l.grupo ?? 'unico'} className={l.grupo ? 'ld-pneus-grupo' : undefined}>
          {l.grupo && <span>{l.grupo}</span>}
          <div className="ld-pneus-linha" role="list">
            {l.pneus.map((p) => <Pneu key={p.chave} tipo={p.tipo} estado={p.estado} />)}
          </div>
        </div>
      ))}
      <div className="ld-pneus-sempre">
        <span>Sempre liberados:</span>
        <span><PneuIlustrado cor={COR_PNEU.Intermediário} tamanho={20} />Intermediário</span>
        <span><PneuIlustrado cor={COR_PNEU.Chuva} tamanho={20} />Chuva forte</span>
      </div>
    </div>
  );
}

/** A corrida numa linha: trecho da qualificação, a corrida com as paradas e a bandeira no fim. */
export function TrilhaCorrida({ qualificacaoMin, duracao, paradas, paradasTexto }: {
  qualificacaoMin?: number; duracao: { numero: number; unidade: string } | null; paradas?: number; paradasTexto: string | null;
}) {
  return (
    <div className="ld-cartao">
      <div className="ld-cartao-cab"><small>Corrida</small></div>
      <div className="ld-trilha" aria-hidden="true">
        {qualificacaoMin ? <div className="ld-trilha-q">QUALI</div> : null}
        <div className="ld-trilha-c">
          <span>{duracao ? `${duracao.numero} ${duracao.unidade}` : 'CORRIDA'}</span>
          {posicoesDasParadas(paradas).map((p) => <i key={p} className="ld-trilha-box" style={{ left: `${p * 100}%` }} />)}
          <i className="ld-trilha-band" />
        </div>
      </div>
      <div className="ld-trilha-leg">
        {qualificacaoMin ? <span><b>{qualificacaoMin}</b> min de quali</span> : null}
        {paradasTexto && <span>{paradasTexto}</span>}
        {duracao && <span><b>{duracao.numero}</b> {duracao.unidade.toLowerCase()}</span>}
      </div>
    </div>
  );
}

/** Medidor em 10 partes (multiplicador 1× a 10×; desligado = vazio). */
export function Medidor({ rotulo, icone, cor, nivel, texto, extra, tipo }: {
  rotulo: string; icone: ReactNode; cor: string; nivel: number | null; texto: string; extra?: string | null; tipo: 'desgaste' | 'combustivel';
}) {
  const cheio = nivel == null ? 0 : Math.max(0, Math.min(10, Math.round(nivel)));
  return (
    <div className="ld-med">
      <div className="ld-med-top"><span style={{ color: cor }}>{icone}</span><small>{rotulo}</small></div>
      <div className="ld-med-val">{nivel === 0 ? 'Off' : texto.replace(/x$/i, '×')}{extra && <small>{extra}</small>}</div>
      {nivel != null && (
        <div className={`ld-segs ${tipo}`} aria-hidden="true">
          {Array.from({ length: 10 }, (_, i) => <i key={i} className={i < cheio ? 'on' : undefined} />)}
        </div>
      )}
    </div>
  );
}

/** Bloco pequeno com ícone, rótulo e valor. */
export function BlocoIcone({ icone, cor, rotulo, valor, apagado }: { icone: ReactNode; cor: string; rotulo: string; valor: string; apagado?: boolean }) {
  return (
    <div className={apagado ? 'ld-ic apagado' : 'ld-ic'}>
      <span style={{ color: cor }}>{icone}</span>
      <small>{rotulo}</small>
      <b>{valor}</b>
    </div>
  );
}

const svg = (filhos: ReactNode) => (
  <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">{filhos}</svg>
);

export const ICONES = {
  gota: svg(<path d="M12 3s6 7 6 11a6 6 0 0 1-12 0c0-4 6-11 6-11z" />),
  desgaste: svg(<><circle cx="12" cy="12" r="9" /><circle cx="12" cy="12" r="4" /><path d="M12 3v3M21 12h-3M12 21v-3M3 12h3" /></>),
  bomba: svg(<><path d="M5 21V5a2 2 0 0 1 2-2h6a2 2 0 0 1 2 2v16M3 21h14M7 8h6" /><path d="M15 9l3 2v6a1.5 1.5 0 0 0 3 0V8l-3-3" /></>),
  sol: svg(<><circle cx="12" cy="12" r="4" /><path d="M12 2v3M12 19v3M2 12h3M19 12h3M4.9 4.9l2.1 2.1M17 17l2.1 2.1M4.9 19.1L7 17M17 7l2.1-2.1" /></>),
  nuvem: svg(<path d="M7 18a4 4 0 0 1-.5-8A6 6 0 0 1 18 9a4.5 4.5 0 0 1-.5 9z" />),
  dano: svg(<><path d="M3 15l2-5h14l2 5v3H3zM7 10l2-4h6l2 4" /><circle cx="7" cy="18" r="1" /><circle cx="17" cy="18" r="1" /></>),
  fantasma: svg(<><path d="M5 21V10a7 7 0 0 1 14 0v11l-2.3-2-2.4 2-2.3-2-2.3 2-2.4-2z" /><circle cx="9.5" cy="10" r=".8" /><circle cx="14.5" cy="10" r=".8" /></>),
  grid: svg(<><path d="M4 4h6v4H4zM14 9h6v4h-6zM4 14h6v4H4z" /><path d="M17 15v5m0 0l-2-2m2 2l2-2" /></>),
  vacuo: svg(<><path d="M3 8h10M3 12h14M3 16h8" /><path d="M16 6l5 6-5 6" /></>),
  globo: svg(<><circle cx="12" cy="12" r="9" /><path d="M3 12h18M12 3c3 3.5 3 14.5 0 18M12 3c-3 3.5-3 14.5 0 18" /></>),
  raio: svg(<path d="M13 2L4 14h7l-1 8 9-12h-7z" />),
};
