import { Link, Navigate, useParams } from 'react-router-dom';
import { usePodeComparar, usePodePagar, useSessao, useVerPi, useVerSelos } from '../lib/sessao';
import { useDados } from '../lib/usarDados';
import { carregarComparacao } from '../lib/indicadores';
import { compararIndicadores, placarDe, resumoDeTitulos, textoEmpates, totalDeTitulos, type LadoComparado } from '../lib/comparar';
import { NOME_DIVISAO } from '../lib/lideres';
import { nomeDoNivel } from '../lib/selos';
import { formatarPI } from '../lib/formato';
import { Avatar } from '../componentes/Avatar';
import { SeloRaposa } from '../componentes/SeloRaposa';
import { Carregando, Erro } from '../componentes/comuns';

function Lado({ p, eu }: { p: LadoComparado; eu?: boolean }) {
  return (
    <div className={`cmp-piloto ${eu ? 'eu' : 'ele'}`}>
      <Avatar caminho={p.avatar_caminho} nome={p.psn_id} tamanho={68} />
      <Link to={`/piloto/${p.id}`}>{p.psn_id}</Link>
      <small>{[eu && 'você', p.divisao && NOME_DIVISAO[p.divisao]].filter(Boolean).join(' · ') || 'sem divisão'}</small>
    </div>
  );
}

/**
 * Comparar (seção 40.6): os indicadores de dois pilotos lado a lado, quem está na frente
 * em cada um, o placar, o PI e os títulos. É do plano Piloto Elite (o banco confere).
 */
export function Comparar() {
  const { id = '' } = useParams();
  const { piloto: eu, parametros } = useSessao();
  const verSelos = useVerSelos();
  const verPi = useVerPi();
  const podeComparar = usePodeComparar();
  const podePagar = usePodePagar();
  const { dados: c, erro, carregando } = useDados(
    () => (podeComparar && id && id !== eu?.id ? carregarComparacao(id) : Promise.resolve(null)), [id, podeComparar, eu?.id]);

  if (!verSelos || !id || id === eu?.id) return <Navigate to={id ? `/piloto/${id}` : '/'} replace />;

  const cabeca = (
    <div className="cmp-cab">
      <Link to={`/piloto/${id}`} className="link-botao">‹ Voltar ao perfil</Link>
      <div className="cmp-titulo"><h1>Comparar</h1><span className="cmp-elite">Elite</span></div>
    </div>
  );

  if (!podeComparar) {
    return (
      <div className="pilha">
        {cabeca}
        <div className="cmp-trava">
          <SeloRaposa simbolo="vencedor" nivel={2} tamanho={72} />
          <strong>A comparação lado a lado é do plano Piloto Elite</strong>
          <p className="fraco">Ver os indicadores e as insígnias de qualquer piloto continua grátis, no perfil dele.</p>
          {podePagar && <Link to="/planos" className="botao">Ver os planos</Link>}
        </div>
      </div>
    );
  }
  if (carregando && !c) return <Carregando />;
  if (erro) return <div className="pilha">{cabeca}<Erro>{erro}</Erro></div>;
  if (!c) return <div className="pilha">{cabeca}<Erro>Não deu para comparar com este piloto.</Erro></div>;

  const linhas = compararIndicadores(c.eu.indicadores, c.ele.indicadores, parametros.selos);
  const placar = placarDe(linhas);
  const titulosEu = totalDeTitulos(c.eu);
  const titulosEle = totalDeTitulos(c.ele);
  const resumo = resumoDeTitulos(c.eu, c.ele);

  return (
    <div className="pilha cmp">
      {cabeca}

      <section className="cmp-pilotos" aria-label="Pilotos">
        <Lado p={c.eu} eu />
        <span className="cmp-x" aria-hidden>×</span>
        <Lado p={c.ele} />
      </section>

      <section className="cmp-placar" aria-label="Placar">
        <div className="cmp-placar-linha">
          <b className="eu">{placar.eu}</b>
          <span>indicadores na frente<br />{textoEmpates(placar.empates)}</span>
          <b className="ele">{placar.ele}</b>
        </div>
        <div className="cmp-barra" role="img" aria-label={`Você ${placar.eu}, ${c.ele.psn_id} ${placar.ele}`}>
          <i className="eu" style={{ flexGrow: placar.eu }} />
          <i className="ele" style={{ flexGrow: placar.ele }} />
        </div>
      </section>

      <ul className="cmp-linhas" aria-label="Indicadores lado a lado">
        {linhas.map((l) => (
          <li key={l.selo}>
            <div className="cmp-linha">
              <span className={`cmp-lado eu${l.frente === 'eu' ? ' frente' : ''}`}>
                <b>{l.eu.valor}</b><small className={`nv${l.eu.nivel}`}>{nomeDoNivel(l.eu.nivel)}</small>
              </span>
              <span className="cmp-meio">
                <SeloRaposa simbolo={l.selo} nivel={Math.max(l.eu.nivel, l.ele.nivel) as -1 | 0 | 1 | 2 | 3} tamanho={30} />
                <small>{l.nome}</small>
              </span>
              <span className={`cmp-lado ele${l.frente === 'ele' ? ' frente' : ''}`}>
                <small className={`nv${l.ele.nivel}`}>{nomeDoNivel(l.ele.nivel)}</small><b>{l.ele.valor}</b>
              </span>
            </div>
            <div className="cmp-barra fina" aria-hidden>
              <i className={`eu${l.frente === 'ele' ? ' atras' : ''}`} style={{ flexGrow: Math.max(0.06, l.fatiaEu) }} />
              <i className={`ele${l.frente === 'eu' ? ' atras' : ''}`} style={{ flexGrow: Math.max(0.06, 1 - l.fatiaEu) }} />
            </div>
          </li>
        ))}
      </ul>

      <section className="cmp-rodape" aria-label="PI e títulos">
        {verPi && (
          <div>
            <small>PI</small>
            <div className="cmp-par">
              <b className={c.eu.pi >= c.ele.pi ? 'eu frente' : 'eu'}>{formatarPI(c.eu.pi)}</b>
              <b className={c.ele.pi > c.eu.pi ? 'ele frente' : 'ele'}>{formatarPI(c.ele.pi)}</b>
            </div>
            <span>{c.eu.posicao ? `${c.eu.posicao}º` : 'fora'} × {c.ele.posicao ? `${c.ele.posicao}º` : 'fora'} no ranking</span>
          </div>
        )}
        <div>
          <small>Títulos</small>
          <div className="cmp-par">
            <b className={titulosEu >= titulosEle && titulosEu > 0 ? 'eu frente' : 'eu'}>{titulosEu}</b>
            <b className={titulosEle > titulosEu ? 'ele frente' : 'ele'}>{titulosEle}</b>
          </div>
          <span>{resumo || 'Nenhum dos dois tem título ainda'}</span>
        </div>
      </section>
    </div>
  );
}
