import { useState } from 'react';
import { Link } from 'react-router-dom';
import { useSessao, useVerSelos, ehAdministrador } from '../lib/sessao';
import { useDados } from '../lib/usarDados';
import { carregarLideres } from '../lib/indicadores';
import {
  NOME_DIVISAO, cartaoVisivel, periodoDoTurno, textoPosicoes, vezesProgressao, vezesTop1,
  type LinhaLider, type TurnoComLideres,
} from '../lib/lideres';
import { formatarPI } from '../lib/formato';
import { SeloRaposa } from './SeloRaposa';

const nomeDe = (l: LinhaLider) => l.piloto?.psn_id ?? 'Piloto';

/** Botão que gera a imagem 1080 × 1350 do líder e abre o compartilhar do aparelho (seção 40.8). */
export function CompartilharLider({ lider, turno, turnos, classe = 'botao', children = 'Compartilhar' }: {
  lider: LinhaLider; turno: TurnoComLideres; turnos: TurnoComLideres[]; classe?: string; children?: React.ReactNode;
}) {
  const [gerando, setGerando] = useState(false);
  const [erro, setErro] = useState<string | null>(null);

  const compartilhar = async () => {
    setGerando(true);
    setErro(null);
    try {
      const { gerarImagemLider, compartilharImagem } = await import('../lib/imagemLider');
      const top1 = lider.tipo === 'top1' && lider.divisao;
      const blob = await gerarImagemLider({
        tipo: lider.tipo,
        divisao: lider.divisao,
        psnId: nomeDe(lider),
        turno: `Turno ${turno.numero} · ${periodoDoTurno(turno.inicio, turno.fim)}`,
        numeros: top1
          ? [
            [Math.round(lider.pi_fechamento).toLocaleString('pt-BR'), 'PI no fechamento'],
            [String(lider.corridas_turno), lider.corridas_turno === 1 ? 'corrida no turno' : 'corridas no turno'],
            [`${vezesTop1(turnos, lider.piloto_id, lider.divisao!, turno.numero)}×`, 'Top 1 da divisão'],
          ]
          : [
            [`+${lider.posicoes}`, lider.posicoes === 1 ? 'posição no ranking' : 'posições no ranking'],
            [`${lider.posicao_inicio}º → ${lider.posicao_fim}º`, 'do início ao fim'],
            [`${vezesProgressao(turnos, lider.piloto_id, turno.numero)}×`, 'maior progressão'],
          ],
      });
      const titulo = top1 ? `Top 1 da ${NOME_DIVISAO[lider.divisao!]}` : 'Maior progressão';
      await compartilharImagem(blob, `racing-ignition-turno-${turno.numero}.png`, `${titulo} no Turno ${turno.numero} do Racing Ignition`);
    } catch (e) {
      setErro(e instanceof Error ? e.message : 'Não deu para gerar a imagem.');
    } finally {
      setGerando(false);
    }
  };

  return (
    <>
      <button type="button" className={classe} disabled={gerando} onClick={() => void compartilhar()}>
        {gerando ? 'Gerando a imagem…' : children}
      </button>
      {erro && <small className="erro-campo" role="alert">{erro}</small>}
    </>
  );
}

/** Linha de um Top 1: a raposa na cor da divisão, o piloto e o PI do fechamento. */
function LinhaTop1({ l, meu }: { l: LinhaLider; meu: boolean }) {
  return (
    <li className={meu ? 'meu' : undefined}>
      <SeloRaposa top1={l.divisao!} tamanho={54} />
      <span className="lider-quem">
        <small className={`div-${l.divisao}`}>Top 1 da {NOME_DIVISAO[l.divisao!]}</small>
        <Link to={`/piloto/${l.piloto_id}`}>{nomeDe(l)}{meu && ' (você)'}</Link>
      </span>
      <span className="lider-valor"><b>{formatarPI(l.pi_fechamento)}</b><small>PI</small></span>
    </li>
  );
}

/**
 * Cartão "Líderes de cada divisão" (seção 40.8): fica no Início e no Ranking por
 * `lideres_cartao_dias` depois do fechamento do turno. Some sozinho depois disso, e não
 * aparece para quem ainda não enxerga os selos.
 */
export function CartaoLideres() {
  const { piloto, parametros } = useSessao();
  const verSelos = useVerSelos();
  const { dados: turnos } = useDados(() => (verSelos ? carregarLideres() : Promise.resolve([])), [verSelos]);

  const turno = turnos?.[0];
  if (!turno || turno.top1.length === 0 || !cartaoVisivel(turno.fechadoEm, parametros.lideresCartaoDias)) return null;
  const meus = [...turno.top1, ...(turno.progressao ? [turno.progressao] : [])].filter((l) => l.piloto_id === piloto?.id);
  const p = turno.progressao;

  return (
    <section className="lideres-cartao" aria-label="Líderes do turno">
      <div className="lideres-cab">
        <span className="lideres-sobre">Turno {turno.numero} encerrado</span>
        <h2>Líderes de cada divisão</h2>
        <small>
          {periodoDoTurno(turno.inicio, turno.fim)}
          {turno.rankingTotal !== null && ` · ${turno.rankingTotal} ${turno.rankingTotal === 1 ? 'piloto' : 'pilotos'} no ranking`}
        </small>
      </div>
      <ul className="lideres-lista">
        {turno.top1.map((l) => <LinhaTop1 key={l.divisao} l={l} meu={l.piloto_id === piloto?.id} />)}
      </ul>
      {p && (
        <div className={`lideres-progressao${p.piloto_id === piloto?.id ? ' meu' : ''}`}>
          <SeloRaposa simbolo="progressao" titulo tamanho={46} />
          <span className="lider-quem">
            <small>Maior progressão</small>
            <Link to={`/piloto/${p.piloto_id}`}>{nomeDe(p)}{p.piloto_id === piloto?.id && ' (você)'}</Link>
          </span>
          <span className="lider-valor"><b>+{p.posicoes}</b><small>{p.posicao_inicio}º → {p.posicao_fim}º</small></span>
        </div>
      )}
      <div className="lideres-acoes">
        <Link to="/lideres" className="botao secundario">Hall dos líderes</Link>
        {meus[0] && <CompartilharLider lider={meus[0]} turno={turno} turnos={turnos!} />}
      </div>
    </section>
  );
}

/** Um turno no Hall dos líderes: os Top 1 em grade e a maior progressão. */
export function TurnoNoHall({ turno, turnos }: { turno: TurnoComLideres; turnos: TurnoComLideres[] }) {
  const { piloto } = useSessao();
  const admin = ehAdministrador(piloto);
  const p = turno.progressao;
  const podeCompartilhar = (l: LinhaLider) => admin || l.piloto_id === piloto?.id;
  return (
    <li className="hall-turno">
      <div className="hall-turno-cab"><b>Turno {turno.numero}</b><small>{periodoDoTurno(turno.inicio, turno.fim)}</small></div>
      <ul className="hall-top1">
        {turno.top1.map((l) => (
          <li key={l.divisao}>
            <SeloRaposa top1={l.divisao!} tamanho={40} />
            <span className="lider-quem">
              <small className={`div-${l.divisao}`}>{NOME_DIVISAO[l.divisao!]}</small>
              <Link to={`/piloto/${l.piloto_id}`}>{nomeDe(l)}</Link>
              {podeCompartilhar(l) && <CompartilharLider lider={l} turno={turno} turnos={turnos} classe="link-botao">Compartilhar</CompartilharLider>}
            </span>
          </li>
        ))}
      </ul>
      {p && (
        <p className="hall-progressao">
          <span className="fraco">Maior progressão:</span>{' '}
          <Link to={`/piloto/${p.piloto_id}`}>{nomeDe(p)}</Link> · {textoPosicoes(p.posicoes ?? 0)}
          {podeCompartilhar(p) && <> · <CompartilharLider lider={p} turno={turno} turnos={turnos} classe="link-botao">Compartilhar</CompartilharLider></>}
        </p>
      )}
    </li>
  );
}
