// Simulação do recálculo das competitivas com os pontos de 25 a 0 (seção 31), com o
// mesmo pi.ts da Edge Function. Lê o JSON exportado do banco (só leitura) e imprime
// o PI de cada piloto antes e depois, todos partindo do PI inicial.
//
// Uso: npx vite-node scripts/simular-pontos.ts <arquivo.json> [saida.sql]
// Com saida.sql, grava também as chamadas pi_proxima_corrida/pi_aplicar com as mesmas
// variações, para ensaiar a migration no banco como se fosse a Edge Function.
import { readFileSync, writeFileSync } from 'node:fs';
import { calcularCorrida, calcularSoDns, PARAMETROS_PADRAO, type EstadoPiloto, type Participante } from '../supabase/functions/_shared/pi.ts';

interface Parte {
  id: string; psn: string; status: Participante['status']; posicao: number | null; fora: boolean; pi_atual: number;
  antes: { corridas: number; status_pi: EstadoPiloto['statusPi']; divisao: EstadoPiloto['divisao']; faltas: number } | null;
}
interface Corrida { ordem: number; nome: string; modo_pi: 'completo' | 'so_dns'; parts: Parte[] }

const NL = String.fromCharCode(10);
const bruto = JSON.parse(readFileSync(process.argv[2], 'utf8'));
const corridas: Corrida[] = bruto.rows[0].json_agg;
const p = PARAMETROS_PADRAO; // modo_pontos 1, modo_divisao 1, PI inicial 1300
const estado = new Map<string, EstadoPiloto>();
const nome = new Map<string, string>();
const piAtual = new Map<string, number>();
const pontos = new Map<string, number[]>();
const sql: string[] = [];

for (const c of corridas) {
  const participantes: Participante[] = c.parts.map((x) => {
    nome.set(x.id, x.psn);
    piAtual.set(x.id, Number(x.pi_atual));
    if (!estado.has(x.id)) {
      const a = x.antes!;
      estado.set(x.id, { pi: p.piInicial, corridasCompetitivas: a.corridas, statusPi: a.status_pi, divisao: a.divisao, faltas: a.faltas });
    }
    return { pilotoId: x.id, status: x.status, posicao: x.posicao, estado: estado.get(x.id)!, correuForaDaLista: x.fora };
  });
  const variacoes = c.modo_pi === 'completo' ? calcularCorrida(participantes, p) : calcularSoDns(participantes, p);

  const paraBanco = variacoes.map((v) => ({
    piloto_id: v.pilotoId, status: v.status, pi_antes: v.estadoAntes.pi, corridas_antes: v.estadoAntes.corridasCompetitivas,
    k_usado: v.kUsado, media_confrontos: v.mediaConfrontos, delta_confrontos: v.deltaConfrontos, penalidade: v.penalidade,
    delta_total: v.deltaTotal, pi_depois: v.estadoDepois.pi, corridas_depois: v.estadoDepois.corridasCompetitivas,
    status_pi_depois: v.estadoDepois.statusPi, divisao_depois: v.estadoDepois.divisao, faltas_depois: v.estadoDepois.faltas,
  }));
  sql.push(`  perform pi_proxima_corrida();`);
  sql.push(`  perform pi_aplicar((select id from corrida where ordem = ${c.ordem}), '${JSON.stringify(paraBanco)}'::jsonb);`);

  console.log(`${NL}## ${c.nome} (ordem ${c.ordem}, ${participantes.filter((x) => x.status !== 'DNS').length} correram)`);
  for (const v of variacoes) {
    const x = c.parts.find((y) => y.id === v.pilotoId)!;
    const rotulo = v.status === 'FIN' ? `${x.posicao}º` : v.status + (x.fora ? ' (correu fora da lista)' : '');
    console.log(`${rotulo.padEnd(28)} ${x.psn.padEnd(18)} ${v.deltaTotal >= 0 ? '+' : ''}${v.deltaTotal}`);
    estado.set(v.pilotoId, v.estadoDepois);
    pontos.set(v.pilotoId, [...(pontos.get(v.pilotoId) ?? []), v.deltaTotal]);
  }
}

console.log(`${NL}## PI final (antes: o de hoje, pelo Elo)`);
[...estado.entries()]
  .sort((a, b) => b[1].pi - a[1].pi || nome.get(a[0])!.localeCompare(nome.get(b[0])!))
  .forEach(([id, e], i) => {
    console.log(`${String(i + 1).padStart(2)} ${nome.get(id)!.padEnd(18)} ${String(piAtual.get(id)).padStart(8)} → ${e.pi.toFixed(2).padStart(8)}  corridas ${e.corridasCompetitivas}  faltas ${e.faltas}  [${pontos.get(id)!.join(' | ')}]`);
  });

if (process.argv[3]) {
  // Confere no fim que o banco chegou ao mesmo PI de cada piloto.
  const conferir = [...estado.entries()].map(([id, e]) =>
    `  if (select pi from piloto where id = '${id}') <> ${e.pi} then raise exception 'PI diferente: ${nome.get(id)}'; end if;`);
  writeFileSync(process.argv[3], ['do $$', 'begin', ...sql, ...conferir, 'end $$;', ''].join(NL));
}
