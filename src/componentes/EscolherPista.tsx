import { useEffect, useRef, useState, type TouchEvent } from 'react';
import {
  buscarPistas, escolhaDoNome, nomeCurtoDaEscolha, nomeDaEscolha, temEscolha, temVariosTracados,
  type JogoPista, type PistaCatalogo,
} from '../lib/catalogoPistas';
import { nomeCurtoDaPista } from '../lib/pistas';
import { TRACADOS } from '../lib/tracados';
import { PADRAO, TracadoPista } from './TracadoPista';

/**
 * Campo Pista do Criar lobby (seção 66): um botão que abre a folha com a lista de pistas; na pista
 * com mais de um traçado (ou com sentido reverso), uma segunda tela com o desenho de cada traçado e
 * a chavinha "Sentido reverso". "Outra pista" no fim da lista deixa digitar o nome.
 */
export function EscolherPista({ id, jogo, valor, onEscolher, rapidas = [], rotulo = 'Escolher pista' }: {
  id: string; jogo: JogoPista; valor: string; onEscolher: (nome: string) => void;
  /** Atalhos embaixo do botão e no topo da lista (nomes gravados). */
  rapidas?: string[]; rotulo?: string;
}) {
  const [aberta, setAberta] = useState(false);
  const escolhido = valor.trim();
  return (
    <>
      <button type="button" id={id} className={`ep-campo${escolhido ? '' : ' vazio'}`} onClick={() => setAberta(true)}
        aria-haspopup="dialog">
        {escolhido ? <TracadoPista pista={escolhido} tamanho={34} /> : <span className="ep-mais" aria-hidden>+</span>}
        <span className="ep-texto">
          <b>{escolhido ? nomeCurtoDaPista(escolhido) : rotulo}</b>
          {escolhido && <small>{escolhaDoNome(escolhido, jogo) ? 'Toque para trocar' : 'Outra pista · toque para trocar'}</small>}
        </span>
        <span className="ep-seta" aria-hidden>›</span>
      </button>
      {rapidas.length > 0 && (
        <div className="cl-chips" role="group" aria-label="Pistas mais usadas">
          {rapidas.map((p) => (
            <button key={p} type="button" className="cl-chip pequeno" aria-pressed={escolhido === p} onClick={() => onEscolher(p)}>
              {nomeCurtoDaPista(p)}
            </button>
          ))}
        </div>
      )}
      {aberta && (
        <FolhaPistas jogo={jogo} valor={escolhido} rapidas={rapidas}
          onEscolher={(nome) => { onEscolher(nome); setAberta(false); document.getElementById(id)?.focus(); }}
          onFechar={() => { setAberta(false); document.getElementById(id)?.focus(); }} />
      )}
    </>
  );
}

type Tela = { qual: 'lista' } | { qual: 'tracados'; pista: PistaCatalogo } | { qual: 'outra' };

function FolhaPistas({ jogo, valor, rapidas, onEscolher, onFechar }: {
  jogo: JogoPista; valor: string; rapidas: string[]; onEscolher: (nome: string) => void; onFechar: () => void;
}) {
  const atual = escolhaDoNome(valor, jogo);
  const [tela, setTela] = useState<Tela>({ qual: 'lista' });
  const [busca, setBusca] = useState('');
  const [reverso, setReverso] = useState(atual?.reverso ?? false);
  const [outra, setOutra] = useState(valor && !atual ? valor : '');
  const folha = useRef<HTMLElement>(null);
  const arrasto = useRef<number | null>(null);
  const fechar = useRef(onFechar);
  fechar.current = onFechar;

  // Esc fecha (na segunda tela, volta); o foco vai para a folha; a página atrás não rola.
  const telaRef = useRef(tela);
  telaRef.current = tela;
  useEffect(() => {
    const tecla = (e: KeyboardEvent) => {
      if (e.key !== 'Escape') return;
      if (telaRef.current.qual === 'lista') fechar.current(); else setTela({ qual: 'lista' });
    };
    window.addEventListener('keydown', tecla);
    folha.current?.focus();
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { window.removeEventListener('keydown', tecla); document.body.style.overflow = antes; };
  }, []);
  useEffect(() => { folha.current?.scrollTo({ top: 0 }); }, [tela]);

  const inicio = (e: TouchEvent) => { arrasto.current = e.touches[0].clientY; };
  const move = (e: TouchEvent) => {
    if (arrasto.current === null || !folha.current) return;
    folha.current.style.transform = `translateY(${Math.max(0, e.touches[0].clientY - arrasto.current)}px)`;
  };
  const solta = (e: TouchEvent) => {
    if (arrasto.current === null || !folha.current) return;
    const dy = e.changedTouches[0].clientY - arrasto.current;
    arrasto.current = null;
    folha.current.style.transform = '';
    if (dy > 90) onFechar();
  };

  const abrirPista = (pista: PistaCatalogo) => {
    if (!temEscolha(pista)) { onEscolher(nomeDaEscolha({ pista, tracado: pista.tracados[0], reverso: false })); return; }
    if (atual?.pista !== pista) setReverso(false);
    setTela({ qual: 'tracados', pista });
  };

  const lista = buscarPistas(jogo, busca);
  const titulo = tela.qual === 'tracados' ? tela.pista.curto : tela.qual === 'outra' ? 'Outra pista' : (jogo === 'f1' ? 'Circuito' : 'Pista');

  return (
    <>
      <div className="previa-fundo ep-fundo" onClick={onFechar} aria-hidden />
      <aside className="previa folha-pista" ref={folha} tabIndex={-1} role="dialog" aria-label={`Escolher ${jogo === 'f1' ? 'circuito' : 'pista'}`}>
        <div className="alca" onTouchStart={inicio} onTouchMove={move} onTouchEnd={solta} aria-hidden><i /></div>
        <button type="button" className="fechar" onClick={onFechar} aria-label="Fechar">✕</button>
        <div className="ep-topo">
          {tela.qual !== 'lista' && (
            <button type="button" className="link-botao ep-voltar" onClick={() => setTela({ qual: 'lista' })}>‹ Pistas</button>
          )}
          <h2>{titulo}</h2>
          {tela.qual === 'tracados' && <small className="fraco">{tela.pista.nome}</small>}
        </div>

        {tela.qual === 'lista' && (
          <>
            <input type="search" className="ep-busca" value={busca} onChange={(e) => setBusca(e.target.value)}
              placeholder="Buscar pista ou traçado" aria-label="Buscar pista ou traçado" />
            {!busca && rapidas.length > 0 && (
              <>
                <span className="rotulo-campo">Mais usadas</span>
                <div className="cl-chips">
                  {rapidas.map((p) => (
                    <button key={p} type="button" className="cl-chip pequeno" aria-pressed={valor === p} onClick={() => onEscolher(p)}>
                      {nomeCurtoDaPista(p)}
                    </button>
                  ))}
                </div>
              </>
            )}
            <ul className="ep-lista">
              {lista.map((p) => {
                const n = p.tracados.length;
                const temReverso = p.tracados.some((x) => x.reverso);
                const info = [n > 1 && `${n} traçados`, temReverso && (jogo === 'f1' ? 'invertida' : 'reverso')].filter(Boolean).join(' · ');
                return (
                  <li key={p.id}>
                    <button type="button" className={`ep-item${atual?.pista === p ? ' atual' : ''}`} onClick={() => abrirPista(p)}>
                      <Desenho chave={p.tracados[0].desenho} tamanho={40} />
                      <span className="ep-texto"><b>{p.curto}</b>{info && <small>{info}</small>}</span>
                      {temEscolha(p) && <span className="ep-seta" aria-hidden>›</span>}
                    </button>
                  </li>
                );
              })}
            </ul>
            {lista.length === 0 && <p className="fraco pequeno">Nenhuma pista com esse nome. Use "Outra pista" logo abaixo.</p>}
            <button type="button" className="ep-item ep-outra" onClick={() => setTela({ qual: 'outra' })}>
              <span className="ep-mais" aria-hidden>✎</span>
              <span className="ep-texto"><b>Outra pista</b><small>Não está na lista? Digite o nome</small></span>
              <span className="ep-seta" aria-hidden>›</span>
            </button>
          </>
        )}

        {tela.qual === 'tracados' && (
          <>
            {tela.pista.tracados.some((x) => x.reverso) && (
              <label className="ep-reverso">
                <span>
                  <b>{jogo === 'f1' ? 'Traçado invertido' : 'Sentido reverso'}</b>
                  <small>{jogo === 'f1' ? 'O circuito no sentido contrário, como no F1 25' : 'O mesmo traçado, no sentido contrário'}</small>
                </span>
                <input type="checkbox" role="switch" className="interruptor" checked={reverso} onChange={(e) => setReverso(e.target.checked)} />
              </label>
            )}
            <ul className={`ep-tracados${temVariosTracados(tela.pista) ? '' : ' um'}`}>
              {tela.pista.tracados.map((x) => {
                const escolha = { pista: tela.pista, tracado: x, reverso: reverso && !!x.reverso };
                const nome = nomeDaEscolha(escolha);
                const semReverso = reverso && !x.reverso;
                return (
                  <li key={x.id}>
                    <button type="button" className={`ep-tracado${valor === nome ? ' atual' : ''}`} onClick={() => onEscolher(nome)}>
                      <Desenho chave={x.desenho} tamanho={84} />
                      <b>{temVariosTracados(tela.pista) ? x.nome : nomeCurtoDaEscolha(escolha)}</b>
                      {semReverso && <small>Sem sentido reverso no jogo</small>}
                      {!x.desenho && <small className="muito-fraco">Desenho em breve</small>}
                    </button>
                  </li>
                );
              })}
            </ul>
          </>
        )}

        {tela.qual === 'outra' && (
          <form className="pilha" onSubmit={(e) => { e.preventDefault(); if (outra.trim()) onEscolher(outra.trim()); }}>
            <label className="campo">
              <span>Nome da pista</span>
              <input value={outra} onChange={(e) => setOutra(e.target.value)} maxLength={80} autoFocus
                placeholder="Como aparece no jogo, com o traçado" />
              <small>Use só para pista que não está na lista. Ela aparece com o desenho neutro.</small>
            </label>
            <button type="submit" className="botao" disabled={!outra.trim()}>Usar este nome</button>
          </form>
        )}
      </aside>
    </>
  );
}

/** O desenho de um traçado do catálogo (o neutro, tracejado, se ele ainda não tem). */
function Desenho({ chave, tamanho }: { chave: string | null; tamanho: number }) {
  const d = (chave && TRACADOS[chave]?.d) || null;
  return (
    <svg className={`tracado${d ? '' : ' padrao'}`} width={tamanho} height={tamanho} viewBox="0 0 100 100" aria-hidden>
      <path className="base" d={d ?? PADRAO} />
      <path className="linha" d={d ?? PADRAO} />
    </svg>
  );
}
