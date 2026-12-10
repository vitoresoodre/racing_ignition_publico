import { useState } from 'react';
import { Link } from 'react-router-dom';
import {
  INFO_SELO, divisaoDoCampeao, nomeDoNivel, textoFalta, unidadeDe,
  type Indicador, type IndicadoresDoPerfil,
} from '../lib/selos';
import type { SeloEvento } from '../lib/eventos';
import { NOME_DIVISAO, textoPosicoes } from '../lib/lideres';
import type { Divisao } from '../lib/tipos';
import { SeloRaposa, type SimboloSelo } from './SeloRaposa';

/**
 * Aba Insígnias do perfil (seção 49): grade compacta de 3 colunas. A barrinha do próximo
 * nível só aparece com `comProgresso` (o dono do perfil e o administrador); o "Faltam N" no toque.
 */
export function GradeInsignias({ indicadores, comProgresso }: { indicadores: Indicador[]; comProgresso: boolean }) {
  const [aberta, setAberta] = useState<string | null>(null);
  return (
    <>
      <ul className="pf-insignias">
        {indicadores.map((i) => {
          const corpo = (
            <>
              <SeloRaposa simbolo={i.selo} nivel={i.nivel} tamanho={38} />
              <b>{i.valor}</b>
              <strong>{INFO_SELO[i.selo].nome}</strong>
              <small className="nivel-nome">{nomeDoNivel(i.nivel)}</small>
              {comProgresso && (
                <span className="pf-barra" aria-hidden><i style={{ width: `${Math.max(4, i.percentual)}%` }} /></span>
              )}
              {comProgresso && aberta === i.selo && <small className="pf-falta">{textoFalta(i)}</small>}
            </>
          );
          return (
            <li key={i.selo} className={`nv${i.nivel}`} title={`${INFO_SELO[i.selo].descricao} · ${i.valor} ${unidadeDe(i)}`}>
              {comProgresso ? (
                <button type="button" aria-expanded={aberta === i.selo} aria-label={`${INFO_SELO[i.selo].nome}: ${i.valor} ${unidadeDe(i)}, ${nomeDoNivel(i.nivel)}. ${textoFalta(i)}`}
                  onClick={() => setAberta(aberta === i.selo ? null : i.selo)}>{corpo}</button>
              ) : corpo}
            </li>
          );
        })}
      </ul>
      <p className="pf-rodape-aba">
        {comProgresso ? 'A barra mostra quanto falta para o próximo nível (toque para ver o número). ' : ''}Contam só competitivas.
      </p>
    </>
  );
}

/** Títulos conquistados, para a aba: uma linha da lista por título que o piloto já tem (o Top 1 conta por divisão). */
export function contarTitulos(titulos: IndicadoresDoPerfil['titulos'], eventos: SeloEvento[]): number {
  const linhas = [titulos.campeao.length, titulos.ignicao.length, (titulos.progressao ?? []).length, titulos.zebra, eventos.length];
  return linhas.filter((n) => n > 0).length + (titulos.top1 ?? []).filter((t) => t.turnos.length > 0).length;
}

function LinhaTitulo({ simbolo, top1, nome, vezes, children }: {
  simbolo?: SimboloSelo; top1?: Divisao; nome: string; vezes: number; children: React.ReactNode;
}) {
  return (
    <li className={vezes > 0 ? undefined : 'nao'}>
      {top1 ? <SeloRaposa top1={top1} tamanho={34} /> : <SeloRaposa simbolo={simbolo ?? 'campeao'} titulo tamanho={34} />}
      <span><strong>{nome}</strong><small>{children}</small></span>
      <b>{vezes > 0 ? `${vezes}×` : '—'}</b>
    </li>
  );
}

/** Aba Títulos do perfil (seção 49): lista; os que ainda não tem ficam apagados, com o jeito de conseguir. */
export function ListaTitulos({ titulos, eventos }: { titulos: IndicadoresDoPerfil['titulos']; eventos: SeloEvento[] }) {
  const [ultimo, ...outros] = titulos.campeao;
  const top1 = titulos.top1 ?? [];
  const progressao = titulos.progressao ?? [];
  const linhas = [
    { vezes: titulos.campeao.length, el: (
      <LinhaTitulo key="campeao" simbolo="campeao" nome="Campeão" vezes={titulos.campeao.length}>
        {ultimo
          ? <>{[ultimo.nome, ultimo.sigla, divisaoDoCampeao(ultimo)].filter(Boolean).join(' · ')}{outros.length > 0 && ` e mais ${outros.length}`}</>
          : 'Vencer um campeonato do paddock'}
      </LinhaTitulo>) },
    { vezes: titulos.ignicao.length, el: (
      <LinhaTitulo key="ignicao" simbolo="ignicao" nome="Ignição" vezes={titulos.ignicao.length}>
        {titulos.ignicao.length > 0
          ? `Top 10% no${titulos.ignicao.length > 1 ? 's turnos' : ' turno'} ${titulos.ignicao.join(', ')}`
          : 'Fechar um turno no top 10%'}
      </LinhaTitulo>) },
    ...(top1.length === 0
      ? [{ vezes: 0, el: <LinhaTitulo key="top1" top1="chama" nome="Top 1 da divisão" vezes={0}>Fechar um turno como líder da sua divisão</LinhaTitulo> }]
      : top1.map((t) => ({ vezes: t.turnos.length, el: (
        <LinhaTitulo key={`top1-${t.divisao}`} top1={t.divisao} nome={`Top 1 da ${NOME_DIVISAO[t.divisao]}`} vezes={t.turnos.length}>
          {t.turnos.length > 1 ? 'Turnos' : 'Turno'} {t.turnos.join(', ')}
        </LinhaTitulo>) }))),
    { vezes: progressao.length, el: (
      <LinhaTitulo key="progressao" simbolo="progressao" nome="Maior progressão" vezes={progressao.length}>
        {progressao[0]
          ? <>{textoPosicoes(progressao[0].posicoes)} no turno {progressao[0].turno} ({progressao[0].de}º → {progressao[0].para}º)</>
          : 'Ser quem mais sobe no ranking num turno'}
      </LinhaTitulo>) },
    { vezes: titulos.zebra, el: (
      <LinhaTitulo key="zebra" simbolo="zebra" nome="Zebra" vezes={titulos.zebra}>
        {titulos.zebra > 0 ? 'Venceu com o menor PI do pódio' : 'Vencer com o menor PI do pódio'}
      </LinhaTitulo>) },
    ...(eventos.length > 0 ? [{ vezes: eventos.length, el: (
      <LinhaTitulo key="evento" simbolo="evento" nome="Evento" vezes={eventos.length}>
        {eventos.map((s, n) => (
          <span key={s.evento_id}>{n > 0 && ' · '}<Link to={`/evento/${s.evento_id}`}>{s.evento?.nome ?? 'Evento'}</Link></span>
        ))}
      </LinhaTitulo>) }] : []),
  ];
  // Os conquistados primeiro; a ordem da seção 40.3 dentro de cada grupo.
  return <ul className="pf-titulos">{[...linhas.filter((l) => l.vezes > 0), ...linhas.filter((l) => l.vezes === 0)].map((l) => l.el)}</ul>;
}
