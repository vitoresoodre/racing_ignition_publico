// Registro dos lobbies na máquina: `npm run registro` (especificação, seção 45).
//
// Baixa do banco o que aconteceu nos lobbies (criação, entradas e saídas do grid e da
// fila, presença, adiamento, cancelamento, troca de host) e acrescenta em
// <DADOS>/registros/lobbies/ (fora do git e do OneDrive, scripts/pastaDados.mjs), um arquivo de texto por lobby:
//   AAAA-MM-DD_nome-do-lobby_<8 primeiros caracteres do id>.txt
// Horários de Brasília. Serve de documento nas contestações.
//
// Depois de gravar nos arquivos, marca as linhas baixadas (lobby_registro.baixado_em): elas
// ficam no banco por mais `registro_banco_dias` (15), para o comissário ver no site (seção
// 45.4), e o próprio comando apaga as baixadas há mais tempo que isso. Com `-- --manter`
// (npm run registro -- --manter) baixa sem marcar; rodar de novo repete as linhas.
//
// Usa o Supabase CLI já logado e linkado (npx supabase db query --linked), como o backup.

import { execFile } from 'node:child_process';
import { appendFile, mkdir, readdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { DADOS } from './pastaDados.mjs';

const RAIZ = join(dirname(fileURLToPath(import.meta.url)), '..');
const PASTA = join(DADOS, 'registros', 'lobbies');

/** Roda um SQL no banco linkado e devolve as linhas (JSON do `db query`). */
function consultar(sql) {
  return new Promise(async (resolver, rejeitar) => {
    const arquivo = join(tmpdir(), `racing-registro-${process.pid}-${Date.now()}.sql`);
    await writeFile(arquivo, sql, 'utf8');
    execFile('npx', ['supabase', 'db', 'query', '--linked', '-f', arquivo],
      { cwd: RAIZ, shell: true, maxBuffer: 512 * 1024 * 1024 },
      async (erro, saida, erros) => {
        await rm(arquivo, { force: true });
        const texto = `${saida}`;
        const inicio = texto.indexOf('{');
        if (erro || inicio < 0) return rejeitar(new Error(`Falha na consulta ao banco:\n${erros || saida || erro}`));
        try {
          resolver(JSON.parse(texto.slice(inicio)).rows);
        } catch (e) {
          rejeitar(new Error(`Resposta inesperada do banco: ${e.message}`));
        }
      });
  });
}

/** Nome do lobby em forma de nome de arquivo. */
function semAcentos(nome) {
  return nome.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
    .replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 40) || 'lobby';
}

/** A linha do arquivo para um evento. */
export function linha(r) {
  const quem = r.piloto_psn ?? '?';
  const detalhe = r.detalhe ? ` (${r.detalhe})` : '';
  // Quem fez, quando não foi o próprio piloto (o host, a organização, o administrador).
  const por = r.autor_psn && r.autor_psn !== r.piloto_psn ? ` — por ${r.autor_psn}` : '';
  const texto = {
    lobby_criado: `LOBBY CRIADO, host ${quem}${detalhe}`,
    adiado: `LOBBY ADIADO${detalhe}${r.autor_psn ? ` — por ${r.autor_psn}` : ''}`,
    cancelado: `LOBBY CANCELADO${detalhe}${r.autor_psn ? ` — por ${r.autor_psn}` : ''}`,
    host_trocado: `HOST TROCADO: agora é ${quem}${detalhe}`,
    entrou_grid: `${quem} entrou no grid${detalhe}${por}`,
    entrou_fila: `${quem} entrou na fila${detalhe}${por}`,
    subiu_da_fila: `${quem} subiu da fila para o grid${detalhe}`,
    saiu: `${quem} saiu${detalhe}${por}`,
    removido_host: `${quem} foi removido pelo host ou pela organização${detalhe}${por}`,
    perdeu_vaga: `${quem} perdeu a vaga por não confirmar a presença${detalhe}`,
    removido: `${quem} foi removido${detalhe}${por}`,
    fila_encerrada: `${quem} ficou na fila até a largada (fila encerrada)`,
    confirmou_presenca: `${quem} confirmou a presença${detalhe}${por}`,
    dns_retirado: `${quem} teve o DNS retirado: fora do resultado${detalhe}${por}`,
    dns_devolvido: `${quem} voltou a poder ser DNS${detalhe}${por}`,
    virou_amistosa: `VIROU AMISTOSA NA LARGADA${detalhe}`,
    sem_codigo: `CANCELADO NO INÍCIO: SALA SEM CÓDIGO${detalhe}`,
    secundario_criado: `${quem} criou o LOBBY SECUNDÁRIO a partir da fila${detalhe}`,
    foi_para_secundario: `${quem} saiu da fila para o lobby secundário`,
    escolheu_classe: `${quem} escolheu a classe${detalhe}`,
    trocou_classe: `${quem} trocou de classe${detalhe}`,
    substituto_print: `${quem} entrou no resultado como SUBSTITUTO pelo print${detalhe}${por}`,
    substituto_desfeito: `${quem} deixou de ser substituto no resultado${por}`,
    liberado_resultado: `${quem} foi liberado no resultado pelo administrador${detalhe}${por}`,
  }[r.evento] ?? `${r.evento}: ${quem}${detalhe}${por}`;
  return `${r.quando}  ${texto}`;
}

async function main() {
  const manter = process.argv.includes('--manter');
  const linhas = await consultar(`select id, lobby_id, lobby_nome, evento, piloto_psn, autor_psn, detalhe,
      to_char(em at time zone 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI:SS') as quando,
      to_char(em at time zone 'America/Sao_Paulo', 'YYYY-MM-DD') as dia
    from lobby_registro where baixado_em is null order by id;`);
  if (!linhas.length) {
    console.log('Nada novo no registro dos lobbies.');
    if (!manter) await apagarAntigas();
    return;
  }

  await mkdir(PASTA, { recursive: true });
  const existentes = await readdir(PASTA);
  const porLobby = new Map();
  for (const r of linhas) {
    if (!porLobby.has(r.lobby_id)) porLobby.set(r.lobby_id, []);
    porLobby.get(r.lobby_id).push(r);
  }

  let novos = 0;
  for (const [lobby, eventos] of porLobby) {
    const fim = `_${lobby.slice(0, 8)}.txt`;
    let arquivo = existentes.find((a) => a.endsWith(fim));
    let texto = '';
    if (!arquivo) {
      const [primeiro] = eventos;
      arquivo = `${primeiro.dia}_${semAcentos(primeiro.lobby_nome)}${fim}`;
      novos++;
      texto = `Racing Ignition — registro do lobby\r\nLobby: ${primeiro.lobby_nome}\r\nID: ${lobby}\r\n`
        + `Horários de Brasília. Tirado do banco pelo comando "npm run registro".\r\n${'-'.repeat(72)}\r\n`;
    }
    texto += eventos.map((r) => `${linha(r)}\r\n`).join('');
    await appendFile(join(PASTA, arquivo), texto, 'utf8');
  }
  console.log(`${linhas.length} linha(s) em ${porLobby.size} lobby(s) (${novos} arquivo(s) novo(s)) em ${PASTA}`);

  // Só marca depois de tudo gravado, e só o que foi baixado agora.
  if (manter) {
    console.log('As linhas continuam no banco sem marca de baixadas (--manter).');
    return;
  }
  const ultimo = Math.max(...linhas.map((r) => Number(r.id)));
  await consultar(`update lobby_registro set baixado_em = now() where id <= ${ultimo} and baixado_em is null;`);
  await apagarAntigas();
}

/** Apaga do banco as linhas já baixadas há mais de registro_banco_dias (seção 45.4). */
async function apagarAntigas() {
  const [{ apagadas }] = await consultar(`with a as (
      delete from lobby_registro
      where baixado_em is not null and baixado_em < now() - param('registro_banco_dias') * interval '1 day'
      returning 1)
    select count(*) as apagadas from a;`);
  console.log(`${apagadas} linha(s) baixada(s) há mais de registro_banco_dias apagada(s) do banco.`);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  main().catch((e) => {
    console.error(e.message);
    process.exit(1);
  });
}
