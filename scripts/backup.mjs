// Backup do banco de produção na máquina: `npm run backup`.
//
// Grava em <DADOS>/backups/AAAA-MM-DD-HHMM/ (fora do git e do OneDrive, scripts/pastaDados.mjs):
// - tabelas/<tabela>.json: todas as tabelas do schema public, linha a linha;
// - auth_users.json: contas de login (id, e-mail, cadastro, datas; sem senha);
// - storage/<espaço>/: as imagens públicas do Storage (fotos de perfil, banners dos
//   pilotos, escudos e banners dos paddocks), com as mesmas pastas;
// - LEIA-ME.md: o que foi salvo e quantas linhas/imagens.
//
// Usa o Supabase CLI já logado e linkado (npx supabase db query --linked), sem
// senha do banco nem Docker. Só lê: nada é alterado no banco.

import { execFile } from 'node:child_process';
import { mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { DADOS } from './pastaDados.mjs';

const RAIZ = join(dirname(fileURLToPath(import.meta.url)), '..');
/** Espaços públicos do Storage copiados no backup. */
const ESPACOS = {
  avatares: 'fotos de perfil (pasta por piloto)',
  'banners-pilotos': 'banners do perfil (pasta por piloto)',
  escudos: 'escudos dos paddocks (pasta por paddock)',
  banners: 'banners dos paddocks (pasta por paddock)',
};

/** Roda um SQL no banco linkado e devolve as linhas (JSON do `db query`). */
function consultar(sql) {
  return new Promise(async (resolver, rejeitar) => {
    const arquivo = join(tmpdir(), `racing-backup-${process.pid}-${Date.now()}.sql`);
    await writeFile(arquivo, sql, 'utf8');
    execFile('npx', ['supabase', 'db', 'query', '--linked', '--read-only', '-f', arquivo],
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

/** Endereço do projeto: do .env.local (VITE_SUPABASE_URL) ou do projeto linkado. */
async function urlProjeto() {
  const env = await readFile(join(RAIZ, '.env.local'), 'utf8').catch(() => '');
  const url = /^VITE_SUPABASE_URL=(.+)$/m.exec(env)?.[1]?.trim();
  if (url) return url.replace(/\/$/, '');
  const ref = (await readFile(join(RAIZ, 'supabase', '.temp', 'project-ref'), 'utf8').catch(() => '')).trim();
  if (!ref) throw new Error('Não achei o endereço do projeto (.env.local ou projeto linkado).');
  return `https://${ref}.supabase.co`;
}

const doisDigitos = (n) => String(n).padStart(2, '0');

async function main() {
  const agora = new Date();
  const nome = `${agora.getFullYear()}-${doisDigitos(agora.getMonth() + 1)}-${doisDigitos(agora.getDate())}`
    + `-${doisDigitos(agora.getHours())}${doisDigitos(agora.getMinutes())}`;
  const pasta = join(DADOS, 'backups', nome);
  await mkdir(join(pasta, 'tabelas'), { recursive: true });
  console.log(`Backup em ${pasta}`);

  // 1. Tabelas: descobre as do schema public e lê todas numa consulta só.
  const tabelas = (await consultar(`select tablename from pg_tables where schemaname = 'public' order by tablename;`))
    .map((r) => r.tablename);
  // json_build_object aceita até 100 argumentos (50 tabelas): lê em lotes de 40.
  const dados = {};
  for (let i = 0; i < tabelas.length; i += 40) {
    const partes = tabelas.slice(i, i + 40).map((t) => `'${t}', (select coalesce(json_agg(x), '[]'::json) from public."${t}" x)`);
    const [{ dados: lote }] = await consultar(`select json_build_object(${partes.join(', ')}) as dados;`);
    Object.assign(dados, lote);
  }
  const contagem = {};
  for (const t of tabelas) {
    const linhas = dados[t] ?? [];
    contagem[t] = linhas.length;
    await writeFile(join(pasta, 'tabelas', `${t}.json`), JSON.stringify(linhas, null, 1), 'utf8');
  }
  console.log(`  ${tabelas.length} tabelas`);

  // 2. Contas de login (sem senha).
  const [{ contas }] = await consultar(`select coalesce(json_agg(json_build_object(
      'id', id, 'email', email, 'raw_user_meta_data', raw_user_meta_data, 'created_at', created_at,
      'email_confirmed_at', email_confirmed_at, 'last_sign_in_at', last_sign_in_at) order by created_at), '[]'::json) as contas
    from auth.users;`);
  await writeFile(join(pasta, 'auth_users.json'), JSON.stringify(contas, null, 1), 'utf8');
  console.log(`  ${contas.length} contas de login`);

  // 3. Imagens dos espaços públicos do Storage.
  const nomes = Object.keys(ESPACOS);
  const objetos = await consultar(`select bucket_id as espaco, name as caminho from storage.objects
    where bucket_id in (${nomes.map((n) => `'${n}'`).join(', ')}) order by bucket_id, name;`);
  const base = await urlProjeto();
  const falhas = [];
  const imagens = Object.fromEntries(nomes.map((n) => [n, 0]));
  for (const { espaco, caminho } of objetos) {
    const url = `${base}/storage/v1/object/public/${espaco}/${caminho.split('/').map(encodeURIComponent).join('/')}`;
    try {
      const resposta = await fetch(url);
      if (!resposta.ok) throw new Error(`HTTP ${resposta.status}`);
      const destino = join(pasta, 'storage', espaco, ...caminho.split('/'));
      await mkdir(dirname(destino), { recursive: true });
      await writeFile(destino, Buffer.from(await resposta.arrayBuffer()));
      imagens[espaco]++;
    } catch (e) {
      falhas.push(`${espaco}/${caminho} (${e.message})`);
    }
  }
  console.log(`  ${objetos.length - falhas.length} de ${objetos.length} imagens (${nomes.map((n) => `${n}: ${imagens[n]}`).join(', ')})`);

  // 4. LEIA-ME
  const linhasTabela = tabelas.map((t) => `| ${t} | ${contagem[t]} |`).join('\n');
  await writeFile(join(pasta, 'LEIA-ME.md'), `# Backup do Racing Ignition — ${agora.toLocaleString('pt-BR')}

Cópia do banco de produção feita com \`npm run backup\`. Só leitura: o banco não foi alterado.

- \`tabelas/\`: uma lista JSON por tabela do schema public (todas as colunas).
- \`auth_users.json\`: contas de login (id, e-mail, dados do cadastro, datas). **Sem senha**: numa restauração, cada piloto usa "Esqueci a senha".
- \`storage/<espaço>/\`: imagens do Storage, nas mesmas pastas:
${nomes.map((n) => `  - \`${n}\`: ${ESPACOS[n]} — ${imagens[n]} arquivo(s)`).join('\n')}
- A estrutura do banco (tabelas, funções, regras) está em \`supabase/migrations/\`, no git.

| Tabela | Linhas |
|---|---|
${linhasTabela}

Contas de login: ${contas.length}. Imagens: ${objetos.length - falhas.length} de ${objetos.length}.
${falhas.length ? `\nImagens que não baixaram:\n${falhas.map((f) => `- ${f}`).join('\n')}\n` : ''}`, 'utf8');

  if (falhas.length) {
    console.log(`Atenção: ${falhas.length} imagem(ns) não baixaram (lista no LEIA-ME.md).`);
    process.exitCode = 1;
  }
  console.log('Pronto.');
}

main().catch((e) => {
  console.error(e.message);
  process.exit(1);
});
