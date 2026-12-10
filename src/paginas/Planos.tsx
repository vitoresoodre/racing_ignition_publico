import { useCallback, useEffect, useState } from 'react';
import { Link, Navigate, useSearchParams } from 'react-router-dom';
import { supabase, mensagemDeErro } from '../lib/supabase';
import { useSessao, usePodeIncidente, usePodePagar } from '../lib/sessao';
import { NOME_PLANO, beneficiosDoPlano, comparacaoDosPlanos, type Plano } from '../lib/planos';
import { CarrosselPlanos } from '../componentes/CarrosselPlanos';
import { BotaoConfirmar, Carregando, Erro, JanelaAviso } from '../componentes/comuns';

type PlanoPago = Exclude<Plano, 'piloto'>;
type Periodo = 'mensal' | 'anual';

interface Assinatura {
  id: string;
  plano: PlanoPago;
  periodo: Periodo;
  meio: 'cartao' | 'pix';
  valor: number;
  status: 'pendente' | 'ativa' | 'pausada' | 'cancelada' | 'paga' | 'recusada' | 'expirada';
  valido_ate: string | null;
  proxima_cobranca: string | null;
  criada_em: string;
}

/** Plano que o piloto ganha por ser apoiador de um paddock (seção 29.9). */
interface Apoio { plano: PlanoPago; paddock_id: string; paddock_nome: string }

interface Pix { assinatura_id: string; plano: PlanoPago; periodo: Periodo; qr_code: string; qr_code_base64: string; ticket_url?: string }

/** Arrependimento (art. 49 do CDC; termos, capítulo 9): o pedido é por e-mail. */
const ARREPENDIMENTO = 'Desistiu? Em até 7 dias após a primeira contratação, peça o reembolso pelo e-mail ignitionracing769@gmail.com com o seu ID da PSN: devolvemos o valor integral e o plano termina na hora.';

const ORDEM: PlanoPago[] = ['plus', 'elite', 'lider', 'lider_plus'];

function dinheiro(v: number): string {
  return v.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
}

function data(iso: string | null): string {
  return iso ? new Date(iso).toLocaleDateString('pt-BR') : '';
}

async function chamar<T>(corpo: Record<string, unknown>): Promise<T> {
  const { data: resposta, error } = await supabase.functions.invoke('pagamentos', { body: corpo });
  if (error) throw new Error(mensagemDeErro(error));
  if (resposta?.erro) throw new Error(resposta.erro);
  return resposta as T;
}

/**
 * Planos (seção 33): assinar no cartão (mensal ou anual, renova sozinho) ou pagar no Pix
 * (1 mês ou 12 meses, não renova sozinho). Liberada pela chave `modulo_pagamento` (o administrador sempre vê).
 * Um pedido em aberto por vez (seção 33.6): retomar ("Ver o Pix", "Continuar no Mercado Pago") ou cancelar.
 */
export function Planos() {
  const { piloto: eu, sessao, recarregarPiloto } = useSessao();
  const podePagar = usePodePagar();
  const verIncidente = usePodeIncidente();
  const [busca, setBusca] = useSearchParams();
  const [periodo, setPeriodo] = useState<Periodo>('mensal');
  const [precos, setPrecos] = useState<Record<string, number> | null>(null);
  // Parâmetros das cotas: a lista de cada plano é montada por eles (beneficiosDoPlano).
  const [cotas, setCotas] = useState<Record<string, number>>({});
  const [assinaturas, setAssinaturas] = useState<Assinatura[]>([]);
  const [apoio, setApoio] = useState<Apoio | null>(null);
  const [pix, setPix] = useState<Pix | null>(null);
  const [ocupado, setOcupado] = useState<string | null>(null);
  const [erro, setErro] = useState<string | null>(null);
  const [aviso, setAviso] = useState<string | null>(null);
  const [copiado, setCopiado] = useState(false);
  // Janela "renova sozinho" antes de ir para o pagamento no cartão.
  const [avisoCartao, setAvisoCartao] = useState<PlanoPago | null>(null);
  // E-mail da conta do Mercado Pago (assinatura do pedido, seção 33.7): o Mercado Pago só deixa pagar logado nele.
  const [emailMp, setEmailMp] = useState('');
  const [emailMpInvalido, setEmailMpInvalido] = useState(false);

  const carregar = useCallback(async () => {
    const [p, a, par, ap] = await Promise.all([
      supabase.from('plano_preco').select('plano, periodo, valor'),
      supabase.from('assinatura').select('*').eq('piloto_id', eu?.id ?? '').order('criada_em', { ascending: false }).limit(20),
      supabase.from('parametros').select('chave, valor'),
      supabase.rpc('meu_plano_apoio'),
    ]);
    setApoio(((ap.data ?? []) as Apoio[])[0] ?? null);
    setPrecos(Object.fromEntries((p.data ?? []).map((x) => [`${x.plano}-${x.periodo}`, Number(x.valor)])));
    setCotas(Object.fromEntries((par.data ?? []).map((x) => [x.chave, Number(x.valor)])));
    setAssinaturas((a.data ?? []) as Assinatura[]);
  }, [eu?.id]);

  useEffect(() => { if (podePagar) void carregar(); }, [carregar, podePagar]);

  // Volta do Mercado Pago depois de assinar no cartão: /planos?preapproval_id=…
  const voltaMp = busca.get('preapproval_id');
  useEffect(() => {
    if (!voltaMp || !podePagar) return;
    setBusca({}, { replace: true });
    setOcupado('confirmar');
    chamar<{ assinatura: Assinatura }>({ acao: 'confirmar', preapproval_id: voltaMp })
      .then(async ({ assinatura }) => {
        setAviso(assinatura.status === 'ativa'
          ? `Assinatura do plano ${NOME_PLANO[assinatura.plano]} confirmada.`
          : 'Recebemos sua assinatura. Assim que o Mercado Pago confirmar a cobrança, o plano é ativado.');
        await Promise.all([carregar(), recarregarPiloto()]);
      })
      .catch((e) => setErro(mensagemDeErro(e)))
      .finally(() => setOcupado(null));
  }, [voltaMp, podePagar, setBusca, carregar, recarregarPiloto]);

  // Pix na tela: confere a cada 5 s se já foi pago (o webhook também atualiza).
  useEffect(() => {
    if (!pix) return;
    let vezes = 0;
    const id = window.setInterval(async () => {
      vezes += 1;
      if (vezes > 120) { window.clearInterval(id); return; }
      try {
        const { assinatura } = await chamar<{ assinatura: Assinatura }>({ acao: 'atualizar', assinatura_id: pix.assinatura_id });
        if (assinatura.status === 'paga') {
          window.clearInterval(id);
          setPix(null);
          setAviso(`Pix recebido. Plano ${NOME_PLANO[assinatura.plano]} ativado até ${data(assinatura.valido_ate)}.`);
          await Promise.all([carregar(), recarregarPiloto()]);
        } else if (assinatura.status === 'recusada' || assinatura.status === 'expirada') {
          window.clearInterval(id);
          setPix(null);
          setErro('O Pix expirou ou foi recusado. Gere um novo para pagar.');
        }
      } catch { /* tenta de novo no próximo ciclo */ }
    }, 5000);
    return () => window.clearInterval(id);
  }, [pix, carregar, recarregarPiloto]);

  if (!eu) return null;
  if (!podePagar) return <Navigate to="/" replace />;
  if (!precos) return <Carregando />;

  const vigente: Plano = eu.plano_ate && new Date(eu.plano_ate) < new Date() ? 'piloto' : eu.plano;
  // Apoiador (seção 29.9): o plano do apoio e os menores são de graça; o Elite, com o preço dele descontado
  // (desde 03/11, só o Elite: Líder e Líder Plus com o preço cheio).
  const gratisPeloApoio = (plano: PlanoPago) => !!apoio && ORDEM.indexOf(plano) <= ORDEM.indexOf(apoio.plano);
  const precoFinal = (plano: PlanoPago) => {
    const cheio = precos[`${plano}-${periodo}`];
    return apoio && !gratisPeloApoio(plano) && plano === 'elite' ? Math.round((cheio - precos[`${apoio.plano}-${periodo}`]) * 100) / 100 : cheio;
  };
  const cartaoAtivo = assinaturas.find((a) => a.meio === 'cartao' && a.status === 'ativa');
  // Um pedido em aberto por vez (seção 33.6): retomar ou cancelar antes de começar outro.
  const pedido = assinaturas.find((a) => a.status === 'pendente' && Date.now() - new Date(a.criada_em).getTime() < 24 * 3_600_000);
  const porPedido = (cotas.pagamento_cartao_por_pedido ?? 0) >= 1;
  const abrirAvisoCartao = (plano: PlanoPago) => {
    setEmailMp(emailMp || sessao?.user.email || '');
    setEmailMpInvalido(false);
    setAvisoCartao(plano);
  };

  // `aceite`: o piloto tocou em "Continuar para o pagamento" na janela da renovação automática
  // (fica no registro dos pagamentos, seção 33.7). Retomar o pedido não mostra a janela de novo.
  const assinarCom = async (plano: PlanoPago, per: Periodo, aceite = false) => {
    setErro(null); setAviso(null); setOcupado(`${plano}-cartao`);
    try {
      const { url } = await chamar<{ url: string }>({
        acao: 'assinar', plano, periodo: per, aceite_renovacao: aceite, ...(porPedido ? { email_mp: emailMp.trim() } : {}),
      });
      window.location.href = url;
    } catch (e) {
      setErro(mensagemDeErro(e));
      setOcupado(null);
      await carregar();
    }
  };
  const assinar = (plano: PlanoPago) => assinarCom(plano, periodo, true);

  const pagarPixCom = async (plano: PlanoPago, per: Periodo) => {
    setErro(null); setAviso(null); setOcupado(`${plano}-pix`);
    try {
      setPix({ ...(await chamar<Omit<Pix, 'plano' | 'periodo'>>({ acao: 'pix', plano, periodo: per })), plano, periodo: per });
      window.scrollTo(0, 0);
    } catch (e) {
      setErro(mensagemDeErro(e));
    } finally {
      setOcupado(null);
      await carregar();
    }
  };
  const pagarPix = (plano: PlanoPago) => pagarPixCom(plano, periodo);

  const cancelar = async (a: Assinatura) => {
    setErro(null); setAviso(null); setOcupado('cancelar');
    try {
      const { assinatura } = await chamar<{ assinatura: Assinatura }>({ acao: 'cancelar', assinatura_id: a.id });
      setAviso(`Renovação cancelada. O plano ${NOME_PLANO[a.plano]} continua até ${data(assinatura.valido_ate)}.`);
      await carregar();
    } catch (e) {
      setErro(mensagemDeErro(e));
    } finally {
      setOcupado(null);
    }
  };

  const continuarPedido = (a: Assinatura) => {
    setPeriodo(a.periodo);
    // Com a assinatura do pedido, a janela volta para conferir o e-mail do Mercado Pago.
    if (a.meio === 'cartao' && porPedido) abrirAvisoCartao(a.plano);
    else if (a.meio === 'cartao') { setOcupado(`${a.plano}-cartao`); void assinarCom(a.plano, a.periodo); }
    else void pagarPixCom(a.plano, a.periodo);
  };

  const cancelarPedido = async (a: Assinatura) => {
    setErro(null); setAviso(null); setOcupado('cancelar-pedido');
    try {
      await chamar({ acao: 'cancelar_pedido', assinatura_id: a.id });
      if (pix?.assinatura_id === a.id) setPix(null);
      setAviso('Pedido cancelado. Agora você pode escolher outro plano.');
      await carregar();
    } catch (e) {
      setErro(mensagemDeErro(e));
      await carregar();
    } finally {
      setOcupado(null);
    }
  };

  const copiar = async () => {
    if (!pix) return;
    try { await navigator.clipboard.writeText(pix.qr_code); } catch { window.prompt('Copie o código Pix:', pix.qr_code); return; }
    setCopiado(true);
    setTimeout(() => setCopiado(false), 2500);
  };

  return (
    <div className="planos pilha">
      <div className="cabeca-foco">
        <Link to="/perfil/configuracoes" className="link-botao">‹ Voltar às configurações</Link>
        <h1>Planos</h1>
      </div>

      {aviso && <p className="aviso ok" role="status">{aviso}</p>}
      {erro && <Erro>{erro}</Erro>}
      {ocupado === 'confirmar' && <p className="aviso" role="status">Conferindo sua assinatura no Mercado Pago…</p>}

      <section className="planos-atual">
        <span className="muito-fraco pequeno">Seu plano</span>
        <b>{NOME_PLANO[vigente]}</b>
        {vigente !== 'piloto' && eu.plano_ate && (
          <span className="fraco pequeno">
            {cartaoAtivo ? `Renova em ${data(cartaoAtivo.proxima_cobranca)} no cartão` : `Vale até ${data(eu.plano_ate)}`}
          </span>
        )}
        {vigente !== 'piloto' && !eu.plano_ate && (
          <span className="fraco pequeno">
            {eu.plano_apoio_paddock && apoio
              ? `De graça por ser apoiador do paddock ${apoio.paddock_nome}, enquanto você for apoiador`
              : 'Concedido pela administração'}
          </span>
        )}
        {apoio && eu.plano_ate && vigente !== 'piloto' && (
          <span className="fraco pequeno">Depois, você volta ao {NOME_PLANO[apoio.plano]}, de graça pelo apoio ao paddock {apoio.paddock_nome}</span>
        )}
        {cartaoAtivo && (
          <BotaoConfirmar classe="link-botao perigo" confirmar="Cancelar a renovação" desabilitado={ocupado === 'cancelar'}
            onConfirmar={() => void cancelar(cartaoAtivo)}>
            Cancelar renovação
          </BotaoConfirmar>
        )}
      </section>

      {pedido && !pix && (
        <section className="aviso atencao pilha" style={{ gap: '.5rem' }}>
          <b>Pedido em aberto: {NOME_PLANO[pedido.plano]} · {pedido.periodo} · {pedido.meio === 'pix' ? 'Pix' : 'cartão'} · {dinheiro(Number(pedido.valor))}</b>
          <span className="pequeno fraco">
            {pedido.meio === 'pix'
              ? 'O Pix ainda não foi pago. Continue para ver o QR de novo ou cancele para escolher outro plano.'
              : 'O pagamento no cartão não foi concluído. Continue no Mercado Pago ou cancele para escolher outro plano.'}
          </span>
          <div className="linha-acoes">
            <button type="button" className="botao" disabled={!!ocupado} onClick={() => continuarPedido(pedido)}>
              {pedido.meio === 'pix' ? 'Ver o Pix' : 'Continuar no Mercado Pago'}
            </button>
            <BotaoConfirmar classe="link-botao perigo" confirmar="Cancelar o pedido" desabilitado={!!ocupado}
              onConfirmar={() => void cancelarPedido(pedido)}>
              Cancelar pedido
            </BotaoConfirmar>
          </div>
        </section>
      )}

      {pix && (
        <section className="planos-pix pilha">
          <h2>Pix do plano {NOME_PLANO[pix.plano]} ({pix.periodo === 'mensal' ? '1 mês' : '12 meses'})</h2>
          <figure className="qr-pix">
            <img src={`data:image/png;base64,${pix.qr_code_base64}`} alt="QR code do Pix" width={240} height={240} />
            <figcaption className="pequeno muito-fraco">Aponte a câmera do app do seu banco. Vale por 24 horas.</figcaption>
          </figure>
          <button type="button" className="botao largo" onClick={copiar}>
            {copiado ? 'Código copiado ✓' : 'Copiar código Pix (copia e cola)'}
          </button>
          <p className="pequeno muito-fraco">
            Assim que o pagamento cair, o plano é ativado aqui e você recebe um aviso. O Pix não renova sozinho: avisamos antes de vencer.
          </p>
          <div className="linha-acoes">
            <button type="button" className="link-botao" onClick={() => setPix(null)}>Fechar</button>
            {pedido?.id === pix.assinatura_id && (
              <BotaoConfirmar classe="link-botao perigo" confirmar="Cancelar o pedido" desabilitado={!!ocupado}
                onConfirmar={() => void cancelarPedido(pedido)}>
                Cancelar este Pix
              </BotaoConfirmar>
            )}
          </div>
        </section>
      )}

      <div className="rk-abas" role="group" aria-label="Período">
        <button type="button" aria-pressed={periodo === 'mensal'} onClick={() => setPeriodo('mensal')}>
          <span className="aba">Mensal<small>cartão ou Pix</small></span>
        </button>
        <button type="button" aria-pressed={periodo === 'anual'} onClick={() => setPeriodo('anual')}>
          <span className="aba">Anual<small>1 mês grátis</small></span>
        </button>
      </div>

      {apoio && (
        <p className="aviso ok pequeno">
          Como apoiador do paddock <b>{apoio.paddock_nome}</b>, você tem o <b>{NOME_PLANO[apoio.plano]}</b> de graça{gratisPeloApoio('elite') ? '.' : <> e paga o <b>{NOME_PLANO.elite}</b> com o preço do {NOME_PLANO[apoio.plano]} descontado.</>}
        </p>
      )}

      <CarrosselPlanos paginas={comparacaoDosPlanos(cotas, verIncidente)} vigente={vigente} porAno={periodo === 'anual'}
        precos={{
          piloto: 'Grátis',
          ...Object.fromEntries(ORDEM.map((pl) => [pl, gratisPeloApoio(pl) ? 'Grátis'
            : precoFinal(pl).toLocaleString('pt-BR', { minimumFractionDigits: 2, maximumFractionDigits: 2 })])),
        } as Record<Plano, string>} />

      <ul className="planos-lista">
        <li id="plano-piloto" className={`plano-cartao piloto${vigente === 'piloto' ? ' atual' : ''}`}>
          <div className="plano-cab">
            <h2>{NOME_PLANO.piloto}</h2>
            {vigente === 'piloto' && <span className="selo">Seu plano</span>}
          </div>
          <p className="plano-preco"><b>Grátis</b></p>
          <ul className="plano-itens">
            {beneficiosDoPlano('piloto', cotas, verIncidente).map((t) => <li key={t}>{t}</li>)}
          </ul>
        </li>
        {ORDEM.map((plano) => {
          const cheio = precos[`${plano}-${periodo}`];
          const peloApoio = gratisPeloApoio(plano);
          const valor = precoFinal(plano);
          const atual = vigente === plano;
          return (
            <li key={plano} id={`plano-${plano}`} className={`plano-cartao ${plano}${atual ? ' atual' : ''}`}>
              <div className="plano-cab">
                <h2>{NOME_PLANO[plano]}</h2>
                {atual && <span className="selo">Seu plano</span>}
              </div>
              {peloApoio ? (
                <p className="plano-preco"><b>Grátis</b><span>pelo apoio</span></p>
              ) : (
                <p className="plano-preco">
                  {valor !== cheio && <s className="muito-fraco">{dinheiro(cheio)}</s>}{' '}
                  <b>{dinheiro(valor)}</b><span>{periodo === 'mensal' ? '/mês' : '/ano'}</span>
                </p>
              )}
              {periodo === 'anual' && !peloApoio && (
                <p className="pequeno muito-fraco">Equivale a {dinheiro(valor / 12)} por mês</p>
              )}
              <ul className="plano-itens">
                {beneficiosDoPlano(plano, cotas, verIncidente).map((t) => <li key={t}>{t}</li>)}
              </ul>
              {!peloApoio && <div className="pilha" style={{ gap: '.5rem' }}>
                {pedido && <small className="muito-fraco">Conclua ou cancele o pedido em aberto para escolher outro.</small>}
                <button type="button" className="botao largo" disabled={!!ocupado || !!pedido} onClick={() => abrirAvisoCartao(plano)}>
                  {ocupado === `${plano}-cartao` ? 'Abrindo o Mercado Pago…' : periodo === 'mensal' ? 'Assinar no cartão' : 'Assinar anual no cartão'}
                </button>
                <button type="button" className="botao secundario largo" disabled={!!ocupado || !!pedido} onClick={() => void pagarPix(plano)}>
                  {ocupado === `${plano}-pix` ? 'Gerando o Pix…' : periodo === 'mensal' ? 'Pagar 1 mês com Pix' : 'Pagar 12 meses com Pix'}
                </button>
              </div>}
            </li>
          );
        })}
      </ul>

      <p className="aviso ok pequeno">
        🔒 <b>Pagamento seguro.</b> O cartão é digitado no site do Mercado Pago: o Racing Ignition não vê nem guarda os
        dados do seu cartão. Toda a conexão, do seu aparelho até o banco de dados, é criptografada (SSL/TLS).
      </p>

      {avisoCartao && (
        <JanelaAviso titulo="Renovação automática no cartão" icone="🔁" classeConfirmar="botao"
          confirmar="Continuar para o pagamento"
          onFechar={() => setAvisoCartao(null)}
          onConfirmar={() => {
            if (porPedido && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(emailMp.trim())) { setEmailMpInvalido(true); return; }
            const p = avisoCartao; setAvisoCartao(null); void assinar(p);
          }}>
          <p>
            O plano <b>{NOME_PLANO[avisoCartao]}</b> custa <b>{dinheiro(precoFinal(avisoCartao))}</b>
            {periodo === 'mensal' ? ' por mês' : ' por ano'} e é <b>cobrado automaticamente no seu cartão</b>{' '}
            {periodo === 'mensal' ? 'todo mês' : 'a cada 12 meses'}, até você cancelar.
          </p>
          <p>
            Para cancelar, é só tocar em "Cancelar renovação" aqui em Planos. O plano continua valendo até o fim do
            período já pago, sem reembolso proporcional.
          </p>
          <p>{ARREPENDIMENTO}</p>
          <p>Na próxima tela, o pagamento é feito no site do Mercado Pago.</p>
          {porPedido && (
            <label className="campo">
              <span>E-mail da sua conta do Mercado Pago</span>
              <input type="email" value={emailMp} onChange={(e) => { setEmailMp(e.target.value); setEmailMpInvalido(false); }}
                autoComplete="email" inputMode="email" autoCapitalize="off" spellCheck={false} aria-describedby="dica-email-mp" />
              <small id="dica-email-mp" className={emailMpInvalido ? 'invalido' : undefined}>
                {emailMpInvalido
                  ? 'Esse e-mail parece incompleto. Use o formato nome@exemplo.com.'
                  : 'Use o e-mail com que você entra no Mercado Pago. Se for outro, o Mercado Pago recusa o pagamento.'}
              </small>
            </label>
          )}
        </JanelaAviso>
      )}

      <p className="pequeno muito-fraco">
        Pagamento pelo Mercado Pago. No cartão, a cobrança se renova sozinha e você cancela quando quiser: o plano vale
        até o fim do período pago. O Pix vale 1 mês ou 12 meses e não renova sozinho: avisamos antes de vencer. Correr, entrar em lobbies e o PI são sempre
        grátis. {ARREPENDIMENTO} Detalhes nos <Link to="/termos">Termos de uso</Link>.
      </p>

      {assinaturas.some((a) => a.status !== 'pendente') && (
        <section className="secao">
          <h2>Histórico</h2>
          <ul className="planos-historico">
            {assinaturas.filter((a) => a.status !== 'pendente').map((a) => (
              <li key={a.id}>
                <span>{NOME_PLANO[a.plano]} · {a.periodo} · {a.meio === 'pix' ? 'Pix' : 'cartão'}</span>
                <span className="fraco pequeno">
                  {dinheiro(Number(a.valor))} · {ROTULO_STATUS[a.status]}{a.valido_ate ? ` · até ${data(a.valido_ate)}` : ''}
                </span>
              </li>
            ))}
          </ul>
        </section>
      )}
    </div>
  );
}

const ROTULO_STATUS: Record<Assinatura['status'], string> = {
  pendente: 'aguardando pagamento',
  ativa: 'ativa',
  pausada: 'pausada',
  cancelada: 'renovação cancelada',
  paga: 'paga',
  recusada: 'recusada',
  expirada: 'expirada',
};
