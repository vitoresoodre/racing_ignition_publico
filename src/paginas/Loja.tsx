import { useEffect, useState } from 'react';
import { Link, useSearchParams } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import type { CartaDoPiloto } from '../lib/carta';
import {
  AMOSTRA_ITEM, CATEGORIAS_LOJA, NOME_CATEGORIA, atualizarCompra, cancelarPedidoLoja, carregarLoja, cartaComVisual, categoriaDoItem, comVisual,
  comprarNoCartao, comprarNoPix, textoPreco, usarItemCarta,
  type CategoriaLoja, type CompraLoja, type ItemLoja, type PixLoja, type VisualDaCarta,
} from '../lib/loja';
import { BotaoConfirmar, Carregando, Erro, Vazio } from '../componentes/comuns';
import { CartaPiloto } from '../componentes/CartaPiloto';

async function carregar(meuId: string) {
  const ve = await rpc<boolean>('ve_loja').catch(() => false);
  if (!ve) return null;
  const [loja, carta] = await Promise.all([carregarLoja(meuId), cartaComVisual(meuId)]);
  return { ...loja, carta: carta.data };
}

const NOME_STATUS: Record<CompraLoja['status'], string> = {
  pendente: 'Em aberto', paga: 'Paga', expirada: 'Expirada', recusada: 'Recusada', estornada: 'Estornada',
};

/**
 * Loja da carta (seção 73): três prateleiras (Cores, Escudo, Animação) em grade; tocar no item prova na
 * carta, e a barra embaixo usa ou compra (Pix ou cartão pelo Mercado Pago, o item fica para sempre).
 */
export function Loja() {
  const { piloto } = useSessao();
  const meuId = piloto?.id ?? '';
  const { dados: d, erro, carregando, recarregar } = useDados(() => carregar(meuId), [meuId]);
  if (carregando && !d) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!d) return <Vazio acao={<Link to="/" className="botao">Voltar ao início</Link>}>A loja da carta ainda não está aberta.</Vazio>;
  return <Pagina d={d} onMudou={() => recarregar(true)} />;
}

type Dados = NonNullable<Awaited<ReturnType<typeof carregar>>>;

function Pagina({ d, onMudou }: { d: Dados; onMudou: () => void }) {
  const { piloto } = useSessao();
  const acao = useAcao();
  const [busca, setBusca] = useSearchParams();
  const [categoria, setCategoria] = useState<CategoriaLoja>('cores');
  const [selecionado, setSelecionado] = useState<string | null>(null);
  // Provar: mostra o item na carta, sem salvar.
  const [provando, setProvando] = useState<VisualDaCarta>(d.visual);
  const [pix, setPix] = useState<(PixLoja & { item: ItemLoja }) | null>(null);
  const [copiado, setCopiado] = useState(false);
  const [aviso, setAviso] = useState<string | null>(null);

  const tenho = new Set(d.posses.map((p) => p.item_id));
  const pedido = d.compras.find((c) => c.status === 'pendente') ?? null;
  const nomeDe = (id: string) => d.itens.find((i) => i.id === id)?.nome ?? id;
  const executar = async (fn: () => Promise<unknown>) => { if (await acao.executar(fn)) onMudou(); };

  // Volta do cartão (Mercado Pago): confere a compra na hora.
  const compraDaVolta = busca.get('compra');
  useEffect(() => {
    if (!compraDaVolta) return;
    let vivo = true;
    atualizarCompra(compraDaVolta).then(({ compra }) => {
      if (!vivo) return;
      setAviso(compra.status === 'paga' ? `Compra confirmada: “${nomeDe(compra.item_id)}” já é seu.`
        : compra.status === 'pendente' ? 'O pagamento ainda não foi confirmado. Assim que cair, o item aparece aqui e você recebe um aviso.'
          : `O pagamento ficou ${NOME_STATUS[compra.status].toLowerCase()}.`);
      setBusca({}, { replace: true });
      onMudou();
    }).catch((e) => vivo && setAviso(e instanceof Error ? e.message : String(e)));
    return () => { vivo = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [compraDaVolta]);

  const carta: CartaDoPiloto | null = d.carta ? comVisual(d.carta, provando) : null;
  const provar = (i: ItemLoja) => {
    setSelecionado(i.id);
    setProvando(i.tipo === 'layout' ? { ...provando, layout: i.id } : { ...provando, animacao: i.id });
  };
  const usar = (i: ItemLoja, usarAgora: boolean) => executar(async () => {
    await usarItemCarta(i.tipo, usarAgora ? i.id : null);
    setProvando(i.tipo === 'layout' ? { ...provando, layout: usarAgora ? i.id : null } : { ...provando, animacao: usarAgora ? i.id : null });
  });
  const pagarPix = (i: ItemLoja) => executar(async () => { setPix({ ...(await comprarNoPix(i.id)), item: i }); });
  const pagarCartao = (i: ItemLoja) => acao.executar(async () => { window.location.href = (await comprarNoCartao(i.id)).url; });
  const copiar = async () => {
    if (!pix) return;
    try { await navigator.clipboard.writeText(pix.qr_code); } catch { window.prompt('Copie o código Pix:', pix.qr_code); return; }
    setCopiado(true);
    setTimeout(() => setCopiado(false), 2500);
  };
  const conferir = (id: string) => executar(async () => {
    const { compra } = await atualizarCompra(id);
    if (compra.status === 'paga') { setPix(null); setAviso(`Compra confirmada: “${nomeDe(compra.item_id)}” já é seu.`); }
    else if (compra.status === 'pendente') setAviso('Ainda não recebemos o pagamento. Pode levar alguns segundos depois de pagar.');
    else { setPix(null); setAviso(`O pagamento ficou ${NOME_STATUS[compra.status].toLowerCase()}.`); }
  });

  const contagem = (c: CategoriaLoja) => d.itens.filter((i) => categoriaDoItem(i) === c).length;
  const lista = d.itens.filter((i) => categoriaDoItem(i) === categoria);
  const emUso = (i: ItemLoja) => (i.tipo === 'layout' ? d.visual.layout : d.visual.animacao) === i.id;
  const item = lista.find((i) => i.id === selecionado) ?? null;
  const mudouCarta = provando.layout !== d.visual.layout || provando.animacao !== d.visual.animacao;
  const bloqueado = (i: ItemLoja) => acao.enviando || (!!pedido && pedido.item_id !== i.id);

  return (
    <div className="lj pilha">
      {/* Na tela a loja se chama Garagem (pedido do Vitor, 09/11); no código e no banco continua "loja". */}
      <header className="lj-cabeca">
        <svg className="lj-cabeca-raposa" viewBox="36 34 184 192" aria-hidden>
          <polygon points="60,40 100,92 156,92 196,40 214,130 170,168 128,220 86,168 42,130" fill="currentColor" />
        </svg>
        <span className="lj-cabeca-sobre">Carta do Piloto</span>
        <h1>Garagem</h1>
        <p>Cores, escudos e animações para a sua carta.</p>
      </header>

      {aviso && <p className="aviso ok" role="status">{aviso}</p>}
      {acao.erro && <Erro>{acao.erro}</Erro>}

      <div className="lj-vitrine">
        {carta && piloto && <CartaPiloto psnId={piloto.psn_id} avatarCaminho={piloto.avatar_caminho} carta={carta} emAvaliacao={!!piloto.em_avaliacao} />}
        {mudouCarta && <button type="button" className="link-botao" onClick={() => { setProvando(d.visual); setSelecionado(null); }}>Voltar para a minha carta</button>}
      </div>

      {pedido && !pix && (
        <section className="caixa lj-pedido">
          <span>Pedido em aberto: <b>{nomeDe(pedido.item_id)}</b> · {textoPreco(Number(pedido.valor))}</span>
          <span className="linha-acoes">
            <button type="button" className="botao secundario pequeno" disabled={acao.enviando} onClick={() => conferir(pedido.id)}>Já paguei</button>
            <BotaoConfirmar classe="link-botao" desabilitado={acao.enviando} confirmar="Cancelar mesmo"
              onConfirmar={() => executar(() => cancelarPedidoLoja(pedido.id))}>Cancelar</BotaoConfirmar>
          </span>
        </section>
      )}

      {pix && (
        <section className="planos-pix pilha">
          <h2>Pix · {pix.item.nome} · {textoPreco(Number(pix.item.preco))}</h2>
          <figure className="qr-pix">
            <img src={`data:image/png;base64,${pix.qr_code_base64}`} alt="QR code do Pix" width={240} height={240} />
            <figcaption className="pequeno muito-fraco">Vale por 24 horas.</figcaption>
          </figure>
          <button type="button" className="botao largo" onClick={copiar}>{copiado ? 'Código copiado ✓' : 'Copiar código Pix'}</button>
          <div className="linha-acoes">
            <button type="button" className="botao secundario" disabled={acao.enviando} onClick={() => conferir(pix.compra_id)}>Já paguei</button>
            <button type="button" className="link-botao" onClick={() => setPix(null)}>Fechar</button>
          </div>
        </section>
      )}

      {/* Três prateleiras, nas abas placar do app */}
      <div className="rk-abas lj-abas" role="tablist" aria-label="Categorias da loja">
        {CATEGORIAS_LOJA.map((c) => (
          <button key={c} type="button" role="tab" aria-selected={categoria === c} aria-pressed={categoria === c}
            onClick={() => { setCategoria(c); setSelecionado(null); }}>
            <span className="aba">{NOME_CATEGORIA[c]}<small>{contagem(c)} {contagem(c) === 1 ? 'item' : 'itens'}</small></span>
          </button>
        ))}
      </div>

      {lista.length === 0 ? <p className="fraco">Em breve.</p> : (
        <ul className="lj-grade">
          {lista.map((i) => {
            const meu = tenho.has(i.id);
            return (
              <li key={i.id}>
                <button type="button" className={`lj-item${selecionado === i.id ? ' ativo' : ''}`} aria-pressed={selecionado === i.id} onClick={() => provar(i)}>
                  <span className={`lj-amostra cat-${categoriaDoItem(i)}`} style={{ background: AMOSTRA_ITEM[i.id] }} aria-hidden />
                  <b>{i.nome}</b>
                  <span className={`lj-preco${meu ? ' meu' : ''}`}>{meu ? (emUso(i) ? 'Em uso' : 'Seu') : textoPreco(Number(i.preco))}</span>
                  {!i.ativo && <span className="lj-preco">Desligado</span>}
                </button>
              </li>
            );
          })}
        </ul>
      )}

      {/* O que fazer com o item escolhido: uma barra só, em vez de botões em cada item */}
      {item && (
        <div className="lj-acao caixa">
          <b>{item.nome}</b>
          <span className="linha-acoes">
            {tenho.has(item.id) ? (
              emUso(item)
                ? <button type="button" className="botao secundario" disabled={acao.enviando} onClick={() => usar(item, false)}>Tirar da carta</button>
                : <button type="button" className="botao" disabled={acao.enviando} onClick={() => usar(item, true)}>Usar na carta</button>
            ) : (
              <>
                <button type="button" className="botao" disabled={bloqueado(item)} onClick={() => pagarPix(item)}>Pix · {textoPreco(Number(item.preco))}</button>
                <button type="button" className="botao secundario" disabled={bloqueado(item)} onClick={() => pagarCartao(item)}>Cartão</button>
              </>
            )}
          </span>
        </div>
      )}
    </div>
  );
}
