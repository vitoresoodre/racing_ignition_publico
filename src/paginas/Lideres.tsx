import { Link, Navigate } from 'react-router-dom';
import { useVerSelos } from '../lib/sessao';
import { useDados } from '../lib/usarDados';
import { carregarLideres } from '../lib/indicadores';
import { NOME_DIVISAO, quemMaisLiderou } from '../lib/lideres';
import { Avatar } from '../componentes/Avatar';
import { TurnoNoHall } from '../componentes/Lideres';
import { Carregando, Erro, Vazio } from '../componentes/comuns';

/**
 * Hall dos líderes (seção 40.8): quem mais fechou turno como Top 1 e os líderes de cada
 * turno encerrado, do mais novo para o mais antigo.
 */
export function Lideres() {
  const verSelos = useVerSelos();
  const { dados: turnos, erro, carregando } = useDados(carregarLideres, []);

  if (!verSelos) return <Navigate to="/ranking" replace />;
  if (carregando && !turnos) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;

  const maiores = quemMaisLiderou(turnos ?? []);
  const n = turnos?.length ?? 0;

  return (
    <div className="pilha">
      <div className="cabeca-foco">
        <Link to="/ranking" className="link-botao">‹ Voltar ao ranking</Link>
        <h1>Hall dos líderes</h1>
        <p className="fraco pequeno">{n === 0 ? 'Nenhum turno encerrado ainda' : n === 1 ? '1 turno encerrado' : `${n} turnos encerrados`}</p>
      </div>

      {n === 0 ? (
        <Vazio>Os líderes aparecem aqui quando o primeiro turno fechar: o Top 1 de cada divisão e quem mais subiu no ranking.</Vazio>
      ) : (
        <>
          <section className="secao">
            <h2>Quem mais liderou</h2>
            <ol className="hall-maiores">
              {maiores.map((m, i) => (
                <li key={m.pilotoId}>
                  <span className="hall-pos">{i + 1}º</span>
                  <Avatar caminho={m.avatarCaminho} nome={m.psnId} tamanho={34} />
                  <span className="lider-quem">
                    <Link to={`/piloto/${m.pilotoId}`}>{m.psnId}</Link>
                    <span className="hall-chips">
                      {m.porDivisao.map((d) => <span key={d.divisao} className={`hall-chip fundo-${d.divisao}`}>{NOME_DIVISAO[d.divisao]} ×{d.vezes}</span>)}
                    </span>
                  </span>
                  <span className="lider-valor"><b>{m.total}×</b><small>Top 1</small></span>
                </li>
              ))}
            </ol>
          </section>

          <section className="secao">
            <h2>Por turno</h2>
            <ul className="hall-turnos">
              {turnos!.map((t) => <TurnoNoHall key={t.numero} turno={t} turnos={turnos!} />)}
            </ul>
          </section>
        </>
      )}
    </div>
  );
}
