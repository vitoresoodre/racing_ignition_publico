import { useCallback, useEffect, useMemo, useState } from 'react';
import { Link, useParams, useSearchParams } from 'react-router-dom';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { formatarDataHora, tempoRelativo } from '../lib/formato';
import {
  FOTOS_MAX, NOME_MAX, apagarPintura, carregarExposicao, gravarVistos, lerVistos, ordemDoPiloto, prepararFotoPintura,
  salvarPintura, urlPintura, votarPintura, type DadosExposicao, type Pintura,
} from '../lib/pinturas';
import { BotaoConfirmar, Carregando, Erro, LinkPiloto, Vazio } from '../componentes/comuns';
import { PuxarParaAtualizar } from '../componentes/PuxarParaAtualizar';
import { StoriesPinturas } from '../componentes/StoriesPinturas';

/**
 * Exposição das pinturas do campeonato (seção 79), em stories: os círculos dos pilotos (anel colorido
 * = ainda não visto neste aparelho), "Ver as pinturas" e, para o inscrito, "Sua pintura" com o envio.
 * Votação aberta: ordem sorteada e fixa por piloto. Fechada: do 1º ao último, com os votos.
 * `?ver=1` (a chamada do Início) já abre os stories.
 */
export function ExposicaoPinturas() {
  const { id = '' } = useParams();
  const [busca, setBusca] = useSearchParams();
  const { piloto } = useSessao();
  const admin = ehAdministrador(piloto);
  const { dados: d, erro, carregando, recarregar } = useDados(() => carregarExposicao(id), [id]);
  const acao = useAcao();
  const [aberto, setAberto] = useState<number | null>(null);
  const [editando, setEditando] = useState(false);
  const [vistos, setVistos] = useState<Set<string>>(() => lerVistos(id));

  const lista = useMemo(() => {
    if (!d) return [];
    return d.fechou ? d.pinturas : ordemDoPiloto(d.pinturas, `${piloto?.id ?? ''}:${id}`);
  }, [d, piloto?.id, id]);

  // Vindo da chamada do Início: abre direto no primeiro ainda não visto.
  useEffect(() => {
    if (busca.get('ver') !== '1' || !lista.length) return;
    const k = lista.findIndex((p) => !vistos.has(p.piloto_id));
    setAberto(k < 0 ? 0 : k);
    setBusca((b) => { b.delete('ver'); return b; }, { replace: true });
  }, [busca, lista, vistos, setBusca]);

  const aoVer = useCallback((alvo: string) => {
    setVistos((v) => {
      if (v.has(alvo)) return v;
      const novo = new Set(v).add(alvo);
      gravarVistos(id, novo);
      return novo;
    });
  }, [id]);
  const fechar = useCallback(() => setAberto(null), []);

  if (carregando && !d) return <Carregando />;
  if (erro || !d) return <Erro>{erro ?? 'Exposição não encontrada.'}</Erro>;

  const minha = d.pinturas.find((p) => p.piloto_id === piloto?.id) ?? null;
  const vencedor = d.fechou ? d.pinturas.find((p) => p.posicao === 1 && (p.votos ?? 0) > 0) ?? null : null;
  const primeiroNaoVisto = Math.max(0, lista.findIndex((p) => !vistos.has(p.piloto_id)));
  const votar = (alvo: string | null) => acao.executar(async () => { await votarPintura(d.campeonato_id, alvo); await recarregar(true); });

  return (
    <>
      <PuxarParaAtualizar aoAtualizar={() => recarregar(true)} />
      <div className="expo-pagina">
        <header className="expo-topo">
          {d.paddock && <Link to={`/paddock/${d.paddock.id}?aba=campeonato`} className="fraco">‹ {d.paddock.nome}</Link>}
          <h1>Pinturas · {d.campeonato}</h1>
          <span className="linha-acoes">
            <span className="selo">{d.pinturas.length} {d.pinturas.length === 1 ? 'pintura' : 'pinturas'}</span>
            <span className={`selo${d.votacao_aberta ? ' expo-aberta' : ''}`}>
              {d.fechou ? 'Votação encerrada' : d.votacao_aberta ? `Votação até ${formatarDataHora(d.votacao_ate).toLowerCase()}`
                : `Votação abre ${tempoRelativo(d.votacao_de)}`}
            </span>
            {d.placar && d.total_votos != null && <span className="selo">{d.total_votos} votos{!d.fechou ? ' · só você vê' : ''}</span>}
          </span>
        </header>

        {acao.erro && <Erro>{acao.erro}</Erro>}

        {vencedor && (
          <section className="expo-vencedor">
            <span aria-hidden>🏆</span>
            <span><b><LinkPiloto id={vencedor.piloto_id} psn={vencedor.psn_id} /></b>
              <small>{vencedor.nome ? `${vencedor.nome} · ` : ''}{vencedor.votos} votos</small></span>
          </section>
        )}

        {lista.length === 0 ? <Vazio>Nenhuma pintura ainda.</Vazio> : (
          <>
            <div className="expo-aneis">
              {lista.map((p, k) => (
                <button key={p.piloto_id} type="button" className={`expo-anel${vistos.has(p.piloto_id) ? ' visto' : ''}`} onClick={() => setAberto(k)}>
                  <span><img src={urlPintura(p.fotos[0])} alt="" loading="lazy" /></span>
                  <small>{d.fechou ? `${p.posicao}º · ` : ''}{p.psn_id}</small>
                </button>
              ))}
            </div>
            <button type="button" className="botao largo" onClick={() => setAberto(d.fechou ? 0 : primeiroNaoVisto)}>
              ▶ {d.fechou ? 'Ver do 1º ao último' : 'Ver as pinturas'}
            </button>
          </>
        )}

        {d.inscrito && d.envio_aberto && (editando || !minha ? (
          <MinhaPintura d={d} minha={minha} pilotoId={piloto!.id} aoFechar={minha ? () => setEditando(false) : undefined}
            aoSalvar={async () => { await recarregar(true); setEditando(false); }} />
        ) : (
          <div className="expo-minha-linha">
            <img src={urlPintura(minha.fotos[0])} alt="" />
            <span><b>Sua pintura</b><small>{minha.nome ? `${minha.nome} · ` : ''}{minha.fotos.length} de {FOTOS_MAX} fotos</small></span>
            <button type="button" className="botao secundario" onClick={() => setEditando(true)}>Editar</button>
          </div>
        ))}
      </div>

      {aberto !== null && (
        <StoriesPinturas lista={lista} inicio={aberto} resultado={d.fechou} placar={d.placar} meuVoto={d.meu_voto}
          pilotoId={piloto?.id ?? null} votacaoAberta={d.votacao_aberta} enviando={acao.enviando}
          aoVotar={votar} aoVer={aoVer} aoFechar={fechar}
          aoTirar={admin ? (alvo) => acao.executar(async () => { await apagarPintura(d.campeonato_id, alvo); setAberto(null); await recarregar(true); }) : undefined} />
      )}
    </>
  );
}

/** Envio do inscrito: até 3 fotos (tira e põe), nome opcional, salvar e tirar da exposição. */
function MinhaPintura({ d, minha, pilotoId, aoSalvar, aoFechar }: {
  d: DadosExposicao; minha: Pintura | null; pilotoId: string; aoSalvar: () => Promise<void> | void; aoFechar?: () => void;
}) {
  const acao = useAcao();
  const [manter, setManter] = useState<string[]>(minha?.fotos ?? []);
  const [novas, setNovas] = useState<Blob[]>([]);
  const [nome, setNome] = useState(minha?.nome ?? '');
  const previas = useMemo(() => novas.map((b) => URL.createObjectURL(b)), [novas]);
  useEffect(() => () => previas.forEach((u) => URL.revokeObjectURL(u)), [previas]);

  const total = manter.length + novas.length;
  const mudou = !minha || novas.length > 0 || manter.length !== minha.fotos.length || nome.trim() !== (minha.nome ?? '');
  // Foto nova (ou a primeira exposição) pede a declaração de criação autoral.
  const precisaAutoral = !minha || novas.length > 0;
  const [autoral, setAutoral] = useState(false);

  const escolher = (arquivos: FileList | null) => {
    if (!arquivos?.length) return;
    const lista = Array.from(arquivos).slice(0, FOTOS_MAX - total);
    acao.executar(async () => {
      const prontas = await Promise.all(lista.map(prepararFotoPintura));
      setNovas((n) => [...n, ...prontas]);
    });
  };

  return (
    <section className="caixa pilha expo-minha">
      <span className="rotulo-linha">Sua pintura · envio até {formatarDataHora(d.envio_ate).toLowerCase()}</span>
      {acao.erro && <Erro>{acao.erro}</Erro>}
      <div className="expo-miniaturas">
        {manter.map((c) => (
          <span key={c} className="expo-mini">
            <img src={urlPintura(c)} alt="" />
            <button type="button" aria-label="Tirar foto" onClick={() => setManter((m) => m.filter((x) => x !== c))}>×</button>
          </span>
        ))}
        {previas.map((u, i) => (
          <span key={u} className="expo-mini">
            <img src={u} alt="" />
            <button type="button" aria-label="Tirar foto" onClick={() => setNovas((n) => n.filter((_, j) => j !== i))}>×</button>
          </span>
        ))}
        {total < FOTOS_MAX && (
          <label className="expo-mini expo-por">
            <input type="file" accept="image/*" multiple hidden onChange={(e) => { escolher(e.target.files); e.target.value = ''; }} />
            <span aria-hidden>＋</span><small>{total}/{FOTOS_MAX}</small>
          </label>
        )}
      </div>
      <label className="campo">
        <span>Nome da pintura (opcional)</span>
        <input type="text" maxLength={NOME_MAX} value={nome} onChange={(e) => setNome(e.target.value)} />
      </label>
      {precisaAutoral && (
        <label className="opcao">
          <input type="checkbox" checked={autoral} onChange={(e) => setAutoral(e.target.checked)} />
          {' '}Declaro que a pintura é criação minha, autoral, e não cópia de outro designer
        </label>
      )}
      <span className="linha-acoes">
        <button type="button" className="botao" disabled={acao.enviando || total === 0 || !mudou || (precisaAutoral && !autoral)}
          onClick={() => acao.executar(async () => {
            await salvarPintura(d.campeonato_id, pilotoId, manter, novas, nome, minha?.fotos ?? []);
            await aoSalvar();
          })}>
          {acao.enviando ? 'Enviando…' : minha ? 'Salvar' : 'Expor pintura'}
        </button>
        {aoFechar && <button type="button" className="botao secundario" disabled={acao.enviando} onClick={aoFechar}>Voltar</button>}
        {minha && (
          <BotaoConfirmar classe="botao secundario" confirmar="Tirar (os votos saem junto)"
            onConfirmar={() => acao.executar(async () => { await apagarPintura(d.campeonato_id); await aoSalvar(); })}>
            Tirar
          </BotaoConfirmar>
        )}
      </span>
    </section>
  );
}
