import { useEffect, useRef, useState, type ChangeEvent, type ReactNode } from 'react';
import { Link, Navigate, useNavigate, useParams } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { useSessao } from '../lib/sessao';
import { useAcao, useDados } from '../lib/usarDados';
import { usePrevia } from '../lib/previa';
import {
  BANNER, CORES_PADDOCK, EXPLICA_MODO_ENTRADA, FUNDOS_BANNER, MODOS_ENTRADA, NOME_MODO_ENTRADA, PERMISSOES_PADDOCK, PERMISSAO_CURTA, corBase, corDaImagem, corDoArquivo, estiloBanner, estiloDestaque,
  linkValido, recortarBanner, removerBanner, removerEscudo, trocarBanner, trocarEscudo, urlBanner, type VisualPaddock,
} from '../lib/paddock';
import type {
  CorPaddock, FundoBanner, MembroPaddock, ModoEntrada, Paddock, PermissaoPaddock,
} from '../lib/tipos';
import { BotaoConfirmar, Carregando, Erro, Vazio } from '../componentes/comuns';
import { Escudo } from '../componentes/Escudo';
import { Avatar } from '../componentes/Avatar';
import { FORMATO_BANNER, RecorteFoto } from '../componentes/RecorteFoto';

type Secao = 'escudo' | 'fundo' | 'cor' | 'info' | 'descricao' | 'entrada' | 'requisitos' | 'apoio' | 'links' | 'mods' | 'perigo';

/** Tela "Personalizar paddock" (seção 18.14): só o líder (e o administrador). */
export function PaddockPersonalizar() {
  const { id = '' } = useParams();
  const { piloto } = useSessao();
  const { dados: d, erro, carregando, recarregar } = useDados(async () => {
    const [p, m] = await Promise.all([
      supabase.from('paddock').select('*').eq('id', id).maybeSingle(),
      supabase.from('paddock_membro').select('*, piloto:piloto_id(id, psn_id, nome_gt7, avatar_caminho)').eq('paddock_id', id),
    ]);
    return { paddock: dados(p) as Paddock | null, membros: dados(m) as MembroPaddock[] };
  }, [id]);

  if (carregando && !d) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!d?.paddock) return <Vazio>Paddock não encontrado.</Vazio>;
  const souLider = piloto?.papel === 'administrador' || d.paddock.lider_id === piloto?.id;
  if (!souLider || d.paddock.estado !== 'ativo') return <Navigate to={`/paddock/${id}`} replace />;
  return <Personalizar key={d.paddock.id} paddock={d.paddock} membros={d.membros} onMembrosMudaram={() => recarregar(true)} />;
}

function Personalizar({ paddock: p, membros, onMembrosMudaram }: {
  paddock: Paddock; membros: MembroPaddock[]; onMembrosMudaram: () => void;
}) {
  const { parametros } = useSessao();
  const navegar = useNavigate();
  const salvar = useAcao();
  const [aberta, setAberta] = useState<Secao | null>(null);

  // Textos e entrada
  const [nome, setNome] = useState(p.nome);
  const [sigla, setSigla] = useState(p.sigla);
  const [descricao, setDescricao] = useState(p.descricao ?? '');
  const [modo, setModo] = useState<ModoEntrada>(p.modo_entrada);
  const [requisitos, setRequisitos] = useState(p.requisitos ?? '');
  // Link para virar apoiador (seção 60): aparece no lobby exclusivo para quem não pode correr.
  const [linkApoio, setLinkApoio] = useState(p.link_apoio ?? '');
  // Visual
  const [fundo, setFundo] = useState<FundoBanner>(p.banner_fundo);
  const [escurecer, setEscurecer] = useState(p.banner_escurecer);
  const [corDestaque, setCorDestaque] = useState<CorPaddock | 'auto'>(p.cor_destaque ?? 'auto');
  const [links, setLinks] = useState(() => Array.from({ length: parametros.paddockLinksMax },
    (_, i) => ({ nome: p.links[i]?.nome ?? '', url: p.links[i]?.url ?? '' })));
  // Imagens: null = sem mudança, Blob = nova (recortada), 'remover' = tirar.
  const [banner, setBanner] = useState<Blob | 'remover' | null>(null);
  const [escudo, setEscudo] = useState<Blob | 'remover' | null>(null);
  const [recorte, setRecorte] = useState<{ tipo: 'banner' | 'escudo'; arquivo: File } | null>(null);
  const [erroImagem, setErroImagem] = useState<string | null>(null);
  const [erroEm, setErroEm] = useState<'banner' | 'escudo'>('banner');
  // Cor automática: a do banner novo (tirada ao recortar) ou, para um banner antigo sem cor gravada, calculada ao abrir.
  const [corNova, setCorNova] = useState<string | null>(null);
  const [corAntiga, setCorAntiga] = useState<string | null>(p.banner_cor);
  const arquivoBanner = useRef<HTMLInputElement>(null);
  const arquivoEscudo = useRef<HTMLInputElement>(null);

  const previaBanner = usePrevia(banner instanceof Blob ? banner : null);
  const previaEscudo = usePrevia(escudo instanceof Blob ? escudo : null);
  const temImagem = banner instanceof Blob || (banner !== 'remover' && !!p.banner_caminho);
  const temEscudo = escudo instanceof Blob || (escudo !== 'remover' && !!p.escudo_caminho);
  const visual: VisualPaddock = {
    banner_caminho: banner === 'remover' ? null : banner instanceof Blob ? 'novo' : p.banner_caminho,
    banner_fundo: fundo, banner_escurecer: escurecer, cor_destaque: corDestaque,
    banner_cor: banner instanceof Blob ? corNova : corAntiga,
  };
  const corAuto = corBase({ ...visual, cor_destaque: 'auto' });

  useEffect(() => {
    if (p.banner_cor || !p.banner_caminho) return;
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => { try { setCorAntiga(corDaImagem(img)); } catch { /* sem cor: fica a laranja */ } };
    img.src = urlBanner(p.banner_caminho)!;
  }, [p.banner_caminho, p.banner_cor]);
  const siglaLimpa = sigla.trim().toUpperCase();

  // Links: linha vazia é ignorada; começada e incompleta segura o Salvar.
  const linksPreenchidos = links.filter((l) => l.nome.trim() || l.url.trim());
  const linksRuins = linksPreenchidos.filter((l) => !linkValido(l.url));
  const linksBons = linksPreenchidos.length - linksRuins.length;

  const problemas: Partial<Record<Secao, string>> = {};
  if (nome.trim().length < 3 || nome.trim().length > 30) problemas.info = 'O nome precisa ter de 3 a 30 caracteres.';
  else if (!/^[A-Z0-9]{2,4}$/.test(siglaLimpa)) problemas.info = 'A sigla precisa ter de 2 a 4 letras ou números.';
  if (descricao.length > parametros.paddockTextoMax) problemas.descricao = `A descrição pode ter no máximo ${parametros.paddockTextoMax} caracteres.`;
  if (requisitos.length > parametros.paddockRequisitosMax) problemas.requisitos = `Os requisitos podem ter no máximo ${parametros.paddockRequisitosMax} caracteres.`;
  if (linkApoio.trim() && !linkValido(linkApoio)) problemas.apoio = 'O link de apoio está incompleto: comece com https:// e use o endereço inteiro.';
  if (linksRuins.length) problemas.links = 'Um dos links está incompleto: comece com https:// e use o endereço inteiro.';
  else if (linksPreenchidos.some((l) => l.nome.trim().length > 30)) problemas.links = 'O nome do link pode ter no máximo 30 caracteres.';
  const valido = Object.keys(problemas).length === 0;

  const escolherImagem = (tipo: 'banner' | 'escudo') => (e: ChangeEvent<HTMLInputElement>) => {
    const f = e.target.files?.[0];
    e.target.value = '';
    if (!f) return;
    setErroEm(tipo);
    if (tipo === 'banner' && (!/^image\/(jpeg|png|webp)$/.test(f.type) || f.size > BANNER.maxEnvioMB * 1024 * 1024)) {
      setErroImagem(`Use JPG, PNG ou WebP de até ${BANNER.maxEnvioMB} MB.`);
      return;
    }
    if (!f.type.startsWith('image/')) { setErroImagem('Escolha um arquivo de imagem.'); return; }
    setErroImagem(null);
    setRecorte({ tipo, arquivo: f });
  };

  const gravar = async () => {
    if (!valido) return;
    const ok = await salvar.executar(async () => {
      await rpc('personalizar_paddock', {
        p_paddock: p.id, p_nome: nome, p_sigla: siglaLimpa, p_descricao: descricao || null, p_modo_entrada: modo,
        p_requisitos: requisitos || null, p_banner_fundo: fundo, p_banner_escurecer: escurecer, p_cor_destaque: corDestaque,
        p_links: linksPreenchidos.map((l) => ({ nome: l.nome.trim() || null, url: l.url.trim() })),
      });
      if (linkApoio.trim() !== (p.link_apoio ?? '')) await rpc('definir_link_apoio', { p_paddock: p.id, p_link: linkApoio.trim() || null });
      if (escudo instanceof Blob) await trocarEscudo(escudo, p.id, p.escudo_caminho);
      else if (escudo === 'remover') await removerEscudo(p.id, p.escudo_caminho);
      if (banner instanceof Blob) await trocarBanner(banner, p.id, p.banner_caminho, corNova);
      else if (banner === 'remover') await removerBanner(p.id, p.banner_caminho);
      else if (p.banner_caminho && !p.banner_cor && corAntiga) {
        await rpc('definir_banner_paddock', { p_paddock: p.id, p_caminho: p.banner_caminho, p_cor: corAntiga });
      }
    });
    if (ok) navegar(`/paddock/${p.id}`, { replace: true });
  };

  // Revisão de 15/11 (esboço docs/prototipo/paddock-revisao-2.html): grupos, o valor à direita e o Salvar fixo embaixo.
  const item = (id: Secao, titulo: ReactNode, resumo: ReactNode, corpo: ReactNode) => (
    <ItemPz id={id} titulo={titulo} resumo={problemas[id] ? `⚠ ${problemas[id]}` : resumo} alerta={!!problemas[id]}
      aberta={aberta === id} onAlternar={() => setAberta(aberta === id ? null : id)}>
      {corpo}
    </ItemPz>
  );
  const nMods = membros.filter((m) => m.papel === 'moderador').length;
  const corResumo = (
    <>
      <i className="pz-bolinha" style={{ background: corDestaque === 'auto' ? corAuto : CORES_PADDOCK[corDestaque].hex }} aria-hidden />
      {corDestaque === 'auto' ? 'Automática' : CORES_PADDOCK[corDestaque].nome}
    </>
  );

  return (
    <div className="pz pagina-paddock" style={estiloDestaque(visual)}>
      <header className="pz-cab">
        <Link to={`/paddock/${p.id}`} className="pz-voltar" aria-label="Voltar ao paddock">‹</Link>
        <span><b>Personalizar</b><small>{p.nome}</small></span>
      </header>

      {/* Prévia do cabeçalho, igual à página do paddock */}
      <div className="pz-capa" aria-hidden>
        <div className="banner-paddock"
          style={estiloBanner(banner instanceof Blob ? { ...visual, banner_caminho: null } : visual, previaBanner)} />
        <div className="pz-capa-corpo">
          <Escudo caminho={escudo === 'remover' ? null : p.escudo_caminho} previa={previaEscudo} sigla={siglaLimpa || '?'} tamanho={52} />
          <span>
            <b>{nome.trim() || p.nome}</b>
            <small><span className="pd-chip lider">Líder</span> {membros.length} membro{membros.length === 1 ? '' : 's'}</small>
          </span>
        </div>
      </div>

      <section className="pz-grupo" aria-label="Visual">
        <span className="pd-rotulo">Visual</span>
        <div className="pz-lista">
          {item('escudo', 'Escudo', escudo instanceof Blob ? 'Imagem nova' : temEscudo ? 'Imagem enviada' : 'Sigla',
            recorte?.tipo === 'escudo' ? (
              <RecorteFoto arquivo={recorte.arquivo} rotulo="Ajuste o escudo"
                onConfirmar={(b) => { setEscudo(b); setRecorte(null); }} onCancelar={() => setRecorte(null)} />
            ) : (
              <>
                <div className="linha-acoes">
                  <input ref={arquivoEscudo} type="file" accept="image/*" hidden onChange={escolherImagem('escudo')} />
                  <button type="button" className="botao secundario pequeno" onClick={() => arquivoEscudo.current?.click()}>
                    {temEscudo ? 'Trocar' : 'Enviar imagem'}
                  </button>
                  {temEscudo && (
                    <button type="button" className="botao secundario pequeno" onClick={() => setEscudo(p.escudo_caminho ? 'remover' : null)}>Tirar</button>
                  )}
                </div>
                {erroImagem && erroEm === 'escudo' && <small className="erro-campo">{erroImagem}</small>}
              </>
            ))}

          {item('fundo', 'Fundo', banner instanceof Blob ? 'Imagem nova' : temImagem ? 'Imagem enviada' : FUNDOS_BANNER[fundo].nome,
            recorte?.tipo === 'banner' ? (
              <RecorteFoto arquivo={recorte.arquivo} formato={FORMATO_BANNER} gerar={recortarBanner} larguraMinima={BANNER.minimo}
                rotulo="Recortar imagem" textoConfirmar="Aplicar recorte"
                onConfirmar={async (b) => { setBanner(b); setRecorte(null); setCorNova(await corDoArquivo(b)); }}
                onCancelar={() => setRecorte(null)} />
            ) : (
              <>
                <div className="linha-acoes">
                  <input ref={arquivoBanner} type="file" accept="image/jpeg,image/png,image/webp" hidden onChange={escolherImagem('banner')} />
                  <button type="button" className="botao secundario pequeno" onClick={() => arquivoBanner.current?.click()}>
                    {temImagem ? 'Trocar imagem' : 'Enviar imagem'}
                  </button>
                  {temImagem && (
                    <button type="button" className="botao secundario pequeno" onClick={() => setBanner(p.banner_caminho ? 'remover' : null)}>Tirar</button>
                  )}
                </div>
                <small className="pz-dica">10:3 · JPG, PNG ou WebP até {BANNER.maxEnvioMB} MB</small>
                {erroImagem && erroEm === 'banner' && <small className="erro-campo">{erroImagem}</small>}
                <div className="pz-fundos" role="group" aria-label="Fundos prontos">
                  {(Object.keys(FUNDOS_BANNER) as FundoBanner[]).map((k) => (
                    <button key={k} type="button" title={FUNDOS_BANNER[k].nome} aria-label={FUNDOS_BANNER[k].nome}
                      aria-pressed={!temImagem && fundo === k} style={{ background: FUNDOS_BANNER[k].css }}
                      onClick={() => { setFundo(k); setBanner(p.banner_caminho ? 'remover' : null); }} />
                  ))}
                </div>
                <label className="pz-faixa">
                  <span>Escurecer</span>
                  <input type="range" min={0} max={90} value={escurecer} onChange={(e) => setEscurecer(Number(e.target.value))} />
                  <span className="num">{escurecer}%</span>
                </label>
              </>
            ))}

          {item('cor', 'Cor', corResumo, (
            <div className="pz-cores" role="group" aria-label="Cor do paddock">
              <button type="button" className="auto" aria-pressed={corDestaque === 'auto'} onClick={() => setCorDestaque('auto')}
                style={{ ['--cor' as string]: corAuto }}>
                Automática
              </button>
              {(Object.keys(CORES_PADDOCK) as CorPaddock[]).map((c) => (
                <button key={c} type="button" aria-pressed={corDestaque === c} title={CORES_PADDOCK[c].nome} aria-label={CORES_PADDOCK[c].nome}
                  style={{ ['--cor' as string]: CORES_PADDOCK[c].hex }} onClick={() => setCorDestaque(c)} />
              ))}
            </div>
          ))}
        </div>
      </section>

      <section className="pz-grupo" aria-label="Informações">
        <span className="pd-rotulo">Informações</span>
        <div className="pz-lista">
          {item('info', 'Nome e sigla', `${nome.trim() || p.nome} · ${siglaLimpa || '?'}`, (
            <div className="pz-dois">
              <label className="campo">
                <span className="pz-rot">Nome <small>{nome.trim().length}/30</small></span>
                <input value={nome} onChange={(e) => setNome(e.target.value)} maxLength={30} />
              </label>
              <label className="campo">
                <span className="pz-rot">Sigla</span>
                <input value={sigla} onChange={(e) => setSigla(e.target.value.toUpperCase())} maxLength={4}
                  autoCapitalize="characters" autoCorrect="off" spellCheck={false} />
              </label>
            </div>
          ))}
          {item('descricao', 'Descrição', descricao.trim() ? `${descricao.length}/${parametros.paddockTextoMax}` : 'Nenhuma', (
            <label className="campo">
              <span className="pz-rot"><span /> <small className={descricao.length > parametros.paddockTextoMax ? 'invalido' : undefined}>{descricao.length}/{parametros.paddockTextoMax}</small></span>
              <textarea value={descricao} onChange={(e) => setDescricao(e.target.value)} rows={3} aria-label="Descrição"
                maxLength={parametros.paddockTextoMax + 20} aria-invalid={descricao.length > parametros.paddockTextoMax} />
            </label>
          ))}
          {item('links', 'Links', `${linksBons} de ${parametros.paddockLinksMax}`, (
            <>
              {links.map((l, i) => (
                <div key={i} className="linha-link">
                  <input value={l.nome} maxLength={30} placeholder="Nome" aria-label={`Nome do link ${i + 1}`}
                    onChange={(e) => setLinks(links.map((x, j) => (j === i ? { ...x, nome: e.target.value } : x)))} />
                  <input value={l.url} placeholder="https://" inputMode="url" autoCapitalize="off" autoCorrect="off" spellCheck={false}
                    aria-label={`Endereço do link ${i + 1}`} aria-invalid={!!(l.nome.trim() || l.url.trim()) && !linkValido(l.url)}
                    onChange={(e) => setLinks(links.map((x, j) => (j === i ? { ...x, url: e.target.value } : x)))} />
                </div>
              ))}
              {problemas.links && <small className="erro-campo">{problemas.links}</small>}
            </>
          ))}
        </div>
      </section>

      <section className="pz-grupo" aria-label="Entrada">
        <span className="pd-rotulo">Entrada</span>
        <div className="pz-lista">
          {item('entrada', 'Como entrar', NOME_MODO_ENTRADA[modo], (
            <>
              <div className="pz-seg" role="group" aria-label="Modo de entrada">
                {MODOS_ENTRADA.map((m) => (
                  <button key={m} type="button" aria-pressed={modo === m} onClick={() => setModo(m)}>{NOME_MODO_ENTRADA[m]}</button>
                ))}
              </div>
              <small className="pz-dica">{EXPLICA_MODO_ENTRADA[modo]}</small>
            </>
          ))}
          {item('requisitos', 'Requisitos', requisitos.trim() ? `${requisitos.length}/${parametros.paddockRequisitosMax}` : 'Nenhum', (
            <label className="campo">
              <span className="pz-rot"><span /> <small className={requisitos.length > parametros.paddockRequisitosMax ? 'invalido' : undefined}>{requisitos.length}/{parametros.paddockRequisitosMax}</small></span>
              <textarea value={requisitos} onChange={(e) => setRequisitos(e.target.value)} rows={2} aria-label="Requisitos para entrar"
                maxLength={parametros.paddockRequisitosMax + 20} placeholder="Ex.: inscrito no meu canal"
                aria-invalid={requisitos.length > parametros.paddockRequisitosMax} />
            </label>
          ))}
          {item('apoio', 'Link de apoio', linkApoio.trim() ? linkApoio.trim().replace(/^https?:\/\/(www\.)?/, '') : 'Nenhum', (
            <>
              <input type="url" inputMode="url" value={linkApoio} onChange={(ev) => setLinkApoio(ev.target.value)} maxLength={320}
                placeholder="https://www.youtube.com/@seucanal/join" aria-label="Link para virar apoiador" aria-invalid={!!problemas.apoio} />
              <small className="pz-dica">Aparece no lobby exclusivo, no botão Apoiar.</small>
            </>
          ))}
        </div>
      </section>

      <section className="pz-grupo" aria-label="Equipe">
        <span className="pd-rotulo">Equipe</span>
        <div className="pz-lista">
          {item('mods', 'Moderadores', `${nMods} de ${parametros.paddockModeradoresMax}`,
            <Moderadores paddockId={p.id} membros={membros} onMudou={onMembrosMudaram} />)}
        </div>
      </section>

      <div className="pz-lista">
        {item('perigo', <span className="pz-perigo">Excluir paddock</span>, '', <Excluir paddockId={p.id} nome={p.nome} />)}
      </div>

      <div className="barra-acao pz-barra">
        {salvar.erro && <Erro>{salvar.erro}</Erro>}
        {!valido && <small className="pz-dica alerta">Confira os itens com ⚠</small>}
        <button type="button" className="botao largo" disabled={salvar.enviando || !valido || !!recorte} onClick={gravar}>
          {salvar.enviando ? 'Salvando…' : 'Salvar'}
        </button>
      </div>
    </div>
  );
}

/** Linha do Personalizar: título, valor à direita e o conteúdo embaixo quando aberta. */
function ItemPz({ id, titulo, resumo, alerta, aberta, onAlternar, children }: {
  id: string; titulo: ReactNode; resumo: ReactNode; alerta?: boolean; aberta: boolean; onAlternar: () => void; children: ReactNode;
}) {
  return (
    <div className={aberta ? 'pz-item aberto' : 'pz-item'}>
      <button type="button" className="pz-linha" aria-expanded={aberta} aria-controls={`secao-${id}`} onClick={onAlternar}>
        <span>{titulo}</span>
        <span className={alerta ? 'pz-val alerta' : 'pz-val'}>{resumo}</span>
      </button>
      {aberta && <div className="pz-corpo" id={`secao-${id}`}>{children}</div>}
    </div>
  );
}

/**
 * Moderadores: os atuais com as permissões em pílulas (cada toque grava na hora);
 * para escolher outro, a busca pelo ID da PSN ou "Ver todos".
 */
function Moderadores({ paddockId, membros, onMudou }: { paddockId: string; membros: MembroPaddock[]; onMudou: () => void }) {
  const { parametros } = useSessao();
  const acao = useAcao();
  const [busca, setBusca] = useState('');
  const [verTodos, setVerTodos] = useState(false);
  const max = parametros.paddockModeradoresMax;
  const mods = membros.filter((m) => m.papel === 'moderador');
  const lotado = mods.length >= max;
  const termo = busca.trim().toLowerCase();
  const comuns = membros
    .filter((m) => m.papel === 'membro' && (!termo || m.piloto.psn_id.toLowerCase().includes(termo)))
    .sort((a, b) => a.piloto.psn_id.localeCompare(b.piloto.psn_id));

  const executar = async (fn: () => Promise<unknown>) => { if (await acao.executar(fn)) onMudou(); };
  const definir = (m: MembroPaddock, moderador: boolean) =>
    executar(() => rpc('definir_moderador_paddock', { p_paddock: paddockId, p_piloto: m.piloto_id, p_moderador: moderador }));
  const marcar = (m: MembroPaddock, perm: PermissaoPaddock, ligar: boolean) =>
    executar(() => rpc('definir_permissoes_moderador', {
      p_paddock: paddockId, p_piloto: m.piloto_id,
      p_permissoes: ligar ? [...m.permissoes, perm] : m.permissoes.filter((x) => x !== perm),
    }));

  return (
    <>
      {acao.erro && <Erro>{acao.erro}</Erro>}
      {mods.length === 0 ? <p className="fraco pequeno">Nenhum moderador ainda.</p> : mods.map((m) => (
        <div key={m.piloto_id} className="pz-mod">
          <div className="pz-mod-topo">
            <span className="pd-av mod"><Avatar caminho={m.piloto.avatar_caminho} nome={m.piloto.psn_id} tamanho={30} /></span>
            <b>{m.piloto.psn_id}</b>
            <BotaoConfirmar classe="botao secundario pequeno" desabilitado={acao.enviando} confirmar="Tirar mesmo"
              onConfirmar={() => definir(m, false)}>
              Tirar
            </BotaoConfirmar>
          </div>
          <div className="pz-perms" role="group" aria-label={`Permissões de ${m.piloto.psn_id}`}>
            {PERMISSOES_PADDOCK.map((x) => {
              const ligada = m.permissoes.includes(x.id);
              return (
                <button key={x.id} type="button" aria-pressed={ligada} title={x.nome} aria-label={x.nome} disabled={acao.enviando}
                  onClick={() => marcar(m, x.id, !ligada)}>
                  {PERMISSAO_CURTA[x.id]}
                </button>
              );
            })}
          </div>
        </div>
      ))}

      <div className="pz-busca-mod">
        <input value={busca} onChange={(e) => setBusca(e.target.value)} placeholder="ID da PSN do membro" aria-label="Buscar membro"
          autoCapitalize="off" autoCorrect="off" spellCheck={false} />
        <button type="button" className="link-botao" aria-pressed={verTodos} onClick={() => setVerTodos(!verTodos)}>
          {verTodos ? 'Esconder' : 'Ver todos'}
        </button>
      </div>
      {(termo || verTodos) && (
        <>
          {lotado && <small className="laranja">Limite de {max} moderadores: tire um para escolher outro.</small>}
          {comuns.length === 0 ? (
            <p className="fraco pequeno">Ninguém encontrado.</p>
          ) : (
            <ul className="pd-linhas pz-candidatos">
              {comuns.map((m) => (
                <li key={m.piloto_id}>
                  <span className="texto"><b>{m.piloto.psn_id}</b></span>
                  <span />
                  <button type="button" className="botao pequeno" disabled={acao.enviando || lotado}
                    title={lotado ? 'Limite de moderadores' : undefined} onClick={() => definir(m, true)}>
                    + Moderador
                  </button>
                </li>
              ))}
            </ul>
          )}
        </>
      )}
    </>
  );
}

function Excluir({ paddockId, nome }: { paddockId: string; nome: string }) {
  const { piloto } = useSessao();
  const navegar = useNavigate();
  const acao = useAcao();
  const [texto, setTexto] = useState('');
  const confere = texto.trim().toLowerCase() === nome.toLowerCase();
  const excluir = async () => {
    if (!confere) return;
    if (await acao.executar(() => rpc('arquivar_paddock', { p_paddock: paddockId, p_confirmacao: texto }))) {
      navegar(piloto?.papel === 'administrador' ? '/admin/paddocks' : '/paddocks', { replace: true });
    }
  };
  return (
    <>
      <label className="campo">
        <span className="pz-rot">Digite {nome} para confirmar</span>
        <input value={texto} onChange={(e) => setTexto(e.target.value)} autoCapitalize="off" autoCorrect="off" spellCheck={false} />
      </label>
      {acao.erro && <Erro>{acao.erro}</Erro>}
      <div><button type="button" className="botao perigo" disabled={acao.enviando || !confere} onClick={excluir}>Excluir paddock</button></div>
      <small className="pz-dica">Os lobbies que não começaram são cancelados. O administrador restaura em até 30 dias.</small>
    </>
  );
}
