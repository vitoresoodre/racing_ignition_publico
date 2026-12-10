/** Tipos de usuário por plano (seção 29 da especificação). */
export type Plano = 'piloto' | 'plus' | 'elite' | 'lider' | 'lider_plus';

export const PLANOS: Plano[] = ['piloto', 'plus', 'elite', 'lider', 'lider_plus'];

/** Planos de líder (Líder do Paddock e Líder do Paddock Plus, seção 29.8): os dois dão o papel de líder. */
export function ehPlanoLider(plano: Plano): boolean {
  return plano === 'lider' || plano === 'lider_plus';
}

/** Elite e os planos de líder: prioridade, foto sem fundo, Comparar e multiclasse seguem juntos. */
export function ehEliteOuAcima(plano: Plano): boolean {
  return plano === 'elite' || ehPlanoLider(plano);
}

/** Plano que vale agora: vencido volta para Piloto (como `plano_vigente` no banco). */
export function planoVigente(p: { plano: Plano; plano_ate: string | null }): Plano {
  return p.plano_ate && new Date(p.plano_ate) < new Date() ? 'piloto' : p.plano;
}

/**
 * Material da carta fixado pelo administrador (seção 48.3a): só até o nível do plano do piloto
 * (Piloto < Plus < Elite < Líder), como `carta_material_permitido` no banco.
 */
export function materialPermitido(material: Plano, plano: Plano): boolean {
  return PLANOS.indexOf(material) <= PLANOS.indexOf(plano);
}

export const NOME_PLANO: Record<Plano, string> = {
  piloto: 'Piloto',
  plus: 'Piloto Plus',
  elite: 'Piloto Elite',
  lider: 'Líder do Paddock',
  lider_plus: 'Líder do Paddock Plus',
};

/** Elite e Líder com o plano em dia passam na frente na fila do comissário (seção 29.2c). */
export function temPrioridadeNaFila(piloto: { plano?: Plano; plano_ate?: string | null }): boolean {
  if (!piloto.plano) return false;
  const plano = planoVigente({ plano: piloto.plano, plano_ate: piloto.plano_ate ?? null });
  return ehEliteOuAcima(plano);
}

/**
 * Fila do comissário (seção 29.2c; item 4 da fila dos planos): contestação de Piloto Elite e de
 * Líder do Paddock vem primeiro; dentro de cada grupo, a mais antiga primeiro. Plano vencido conta
 * como Piloto. Sem prioridade (cotas desligadas), só pela data.
 */
export function ordenarFilaComissario<T extends { criada_em: string; piloto: { plano?: Plano; plano_ate?: string | null } }>(
  lista: T[], comPrioridade: boolean,
): T[] {
  const prioridade = (c: T) => (comPrioridade && temPrioridadeNaFila(c.piloto) ? 1 : 0);
  return [...lista].sort((a, b) => prioridade(b) - prioridade(a) || a.criada_em.localeCompare(b.criada_em));
}

/** Valor de uma célula do carrossel: texto curto, `true` (✓) ou `false` (—). */
export type CelulaPlano = string | boolean;
export interface LinhaComparacao { rotulo: string; valores: Record<Plano, CelulaPlano> }
export interface PaginaComparacao { titulo: string; icone: string; linhas: LinhaComparacao[] }

/** Nome curto para a coluna do carrossel. */
export const NOME_CURTO_PLANO: Record<Plano, string> = {
  piloto: 'Piloto', plus: 'Plus', elite: 'Elite', lider: 'Líder', lider_plus: 'Líder+',
};

/**
 * Carrossel "Compare os planos" (tela Planos, seção 33.9): cada página compara um assunto entre os
 * cinco planos, com os mesmos parâmetros das cotas de `beneficiosDoPlano` (ausente = sem limite, "∞").
 * A linha do incidente só entra com o incidente liberado (`comIncidente`).
 */
export function comparacaoDosPlanos(p: Record<string, number | undefined>, comIncidente: boolean): PaginaComparacao[] {
  const linha = (rotulo: string, f: (plano: Plano) => CelulaPlano): LinhaComparacao =>
    ({ rotulo, valores: Object.fromEntries(PLANOS.map((pl) => [pl, f(pl)])) as Record<Plano, CelulaPlano> });
  const n = (chave: string, plano: Plano) => p[`${chave}_${plano}`];
  const cota = (q: number | undefined, por: string): CelulaPlano => (q === undefined ? '∞' : q === 0 ? false : `${q}/${por}`);
  const liga = (chave: string) => (plano: Plano): CelulaPlano => (n(chave, plano) ?? 0) >= 1;

  const competitiva = (plano: Plano): CelulaPlano => {
    const semana = n('lobby_competitiva_semana', plano);
    return semana !== undefined ? cota(semana, 'sem') : cota(n('lobby_competitiva_dia', plano), 'dia');
  };
  const salvos = (plano: Plano): CelulaPlano => {
    const teto = p.lobby_salvo_teto, q = n('lobby_salvo_max', plano);
    const v = q === undefined ? teto : teto === undefined ? q : Math.min(q, teto);
    return v === undefined ? '∞' : v === 0 ? false : String(v);
  };
  const lider = (sim: CelulaPlano) => (plano: Plano): CelulaPlano => (ehPlanoLider(plano) ? sim : false);
  const deLider = (base: number, plus: number) => (plano: Plano): CelulaPlano =>
    (plano === 'lider_plus' ? String(plus) : plano === 'lider' ? String(base) : false);

  const conduta: LinhaComparacao[] = [linha('Contestar resultado', (pl) => cota(n('contestacao_cota_semana', pl), 'sem'))];
  if (comIncidente) conduta.push(linha('Abrir incidente', (pl) => cota(n('incidente_cota_mes', pl), 'mês')));
  conduta.push(linha('Prioridade com o comissário', ehEliteOuAcima));

  const historico = (pl: Plano): CelulaPlano => {
    const h = n('historico_corridas', pl);
    return h === undefined ? 'Todo' : String(h);
  };

  return [
    {
      titulo: 'Criar lobbies', icone: '🏁', linhas: [
        linha('Amistosa pública', (pl) => cota(n('lobby_amistosa_dia', pl), 'dia')),
        linha('Competitiva', competitiva),
        linha('Corrida em dupla', liga('corrida_time')),
        linha('Multiclasse', liga('multiclasse')),
        linha('Lobby estruturado', liga('lobby_estruturado')),
        linha('Lobbies salvos', salvos),
      ],
    },
    { titulo: 'Resultado e conduta', icone: '⚖️', linhas: conduta },
    {
      titulo: 'Paddock', icone: '🛡️', linhas: [
        linha('Lobby privado no paddock', (pl) => ehPlanoLider(pl) || (n('lobby_paddock', pl) ?? 1) > 0),
        linha('O seu próprio paddock', lider(true)),
        linha('Apoiadores', deLider(p.paddock_apoiadores_max ?? 32, p.paddock_apoiadores_max_lider_plus ?? 64)),
        linha('Lobby exclusivo', lider(true)),
        linha('Campeonato (pilotos)', deLider(p.campeonato_pilotos_max ?? 32, p.campeonato_pilotos_max_lider_plus ?? 64)),
      ],
    },
    {
      titulo: 'Perfil e carta', icone: '🃏', linhas: [
        linha('Carta do Piloto', (pl) => ({ piloto: 'Grafite', plus: 'Laranja', elite: 'Holo', lider: 'Ouro', lider_plus: 'Rubi' }[pl])),
        linha('Foto sem fundo', ehEliteOuAcima),
        linha('Comparar pilotos', liga('comparar')),
        linha('Histórico (corridas)', historico),
      ],
    },
  ];
}

/**
 * O que cada plano traz, montado pelos parâmetros das cotas (tela Planos; seções 29 e 33.6). Parâmetro
 * ausente = sem limite. A linha do incidente só entra com o incidente liberado (`comIncidente`).
 * O que não é número (prioridade, foto sem fundo, material da carta) segue a regra do código.
 */
export function beneficiosDoPlano(plano: Plano, p: Record<string, number | undefined>, comIncidente: boolean): string[] {
  const n = (chave: string) => p[`${chave}_${plano}`];
  const s = (q: number, um: string, varios: string) => `${q} ${q === 1 ? um : varios}`;
  const linhas: string[] = [];
  if (plano === 'piloto') linhas.push('Corre e entra em lobbies sem limite, com PI, ranking e insígnias');

  const amistosa = n('lobby_amistosa_dia');
  const competitiva = n('lobby_competitiva_dia');
  // Competitivas por semana, públicas e privadas somadas (seção 60.6), no lugar da cota do dia.
  const semana = n('lobby_competitiva_semana');
  const parte = (q: number | undefined, um: string, varios: string) => (q === undefined ? `${varios} sem limite` : s(q, um, varios));
  if (semana !== undefined) {
    linhas.push(`Cria ${parte(amistosa, 'amistosa', 'amistosas')} e ${s(semana, 'competitiva', 'competitivas')} por semana, públicas e privadas somadas`);
  } else if (amistosa === undefined && competitiva === undefined) linhas.push('Cria lobbies públicos sem limite');
  else if (competitiva === 0) {
    // Desde 23/10 o Piloto não cria competitiva pública.
    linhas.push(`Cria ${amistosa === undefined ? 'amistosas públicas sem limite' : `${s(amistosa, 'amistosa pública', 'amistosas públicas')} por dia`}`);
  } else {
    linhas.push(`Cria ${parte(amistosa, 'amistosa', 'amistosas')} e ${parte(competitiva, 'competitiva', 'competitivas')} ${
      (competitiva ?? 2) === 1 ? 'pública' : 'públicas'} por dia`);
  }
  if (ehPlanoLider(plano)) {
    // Desde 22/10 (seção 60.6) membros sem limite; o limite é de apoiadores.
    const apoiadores = plano === 'lider_plus' ? p.paddock_apoiadores_max_lider_plus ?? 64 : p.paddock_apoiadores_max ?? 32;
    linhas.push(`Seu paddock: membros sem limite, ${apoiadores} apoiadores e ${p.paddock_moderadores_max ?? 3} moderadores`);
    linhas.push('Lobbies do paddock sem limite');
    // Lobby exclusivo (seção 60): só o líder cria.
    linhas.push('Cria lobby exclusivo, só para os apoiadores');
    const campeonato = plano === 'lider_plus' ? p.campeonato_pilotos_max_lider_plus ?? 64 : p.campeonato_pilotos_max ?? 32;
    linhas.push(`Campeonato do paddock com até ${campeonato} pilotos`);
  } else if ('lobby_paddock_piloto' in p && (n('lobby_paddock') ?? 1) > 0) {
    // Só com a regra de 22/10 no banco (o parâmetro do Piloto marca a migration).
    linhas.push('Cria lobbies privados nos paddocks de que é membro');
  }

  // Corrida em dupla (seção 35, 23/10) e multiclasse (seção 55) por plano; sem o parâmetro, a linha não entra.
  // Os dois entram nas cotas de criar lobby pelo tipo (exigir_cota_lobby conta todo lobby, de qualquer formato).
  if ((n('corrida_time') ?? 0) >= 1) linhas.push('Cria corrida em dupla (conta como amistosa ou competitiva)');
  if ((n('multiclasse') ?? 0) >= 1) linhas.push('Cria lobby multiclasse, Gr.3 + Gr.1 (conta como amistosa ou competitiva)');
  // Lobby estruturado (seção 61, 24/10): conta como 2 lobbies do tipo dele.
  if ((n('lobby_estruturado') ?? 0) >= 1) linhas.push('Cria lobby estruturado, 2 corridas em sequência (conta como 2 lobbies)');

  const contesta = n('contestacao_cota_semana');
  if (contesta === undefined) linhas.push('Contesta resultados sem limite');
  else if (contesta > 0) linhas.push(`Contesta ${s(contesta, 'resultado', 'resultados')} por semana`);

  if (comIncidente) {
    const incidentes = n('incidente_cota_mes');
    if (incidentes === undefined) linhas.push('Abre incidentes de corrida sem limite');
    else if (incidentes > 0) linhas.push(`Abre ${s(incidentes, 'incidente', 'incidentes')} de corrida por mês`);
  }

  const teto = p.lobby_salvo_teto;
  const salvosParam = n('lobby_salvo_max');
  const salvos = salvosParam === undefined ? teto : teto === undefined ? salvosParam : Math.min(salvosParam, teto);
  if (salvos === undefined) linhas.push('Lobbies salvos sem limite');
  else if (salvos > 0) {
    linhas.push(salvos === 1 ? '1 lobby salvo, para criar de novo com 2 toques'
      : `${salvos} lobbies salvos${ehPlanoLider(plano) ? ', divididos com os moderadores' : ''}`);
  }

  const historico = n('historico_corridas');
  linhas.push(historico === undefined ? 'Todo o histórico de corridas' : `Histórico das últimas ${historico} corridas`);

  if ((n('comparar') ?? 0) >= 1) linhas.push('Comparar com outros pilotos');
  if (ehEliteOuAcima(plano)) linhas.push('Prioridade na fila do comissário');
  linhas.push({
    piloto: 'Carta do Piloto grafite',
    plus: 'Carta laranja metálica e selo Plus',
    elite: 'Carta holográfica, foto sem fundo e selo Elite',
    lider: 'Carta preta e dourada, foto sem fundo e selo 👑 Líder',
    lider_plus: 'Carta vinho com ouro e rubi, foto sem fundo e selo 👑 Líder Plus',
  }[plano]);
  return linhas;
}
