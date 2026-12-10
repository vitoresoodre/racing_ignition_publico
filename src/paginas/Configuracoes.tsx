import { useEffect, useState, type FormEvent } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { rpc, supabase } from '../lib/supabase';
import { usePodePagar, useSessao, useVerComissario } from '../lib/sessao';
import { NOME_PLANO } from '../lib/planos';
import { useAcao } from '../lib/usarDados';
import { BotaoConfirmar, Erro } from '../componentes/comuns';
import { CampoSenha, cumpre, Requisitos, requisitosSenha } from '../componentes/Senha';

/**
 * Configurações (seção 19), aberta pela linha ⚙ do próprio perfil: Conta, Administração
 * (só o que o papel permite) e Sair da conta. Trocar senha abre em foco, aqui mesmo.
 */
export function Configuracoes() {
  const { piloto: eu, sessao, sair, parametros } = useSessao();
  const verComissario = useVerComissario();
  const podePagar = usePodePagar();
  const navegar = useNavigate();
  const [senha, setSenha] = useState(false);
  const [excluir, setExcluir] = useState(false);
  const [aviso, setAviso] = useState<string | null>(null);

  useEffect(() => { window.scrollTo(0, 0); }, [senha, excluir]);

  if (!eu) return null;
  const admin = eu.papel === 'administrador';

  if (senha) {
    return (
      <TrocarSenha email={sessao?.user.email ?? ''} onCancelar={() => setSenha(false)}
        onSalvo={() => { setSenha(false); setAviso('Senha alterada.'); }} />
    );
  }

  if (excluir) {
    return <ExcluirConta email={sessao?.user.email ?? ''} onCancelar={() => setExcluir(false)} />;
  }

  return (
    <div className="perfil-foco pilha">
      <div className="cabeca-foco">
        <Link to={`/piloto/${eu.id}`} className="link-botao">‹ Voltar ao perfil</Link>
        <h1>Configurações</h1>
      </div>
      {aviso && <p className="aviso ok" role="status">{aviso}</p>}

      <section>
        <h2>Conta</h2>
        <ul className="lista-conta">
          {podePagar && <ItemConta para="/planos" titulo="Planos" descricao={`Seu plano: ${NOME_PLANO[eu.plano_ate && new Date(eu.plano_ate) < new Date() ? 'piloto' : eu.plano]}`} />}
          <ItemConta para="/avisos" titulo="Avisos e notificações" descricao="Ver avisos e ligar as notificações no celular" />
          <ItemConta para="/ajuda" titulo="Ajuda" descricao="Dúvidas frequentes e como usar o app" />
          <li>
            <button type="button" onClick={() => { setAviso(null); setSenha(true); }}>
              <span className="texto"><b>Trocar senha</b><small>Pede a senha atual</small></span>
              <span className="seta" aria-hidden>›</span>
            </button>
          </li>
        </ul>
      </section>

      {(verComissario || admin) && (
        <section>
          <h2>Administração</h2>
          <ul className="lista-conta">
            {verComissario && <ItemConta para="/comissario" titulo="Painel do comissário" descricao="Resultados pendentes e correções" />}
            {admin && <ItemConta para="/usuarios" titulo="Usuários" descricao="Incluir, excluir e mudar perfis" />}
            {admin && <ItemConta para="/admin/assinaturas" titulo="Assinaturas" descricao="Quem pagou um plano e até quando vale" />}
            {admin && <ItemConta para="/admin/paddocks" titulo="Paddocks" descricao="Todos os paddocks: suspender, reativar e restaurar" />}
            {admin && <ItemConta para="/admin/eventos" titulo="Eventos" descricao="Corridas com pontos em dobro e insígnia do vencedor" />}
            {admin && <ItemConta para="/admin/selos" titulo="Insígnias" descricao="Folha de insígnias e indicadores de cada piloto" />}
            {admin && <ItemConta para="/admin/loja" titulo="Loja da carta" descricao="Layouts e animações da carta: preço, ligar e dar de presente" />}
          </ul>
        </section>
      )}

      {!admin && (
        <section>
          <h2>Zona de perigo</h2>
          <ul className="lista-conta">
            <li>
              <button type="button" onClick={() => { setAviso(null); setExcluir(true); }}>
                <span className="texto"><b className="vermelho">Excluir minha conta</b><small>Pode ser reativada em até {parametros.exclusaoContaDias} dias</small></span>
                <span className="seta" aria-hidden>›</span>
              </button>
            </li>
          </ul>
        </section>
      )}

      <button type="button" className="botao perigo sair-conta" onClick={async () => { await sair(); navegar('/entrar', { replace: true }); }}>
        Sair da conta
      </button>
      <p className="versao-app">Racing Ignition v{__VERSAO__}</p>
    </div>
  );
}

function ItemConta({ para, titulo, descricao }: { para: string; titulo: string; descricao: string }) {
  return (
    <li>
      <Link to={para}>
        <span className="texto"><b>{titulo}</b><small>{descricao}</small></span>
        <span className="seta" aria-hidden>›</span>
      </Link>
    </li>
  );
}

/** Trocar a senha estando logado: confere a senha atual antes de gravar a nova. */
function TrocarSenha({ email, onSalvo, onCancelar }: { email: string; onSalvo: () => void; onCancelar: () => void }) {
  const [atual, setAtual] = useState('');
  const [nova, setNova] = useState('');
  const { enviando, erro, executar } = useAcao();
  const regras = requisitosSenha(nova);

  const enviar = async (e: FormEvent) => {
    e.preventDefault();
    const ok = await executar(async () => {
      if (!cumpre(regras)) throw new Error('A nova senha ainda não cumpre os requisitos da lista.');
      if (nova === atual) throw new Error('A nova senha precisa ser diferente da atual.');
      const conferida = await supabase.auth.signInWithPassword({ email, password: atual });
      if (conferida.error) throw new Error('Senha atual incorreta.');
      const { error } = await supabase.auth.updateUser({ password: nova });
      if (error) throw error;
    });
    if (ok) onSalvo();
  };

  return (
    <form className="perfil-foco pilha" onSubmit={enviar} aria-label="Trocar senha">
      <div className="cabeca-foco">
        <button type="button" className="link-botao" onClick={onCancelar}>‹ Voltar às configurações</button>
        <h1>Trocar senha</h1>
      </div>
      <label className="campo">
        <span>Senha atual</span>
        <CampoSenha valor={atual} onChange={setAtual} novo={false} />
      </label>
      <label className="campo">
        <span>Nova senha</span>
        <CampoSenha valor={nova} onChange={setNova} novo descricao="regras-trocar-senha" />
        <Requisitos lista={regras} id="regras-trocar-senha" />
      </label>
      {erro && <Erro>{erro}</Erro>}
      <div className="acoes-foco">
        <button className="botao" disabled={enviando || !atual || !cumpre(regras)}>{enviando ? 'Salvando…' : 'Salvar nova senha'}</button>
        <button type="button" className="botao secundario" disabled={enviando} onClick={onCancelar}>Cancelar</button>
      </div>
    </form>
  );
}

/**
 * Excluir minha conta (seção 28.1): explica o que acontece, pede a senha e um segundo toque.
 * Depois do pedido, o App mostra a tela de conta em exclusão (reativar ou sair).
 */
function ExcluirConta({ email, onCancelar }: { email: string; onCancelar: () => void }) {
  const { parametros, recarregarPiloto } = useSessao();
  const [senhaAtual, setSenhaAtual] = useState('');
  const { enviando, erro, executar } = useAcao();
  const dias = parametros.exclusaoContaDias;

  const pedir = async () => {
    const ok = await executar(async () => {
      const conferida = await supabase.auth.signInWithPassword({ email, password: senhaAtual });
      if (conferida.error) throw new Error('Senha incorreta.');
      await rpc('pedir_exclusao_conta');
    });
    if (ok) await recarregarPiloto();
  };

  return (
    <form className="perfil-foco pilha" onSubmit={(e) => e.preventDefault()} aria-label="Excluir minha conta">
      <div className="cabeca-foco">
        <button type="button" className="link-botao" onClick={onCancelar}>‹ Voltar às configurações</button>
        <h1>Excluir minha conta</h1>
      </div>
      <ul className="lista fraco excluir-conta-lista">
        <li>A conta fica <b>parada por {dias} dias</b>: nesse tempo, é só entrar e tocar em "Reativar minha conta" para voltar como estava.</li>
        <li>Você sai do grid e da fila dos lobbies que ainda não começaram, sem DNS.</li>
        <li>Depois de {dias} dias, a conta é <b>excluída de vez</b> e não volta mais: seu ID da PSN, nome no GT7, e-mail, foto, banner e frase são apagados.</li>
        <li>Os resultados das corridas que você já disputou continuam, como "Piloto removido", para não mudar o PI dos outros pilotos.</li>
        <li>Se você é host de um lobby que ainda não começou, cancele ou passe o host antes.</li>
      </ul>
      <label className="campo">
        <span>Sua senha</span>
        <CampoSenha valor={senhaAtual} onChange={setSenhaAtual} novo={false} />
      </label>
      {erro && <Erro>{erro}</Erro>}
      <div className="acoes-foco">
        <BotaoConfirmar confirmar="Excluir mesmo" onConfirmar={pedir} desabilitado={enviando || !senhaAtual}>
          {enviando ? 'Excluindo…' : 'Excluir minha conta'}
        </BotaoConfirmar>
        <button type="button" className="botao secundario" disabled={enviando} onClick={onCancelar}>Cancelar</button>
      </div>
    </form>
  );
}
