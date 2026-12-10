import { useEffect, useState, type FormEvent, type ReactNode } from 'react';
import { Link, Navigate } from 'react-router-dom';
import { erroDoLink, rpc, supabase } from '../lib/supabase';
import { useSessao } from '../lib/sessao';
import { useAcao } from '../lib/usarDados';
import { Erro } from '../componentes/comuns';
import { CampoSenha, cumpre, Requisitos, requisitosSenha } from '../componentes/Senha';
import { requisitosPsn } from '../lib/idPsn';
import { normalizarNomeGt7, NOME_GT7_MAX, requisitosNomeGt7 } from '../lib/nomeGt7';
import { erroDoEaId, gamertagValida, normalizarEaId, normalizarGamertag, requisitosGamertag } from '../lib/f1';
import { PopupTermos } from '../componentes/AceitarTermos';
import { esperar, LuzesLargada, TEMPO_ACENDER, TEMPO_LARGADA, type FaseLuzes } from '../componentes/LuzesLargada';

type Modo = 'entrar' | 'cadastrar' | 'esqueci';


const FORMATO_PSN = /^[A-Za-z][A-Za-z0-9_-]{2,15}$/;
const FORMATO_EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

/** Aviso grande do spam no cadastro (seção 3, Cadastro; esboço docs/prototipo/aviso-spam-cadastro.html).
 *  Só spans: no pop-up dos termos ele fica dentro do parágrafo da introdução. */
function AvisoSpam({ titulo, compacto, children }: { titulo: string; compacto?: boolean; children?: ReactNode }) {
  return (
    <span className={`aviso-spam${compacto ? ' compacto' : ''}`} role="alert">
      <span className="aviso-spam-topo">
        <svg viewBox="0 0 48 48" aria-hidden="true">
          <g className="envelope">
            <rect x="5" y="11" width="38" height="27" rx="4" fill="var(--breu-3)" stroke="var(--laranja)" strokeWidth="2.5" />
            <path d="M6 13l18 14 18-14" fill="none" stroke="var(--laranja)" strokeWidth="2.5" strokeLinejoin="round" />
          </g>
          <circle cx="38" cy="12" r="8" fill="var(--laranja)" />
          <path d="M38 7.5v5.5M38 16v.2" stroke="var(--breu)" strokeWidth="2.6" strokeLinecap="round" />
        </svg>
        <span className="aviso-spam-titulo">{titulo}</span>
      </span>
      {children && <span className="aviso-spam-texto">{children}</span>}
      <span className="aviso-spam-pastas"><span>Spam</span><span>Lixo eletrônico</span><span>Promoções</span></span>
    </span>
  );
}

export function Entrar() {
  const { sessao } = useSessao();
  // "Criar conta grátis" da apresentação (seção 64) abre direto no cadastro: /entrar?cadastro=1.
  const [modo, setModo] = useState<Modo>(() => erroDoLink ? 'esqueci'
    : new URLSearchParams(window.location.search).has('cadastro') ? 'cadastrar' : 'entrar');
  const [avisoLink, setAvisoLink] = useState(erroDoLink);
  const [email, setEmail] = useState('');
  const [senha, setSenha] = useState('');
  const [psn, setPsn] = useState('');
  const [nomeGt7, setNomeGt7] = useState('');
  // Cadastro pelo Xbox (seção 62.8): Gamertag no lugar do ID da PSN e o EA ID; aparece com a F1 liberada.
  const [plataforma, setPlataforma] = useState<'psn' | 'xbox'>('psn');
  const [eaId, setEaId] = useState('');
  const [xboxLiberado, setXboxLiberado] = useState(false);
  useEffect(() => {
    if (modo !== 'cadastrar') return;
    supabase.rpc('cadastro_xbox_liberado').then(({ data }) => setXboxLiberado(data === true));
  }, [modo]);
  // Pop-up dos termos: abre ao tocar em "Criar conta"; a conta só é criada no "Aceitar e criar conta".
  const [pedindoAceite, setPedindoAceite] = useState(false);
  const [mensagem, setMensagem] = useState<string | null>(null);
  // Depois de criar a conta, o aviso do spam fica embaixo do "Conta criada!" até trocar de tela.
  const [contaCriada, setContaCriada] = useState(false);
  const { enviando, erro, setErro, executar } = useAcao();
  // Luzes de largada: acendem enquanto o login é conferido e apagam ao entrar.
  const [luzes, setLuzes] = useState<FaseLuzes>('parado');
  const [largou, setLargou] = useState(false);

  // Depois do login, sempre o início. Espera o "lights out" terminar antes de sair da tela.
  if (sessao && (luzes === 'parado' || largou)) return <Navigate to="/" replace />;

  const trocar = (novo: Modo) => { setModo(novo); setErro(null); setMensagem(null); setAvisoLink(null); setPedindoAceite(false); setContaCriada(false); };

  const cadastrando = modo === 'cadastrar';
  const xbox = xboxLiberado && plataforma === 'xbox';
  // No Xbox, o campo do nome no app é a Gamertag (gravada no lugar do ID da PSN).
  const idDigitado = xbox ? normalizarGamertag(psn) : psn.trim();
  const regrasPsn = xbox ? requisitosGamertag(psn) : requisitosPsn(idDigitado);
  const regrasNomeGt7 = requisitosNomeGt7(nomeGt7);
  const regrasSenha = requisitosSenha(senha);
  const emailValido = FORMATO_EMAIL.test(email.trim());
  const erroEa = !normalizarEaId(eaId) ? 'Informe o seu EA ID.' : erroDoEaId(eaId);
  const cadastroPronto = cumpre(regrasPsn) && (xbox ? !erroEa : cumpre(regrasNomeGt7)) && emailValido && cumpre(regrasSenha);

  async function enviar(e: FormEvent) {
    e.preventDefault();
    setMensagem(null);
    setAvisoLink(null);
    await executar(async () => {
      if (modo === 'entrar') {
        setLuzes('acendendo');
        const [{ error }] = await Promise.all([
          supabase.auth.signInWithPassword({ email: email.trim(), password: senha }),
          esperar(TEMPO_ACENDER),
        ]);
        if (error) {
          setLuzes('erro');
          setTimeout(() => setLuzes('parado'), 900);
          throw error;
        }
        setLuzes('largada');
        await esperar(TEMPO_LARGADA);
        setLargou(true);
        return;
      }

      if (modo === 'esqueci') {
        const { error } = await supabase.auth.resetPasswordForEmail(email.trim(), {
          redirectTo: `${window.location.origin}/nova-senha`,
        });
        if (error) throw error;
        setMensagem('Se houver uma conta com esse e-mail, você vai receber um link para criar uma nova senha.');
        return;
      }

      const id = idDigitado;
      if (xbox) {
        if (!gamertagValida(id)) throw new Error('Confira a Gamertag: ela precisa cumprir os requisitos da lista.');
        if (erroEa) throw new Error(erroEa);
      } else {
        if (!FORMATO_PSN.test(id)) throw new Error('Confira o ID da PSN: ele precisa cumprir os requisitos da lista.');
        if (!cumpre(regrasNomeGt7)) throw new Error('Confira o nome no GT7: ele precisa cumprir os requisitos da lista.');
      }
      if (!emailValido) throw new Error('Digite um e-mail válido, como nome@exemplo.com.');
      if (!cumpre(regrasSenha)) throw new Error('A senha ainda não cumpre os requisitos da lista.');

      if (!(await rpc<boolean>('psn_disponivel', { p_psn: id }))) {
        throw new Error(xbox ? 'Essa Gamertag já tem conta no Racing Ignition.' : 'Esse ID da PSN já tem conta no Racing Ignition.');
      }

      setPedindoAceite(true);
    });
  }

  /** Botão do pop-up dos termos: o toque é o aceite, e a conta é criada. */
  async function aceitarECriar() {
    await executar(async () => {
      const { data, error } = await supabase.auth.signUp({
        email: email.trim(),
        password: senha,
        options: {
          data: xbox
            ? { plataforma: 'xbox', psn_id: idDigitado, ea_id: normalizarEaId(eaId), aceite_termos: true }
            : { psn_id: idDigitado, nome_gt7: normalizarNomeGt7(nomeGt7), aceite_termos: true },
          emailRedirectTo: window.location.origin,
        },
      });
      if (error) throw error;
      if (!data.session) {
        setMensagem(`Conta criada! Enviamos um link de confirmação para ${email.trim()}. Abra o link e depois entre aqui. Errou o e-mail? É só criar a conta de novo, com o mesmo ID e o e-mail certo.`);
        setContaCriada(true);
        setModo('entrar');
        setSenha('');
      }
    });
    setPedindoAceite(false);
  }

  const titulo = modo === 'entrar' ? 'Entrar' : cadastrando ? 'Criar conta' : 'Recuperar senha';
  const botao = modo === 'entrar' ? 'Entrar' : cadastrando ? 'Criar conta' : 'Enviar link';

  return (
    <div className="entrada">
      <img src="/icons/icone.svg" alt="" className="logo" />
      <LuzesLargada fase={modo === 'entrar' ? luzes : undefined} />
      <h1>{titulo}</h1>

      {avisoLink && <p className="aviso erro" role="alert">{avisoLink}</p>}
      {mensagem && <p className="aviso ok" role="status">{mensagem}</p>}
      {contaCriada && modo === 'entrar' && (
        <AvisoSpam titulo="Não achou? Olhe no spam!">
          Procure por <b>Racing Ignition</b> no <b>Spam</b> ou no <b>Lixo eletrônico</b>. Se estiver lá, marque como "Não é spam".
        </AvisoSpam>
      )}
      {cadastrando && (
        <AvisoSpam titulo="Olhe no spam!">
          O e-mail de confirmação <b>quase sempre cai no Spam ou no Lixo eletrônico</b>. Sem abrir o link, você não entra.
        </AvisoSpam>
      )}

      <form className="pilha" onSubmit={enviar} noValidate={cadastrando}>
        {cadastrando && xboxLiberado && (
          <div className="campo">
            <span id="rotulo-plataforma">Onde você joga</span>
            <div className="segmentos" role="group" aria-labelledby="rotulo-plataforma">
              <button type="button" aria-pressed={plataforma === 'psn'} onClick={() => setPlataforma('psn')}>PlayStation</button>
              <button type="button" aria-pressed={plataforma === 'xbox'} onClick={() => setPlataforma('xbox')}>Xbox</button>
            </div>
            {xbox && <small>No Xbox, você corre os lobbies de F1 (crossplay). Os lobbies do GT7 são só da PlayStation.</small>}
          </div>
        )}

        {cadastrando && (
          <label className="campo">
            <span>{xbox ? 'Gamertag' : 'ID da PSN'}</span>
            <input value={psn} onChange={(e) => setPsn(e.target.value)} autoComplete="nickname"
              autoCapitalize="off" autoCorrect="off" spellCheck={false} required maxLength={xbox ? 31 : 16}
              aria-describedby="dica-psn regras-psn" />
            <small id="dica-psn">
              {xbox
                ? <><b>Tem que ser exatamente a sua Gamertag</b> (o nome da sua conta do Xbox), com o número depois do # se ele aparecer. Ela vira o seu nome no app e não pode repetir.</>
                : <><b>Tem que ser exatamente o seu ID da PSN</b> (a sua conta da PlayStation). Ele vira o seu nome no app
                  e não pode repetir.</>}
            </small>
            {psn && <Requisitos lista={regrasPsn} id="regras-psn" />}
          </label>
        )}

        {cadastrando && xbox && (
          <label className="campo">
            <span>EA ID</span>
            <input value={eaId} onChange={(e) => setEaId(e.target.value)} autoCapitalize="off" autoCorrect="off"
              spellCheck={false} required maxLength={40} aria-describedby="dica-ea" aria-invalid={!!eaId && !!erroEa} />
            <small id="dica-ea" className={eaId && erroEa ? 'invalido' : undefined}>
              {eaId && erroEa ? erroEa : 'O seu nome na EA: é por ele que o host convida você na F1, com o crossplay.'}
            </small>
          </label>
        )}

        {cadastrando && !xbox && (
          <label className="campo">
            <span>Nome no GT7</span>
            <input value={nomeGt7} onChange={(e) => setNomeGt7(e.target.value)} autoCapitalize="off" autoCorrect="off"
              spellCheck={false} required maxLength={NOME_GT7_MAX + 10} aria-describedby="dica-gt7 regras-gt7" />
            <small id="dica-gt7">
              O nome que aparece para os outros no GT7, na tela de resultado da corrida. Se for igual ao ID da PSN,
              repita aqui. O host usa esse nome para lançar o resultado.
            </small>
            {nomeGt7 && <Requisitos lista={regrasNomeGt7} id="regras-gt7" />}
          </label>
        )}

        <label className="campo">
          <span>E-mail</span>
          <input type="email" value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="email"
            inputMode="email" autoCapitalize="off" required aria-describedby={cadastrando ? 'dica-email' : undefined} />
          {cadastrando && (
            <small id="dica-email" className={email && !emailValido ? 'invalido' : undefined}>
              {email && !emailValido
                ? 'Esse e-mail parece incompleto. Use o formato nome@exemplo.com.'
                : `Qualquer e-mail seu que funcione. Não precisa ser o ${xbox ? 'do Xbox' : 'da PSN'}. Vamos mandar um link para confirmar.`}
            </small>
          )}
        </label>

        {modo !== 'esqueci' && (
          <label className="campo">
            <span>Senha</span>
            <CampoSenha valor={senha} onChange={setSenha} novo={cadastrando} descricao={cadastrando ? 'regras-senha' : undefined} />
            {cadastrando && <Requisitos lista={regrasSenha} id="regras-senha" />}
          </label>
        )}

        {erro && <Erro>{erro}</Erro>}
        <button className="botao largo" disabled={enviando || (cadastrando && !cadastroPronto)}>
          {enviando ? 'Aguarde…' : botao}
        </button>
      </form>

      <div className="pilha" style={{ justifyItems: 'center' }}>
        {modo === 'entrar' && (
          <>
            <button type="button" className="botao secundario largo" onClick={() => trocar('cadastrar')}>Criar conta</button>
            <button type="button" className="botao secundario pequeno" onClick={() => trocar('esqueci')}>Esqueci a senha</button>
          </>
        )}
        {modo !== 'entrar' && (
          <button type="button" className="botao secundario largo" onClick={() => trocar('entrar')}>Já tenho conta</button>
        )}
      </div>
      <p className="versao-app">Racing Ignition v{__VERSAO__}</p>

      {cadastrando && pedindoAceite && (
        <PopupTermos
          titulo="Termos de uso"
          intro={<>
            {/* Conferir o e-mail antes de criar (seção 47.2a): com ele errado, a conta não abre. */}
            O link de confirmação vai para <b className="email-conferir">{email.trim()}</b>. Confira se está certo: sem
            confirmar o e-mail, você não consegue entrar. Se estiver errado, toque em <b>Voltar</b> e corrija.
            <AvisoSpam titulo="Não chegou? Olhe no spam" compacto />
            Tudo certo? Toque em <b>Aceitar e criar conta</b>. Ao tocar, você aceita os Termos de uso e a
            Política de privacidade.</>}
          botao="Aceitar e criar conta"
          enviando={enviando}
          onAceitar={aceitarECriar}
        >
          <button type="button" className="botao secundario largo" disabled={enviando} onClick={() => setPedindoAceite(false)}>Voltar</button>
        </PopupTermos>
      )}
    </div>
  );
}

export function NovaSenha() {
  const { sessao } = useSessao();
  const [senha, setSenha] = useState('');
  const [pronto, setPronto] = useState(false);
  const { enviando, erro, executar } = useAcao();
  const regras = requisitosSenha(senha);

  async function enviar(e: FormEvent) {
    e.preventDefault();
    const ok = await executar(async () => {
      if (!cumpre(regras)) throw new Error('A senha ainda não cumpre os requisitos da lista.');
      const { error } = await supabase.auth.updateUser({ password: senha });
      if (error) throw error;
    });
    if (ok) setPronto(true);
  }

  if (!sessao) {
    return (
      <div className="entrada">
        <h1>Nova senha</h1>
        <p className={`aviso ${erroDoLink ? 'erro' : 'atencao'}`}>{erroDoLink ?? 'Abra esta página pelo link enviado ao seu e-mail.'}</p>
        <Link to="/entrar" className="botao secundario">Pedir outro link</Link>
      </div>
    );
  }

  return (
    <div className="entrada">
      <h1>Nova senha</h1>
      {pronto ? (
        <>
          <p className="aviso ok" role="status">Senha alterada.</p>
          <Link to="/" className="botao">Ir para o início</Link>
        </>
      ) : (
        <form className="pilha" onSubmit={enviar}>
          <label className="campo">
            <span>Nova senha</span>
            <CampoSenha valor={senha} onChange={setSenha} novo descricao="regras-nova-senha" />
            <Requisitos lista={regras} id="regras-nova-senha" />
          </label>
          {erro && <Erro>{erro}</Erro>}
          <button className="botao largo" disabled={enviando || !cumpre(regras)}>Salvar senha</button>
        </form>
      )}
    </div>
  );
}
