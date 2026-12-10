import type { ReactNode } from 'react';
import { pneusDoLobby } from '../lib/formato';
import { climaCurto, linhasDePneus, nivelMultiplicador } from '../lib/configuracaoVisual';
import { BlocoIcone, CartaoPneus, ICONES, Medidor, TrilhaCorrida } from './ConfiguracaoVisual';
import { creditoFoto, fotoDaPista } from '../lib/pistas';
import { CLASSES, type LobbyStatus } from '../lib/tipos';
import { especificacoesF1, jogoDo, textoPerformance } from '../lib/f1';
import { sessoesAcc } from '../lib/acc';
import { itensCarroLivre } from '../lib/carros';

/** Acima disto, a lista de carros permitidos fica recolhida. */
const CARROS_ABERTOS = 6;

function listaDeCarros(carros: string[]): ReactNode {
  return carros.length > CARROS_ABERTOS ? (
    <details className="ld-carros">
      <summary>{carros.length} carros</summary>
      <ul>{carros.map((c) => <li key={c}>{c}</li>)}</ul>
    </details>
  ) : <ul className="ld-carros-lista">{carros.map((c) => <li key={c}>{c}</li>)}</ul>;
}

/**
 * Aba "Configuração" da página do lobby (seção 52): as regras do host num cartão amarelo e,
 * embaixo, a configuração em blocos de 2 colunas. O que não foi informado não aparece.
 */
export function ConfiguracaoLobby({ lobby }: { lobby: LobbyStatus }) {
  const cfg = lobby.configuracoes ?? {};
  const regrasHost = cfg.regras_host ?? [];
  const competitiva = lobby.tipo === 'competitiva';
  const linhasPneus = linhasDePneus(cfg.pneus_permitidos ?? [], cfg.pneus_obrigatorios ?? [], competitiva);
  const pneusTexto = linhasPneus.length ? null : pneusDoLobby(cfg, { competitiva });
  const carros = cfg.carros_permitidos ?? [];
  const foto = fotoDaPista(lobby.pista);
  const f1 = jogoDo(lobby) === 'f1';
  const acc = jogoDo(lobby) === 'acc';

  const blocos: { rotulo: string; valor: ReactNode; largo?: boolean }[] = [];
  const bloco = (rotulo: string, valor: ReactNode | null | undefined, largo?: boolean) => {
    if (valor !== null && valor !== undefined && valor !== '') blocos.push({ rotulo, valor, largo });
  };
  if (f1) {
    // Lobby de F1 (seção 62): carros, a configuração da sala e as equipes.
    const espec = especificacoesF1(cfg);
    bloco('Carros', `${lobby.categoria ?? 'F1'} · ${textoPerformance(lobby.bop)}`);
    for (const [rotulo, valor] of [...espec.principais, ...espec.outras]) bloco(rotulo, valor);
    if (carros.length) bloco(carros.length === 1 ? 'Equipe permitida' : 'Equipes permitidas', listaDeCarros(carros), true);
    bloco('Região', lobby.regiao);
  } else if (acc) {
    // Lobby de ACC (seção 71): classe, as sessões em minutos e os carros.
    bloco('Classe', `${lobby.categoria ?? 'GT3'} · BoP do jogo`);
    for (const [rotulo, valor] of sessoesAcc(cfg)) bloco(rotulo, valor);
    if (carros.length) bloco(carros.length === 1 ? 'Carro permitido' : 'Carros permitidos', listaDeCarros(carros), true);
    bloco('Região', lobby.regiao);
  } else {
    // GT7 (seção 52.1a): corrida, pneus, medidores e ícones desenhados; o resto em blocos.
    bloco('Pneus', pneusTexto, true);
    bloco('PP máximo', cfg.pp_maximo ? `${cfg.pp_maximo} (acima dá DSQ)` : null);
    if (carros.length) {
      bloco(carros.length === 1 ? 'Carro permitido' : 'Carros permitidos', listaDeCarros(carros), true);
    }
    // Multiclasse (seção 55.4): modelos de cada classe; a classe sem lista vale com qualquer carro dela.
    if (cfg.multiclasse && cfg.carros_por_classe) {
      for (const c of CLASSES) {
        const lista = cfg.carros_por_classe[c];
        bloco(`Carros ${c}`, lista?.length ? listaDeCarros(lista) : c === 'Gr.1' ? 'Qualquer um (menos os VGT)' : 'Qualquer um', true);
      }
    }
    if (!linhasPneus.length) bloco('Trocar de composto', cfg.troca_composto == null ? null : cfg.troca_composto ? 'Sim' : 'Não');
    bloco('Fast lobby', cfg.fast_lobby ? 'Quem entra já fica confirmado' : null);
    bloco('Multiclasse', cfg.multiclasse ? `${Math.floor(lobby.vagas / 2)} Gr.3 + ${Math.floor(lobby.vagas / 2)} Gr.1` : null);
  }

  // Peças visuais do GT7 (seção 52.1a).
  const gt7 = !f1 && !acc;
  const paradasTexto = cfg.paradas == null ? null : cfg.paradas === 0 ? 'Sem parada obrigatória'
    : `${cfg.paradas} ${cfg.paradas === 1 ? 'parada obrigatória' : 'paradas obrigatórias'}`;
  const temCorrida = gt7 && !!(cfg.qualificacao_min || cfg.voltas || cfg.minutos || cfg.paradas != null);
  const medidores: ReactNode[] = [];
  const icones: ReactNode[] = [];
  if (gt7) {
    if (cfg.desgaste) {
      medidores.push(<Medidor key="d" tipo="desgaste" rotulo="Desgaste" icone={ICONES.desgaste} cor="var(--amarelo)"
        nivel={nivelMultiplicador(cfg.desgaste)} texto={cfg.desgaste} />);
    }
    if (cfg.combustivel) {
      medidores.push(<Medidor key="c" tipo="combustivel" rotulo="Combustível" icone={ICONES.gota} cor="var(--azul-comb)"
        nivel={nivelMultiplicador(cfg.combustivel)} texto={cfg.combustivel} extra={cfg.reabastecimento} />);
    } else if (cfg.reabastecimento) {
      icones.push(<BlocoIcone key="r" icone={ICONES.bomba} cor="var(--azul-comb)" rotulo="Reabast." valor={cfg.reabastecimento} />);
    }
    if (cfg.clima) {
      icones.push(<BlocoIcone key="cl" icone={/chuva/i.test(cfg.clima) ? ICONES.gota : /vari/i.test(cfg.clima) ? ICONES.nuvem : ICONES.sol}
        cor={/chuva/i.test(cfg.clima) ? 'var(--azul-comb)' : /vari/i.test(cfg.clima) ? 'var(--creme-2)' : 'var(--amarelo)'}
        rotulo="Clima" valor={climaCurto(cfg.clima)} />);
    }
    if (cfg.dano) icones.push(<BlocoIcone key="da" icone={ICONES.dano} cor="var(--vermelho)" rotulo="Dano" valor={cfg.dano} apagado={cfg.dano === 'Nenhum'} />);
    if (cfg.ultrapassagem) icones.push(<BlocoIcone key="u" icone={ICONES.vacuo} cor="var(--roxo)" rotulo="Ultrap." valor={cfg.ultrapassagem} />);
    if (cfg.fantasma != null) icones.push(<BlocoIcone key="f" icone={ICONES.fantasma} cor="var(--creme-2)" rotulo="Fantasma" valor={cfg.fantasma ? 'Sim' : 'Não'} apagado={!cfg.fantasma} />);
    if (cfg.grid_invertido != null) icones.push(<BlocoIcone key="g" icone={ICONES.grid} cor={cfg.grid_invertido ? 'var(--laranja)' : 'var(--creme-2)'} rotulo="Grid" valor={cfg.grid_invertido ? 'Invertido' : 'Normal'} />);
    if (lobby.regiao) icones.push(<BlocoIcone key="re" icone={ICONES.globo} cor="var(--verde)" rotulo="Região" valor={lobby.regiao} />);
  }

  return (
    <div className="ld-config">
      {regrasHost.length > 0 && (
        <div className="ld-regras" id="ld-regras" role="note" tabIndex={-1}>
          <small>⚠ {regrasHost.length > 1 ? `Regras do host · ${regrasHost.length}` : 'Regra do host'}</small>
          <ul>{regrasHost.map((r) => <li key={r}>{r}</li>)}</ul>
          <p>{f1 || acc ? 'Combine com o host o que acontece com quem quebrar uma regra.' : 'Quebrar uma regra do host pode dar DSQ.'}</p>
        </div>
      )}
      {cfg.carro_livre && !f1 && !acc && (
        <div className="ld-limites" id="ld-limites" role="note" tabIndex={-1}>
          <small>🏁 Carro livre · limites do carro</small>
          <dl>
            {itensCarroLivre(cfg.carro_livre).map(([rotulo, valor]) => (
              <div key={rotulo}><dt>{rotulo}</dt><dd>{valor}</dd></div>
            ))}
          </dl>
          {(cfg.carro_livre.sugestoes?.length ?? 0) > 0 && (
            <div className="ld-limites-sug">
              <small>Sugestões do host</small>
              <ul>{cfg.carro_livre.sugestoes!.map((c) => <li key={c}>{c}</li>)}</ul>
            </div>
          )}
          <p>BoP ligado · fora dos limites, DSQ</p>
        </div>
      )}
      {gt7 && (temCorrida || linhasPneus.length > 0 || medidores.length > 0 || icones.length > 0) && (
        <div className="ld-visual">
          {temCorrida && (
            <TrilhaCorrida
              qualificacaoMin={cfg.qualificacao_min}
              duracao={cfg.voltas ? { numero: cfg.voltas, unidade: 'VOLTAS' } : cfg.minutos ? { numero: cfg.minutos, unidade: 'MIN' } : null}
              paradas={cfg.paradas}
              paradasTexto={paradasTexto} />
          )}
          {linhasPneus.length > 0 && <CartaoPneus linhas={linhasPneus} trocaComposto={cfg.troca_composto} />}
          {medidores.length > 0 && <div className="ld-medidores">{medidores}</div>}
          {icones.length > 0 && <div className="ld-icones">{icones}</div>}
        </div>
      )}
      {blocos.length > 0 ? (
        <dl className="ld-specs">
          {blocos.map((b) => (
            <div key={b.rotulo} className={b.largo ? 'ld-spec largo' : 'ld-spec'}>
              <dt>{b.rotulo}</dt>
              <dd>{b.valor}</dd>
            </div>
          ))}
        </dl>
      ) : !gt7 || !(temCorrida || linhasPneus.length || medidores.length || icones.length)
        ? <p className="fraco">O host não informou a configuração da corrida.</p> : null}
      <p className="ld-credito">
        {gt7 && !linhasPneus.length && 'Intermediário e chuva forte sempre liberados.'}
        {foto && <>{gt7 && !linhasPneus.length && <br />}Foto da pista: {creditoFoto(foto)}</>}
      </p>
    </div>
  );
}
