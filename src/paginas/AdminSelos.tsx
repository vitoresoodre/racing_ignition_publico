import { useState } from 'react';
import { Link } from 'react-router-dom';
import { supabase } from '../lib/supabase';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useDados } from '../lib/usarDados';
import {
  INFO_SELO, NIVEIS, SELOS, divisaoDoCampeao, indicadoresDe, nomeDoNivel, resumoDosNiveis,
  selosEmDestaque, textoFalta, unidadeDe, type Nivel,
} from '../lib/selos';
import { carregarIndicadores } from '../lib/indicadores';
import { SeloRaposa, type SimboloSelo } from '../componentes/SeloRaposa';
import { Carregando, Erro } from '../componentes/comuns';

const TITULOS: { simbolo: SimboloSelo; nome: string; descricao: string }[] = [
  { simbolo: 'campeao', nome: 'Campeão', descricao: 'Vence um campeonato do paddock' },
  { simbolo: 'ignicao', nome: 'Ignição', descricao: 'Fecha um turno no top 10%' },
  { simbolo: 'zebra', nome: 'Zebra', descricao: 'Vence com o menor PI do pódio' },
  { simbolo: 'progressao', nome: 'Maior progressão', descricao: 'Mais posições ganhas no turno' },
  { simbolo: 'evento', nome: 'Evento', descricao: 'Vence um evento' },
];

async function carregarPilotos() {
  const { data } = await supabase.from('piloto').select('id, psn_id').is('removido_em', null).order('psn_id');
  return (data ?? []) as { id: string; psn_id: string }[];
}

/**
 * Folha de insígnias ("selos" no código; seção 40; só o administrador): os 9 marcos nos 4 níveis, os títulos e a
 * conferência dos indicadores de qualquer piloto, antes de o módulo abrir para todos.
 */
export function AdminSelos() {
  const { piloto, parametros } = useSessao();
  const pilotos = useDados(carregarPilotos, []);
  const [escolhido, setEscolhido] = useState(piloto?.id ?? '');
  const indicadores = useDados(() => (escolhido ? carregarIndicadores(escolhido) : Promise.resolve(null)), [escolhido]);

  if (!ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;

  const lista = indicadores.dados ? indicadoresDe(indicadores.dados.marcos, parametros.selos) : [];
  const destaque = selosEmDestaque(lista);
  const titulos = indicadores.dados?.titulos;

  return (
    <div className="pilha selos-pagina">
      <div className="cabeca-foco">
        <Link to="/perfil/configuracoes" className="link-botao">‹ Voltar às configurações</Link>
        <h1>Insígnias</h1>
      </div>
      <p className="aviso-admin">
        {parametros.moduloSelos >= 1 ? 'Módulo das insígnias liberado para todos.' : 'Visível só para você: módulo das insígnias desligado (modulo_selos = 0).'}
      </p>

      <section className="secao">
        <h2>Conferir um piloto</h2>
        <label className="campo" style={{ maxWidth: 320 }}>
          <span>Piloto</span>
          <select value={escolhido} onChange={(e) => setEscolhido(e.target.value)}>
            {(pilotos.dados ?? []).map((p) => <option key={p.id} value={p.id}>{p.psn_id}</option>)}
          </select>
        </label>
        {indicadores.carregando && !indicadores.dados ? <Carregando /> : !indicadores.dados ? (
          <p className="fraco">Sem indicadores para este piloto.</p>
        ) : (
          <>
            <p className="pequeno fraco" style={{ marginTop: '.75rem' }}>
              {resumoDosNiveis(lista) || 'Ainda sem insígnia'}
              {destaque.length > 0 && ` · em destaque: ${destaque.map((i) => INFO_SELO[i.selo].nome).join(', ')}`}
            </p>
            <ul className="selos-grade">
              {lista.map((i) => (
                <li key={i.selo} className={i.nivel < 0 ? 'sem-selo' : undefined}>
                  <SeloRaposa simbolo={i.selo} nivel={i.nivel} tamanho={56} />
                  <span className="selo-numero"><b>{i.valor}</b> <small>{unidadeDe(i)}</small></span>
                  <strong>{INFO_SELO[i.selo].nome}</strong>
                  <small>{nomeDoNivel(i.nivel)} · {textoFalta(i)}</small>
                </li>
              ))}
            </ul>
            {titulos && (
              <p className="pequeno fraco">
                Títulos: Campeão {titulos.campeao.length}×
                {titulos.campeao.length > 0 && ` (${titulos.campeao.map((t) => [t.nome, divisaoDoCampeao(t)].filter(Boolean).join(' · ')).join('; ')})`}
                {' · '}Ignição {titulos.ignicao.length}× · Zebra {titulos.zebra}×
              </p>
            )}
          </>
        )}
      </section>

      <section className="secao">
        <h2>Folha de insígnias</h2>
        <p className="pequeno fraco">Deslize cada linha para ver os 4 níveis.</p>
        <ul className="selos-folha">
          {SELOS.map((selo) => (
            <li key={selo}>
              <div className="selos-folha-cab">
                <b>{INFO_SELO[selo].nome}</b>
                <small>{INFO_SELO[selo].descricao}</small>
              </div>
              {/* Carrossel: os níveis lado a lado, deslizando com o dedo (encaixa em cada selo). */}
              <ol className="selos-trilho" aria-label={`Níveis de ${INFO_SELO[selo].nome}`}>
                {parametros.selos[selo].map((marco, n) => (
                  <li key={n}>
                    <SeloRaposa simbolo={selo} nivel={n as Nivel} tamanho={76} />
                    <strong>{NIVEIS[n]}</strong>
                    <span>{marco}</span>
                  </li>
                ))}
              </ol>
            </li>
          ))}
        </ul>
      </section>

      <section className="secao">
        <h2>Títulos</h2>
        <ul className="selos-trilho selos-titulos" aria-label="Títulos">
          {TITULOS.map((t) => (
            <li key={t.simbolo}>
              <SeloRaposa simbolo={t.simbolo} titulo tamanho={84} />
              <strong>{t.nome}</strong>
              <small>{t.descricao}</small>
            </li>
          ))}
          {(['ignicao', 'combustao', 'chama', 'faisca'] as const).map((d) => (
            <li key={d}>
              <SeloRaposa top1={d} tamanho={84} />
              <strong>Top 1 da divisão</strong>
              <small>Fecha o turno como líder da divisão</small>
            </li>
          ))}
        </ul>
      </section>
    </div>
  );
}
