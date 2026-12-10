import type { ReactNode } from 'react';
import { supabase } from '../lib/supabase';
import { paraCampoDataHora } from '../lib/formato';
import { NOME_JOGO, SIGLA_JOGO, type Jogo } from '../lib/f1';
import type { MeuPaddock } from '../lib/tipos';
import { usePodeFastLobby } from '../lib/sessao';

/** Peças comuns do Criar lobby do GT7 (CriarLobby.tsx) e da F1 (CriarLobbyF1.tsx, seção 62). */

/** Até quantos minutos depois do início do lobby a corrida pode começar (só na tela). */
export const CORRIDA_APOS_MAX_MIN = 240;
/** Diferença padrão entre o início do lobby e o da corrida, ao abrir o formulário. */
export const CORRIDA_APOS_PADRAO_MIN = 15;

export const REGIOES = ['Brasil', 'América do Sul', 'América do Norte', 'Europa'];

export function daquiAUmaHora(): string {
  const d = new Date(Date.now() + 3600_000);
  d.setMinutes(Math.ceil(d.getMinutes() / 15) * 15, 0, 0);
  return paraCampoDataHora(d.toISOString());
}

export const emMinutos = (hhmm: string) => { const [h, m] = hhmm.split(':').map(Number); return h * 60 + m; };
/** "23:50" + 20 → "00:10" */
export function somarMinutos(hhmm: string, minutos: number): string {
  const total = (((emMinutos(hhmm) + minutos) % 1440) + 1440) % 1440;
  return `${String(Math.floor(total / 60)).padStart(2, '0')}:${String(total % 60).padStart(2, '0')}`;
}

/** "2026-10-08" → "08/10" */
export const diaMes = (data: string) => (data ? `${data.slice(8, 10)}/${data.slice(5, 7)}` : '');

export interface OpcaoPaddock {
  id: string; nome: string; sigla: string; escudo_caminho?: string | null;
  /** Líder (ou administrador): pode criar lobby exclusivo. */ lider?: boolean;
}

/** Paddocks em que o usuário pode criar lobby privado: qualquer membro, desde 22/10 (o administrador, em qualquer um ativo). */
export async function paddocksParaCriar(admin: boolean): Promise<OpcaoPaddock[]> {
  if (admin) {
    const { data } = await supabase.rpc('admin_listar_paddocks');
    return ((data ?? []) as (OpcaoPaddock & { estado: string })[]).filter((p) => p.estado === 'ativo').map((p) => ({ ...p, lider: true }));
  }
  const { data } = await supabase.rpc('meus_paddocks');
  return ((data ?? []) as MeuPaddock[]).filter((p) => p.estado === 'ativo').map((p) => ({ ...p, lider: p.papel === 'lider' }));
}

export type EstadoEtapa = 'ok' | 'falta' | 'opcional';

/** Linha de etapa: marca (✓ pronta, ! falta algo obrigatório, · opcional), título, resumo e seta. */
export function Etapa<T extends string>({ id, titulo, sub, resumo, estado, aberta, onAlternar, children }: {
  id: T; titulo: string; sub: string; resumo: string; estado: EstadoEtapa; aberta: boolean;
  onAlternar: (id: T) => void; children: ReactNode;
}) {
  return (
    <div className={`cl-etapa${aberta ? ' aberta' : ''}`}>
      <button type="button" className="cl-cab" aria-expanded={aberta} aria-controls={`etapa-${id}`} onClick={() => onAlternar(id)}>
        <span className={`cl-marca ${estado}`} aria-label={estado === 'ok' ? 'Pronta' : estado === 'falta' ? 'Falta preencher' : 'Opcional'}>
          {estado === 'ok' ? '✓' : estado === 'falta' ? '!' : '·'}
        </span>
        <span className="cl-titulo"><b>{titulo}</b><small>{sub}</small></span>
        <span className="cl-resumo">{resumo}</span>
        <span className="cl-seta" aria-hidden>›</span>
      </button>
      {aberta && <div className="cl-conteudo" id={`etapa-${id}`}>{children}</div>}
    </div>
  );
}

/** Primeira escolha do Criar lobby quando a F1 está liberada (seção 62): o jogo. */
const SUB_JOGO: Record<Jogo, string> = {
  gt7: 'Competitiva ou amistosa · PSN',
  f1: 'Crossplay pelo EA ID',
  acc: 'Amistosa · PS5 e Xbox',
};

/**
 * Fast lobby (seção 74): para quando a galera já está na sala do jogo; quem entra no grid já fica
 * com a presença confirmada. Do Piloto Plus para cima (o banco confere); quem já tem a opção ligada
 * continua vendo para poder desligar.
 */
export function OpcaoFastLobby({ marcado, onMudar, competitiva }: { marcado: boolean; onMudar: (v: boolean) => void; competitiva: boolean }) {
  const pode = usePodeFastLobby();
  if (!pode && !marcado) return null;
  return (
    <div className="cl-onde" role="group" aria-label="Confirmação de presença">
      <span>Confirmação:</span>
      <button type="button" className="cl-chip" aria-pressed={!marcado} onClick={() => onMudar(false)}>Normal</button>
      <button type="button" className="cl-chip" aria-pressed={marcado} disabled={!pode} onClick={() => onMudar(true)}>⚡ Fast lobby</button>
      <span>{marcado
        ? `Fast lobby: quem entrar no grid já fica com a presença confirmada. Bom para quando a galera já está na sala.${competitiva ? ' Na competitiva, quem entrar e não correr leva DNS.' : ''}`
        : 'Cada piloto confirma a presença a partir de 30 min antes do início.'}</span>
    </div>
  );
}

export function EscolhaJogo({ jogo, onEscolher, jogos = ['gt7', 'f1'] }: { jogo: Jogo; onEscolher: (j: Jogo) => void; jogos?: Jogo[] }) {
  // Com três jogos, o ACC aparece pela sigla (o nome inteiro não cabe no celular).
  const nome = (j: Jogo) => (j === 'acc' ? SIGLA_JOGO.acc : NOME_JOGO[j]);
  return (
    <section className="cl-jogo" aria-label="Jogo">
      <span className="cl-rotulo">Jogo</span>
      <div className="rk-abas cl-abas" role="group" aria-label="Jogo">
        {jogos.map((j) => (
          <button key={j} type="button" aria-pressed={jogo === j} onClick={() => onEscolher(j)}>
            <span className="aba">
              {nome(j)}
              <small>{SUB_JOGO[j]}</small>
            </span>
          </button>
        ))}
      </div>
    </section>
  );
}
