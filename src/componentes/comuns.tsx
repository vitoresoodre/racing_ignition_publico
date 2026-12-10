import { NOME_PLANO, planoVigente, type Plano } from '../lib/planos';
import { RaposaCorrendo } from './RaposaCorrendo';
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { Link } from 'react-router-dom';
import { NOME_DIVISAO, NOME_STATUS_LOBBY } from '../lib/formato';
import type { Divisao, PilotoResumo, StatusLobby } from '../lib/tipos';
import { ehAdministrador, useSessao } from '../lib/sessao';

/**
 * O selo "Provisório" só faz sentido no Elo (K 64 nas 8 primeiras). Com os pontos de 25 a 0
 * (seção 31, `modo_pontos` = 1) todos pontuam igual, então ele não aparece.
 */
export function useMostrarProvisorio(): boolean {
  return useSessao().parametros.pi.modoPontos === 0;
}

/**
 * Divisão e situação do PI. No modelo por decil (seção 30) o provisório pode ter divisão
 * (ganha na atualização diária) e o estabelecido pode estar sem (fora do ranking).
 */
export function ChipDivisao({ piloto, limite = 8 }: {
  piloto: Pick<PilotoResumo, 'divisao' | 'status_pi' | 'corridas_competitivas'>;
  limite?: number;
}) {
  const mostrarProvisorio = useMostrarProvisorio();
  const provisorio = mostrarProvisorio && piloto.status_pi === 'provisorio' && (
    <span className="divisao provisorio" title={`Menos de ${limite} corridas competitivas: o PI anda mais rápido (K 64)`}>
      <i aria-hidden /> Provisório {piloto.corridas_competitivas} de {limite}
    </span>
  );
  if (!piloto.divisao) {
    return provisorio || <span className="divisao provisorio" title="Ganha divisão na próxima atualização diária em que estiver no ranking"><i aria-hidden /> Sem divisão</span>;
  }
  return <>{<SoDivisao divisao={piloto.divisao} />}{provisorio}</>;
}

/** Divisão no ranking: sem divisão ainda, "Sem divisão" (ou o selo de provisório, no Elo). */
export function DivisaoRanking({ divisao, provisorio, percentual }: { divisao: Divisao | null; provisorio: boolean; percentual?: number | null }) {
  return (
    <span className="rk-divisao">
      {divisao && <SoDivisao divisao={divisao} />}
      {provisorio && <span className="divisao provisorio" title="Nas 8 primeiras competitivas: o PI anda mais rápido (K 64)"><i aria-hidden /> Provisório</span>}
      {!divisao && !provisorio && <span className="divisao provisorio"><i aria-hidden /> Sem divisão</span>}
      {percentual != null && <small className="rk-top" title="Posição no ranking na última atualização das divisões (uma vez por dia)">Top {percentual}%</small>}
    </span>
  );
}

export function SoDivisao({ divisao }: { divisao: Divisao }) {
  return <span className={`divisao ${divisao}`}><i aria-hidden /> {NOME_DIVISAO[divisao]}</span>;
}

export function Status({ status }: { status: StatusLobby }) {
  return <span className={`status ${status}`}>{NOME_STATUS_LOBBY[status]}</span>;
}

/** Vagas como luzes de largada: uma luz por vaga, acesas as ocupadas. */
export function Vagas({ ocupadas, total }: { ocupadas: number; total: number }) {
  return (
    <span className="vagas" aria-label={`${ocupadas} de ${total} vagas ocupadas`}>
      {Array.from({ length: total }, (_, i) => <i key={i} className={i < ocupadas ? 'cheia' : ''} />)}
      <small>{ocupadas}/{total}</small>
    </span>
  );
}

export function Carregando({ texto = 'Carregando…' }: { texto?: string }) {
  return (
    <div className="rc-carregando" role="status" aria-label={texto}>
      <RaposaCorrendo />
      <p aria-hidden>{texto}</p>
    </div>
  );
}

export function Erro({ children }: { children: ReactNode }) {
  return <p className="aviso erro" role="alert">{children}</p>;
}

export function Vazio({ children, acao }: { children: ReactNode; acao?: ReactNode }) {
  return <div className="vazio"><p>{children}</p>{acao}</div>;
}

export function LinkPiloto({ id, psn }: { id: string | null; psn: string }) {
  return id ? <Link to={`/piloto/${id}`}>{psn}</Link> : <span>{psn}</span>;
}

const TEXTO_SELO_PLANO: Record<Exclude<Plano, 'piloto'>, string> = { plus: 'Plus', elite: 'Elite', lider: '👑 Líder', lider_plus: '👑 Líder Plus' };

/**
 * Selo do plano ao lado do nome, no grid e na fila do lobby (seção 29.3): Plus, Elite (com
 * brilho animado) e Líder. Plano Piloto, ou plano vencido, não tem selo. Os planos só aparecem
 * para os pilotos depois que a cobrança começar (`modulo_planos` = 1); até lá, só o administrador vê.
 */
export function SeloPlano({ piloto }: { piloto: { plano?: Plano; plano_ate?: string | null } }) {
  const { piloto: eu, parametros } = useSessao();
  const plano = piloto.plano ? planoVigente({ plano: piloto.plano, plano_ate: piloto.plano_ate ?? null }) : 'piloto';
  if (plano === 'piloto' || !(parametros.moduloPlanos || ehAdministrador(eu))) return null;
  return <span className={`selo-plano ${plano}`} title={`Plano ${NOME_PLANO[plano]}`}>{TEXTO_SELO_PLANO[plano]}</span>;
}

/** Nome no GT7, quando existe e é diferente do ID da PSN (ajuda o host a achar o piloto na tela do jogo). */
export function NomeGt7({ psn, nome }: { psn: string; nome: string | null | undefined }) {
  if (!nome || nome.toLowerCase() === psn.toLowerCase()) return null;
  return <span className="nome-gt7" title="Nome no GT7">GT7: {nome}</span>;
}

/** Botão que pede confirmação na segunda batida (evita diálogos nativos no celular). */
export function BotaoConfirmar({ children, confirmar, onConfirmar, classe = 'botao perigo', desabilitado }: {
  children: ReactNode;
  confirmar: ReactNode;
  onConfirmar: () => void;
  classe?: string;
  desabilitado?: boolean;
}) {
  const [armado, setArmado] = useState(false);
  if (!armado) {
    return <button type="button" className={classe} disabled={desabilitado} onClick={() => setArmado(true)}>{children}</button>;
  }
  return (
    <span className="linha-acoes">
      <button type="button" className={classe} disabled={desabilitado} onClick={() => { setArmado(false); onConfirmar(); }}>
        {confirmar}
      </button>
      <button type="button" className="botao secundario" onClick={() => setArmado(false)}>Voltar</button>
    </span>
  );
}

/**
 * Janela de aviso no meio da tela, para ações que pedem uma pausa (sair ou remover
 * um piloto confirmado). Fecha no "Voltar", no Esc e tocando fora.
 */
export function JanelaAviso({ titulo, children, confirmar, onConfirmar, onFechar, icone = '⚠', classeConfirmar = 'botao perigo' }: {
  titulo: string;
  children: ReactNode;
  confirmar: string;
  onConfirmar: () => void;
  onFechar: () => void;
  /** Ícone antes do título (aviso informativo: outro ícone e botão laranja). */
  icone?: string;
  classeConfirmar?: string;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const d = ref.current;
    if (d && !d.open) d.showModal();
  }, []);
  return (
    <dialog ref={ref} className="janela-aviso" aria-labelledby="janela-aviso-titulo"
      onCancel={(e) => { e.preventDefault(); onFechar(); }}
      onClick={(e) => { if (e.target === ref.current) onFechar(); }}>
      <h2 id="janela-aviso-titulo"><span aria-hidden>{icone}</span> {titulo}</h2>
      <div className="janela-aviso-texto">{children}</div>
      <div className="janela-aviso-acoes">
        <button type="button" className="botao secundario" onClick={onFechar} autoFocus>Voltar</button>
        <button type="button" className={classeConfirmar} onClick={onConfirmar}>{confirmar}</button>
      </div>
    </dialog>
  );
}

export const Icone = {
  Inicio: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M3.5 11 12 4l8.5 7M6 9.5V20h4.5v-5.5h3V20H18V9.5" strokeLinejoin="round" strokeLinecap="round" />
    </svg>
  ),
  // Carro de corrida visto de lado (29/11, pedido do Vitor).
  Lobbies: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
      <path d="M2.5 15.5V13l2.6-1.2L8.2 8h7.4l3.6 3.8 2.3.7v3" />
      <path d="M9 15.5h6M2.5 15.5h2.5M19 15.5h2.5M9.5 8v3.8h9.5" />
      <circle cx="7" cy="15.5" r="2" />
      <circle cx="17" cy="15.5" r="2" />
    </svg>
  ),
  Agenda: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <rect x="4" y="5.5" width="16" height="14.5" rx="2.5" />
      <path d="M4 10h16M8.5 3.5v4M15.5 3.5v4" strokeLinecap="round" />
    </svg>
  ),
  Minhas: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M5 21V4M5 4h11l-2 4 2 4H5" strokeLinejoin="round" strokeLinecap="round" />
    </svg>
  ),
  Ranking: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M8 4h8v5a4 4 0 0 1-8 0zM8 6H5a3 3 0 0 0 3 4M16 6h3a3 3 0 0 1-3 4M12 13v4M8 20h8M10 17h4" strokeLinejoin="round" strokeLinecap="round" />
    </svg>
  ),
  Rivais: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M4 20 14.5 9.5M14.5 9.5 16 4h4v4l-5.5 1.5M20 20 9.5 9.5M9.5 9.5 8 4H4v4l5.5 1.5" strokeLinejoin="round" strokeLinecap="round" />
    </svg>
  ),
  Perfil: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <circle cx="12" cy="8" r="4" /><path d="M4 21c1.5-4 4.5-6 8-6s6.5 2 8 6" strokeLinecap="round" />
    </svg>
  ),
  Atualizar: () => (
    <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M20 12a8 8 0 1 1-2.34-5.66M20 4v5h-5" strokeLinejoin="round" strokeLinecap="round" />
    </svg>
  ),
  Compartilhar: () => (
    <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M12 15V3M7 8l5-5 5 5M5 13v6a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-6" strokeLinejoin="round" strokeLinecap="round" />
    </svg>
  ),
  Documento: () => (
    <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8l-5-5ZM14 3v5h5M12 11v6M9 14l3 3 3-3" strokeLinejoin="round" strokeLinecap="round" />
    </svg>
  ),
  Criar: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <circle cx="12" cy="12" r="9" /><path d="M12 8v8M8 12h8" strokeLinecap="round" />
    </svg>
  ),
  Supervisor: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M12 3l8 3v6c0 4.5-3.4 8.2-8 9-4.6-.8-8-4.5-8-9V6l8-3Z" strokeLinejoin="round" /><path d="M8.5 12l2.5 2.5 4.5-5" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  ),
  Usuarios: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <circle cx="9" cy="8" r="3.5" /><path d="M2.5 20c1-3.5 3.6-5.5 6.5-5.5s5.5 2 6.5 5.5" strokeLinecap="round" />
      <path d="M16 4.8a3.5 3.5 0 0 1 0 6.4M18.5 14.8c1.4.9 2.4 2.6 3 5.2" strokeLinecap="round" />
    </svg>
  ),
  Paddock: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M12 3 4.5 6v5.5c0 4.6 3.2 8.4 7.5 9.5 4.3-1.1 7.5-4.9 7.5-9.5V6L12 3Z" strokeLinejoin="round" />
      <rect x="9" y="11" width="6" height="5" rx="1" /><path d="M10.2 11V9.6a1.8 1.8 0 0 1 3.6 0V11" strokeLinecap="round" />
    </svg>
  ),
  Modelo: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M6 4h12v17l-6-4-6 4z" strokeLinejoin="round" strokeLinecap="round" />
    </svg>
  ),
  Time: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <circle cx="8" cy="9" r="3" /><circle cx="16" cy="9" r="3" />
      <path d="M3 20c.6-3 2.5-5 5-5s4.4 2 5 5M11 20c.6-3 2.5-5 5-5s4.4 2 5 5" strokeLinecap="round" />
    </svg>
  ),
  Ajuda: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <circle cx="12" cy="12" r="9" />
      <path d="M9.5 9.3a2.6 2.6 0 0 1 5 .9c0 1.7-2.5 2.2-2.5 3.8" strokeLinecap="round" strokeLinejoin="round" />
      <circle cx="12" cy="17.2" r=".6" fill="currentColor" />
    </svg>
  ),
  Busca: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <circle cx="11" cy="11" r="6" /><path d="M20 20l-4.5-4.5" strokeLinecap="round" />
    </svg>
  ),
  Carta: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M4 6h16v12H4zM4 7l8 6 8-6" strokeLinejoin="round" strokeLinecap="round" />
    </svg>
  ),
  Estrela: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M12 3l2.7 5.6 6.1.8-4.5 4.2 1.2 6-5.5-3-5.5 3 1.2-6L3.2 9.4l6.1-.8z" strokeLinejoin="round" />
    </svg>
  ),
  Engrenagem: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <circle cx="12" cy="12" r="3" />
      <path d="M12 3v3M12 18v3M3 12h3M18 12h3M5.6 5.6l2.1 2.1M16.3 16.3l2.1 2.1M18.4 5.6l-2.1 2.1M7.7 16.3l-2.1 2.1" strokeLinecap="round" />
    </svg>
  ),
  Cafe: () => (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M5 9h12v5a5 5 0 0 1-5 5h-2a5 5 0 0 1-5-5zM17 10h2a2 2 0 0 1 0 4h-2M8 3v3M12 3v3" strokeLinejoin="round" strokeLinecap="round" />
    </svg>
  ),
  Sino: () => (
    <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden>
      <path d="M6 16V11a6 6 0 1 1 12 0v5l2 2H4l2-2ZM10 21h4" strokeLinejoin="round" strokeLinecap="round" />
    </svg>
  ),
};
