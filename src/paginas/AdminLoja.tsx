import { useState } from 'react';
import { Link } from 'react-router-dom';
import { dados, supabase } from '../lib/supabase';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { formatarDataHora } from '../lib/formato';
import { darItemLoja, itensComVisual, ordenarItens, salvarItemLoja, textoPreco, tirarItemLoja, type ItemLoja } from '../lib/loja';
import { BotaoConfirmar, Carregando, Erro } from '../componentes/comuns';

async function carregar() {
  const [itens, pilotos, vendas] = await Promise.all([
    supabase.from('loja_item').select('*'),
    supabase.from('piloto').select('id, psn_id').is('removido_em', null).order('psn_id'),
    supabase.from('loja_compra').select('id, item_id, piloto_id, meio, valor, status, criada_em').order('criada_em', { ascending: false }).limit(30),
  ]);
  return {
    itens: ordenarItens(itensComVisual(dados(itens) as ItemLoja[])),
    pilotos: dados(pilotos) as { id: string; psn_id: string }[],
    vendas: dados(vendas) as { id: string; item_id: string; piloto_id: string; meio: string; valor: number; status: string; criada_em: string }[],
  };
}

/** Loja da carta, lado do administrador (seção 73): liga, desliga e muda o preço; dá ou tira itens. */
export function AdminLoja() {
  const { piloto } = useSessao();
  const { dados: d, erro, carregando, recarregar } = useDados(carregar, []);
  const acao = useAcao();
  const [quem, setQuem] = useState('');
  const [item, setItem] = useState('');
  if (!ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;
  if (carregando && !d) return <Carregando />;
  if (erro || !d) return <Erro>{erro ?? 'Não foi possível carregar.'}</Erro>;

  const alvo = d.pilotos.find((p) => p.psn_id.toLowerCase() === quem.trim().toLowerCase()) ?? null;
  const psn = (id: string) => d.pilotos.find((p) => p.id === id)?.psn_id ?? '—';
  const nome = (id: string) => d.itens.find((i) => i.id === id)?.nome ?? id;
  const executar = async (fn: () => Promise<unknown>) => { if (await acao.executar(fn)) recarregar(true); };

  return (
    <div className="pilha">
      <h1>Loja da carta</h1>
      <p className="fraco">
        Os itens têm o visual no código; aqui você liga, desliga, muda o nome e o preço. Com <code>modulo_loja</code> = 0, só você vê a loja.{' '}
        <Link to="/loja">Abrir a Garagem (como o piloto vê)</Link>
      </p>
      {acao.erro && <Erro>{acao.erro}</Erro>}

      <ul className="lj-itens">
        {d.itens.map((i) => <ItemEditavel key={i.id} item={i} enviando={acao.enviando} onSalvar={(x) => executar(() => salvarItemLoja(x))} />)}
      </ul>

      <section className="caixa pilha">
        <h2>Dar ou tirar um item</h2>
        <div className="cl-duas">
          <label className="campo">
            <span>ID da PSN</span>
            <input list="lj-pilotos" value={quem} onChange={(e) => setQuem(e.target.value)} placeholder="Digite o ID" />
            <datalist id="lj-pilotos">{d.pilotos.map((p) => <option key={p.id} value={p.psn_id} />)}</datalist>
          </label>
          <label className="campo">
            <span>Item</span>
            <select value={item} onChange={(e) => setItem(e.target.value)}>
              <option value="">Escolha</option>
              {d.itens.map((i) => <option key={i.id} value={i.id}>{i.nome}</option>)}
            </select>
          </label>
        </div>
        <div className="linha-acoes">
          <button type="button" className="botao" disabled={!alvo || !item || acao.enviando}
            onClick={() => executar(() => darItemLoja(alvo!.id, item))}>Dar de presente</button>
          <BotaoConfirmar classe="link-botao" desabilitado={!alvo || !item || acao.enviando} confirmar="Tirar mesmo"
            onConfirmar={() => executar(() => tirarItemLoja(alvo!.id, item))}>Tirar da conta</BotaoConfirmar>
        </div>
        <small className="muito-fraco">Presente avisa o piloto (se ele já vê a loja). Tirar também tira da carta.</small>
      </section>

      <section className="caixa pilha">
        <h2>Últimos pedidos</h2>
        {d.vendas.length === 0 ? <p className="fraco">Nenhum pedido ainda.</p> : (
          <ul className="lista-membros">
            {d.vendas.map((v) => (
              <li key={v.id}>
                <span className="texto">
                  <b>{psn(v.piloto_id)} · {nome(v.item_id)}</b>
                  <small className="muito-fraco">{textoPreco(Number(v.valor))} · {v.meio === 'pix' ? 'Pix' : 'cartão'} · {v.status} · {formatarDataHora(v.criada_em).toLowerCase()}</small>
                </span>
              </li>
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}

function ItemEditavel({ item, enviando, onSalvar }: { item: ItemLoja; enviando: boolean; onSalvar: (i: ItemLoja) => void }) {
  const [x, setX] = useState(item);
  const mudou = JSON.stringify(x) !== JSON.stringify(item);
  return (
    <li className="caixa pilha">
      <span className="lj-cab">
        <b>{item.nome}</b>
        <span className="selo">{item.tipo === 'layout' ? 'Layout' : 'Animação'}</span>
        <span className={item.ativo ? 'selo papel' : 'selo'}>{item.ativo ? 'Na loja' : 'Desligado'}</span>
      </span>
      <div className="cl-duas">
        <label className="campo"><span>Nome</span><input value={x.nome} maxLength={40} onChange={(e) => setX({ ...x, nome: e.target.value })} /></label>
        <label className="campo">
          <span>Preço (R$)</span>
          <input type="number" inputMode="decimal" min={1} max={999} step={0.1} value={x.preco}
            onChange={(e) => setX({ ...x, preco: Number(e.target.value) })} />
        </label>
      </div>
      <label className="campo"><span>Descrição</span><input value={x.descricao} maxLength={200} onChange={(e) => setX({ ...x, descricao: e.target.value })} /></label>
      <div className="linha-acoes">
        <label className="opcao"><input type="checkbox" checked={x.ativo} onChange={(e) => setX({ ...x, ativo: e.target.checked })} /> Na loja</label>
        <label className="campo" style={{ maxWidth: '6rem' }}>
          <span>Ordem</span><input type="number" value={x.ordem} onChange={(e) => setX({ ...x, ordem: Number(e.target.value) })} />
        </label>
        <button type="button" className="botao" disabled={!mudou || enviando} onClick={() => onSalvar(x)}>Salvar</button>
      </div>
    </li>
  );
}
