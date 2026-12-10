import { useEffect, useState, type ReactNode } from 'react';
import { useNavigate } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { ehAdministrador, useSessao } from '../lib/sessao';
import { useAcao } from '../lib/usarDados';
import { Markdown } from '../lib/markdown';
import { Erro } from './comuns';
import termos from '../../docs/legal/termos-de-uso.md?raw';
import privacidade from '../../docs/legal/politica-de-privacidade.md?raw';

const EMAIL_PROJETO = 'ignitionracing769@gmail.com';

/**
 * Pop-up do aceite (seção 28): um botão só. Sem caixa para marcar: tocar no
 * botão é o aceite. Ler é opcional ("Ler os termos" abre o texto em abas).
 */
export function PopupTermos({ selo, titulo, intro, botao, enviando, erro, onAceitar, children }: {
  selo?: string;
  titulo: string;
  intro: ReactNode;
  botao: string;
  enviando: boolean;
  erro?: string | null;
  onAceitar: () => void;
  /** O que vai abaixo do botão de aceitar (voltar, sair da conta). */
  children?: ReactNode;
}) {
  const [aba, setAba] = useState<'termos' | 'privacidade'>('termos');
  // Ler é opcional: o texto só abre se o piloto pedir.
  const [lendo, setLendo] = useState(false);

  // Trava a rolagem da página por baixo enquanto o pop-up estiver aberto.
  useEffect(() => {
    const antes = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => { document.body.style.overflow = antes; };
  }, []);

  return (
    <div className="termos-tela" role="dialog" aria-modal="true" aria-labelledby="termos-titulo">
      <div className="termos-caixa">
        <div className="termos-cabeca">
          {selo && <span className="termos-selo">{selo}</span>}
          <h1 id="termos-titulo">{titulo}</h1>
        </div>
        <p className="fraco">{intro}</p>
        {lendo && (
          <>
            <div className="termos-abas" role="tablist">
              <button type="button" role="tab" aria-selected={aba === 'termos'} className={aba === 'termos' ? 'ativa' : ''}
                onClick={() => setAba('termos')}>Termos de uso</button>
              <button type="button" role="tab" aria-selected={aba === 'privacidade'} className={aba === 'privacidade' ? 'ativa' : ''}
                onClick={() => setAba('privacidade')}>Política de privacidade</button>
            </div>
            <div className="termos-texto legal" key={aba} tabIndex={0}>
              <Markdown texto={aba === 'termos' ? termos : privacidade} />
            </div>
          </>
        )}
        {erro && <Erro>{erro}</Erro>}
        <button type="button" className="botao largo" disabled={enviando} onClick={onAceitar}>
          {enviando ? 'Aguarde…' : botao}
        </button>
        <button type="button" className="link-botao" aria-expanded={lendo} onClick={() => setLendo(!lendo)}>
          {lendo ? 'Fechar o texto' : 'Ler os termos (opcional)'}
        </button>
        {children}
      </div>
    </div>
  );
}

/**
 * Contas sem o aceite das versões atuais (de antes do aceite ou depois de uma
 * mudança relevante): pop-up por cima de tudo (topo e barra de baixo), em
 * qualquer página com login, até aceitar. Quem já aceitou não vê nada.
 * Com `previa` (`/admin/previa-termos`, só o administrador, que nunca precisa
 * aceitar), é o mesmo pop-up só para conferir: os botões voltam ao início e
 * nada é gravado.
 */
export function AceitarTermos({ previa = false }: { previa?: boolean }) {
  const { piloto, recarregarPiloto, sair } = useSessao();
  const aceitar = useAcao();
  const navegar = useNavigate();

  if (previa && !ehAdministrador(piloto)) return <Erro>Esta página é só para o administrador.</Erro>;

  const enviar = async () => {
    if (previa) { navegar('/'); return; }
    if (await aceitar.executar(() => rpc('aceitar_termos'))) await recarregarPiloto();
  };

  return (
    <PopupTermos
      selo="Ação necessária"
      titulo="Aceite os termos para continuar"
      intro={<>Olá, <b>{piloto?.psn_id}</b>! Para continuar usando o Racing Ignition, toque em <b>Aceitar e continuar</b>.
        Ao tocar, você aceita os Termos de uso e a Política de privacidade.</>}
      botao="Aceitar e continuar"
      enviando={aceitar.enviando}
      erro={aceitar.erro}
      onAceitar={enviar}
    >
      <p className="fraco" style={{ fontSize: '.9em' }}>
        Não quer aceitar? Você pode sair da conta ou pedir a exclusão dela pelo
        e-mail <a href={`mailto:${EMAIL_PROJETO}?subject=Exclus%C3%A3o%20de%20conta`}>{EMAIL_PROJETO}</a>.
      </p>
      <button type="button" className="link-botao" onClick={() => (previa ? navegar('/') : sair())}>Sair da conta</button>
    </PopupTermos>
  );
}
