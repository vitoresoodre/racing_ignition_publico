// Edge Function processar-pi: esvazia a fila do PI, uma corrida por vez, na
// ordem de publicação. O site chama depois de publicar/corrigir um resultado, e o
// vigia do banco (vigiar_filas) chama se alguma corrida ficar parada na fila.
// Qualquer usuário logado pode acionar: a função só processa o que já está na fila.

import { createClient } from 'npm:@supabase/supabase-js@2';
import {
  calcularPorClasse,
  calcularSoDns,
  parametrosDoBanco,
  type Divisao,
  type Participante,
  type StatusPi,
  type StatusResultado,
  type VariacaoPI,
} from '../_shared/pi.ts';
import { comCors } from '../_shared/cors.ts';

const MAX_CORRIDAS_POR_CHAMADA = 200;
const MAX_TENTATIVAS = 3 * MAX_CORRIDAS_POR_CHAMADA;

const cors = {
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

interface ParticipanteBanco {
  piloto_id: string;
  status: StatusResultado;
  posicao: number | null;
  pi: number;
  corridas_competitivas: number;
  status_pi: StatusPi;
  divisao: Divisao | null;
  faltas: number;
  /** DNS que aparece no print fora da lista do lobby (seção 31: fica com 0). */
  correu_fora_da_lista?: boolean;
  /** Posição de largada, quando o host informou a classificação (seção 46). */
  posicao_largada?: number | null;
  /** Lobby multiclasse (seção 55): a classe do piloto e se ela chegou ao mínimo de pilotos. */
  classe?: string | null;
  classe_vale_pi?: boolean;
}

interface ProximaCorrida {
  corrida_id: string;
  modo: 'completo' | 'so_dns';
  participantes: ParticipanteBanco[];
  parametros: Record<string, number>;
}

const supabase = createClient(
  Deno.env.get('SUPABASE_URL')!,
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
);

function responder(corpo: unknown, status = 200): Response {
  return new Response(JSON.stringify(corpo), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });
}

function paraParticipante(x: ParticipanteBanco): Participante {
  return {
    pilotoId: x.piloto_id,
    status: x.status,
    posicao: x.posicao,
    estado: {
      pi: Number(x.pi),
      corridasCompetitivas: x.corridas_competitivas,
      statusPi: x.status_pi,
      divisao: x.divisao,
      faltas: x.faltas,
    },
    correuForaDaLista: x.correu_fora_da_lista ?? false,
    posicaoLargada: x.posicao_largada ?? null,
    classe: x.classe ?? null,
    classeValePi: x.classe_vale_pi ?? true,
  };
}

function paraBanco(v: VariacaoPI) {
  return {
    piloto_id: v.pilotoId,
    status: v.status,
    pi_antes: v.estadoAntes.pi,
    corridas_antes: v.estadoAntes.corridasCompetitivas,
    k_usado: v.kUsado,
    media_confrontos: v.mediaConfrontos,
    delta_confrontos: v.deltaConfrontos,
    penalidade: v.penalidade,
    bonus_pole: v.bonusPole,
    bonus_posicoes: v.bonusPosicoes,
    // Cálculo 5.0 (seção 68); o pi_aplicar antigo ignora as chaves que não conhece.
    fator_grid: v.fatorGrid,
    bonus_superacao: v.bonusSuperacao,
    delta_total: v.deltaTotal,
    pi_depois: v.estadoDepois.pi,
    corridas_depois: v.estadoDepois.corridasCompetitivas,
    status_pi_depois: v.estadoDepois.statusPi,
    divisao_depois: v.estadoDepois.divisao,
    faltas_depois: v.estadoDepois.faltas,
  };
}

// PI001: fila ou snapshot mudou (outra chamada processou antes). 40P01: deadlock.
const ERROS_PARA_TENTAR_DE_NOVO = new Set(['PI001', '40P01']);

Deno.serve(comCors(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { headers: cors });

  // O vigia do banco (pg_net) se identifica pelo segredo interno; o site, pelo login.
  const segredo = Deno.env.get('SEGREDO_INTERNO');
  const chamadaInterna = !!segredo && req.headers.get('x-segredo-interno') === segredo;
  if (!chamadaInterna) {
    const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
    const { data: usuario } = await supabase.auth.getUser(token);
    if (!usuario?.user) return responder({ erro: 'Faça login para continuar.' }, 401);
  }

  let processadas = 0;
  for (let tentativa = 0; processadas < MAX_CORRIDAS_POR_CHAMADA && tentativa < MAX_TENTATIVAS; tentativa++) {
    const { data, error } = await supabase.rpc('pi_proxima_corrida');
    if (error) return responder({ erro: error.message, processadas }, 500);
    if (!data) break; // fila vazia

    const proxima = data as ProximaCorrida;
    const parametros = parametrosDoBanco(proxima.parametros);
    const participantes = proxima.participantes.map(paraParticipante);
    const variacoes = proxima.modo === 'completo'
      ? calcularPorClasse(participantes, parametros)
      : calcularSoDns(participantes, parametros);

    const { error: erroAplicar } = await supabase.rpc('pi_aplicar', {
      p_corrida: proxima.corrida_id,
      p_variacoes: variacoes.map(paraBanco),
    });
    if (erroAplicar) {
      if (ERROS_PARA_TENTAR_DE_NOVO.has(erroAplicar.code ?? '')) continue;
      return responder({ erro: erroAplicar.message, processadas }, 500);
    }
    processadas++;
  }

  return responder({ processadas });
}));
