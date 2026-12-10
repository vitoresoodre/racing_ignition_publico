import { useEffect, useRef, useState, type ChangeEvent, type ReactNode } from 'react';
import { cartaComVisual, minhasCartas, usarItemCarta } from '../lib/loja';
import { Link, Navigate, useNavigate, useParams, useSearchParams } from 'react-router-dom';
import { dados, rpc, supabase } from '../lib/supabase';
import { useSessao, useVerCarta, useVerF1 } from '../lib/sessao';
import { erroDoEaId, normalizarEaId, normalizarGamertag, requisitosGamertag } from '../lib/f1';
import { requisitosPsn } from '../lib/idPsn';
import { useAcao, useDados } from '../lib/usarDados';
import { usePrevia } from '../lib/previa';
import { BANNER, FUNDOS_BANNER, recortarBanner } from '../lib/paddock';
import {
  LIMITE_FRASE, recortarFotoEmPe, removerBannerPiloto, removerFoto, removerFotoSemFundo, trocarBannerPiloto, trocarFoto,
  trocarFotoSemFundo, urlAvatar,
} from '../lib/avatar';
import { tirarFundo } from '../lib/tirarFundo';
import { FOTO_CARTA, MATERIAIS_DO_ELITE, type CartaDoPiloto, type MaterialCarta, type SemFotoCarta } from '../lib/carta';
import { planoVigente } from '../lib/planos';
import { normalizarNomeGt7, NOME_GT7_MAX, requisitosNomeGt7 } from '../lib/nomeGt7';
import type { FundoBanner, Piloto } from '../lib/tipos';
import { Carregando, Erro, Vazio } from '../componentes/comuns';
import { cumpre, Requisitos } from '../componentes/Senha';
import { FORMATO_BANNER, FORMATO_CARTA, RecorteFoto } from '../componentes/RecorteFoto';
import { CartaPiloto } from '../componentes/CartaPiloto';
import { ItemLista } from '../componentes/ItemLista';
import { CapaPiloto } from '../componentes/CapaPiloto';
import { NOME_EQUIPAMENTO, type Equipamento } from '../componentes/PesquisaEquipamento';
import { COLUNAS_PILOTO } from '../lib/colunasPiloto';
import { normalizarDiscord, textoDiscord } from '../lib/discord';

/** Arquivos aceitos no envio (foto e banner); o app reduz antes de gravar. */
const TIPOS_IMAGEM = /^image\/(jpeg|png|webp)$/;

type Secao = 'foto' | 'banner' | 'frase' | 'psn' | 'gt7' | 'ea' | 'equipamento' | 'discord';

/** Tela "Editar perfil" (seção 19): o próprio piloto e o administrador. */
export function PerfilEditar() {
  const { id = '' } = useParams();
  const { piloto: eu } = useSessao();
  const verCarta = useVerCarta();
  const { dados: d, erro, carregando } = useDados(async () => {
    const [piloto, carta] = await Promise.all([
      supabase.from('piloto').select(COLUNAS_PILOTO).eq('id', id).maybeSingle(),
      // Seção 48: com a carta, a foto é recortada em pé e a prévia é a carta.
      verCarta ? cartaComVisual(id) : Promise.resolve({ data: null, error: null }),
    ]);
    return { piloto: dados(piloto) as Piloto | null, carta: (carta.error ? null : carta.data) as CartaDoPiloto | null };
  }, [id, verCarta]);

  if (carregando && !d) return <Carregando />;
  if (erro) return <Erro>{erro}</Erro>;
  if (!d?.piloto) return <Vazio>Piloto não encontrado.</Vazio>;
  if (eu?.id !== d.piloto.id && eu?.papel !== 'administrador') return <Navigate to={`/piloto/${id}`} replace />;
  return <Editar key={d.piloto.id} piloto={d.piloto} carta={d.carta} />;
}

const recortarEmPe = (img: HTMLImageElement, a: { x: number; y: number; largura: number; altura: number }) => recortarFotoEmPe(img, a);

function Editar({ piloto: p, carta }: { piloto: Piloto; carta: CartaDoPiloto | null }) {
  const { piloto: eu, recarregarPiloto } = useSessao();
  const navegar = useNavigate();
  const salvar = useAcao();
  // ?secao=ea: o Criar lobby da F1 manda direto para o EA ID.
  const [busca] = useSearchParams();
  const [aberta, setAberta] = useState<Secao | null>(busca.get('secao') === 'ea' ? 'ea' : null);

  const [frase, setFrase] = useState(p.frase ?? '');
  const [nomeGt7, setNomeGt7] = useState(p.nome_gt7 ?? '');
  // Trocar o ID da PSN / Gamertag (seção 72): preencheu errado no cadastro; uma troca a cada 30 dias.
  const [idPsn, setIdPsn] = useState(p.psn_id);
  const [liberaTroca, setLiberaTroca] = useState<Date | null>(null);
  useEffect(() => {
    rpc<{ libera_em: string | null }>('troca_id_psn_situacao', { p_piloto: p.id })
      .then((r) => setLiberaTroca(r?.libera_em && new Date(r.libera_em) > new Date() ? new Date(r.libera_em) : null))
      .catch(() => setLiberaTroca(null));
  }, [p.id]);
  // EA ID (seção 62): para entrar em lobby de F1; aparece com a F1 liberada ou se já foi informado.
  const verF1 = useVerF1();
  const [eaId, setEaId] = useState(p.ea_id ?? '');
  const mostrarEaId = verF1 || !!p.ea_id || p.plataforma === 'xbox';
  // Pesquisa da seção 58: controle ou volante ('' = não respondeu).
  const [equipamento, setEquipamento] = useState<Equipamento | ''>(p.equipamento ?? '');
  // Convite do Discord (seção 57.1): privado, só o dono lê e muda; o Criar lobby já abre com ele.
  const proprio = eu?.id === p.id;
  const discordAtual = proprio ? eu?.discord_convite ?? '' : '';
  const [discord, setDiscord] = useState(discordAtual);
  const discordFinal = normalizarDiscord(discord);
  const [fundo, setFundo] = useState<FundoBanner>(p.banner_fundo);
  const [escurecer, setEscurecer] = useState(p.banner_escurecer);
  // Imagens: null = sem mudança, Blob = nova (recortada), 'remover' = tirar.
  const [foto, setFoto] = useState<Blob | 'remover' | null>(null);
  const [banner, setBanner] = useState<Blob | 'remover' | null>(null);
  const [semFoto, setSemFoto] = useState<SemFotoCarta>(p.carta_sem_foto ?? 'raposa');
  // Material da carta (seção 48.3b): só o próprio piloto Elite escolhe; null = a Elite (padrão).
  const escolheMaterial = !!carta && eu?.id === p.id && planoVigente(p) === 'elite';
  const [material, setMaterial] = useState<MaterialCarta | null>(p.carta_material ?? null);
  // Minhas cartas (seção 73.12): só o próprio piloto escolhe entre as que tem; null = a carta do plano.
  const [cartasMinhas, setCartasMinhas] = useState<{ id: string; nome: string }[]>([]);
  const [layout, setLayout] = useState<string | null>(carta?.layout ?? null);
  useEffect(() => {
    if (!carta || eu?.id !== p.id) return;
    let vivo = true;
    minhasCartas(p.id).then((l) => { if (vivo) setCartasMinhas(l); }).catch(() => undefined);
    return () => { vivo = false; };
  }, [carta, eu?.id, p.id]);
  // Tirar o fundo (seção 48.1a): a opção, a recortada nova (feita aqui no aparelho) e o andamento.
  const podeFundo = !!carta?.pode_tirar_fundo;
  const [semFundo, setSemFundo] = useState(!!p.carta_sem_fundo);
  const [recortada, setRecortada] = useState<Blob | null>(null);
  const [recortando, setRecortando] = useState(false);
  const [erroFundo, setErroFundo] = useState<string | null>(null);
  const pedidoRecorte = useRef(0);
  const [recorte, setRecorte] = useState<{ tipo: 'foto' | 'banner'; arquivo: File } | null>(null);
  const [erroImagem, setErroImagem] = useState<string | null>(null);
  const arquivoFoto = useRef<HTMLInputElement>(null);
  const arquivoBanner = useRef<HTMLInputElement>(null);

  useEffect(() => { window.scrollTo(0, 0); }, []);

  const previaFoto = usePrevia(foto instanceof Blob ? foto : null);
  const previaBanner = usePrevia(banner instanceof Blob ? banner : null);
  const temFoto = foto instanceof Blob || (foto !== 'remover' && !!p.avatar_caminho);
  const temBanner = banner instanceof Blob || (banner !== 'remover' && !!p.banner_caminho);
  const previaRecortada = usePrevia(recortada);
  // A recortada já salva só vale enquanto a foto original não muda.
  const recortadaGuardada = foto === null ? urlAvatar(p.avatar_sem_fundo_caminho) : null;
  const fotoSemFundo = podeFundo && semFundo && temFoto ? previaRecortada ?? recortadaGuardada : null;

  /** Recorta a pessoa da foto (nova ou a já salva); se falhar, a opção desliga e o erro aparece. */
  const fazerRecorte = async (origem: Blob | string) => {
    const pedido = ++pedidoRecorte.current;
    setRecortando(true);
    setErroFundo(null);
    try {
      const b = await tirarFundo(origem);
      if (pedido === pedidoRecorte.current) setRecortada(b);
    } catch (e) {
      if (pedido !== pedidoRecorte.current) return;
      setErroFundo(e instanceof Error ? e.message : 'Não foi possível tirar o fundo.');
      setSemFundo(false);
    } finally {
      if (pedido === pedidoRecorte.current) setRecortando(false);
    }
  };

  const alternarFundo = () => {
    if (semFundo) {
      pedidoRecorte.current++;
      setRecortando(false);
      setSemFundo(false);
      return;
    }
    setSemFundo(true);
    if (recortada || recortadaGuardada) return;
    const origem = foto instanceof Blob ? foto : urlAvatar(p.avatar_caminho);
    if (origem) fazerRecorte(origem);
  };

  /** Foto nova: a recortada antiga não serve mais; com a opção ligada, recorta a nova. */
  const novaFoto = (b: Blob) => {
    setFoto(b);
    setRecorte(null);
    setRecortada(null);
    pedidoRecorte.current++;
    setRecortando(false);
    if (semFundo && podeFundo) fazerRecorte(b);
  };

  const regrasGt7 = requisitosNomeGt7(nomeGt7);
  const problemas: Partial<Record<Secao, string>> = {};
  // Conta do Xbox (seção 62.8): sem nome no GT7; o EA ID é obrigatório.
  const xbox = p.plataforma === 'xbox';
  const idNovo = xbox ? normalizarGamertag(idPsn) : idPsn.trim();
  const trocaId = idNovo !== p.psn_id;
  const regrasId = xbox ? requisitosGamertag(idPsn) : requisitosPsn(idNovo);
  if (trocaId && !cumpre(regrasId)) problemas.psn = xbox ? 'Confira a Gamertag.' : 'Confira o ID da PSN.';
  if (trocaId && liberaTroca) problemas.psn = `A próxima troca fica liberada em ${liberaTroca.toLocaleDateString('pt-BR')}.`;
  if (!xbox && !cumpre(regrasGt7)) problemas.gt7 = 'Confira o nome no GT7.';
  if (xbox && !normalizarEaId(eaId)) problemas.ea = 'Na conta do Xbox, o EA ID é obrigatório.';
  const erroEa = erroDoEaId(eaId);
  if (erroEa) problemas.ea = erroEa;
  if (discordFinal === null) problemas.discord = 'Use um convite do Discord: discord.gg/…';
  if (frase.trim().length > LIMITE_FRASE) problemas.frase = `A frase pode ter no máximo ${LIMITE_FRASE} caracteres.`;
  const valido = Object.keys(problemas).length === 0;

  const escolher = (tipo: 'foto' | 'banner') => (e: ChangeEvent<HTMLInputElement>) => {
    const f = e.target.files?.[0];
    e.target.value = '';
    if (!f) return;
    if (!TIPOS_IMAGEM.test(f.type) || f.size > BANNER.maxEnvioMB * 1024 * 1024) {
      setErroImagem(`Use JPG, PNG ou WebP de até ${BANNER.maxEnvioMB} MB.`);
      return;
    }
    setErroImagem(null);
    setRecorte({ tipo, arquivo: f });
  };

  const alternar = (s: Secao) => {
    setAberta(aberta === s ? null : s);
    setRecorte(null);
    setErroImagem(null);
  };

  const gravar = async () => {
    if (!valido) return;
    const ok = await salvar.executar(async () => {
      if (trocaId) {
        // Confere antes de mexer em qualquer outra coisa: o novo ID não pode ser de outro piloto.
        if (!(await rpc<boolean>('id_psn_livre_para', { p_novo: idNovo, p_piloto: p.id }))) {
          throw new Error(`O ID ${idNovo} já está em uso por outro piloto do Racing Ignition.`);
        }
        await rpc('trocar_id_psn', { p_novo: idNovo, p_piloto: p.id });
      }
      await rpc('personalizar_perfil', {
        p_piloto: p.id, p_nome_gt7: normalizarNomeGt7(nomeGt7), p_frase: frase || null,
        p_banner_fundo: fundo, p_banner_escurecer: escurecer,
      });
      if (carta && semFoto !== (p.carta_sem_foto ?? 'raposa')) {
        await rpc('definir_carta_sem_foto', { p_piloto: p.id, p_valor: semFoto });
      }
      if (escolheMaterial && material !== (p.carta_material ?? null)) {
        await rpc('definir_carta_material', { p_piloto: p.id, p_material: material });
      }
      if (cartasMinhas.length && layout !== (carta?.layout ?? null)) await usarItemCarta('layout', layout);
      if (equipamento && equipamento !== (p.equipamento ?? '')) {
        await rpc('definir_equipamento', { p_valor: equipamento, p_piloto: p.id });
      }
      if (normalizarEaId(eaId) !== (p.ea_id ?? '')) {
        await rpc('definir_ea_id', { p_valor: normalizarEaId(eaId) || null, p_piloto: p.id });
      }
      if (proprio && discordFinal !== null && discordFinal !== discordAtual) {
        await rpc('definir_discord_convite', { p_valor: discordFinal || null });
      }
      if (foto instanceof Blob) await trocarFoto(foto, p.id, p.avatar_caminho);
      else if (foto === 'remover') await removerFoto(p.id, p.avatar_caminho);
      if (carta) {
        // A recortada acompanha a original: foto nova sem recorte ou foto removida apagam a antiga.
        if (recortada && foto !== 'remover') await trocarFotoSemFundo(recortada, p.id, p.avatar_sem_fundo_caminho);
        else if (foto !== null) await removerFotoSemFundo(p.id, p.avatar_sem_fundo_caminho);
        const ligado = !!fotoSemFundo;
        if (ligado !== !!p.carta_sem_fundo) await rpc('definir_carta_sem_fundo', { p_piloto: p.id, p_ligado: ligado });
      }
      if (banner instanceof Blob) await trocarBannerPiloto(banner, p.id, p.banner_caminho);
      else if (banner === 'remover') await removerBannerPiloto(p.id, p.banner_caminho);
    });
    if (!ok) return;
    if (eu?.id === p.id) await recarregarPiloto();
    navegar(`/piloto/${p.id}`, { replace: true, state: { aviso: 'Perfil atualizado.' } });
  };

  const item = (id: Secao, titulo: string, resumo: string, corpo: ReactNode) => (
    <ItemLista id={id} titulo={titulo} resumo={problemas[id] ? `⚠ ${problemas[id]}` : resumo} alerta={!!problemas[id]}
      aberta={aberta === id} onAlternar={() => alternar(id)}>
      {corpo}
    </ItemLista>
  );

  const especificacaoBanner = (
    <small className="muito-fraco">
      Formato do banner: <b className="fraco">10:3</b> (fica com {BANNER.largura} × {BANNER.altura} px). JPG, PNG ou WebP, até {BANNER.maxEnvioMB} MB;
      o app reduz sozinho. Ideal: imagem com pelo menos {BANNER.minimo} px de largura.
    </small>
  );

  // Prévia do cabeçalho com o que ainda não foi salvo.
  const previa = { ...p, nome_gt7: normalizarNomeGt7(nomeGt7) || p.nome_gt7, banner_fundo: fundo, banner_escurecer: escurecer };

  return (
    <div className="perfil-foco pilha personalizar" style={{ gap: '1.25rem' }}>
      <div className="cabeca-foco">
        <Link to={`/piloto/${p.id}`} className="link-botao">‹ Voltar</Link>
        <h1>Editar perfil</h1>
        {eu?.id !== p.id && <p className="aviso-admin" style={{ marginTop: 0 }}>Editando o perfil de {p.psn_id} como administrador</p>}
      </div>

      <div className="previa-capa" aria-hidden>
        <CapaPiloto piloto={previa} compacta
          previa={{ foto: previaFoto, banner: previaBanner, semFoto: foto === 'remover', semBanner: banner === 'remover' }} />
      </div>

      <div className="lista-personalizar">
        {item('foto', 'Foto', temFoto ? 'Foto enviada' : carta ? `Sem foto (${semFoto})` : 'Sem foto (iniciais)', recorte?.tipo === 'foto' ? (
          carta ? (
            <RecorteFoto arquivo={recorte.arquivo} formato={FORMATO_CARTA} gerar={recortarEmPe} rotulo="Recortar foto"
              textoConfirmar="Aplicar recorte" onConfirmar={novaFoto} onCancelar={() => setRecorte(null)} />
          ) : (
            <RecorteFoto arquivo={recorte.arquivo} rotulo="Recortar foto" textoConfirmar="Aplicar recorte"
              onConfirmar={(b) => { setFoto(b); setRecorte(null); }} onCancelar={() => setRecorte(null)} />
          )
        ) : (
          <>
            {carta ? (
              <small className="muito-fraco">
                Formato da foto: <b className="fraco">em pé, 3 × 4</b> (fica com {FOTO_CARTA.largura} × {FOTO_CARTA.altura} px). É a
                imagem da sua carta; nos outros lugares aparece em círculo, com o centro da foto. JPG, PNG ou WebP,
                até {BANNER.maxEnvioMB} MB; o app reduz sozinho.
              </small>
            ) : (
              <small className="muito-fraco">
                Formato da foto: <b className="fraco">quadrada</b> (fica com 512 × 512 px e aparece em círculo). JPG, PNG ou WebP,
                até {BANNER.maxEnvioMB} MB; o app reduz sozinho.
              </small>
            )}
            <div className="linha-acoes">
              <input ref={arquivoFoto} type="file" accept="image/jpeg,image/png,image/webp" hidden onChange={escolher('foto')} />
              <button type="button" className="botao secundario pequeno" onClick={() => arquivoFoto.current?.click()}>
                {temFoto ? 'Trocar foto' : 'Enviar foto'}
              </button>
              {temFoto && (
                <button type="button" className="botao secundario pequeno" onClick={() => setFoto(p.avatar_caminho ? 'remover' : null)}>
                  Tirar foto
                </button>
              )}
            </div>
            {erroImagem && <small className="erro-campo">{erroImagem}</small>}
            {carta && (
              <div className="previa-carta" aria-hidden>
                <CartaPiloto psnId={p.psn_id} emAvaliacao={!!p.em_avaliacao} avatarCaminho={foto === 'remover' ? null : p.avatar_caminho}
                  previa={fotoSemFundo ?? previaFoto} semFundo={!!fotoSemFundo}
                  carta={{ ...carta, material: escolheMaterial ? material ?? 'elite' : carta.material, layout }} semFoto={semFoto} />
              </div>
            )}
            {cartasMinhas.length > 0 && (
              <div className="pilha" style={{ gap: '.4rem' }}>
                <small className="fraco">Minhas cartas:</small>
                <div className="escolha-sem-foto" role="group" aria-label="Minhas cartas">
                  {[{ id: null, nome: 'Carta do plano' }, ...cartasMinhas].map((c) => (
                    <button key={c.id ?? 'plano'} type="button" className="botao secundario pequeno" aria-pressed={layout === c.id}
                      onClick={() => setLayout(c.id)}>
                      {layout === c.id ? '✓ ' : ''}{c.nome}
                    </button>
                  ))}
                </div>
                <small className="muito-fraco">A carta escolhida aparece no seu perfil para todos.</small>
              </div>
            )}
            {escolheMaterial && !layout && (
              <div className="pilha" style={{ gap: '.4rem' }}>
                <small className="fraco">Material da carta:</small>
                <div className="escolha-sem-foto" role="group" aria-label="Material da carta">
                  {MATERIAIS_DO_ELITE.map(({ material: m, nome }, i) => {
                    const escolhido = (material ?? 'elite') === m;
                    return (
                      <button key={m} type="button" className="botao secundario pequeno" aria-pressed={escolhido}
                        onClick={() => setMaterial(i === 0 ? null : m)}>
                        {escolhido ? '✓ ' : ''}{nome}
                      </button>
                    );
                  })}
                </div>
                <small className="muito-fraco">Muda só a aparência da carta, para todos que a veem.</small>
              </div>
            )}
            {carta && podeFundo && temFoto && (
              <div className="pilha" style={{ gap: '.4rem' }}>
                <div className="linha-acoes">
                  <button type="button" className="botao secundario pequeno" aria-pressed={semFundo} disabled={recortando}
                    onClick={alternarFundo}>
                    {recortando ? 'Tirando o fundo…' : semFundo ? '✓ Sem fundo' : 'Tirar o fundo'}
                  </button>
                </div>
                <small className="muito-fraco">
                  A carta mostra só você, sem o fundo da foto. Fica melhor com uma foto de frente, do peito para cima. O recorte
                  é feito no seu aparelho; na primeira vez ele baixa a ferramenta (cerca de 12 MB). Nos outros lugares, a foto
                  continua inteira.
                </small>
                {erroFundo && <small className="erro-campo">{erroFundo}</small>}
              </div>
            )}
            {carta && !temFoto && (
              <div className="pilha" style={{ gap: '.4rem' }}>
                <small className="fraco">Sem foto, a carta mostra:</small>
                <div className="escolha-sem-foto" role="group" aria-label="Sem foto, a carta mostra">
                  {(['raposa', 'capacete'] as const).map((op) => (
                    <button key={op} type="button" className="botao secundario pequeno" aria-pressed={semFoto === op}
                      onClick={() => setSemFoto(op)}>
                      {semFoto === op ? '✓ ' : ''}{op === 'raposa' ? 'Raposa' : 'Capacete'}
                    </button>
                  ))}
                </div>
              </div>
            )}
          </>
        ))}

        {item('banner', 'Banner', temBanner ? 'Imagem enviada' : `Fundo pronto: ${FUNDOS_BANNER[fundo].nome}`,
          recorte?.tipo === 'banner' ? (
            <>
              <RecorteFoto arquivo={recorte.arquivo} formato={FORMATO_BANNER} gerar={recortarBanner} larguraMinima={BANNER.minimo}
                rotulo="Recortar imagem" textoConfirmar="Aplicar recorte"
                onConfirmar={(b) => { setBanner(b); setRecorte(null); }} onCancelar={() => setRecorte(null)} />
              <small className="muito-fraco">O que está dentro do quadro laranja é o que aparece no banner.</small>
              {especificacaoBanner}
            </>
          ) : (
            <>
              {especificacaoBanner}
              <div className="linha-acoes">
                <input ref={arquivoBanner} type="file" accept="image/jpeg,image/png,image/webp" hidden onChange={escolher('banner')} />
                <button type="button" className="botao secundario pequeno" onClick={() => arquivoBanner.current?.click()}>
                  {temBanner ? 'Trocar imagem' : 'Enviar imagem'}
                </button>
                {temBanner && (
                  <button type="button" className="botao secundario pequeno" onClick={() => setBanner(p.banner_caminho ? 'remover' : null)}>
                    Tirar imagem
                  </button>
                )}
              </div>
              {erroImagem && <small className="erro-campo">{erroImagem}</small>}
              <div className="fundos-prontos" role="group" aria-label="Fundos prontos">
                {(Object.keys(FUNDOS_BANNER) as FundoBanner[]).map((k) => (
                  <button key={k} type="button" title={FUNDOS_BANNER[k].nome} aria-label={FUNDOS_BANNER[k].nome}
                    aria-pressed={!temBanner && fundo === k} style={{ background: FUNDOS_BANNER[k].css }}
                    onClick={() => { setFundo(k); setBanner(p.banner_caminho ? 'remover' : null); }} />
                ))}
                <small className="muito-fraco">ou um fundo pronto</small>
              </div>
              <label className="faixa">
                <span>Escurecer</span>
                <input type="range" min={0} max={90} value={escurecer} onChange={(e) => setEscurecer(Number(e.target.value))} />
                <span className="num">{escurecer}%</span>
              </label>
            </>
          ))}

        {item('frase', 'Frase de status', frase.trim() ? `“${frase.trim()}”` : 'Sem frase', (
          <label className="campo">
            <span>Frase de status <span className="muito-fraco">(opcional)</span></span>
            <input value={frase} onChange={(e) => setFrase(e.target.value)} maxLength={LIMITE_FRASE}
              placeholder="Ex.: Caçando o pódio em Interlagos" aria-describedby="contador-frase" />
            <small id="contador-frase" className={frase.length >= LIMITE_FRASE ? 'invalido' : undefined}>
              {frase.length}/{LIMITE_FRASE} caracteres
            </small>
          </label>
        ))}

        {item('psn', xbox ? 'Gamertag' : 'ID da PSN', idNovo || '—', (
          <label className="campo">
            <span>{xbox ? 'Gamertag' : 'ID da PSN'}</span>
            <input value={idPsn} onChange={(e) => setIdPsn(e.target.value)} maxLength={xbox ? 30 : 16} required
              autoCapitalize="off" autoCorrect="off" spellCheck={false} aria-describedby="dica-psn regras-psn" />
            <small id="dica-psn">
              Preencheu errado no cadastro? Corrija aqui. É o seu nome no app; o PI, as corridas e o resto continuam com você.
              O novo {xbox ? 'nome' : 'ID'} não pode estar em uso por outro piloto. Uma troca a cada 30 dias.
              {liberaTroca && <> Próxima troca liberada em {liberaTroca.toLocaleDateString('pt-BR')}.</>}
            </small>
            {trocaId && !cumpre(regrasId) && <Requisitos lista={regrasId} id="regras-psn" />}
          </label>
        ))}

        {!xbox && item('gt7', 'Nome no GT7', normalizarNomeGt7(nomeGt7) || '—', (
          <label className="campo">
            <span>Nome no GT7</span>
            <input value={nomeGt7} onChange={(e) => setNomeGt7(e.target.value)} maxLength={NOME_GT7_MAX + 10} required
              autoCapitalize="off" autoCorrect="off" spellCheck={false} aria-describedby="dica-gt7 regras-gt7" />
            <small id="dica-gt7">O nome que aparece para os outros no GT7. Mudou no jogo? Atualize aqui.</small>
            {!cumpre(regrasGt7) && <Requisitos lista={regrasGt7} id="regras-gt7" />}
          </label>
        ))}

        {mostrarEaId && item('ea', 'EA ID (F1)', normalizarEaId(eaId) || 'Não informado', (
          <label className="campo">
            <span>EA ID {!xbox && <span className="muito-fraco">(opcional)</span>}</span>
            <input id="campo-ea-id" value={eaId} onChange={(e) => setEaId(e.target.value)} maxLength={40}
              autoCapitalize="off" autoCorrect="off" spellCheck={false} aria-invalid={!!erroEa} placeholder="Seu EA ID na F1" />
            {erroEa
              ? <small className="erro-campo">{erroEa}</small>
              : <small>Obrigatório para entrar em lobby de F1: é por ele que o host convida você no jogo (crossplay entre PS5, Xbox e PC). Em branco, fica sem.</small>}
          </label>
        ))}

        {item('equipamento', 'Controle ou volante', equipamento ? NOME_EQUIPAMENTO[equipamento] : 'Não informado', (
          <fieldset className="campo">
            <legend>No que você corre</legend>
            <div className="linha-acoes">
              {(['controle', 'volante'] as const).map((v) => (
                <label key={v} className="opcao-radio">
                  <input type="radio" name="equipamento" checked={equipamento === v} onChange={() => setEquipamento(v)} />
                  {NOME_EQUIPAMENTO[v]}
                </label>
              ))}
            </div>
            <small>Aparece no seu perfil.</small>
          </fieldset>
        ))}

        {proprio && item('discord', 'Discord', discordFinal ? textoDiscord(discordFinal) : 'Não informado', (
          <label className="campo">
            <span>Convite do Discord <span className="muito-fraco">(opcional)</span></span>
            <input id="campo-discord" value={discord} onChange={(e) => setDiscord(e.target.value)} maxLength={120}
              inputMode="url" autoCapitalize="off" autoCorrect="off" spellCheck={false}
              placeholder="discord.gg/seu-convite" aria-invalid={discordFinal === null} />
            {discordFinal === null
              ? <small className="erro-campo">Use um convite do Discord: discord.gg/… ou discord.com/invite/…</small>
              : <small>Vem preenchido nos lobbies que você criar. Só você vê.</small>}
          </label>
        ))}
      </div>

      {salvar.erro && <Erro>{salvar.erro}</Erro>}
      <div className="acoes-foco">
        <button type="button" className="botao" disabled={salvar.enviando || !valido || !!recorte || recortando} onClick={gravar}>
          {salvar.enviando ? 'Salvando…' : 'Salvar'}
        </button>
        <Link to={`/piloto/${p.id}`} className="botao secundario">Cancelar</Link>
      </div>
    </div>
  );
}
