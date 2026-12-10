import { useMemo, useState } from 'react';
import { dados, supabase } from '../lib/supabase';
import { useSessao } from '../lib/sessao';
import { useDados } from '../lib/usarDados';
import { formatarDataHora } from '../lib/formato';
import { NOME_PLANO, type Plano } from '../lib/planos';
import { Carregando, Erro, LinkPiloto, Vazio } from '../componentes/comuns';

type StatusAssinatura = 'pendente' | 'ativa' | 'pausada' | 'cancelada' | 'paga' | 'recusada' | 'expirada';

interface LinhaAssinatura {
  id: string;
  plano: Plano;
  periodo: 'mensal' | 'anual';
  meio: 'cartao' | 'pix';
  valor: number;
  status: StatusAssinatura;
  valido_ate: string | null;
  proxima_cobranca: string | null;
  criada_em: string;
  piloto: { id: string; psn_id: string } | null;
}

type Filtro = 'vigentes' | 'pendentes' | 'encerradas' | 'todas';
type Situacao = Exclude<Filtro, 'todas'>;

const NOME_FILTRO: Record<Filtro, string> = { vigentes: 'Pagas', pendentes: 'Pendentes', encerradas: 'Encerradas', todas: 'Todas' };

/** Pago e ainda valendo; pendente (não pagou ainda); ou encerrada (recusada, expirada, vencida). */
function situacao(a: LinhaAssinatura, agora: number): Situacao {
  if (a.status === 'pendente') return 'pendentes';
  const pagou = ['ativa', 'paga', 'pausada', 'cancelada'].includes(a.status);
  return pagou && a.valido_ate && new Date(a.valido_ate).getTime() > agora ? 'vigentes' : 'encerradas';
}

function textoRenovacao(a: LinhaAssinatura): string {
  if (a.status === 'ativa') return a.proxima_cobranca ? `Renova sozinho em ${formatarDataHora(a.proxima_cobranca)}` : 'Renova sozinho';
  if (a.status === 'paga') return 'Pix: avisa antes de vencer';
  if (a.status === 'pausada' || a.status === 'cancelada') return 'Cartão parado: não renova';
  return '';
}

/** Tela Assinaturas (só administrador): quem pagou um plano e até quando vale (seção 33). */
export function AdminAssinaturas() {
  const { piloto } = useSessao();
  const { dados: lista, erro, carregando } = useDados(
    async () => (dados(await supabase.from('assinatura')
      .select('id, plano, periodo, meio, valor, status, valido_ate, proxima_cobranca, criada_em, piloto:piloto_id (id, psn_id)')
      .eq('ambiente', 'producao')
      .order('criada_em', { ascending: false })) ?? []) as unknown as LinhaAssinatura[],
    [],
  );
  const [filtro, setFiltro] = useState<Filtro>('vigentes');

  const { comSituacao, mensal } = useMemo(() => {
    const agora = Date.now();
    const todas = (lista ?? []).map((a) => ({ ...a, situacao: situacao(a, agora) }));
    // Pedido pendente de quem já tem um plano pago valendo não conta como pendente.
    const pagantes = new Set(todas.filter((a) => a.situacao === 'vigentes').map((a) => a.piloto?.id));
    const comSituacao = todas.filter((a) => a.situacao !== 'pendentes' || !pagantes.has(a.piloto?.id));
    const mensal = comSituacao.filter((a) => a.situacao === 'vigentes')
      .reduce((s, a) => s + Number(a.valor) / (a.periodo === 'anual' ? 12 : 1), 0);
    return { comSituacao, mensal };
  }, [lista]);

  if (piloto?.papel !== 'administrador') return <Erro>Esta página é só para o administrador.</Erro>;
  if (carregando && !lista) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;

  const contar = (f: Filtro) => comSituacao.filter((a) => f === 'todas' || a.situacao === f).length;
  const filtradas = comSituacao.filter((a) => filtro === 'todas' || a.situacao === filtro);
  const vigentes = contar('vigentes');

  return (
    <>
      <div className="cabeca">
        <div>
          <h1>Assinaturas</h1>
          <p className="pequeno fraco">
            {vigentes} pagante{vigentes === 1 ? '' : 's'} · R$ {mensal.toFixed(2).replace('.', ',')} por mês
          </p>
        </div>
      </div>

      <div className="segmentos" role="group" aria-label="Situação" style={{ marginBottom: '1rem' }}>
        {(['vigentes', 'pendentes', 'encerradas', 'todas'] as const).map((f) => (
          <button key={f} type="button" aria-pressed={filtro === f} onClick={() => setFiltro(f)}>
            {NOME_FILTRO[f]} ({contar(f)})
          </button>
        ))}
      </div>

      {filtro === 'pendentes' && filtradas.length > 0 && (
        <p className="pequeno fraco" style={{ marginBottom: '1rem' }}>
          Começaram o pagamento e não terminaram. Seguem no plano que já tinham.
        </p>
      )}

      {filtradas.length === 0 ? <Vazio>Nenhuma assinatura.</Vazio> : (
        <ul className="usuarios">
          {filtradas.map((a) => (
            <li key={a.id}>
              <div className="quem">
                <span className="linha-acoes">
                  {a.piloto ? <LinkPiloto id={a.piloto.id} psn={a.piloto.psn_id} /> : <span className="fraco">Conta excluída</span>}
                  <span className="selo">{NOME_PLANO[a.plano]}</span>
                  {a.situacao === 'pendentes' && <span className="selo adiado">Pendente</span>}
                  {a.situacao === 'encerradas' && <span className="selo estado-arquivado">{a.status === 'recusada' ? 'Recusada' : 'Encerrada'}</span>}
                </span>
                <span className="detalhe">
                  <span>{a.periodo === 'anual' ? 'Anual' : 'Mensal'} · {a.meio === 'pix' ? 'Pix' : 'Cartão'} · R$ {Number(a.valor).toFixed(2).replace('.', ',')}</span>
                  <span>Assinou {formatarDataHora(a.criada_em).replace(/^(Hoje|Ontem|Amanhã)/, (x) => x.toLowerCase())}</span>
                </span>
                {a.situacao === 'vigentes' && a.valido_ate && (
                  <span className="pequeno"><b>Vale até {new Date(a.valido_ate).toLocaleDateString('pt-BR')}</b> · {textoRenovacao(a)}</span>
                )}
                {a.situacao === 'encerradas' && a.valido_ate && (
                  <span className="pequeno fraco">Valeu até {new Date(a.valido_ate).toLocaleDateString('pt-BR')}</span>
                )}
              </div>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}
