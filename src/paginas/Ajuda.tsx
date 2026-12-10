import { useEffect, useMemo } from 'react';
import { Link, useSearchParams } from 'react-router-dom';
import { usePodeIncidente, usePodeLobbyEstruturado, usePodePagar, useSessao, useVerAgenda, useVerF1, useVerPi } from '../lib/sessao';
import { buscar, topicosVisiveis, type Pergunta } from '../lib/ajuda';
import { Icone, Vazio } from '../componentes/comuns';

/**
 * Ajuda (seção 56): busca por dúvida e tópicos com perguntas e respostas em lista.
 * O tópico aberto e a busca ficam no endereço (?t= e ?q=), para o Voltar do celular funcionar.
 */
export function Ajuda() {
  const { verPaddock } = useSessao();
  const verPi = useVerPi();
  const incidente = usePodeIncidente();
  const agenda = useVerAgenda();
  const estruturado = usePodeLobbyEstruturado();
  const planos = usePodePagar();
  const f1 = useVerF1();
  const [parametros, setParametros] = useSearchParams();
  const consulta = parametros.get('q') ?? '';
  const aberto = parametros.get('t');

  const topicos = useMemo(
    () => topicosVisiveis({ pi: verPi, paddock: verPaddock, incidente, agenda, estruturado, planos, f1 }),
    [verPi, verPaddock, incidente, agenda, estruturado, planos, f1],
  );
  const achados = useMemo(() => buscar(topicos, consulta), [topicos, consulta]);
  const topico = topicos.find((t) => t.id === aberto) ?? null;

  useEffect(() => { window.scrollTo(0, 0); }, [aberto]);

  const digitar = (texto: string) => setParametros(texto ? { q: texto } : {}, { replace: true });

  if (topico) {
    return (
      <div className="pilha aj">
        <div className="cabeca-foco">
          <Link to="/ajuda" className="link-botao">‹ Ajuda</Link>
          <h1>{topico.titulo}</h1>
          <p className="fraco">{topico.descricao}</p>
        </div>
        <ListaPerguntas perguntas={topico.perguntas} />
        <Contato />
      </div>
    );
  }

  return (
    <div className="pilha aj">
      <div className="cabeca-foco">
        <h1>Ajuda</h1>
        <p className="fraco">Procure a sua dúvida ou escolha um tópico.</p>
      </div>

      <label className="aj-busca">
        <Icone.Busca />
        <input type="search" value={consulta} onChange={(e) => digitar(e.target.value)}
          placeholder="Ex.: código da sala, DNS, contestar" aria-label="Procurar uma dúvida" enterKeyHint="search" />
      </label>

      {consulta.trim().length >= 2 ? (
        achados.length > 0
          ? <ListaPerguntas perguntas={achados.map((a) => a.pergunta)} topicos={achados.map((a) => a.topico.titulo)} />
          : <Vazio>Nada encontrado para "{consulta.trim()}". Tente outra palavra ou veja os tópicos.</Vazio>
      ) : (
        <div className="in-lista">
          {topicos.map((t) => (
            <Link key={t.id} to={`/ajuda?t=${t.id}`} className="in-item">
              <span className="in-icone aj-icone" aria-hidden>?</span>
              <span className="in-texto"><b>{t.titulo}</b><small>{t.descricao}</small></span>
              <span className="in-lado">{t.perguntas.length}</span>
              <span className="in-seta" aria-hidden>›</span>
            </Link>
          ))}
        </div>
      )}

      <Contato />
    </div>
  );
}

function ListaPerguntas({ perguntas, topicos }: { perguntas: Pergunta[]; topicos?: string[] }) {
  return (
    <div className="aj-lista">
      {perguntas.map((q, i) => (
        <details key={`${q.p}-${i}`} className="aj-item">
          <summary>
            <span>
              {topicos && <small className="aj-topico">{topicos[i]}</small>}
              {q.p}
            </span>
          </summary>
          {typeof q.r === 'string'
            ? <p>{q.r}</p>
            : <ul>{q.r.map((linha) => <li key={linha}>{linha}</li>)}</ul>}
        </details>
      ))}
    </div>
  );
}

function Contato() {
  return (
    <p className="pequeno fraco aj-contato">
      Não achou? Fale com a organização pelo Instagram{' '}
      <a href="https://www.instagram.com/racingignition/" target="_blank" rel="noopener">@racingignition</a>.
    </p>
  );
}
