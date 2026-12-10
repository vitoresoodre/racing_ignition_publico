import { useRef, useState, type ChangeEvent, type FormEvent } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { rpc } from '../lib/supabase';
import { useSessao } from '../lib/sessao';
import { useAcao } from '../lib/usarDados';
import { usePrevia } from '../lib/previa';
import { EXPLICA_MODO_ENTRADA, MODOS_ENTRADA, NOME_MODO_ENTRADA, trocarEscudo } from '../lib/paddock';
import type { ModoEntrada } from '../lib/tipos';
import { Erro } from '../componentes/comuns';
import { Escudo } from '../componentes/Escudo';
import { RecorteFoto } from '../componentes/RecorteFoto';

/**
 * Criar paddock (líder): nome, sigla, escudo, descrição, modo de entrada e requisitos.
 * Depois de criado, tudo se muda em "Personalizar paddock" (seção 18.14).
 */
export function PaddockForm() {
  const { parametros } = useSessao();
  const navegar = useNavigate();
  const salvar = useAcao();
  const [nome, setNome] = useState('');
  const [sigla, setSigla] = useState('');
  const [descricao, setDescricao] = useState('');
  const [modo, setModo] = useState<ModoEntrada>('convite');
  const [requisitos, setRequisitos] = useState('');
  const [escudo, setEscudo] = useState<Blob | null>(null);
  const [original, setOriginal] = useState<File | null>(null);
  const [recortando, setRecortando] = useState(false);
  const [erroEscudo, setErroEscudo] = useState<string | null>(null);
  const arquivo = useRef<HTMLInputElement>(null);

  const previa = usePrevia(escudo);
  const maxTexto = parametros.paddockTextoMax;
  const maxRequisitos = parametros.paddockRequisitosMax;
  const siglaLimpa = sigla.trim().toUpperCase();
  const erros = {
    nome: nome.trim().length < 3 || nome.trim().length > 30 ? 'De 3 a 30 caracteres.' : null,
    sigla: !/^[A-Z0-9]{2,4}$/.test(siglaLimpa) ? 'De 2 a 4 letras ou números.' : null,
    descricao: descricao.length > maxTexto ? `No máximo ${maxTexto} caracteres.` : null,
    requisitos: requisitos.length > maxRequisitos ? `No máximo ${maxRequisitos} caracteres.` : null,
  };
  const valido = !Object.values(erros).some(Boolean);

  const escolher = (e: ChangeEvent<HTMLInputElement>) => {
    const f = e.target.files?.[0];
    e.target.value = '';
    if (!f) return;
    if (!f.type.startsWith('image/')) { setErroEscudo('Escolha um arquivo de imagem.'); return; }
    setErroEscudo(null);
    setOriginal(f);
    setRecortando(true);
  };

  const enviar = async (e: FormEvent) => {
    e.preventDefault();
    if (!valido) return;
    let destino = '';
    const ok = await salvar.executar(async () => {
      destino = await rpc<string>('criar_paddock', {
        p_nome: nome, p_sigla: siglaLimpa, p_descricao: descricao || null, p_modo_entrada: modo, p_requisitos: requisitos || null,
      });
      if (escudo) await trocarEscudo(escudo, destino, null);
    });
    // Se só o escudo falhou, o paddock já existe: segue para a página dele.
    if (ok || destino) navegar(`/paddock/${destino}`, { replace: true });
  };

  if (recortando && original) {
    return (
      <div className="perfil-foco pilha">
        <h1>Escudo</h1>
        <RecorteFoto arquivo={original}
          onConfirmar={(recortado) => { setEscudo(recortado); setRecortando(false); }}
          onCancelar={() => setRecortando(false)} />
      </div>
    );
  }

  // Revisão de 15/11 (esboço docs/prototipo/paddock-revisao-2.html): escudo no centro, nome e sigla lado a lado,
  // contadores no rótulo e o Criar fixo embaixo.
  return (
    <form className="pz pz-criar" onSubmit={enviar}>
      <header className="pz-cab">
        <Link to="/paddocks" className="pz-voltar" aria-label="Voltar">‹</Link>
        <span><b>Criar paddock</b></span>
      </header>

      <div className="pz-escudo">
        <Escudo caminho={null} previa={previa} sigla={siglaLimpa || '?'} tamanho={84} />
        <input ref={arquivo} type="file" accept="image/*" hidden onChange={escolher} />
        <span className="linha-acoes">
          <button type="button" className="botao secundario pequeno" disabled={salvar.enviando} onClick={() => arquivo.current?.click()}>
            {escudo ? 'Trocar escudo' : 'Escudo'}
          </button>
          {escudo && (
            <button type="button" className="botao secundario pequeno" disabled={salvar.enviando} onClick={() => setEscudo(null)}>Tirar</button>
          )}
        </span>
        {erroEscudo && <small className="erro-campo">{erroEscudo}</small>}
      </div>

      <div className="pz-dois">
        <label className="campo">
          <span className="pz-rot">Nome <small className={nome && erros.nome ? 'invalido' : undefined}>{nome.trim().length}/30</small></span>
          <input value={nome} onChange={(e) => setNome(e.target.value)} maxLength={30} required aria-invalid={!!nome && !!erros.nome} />
        </label>
        <label className="campo">
          <span className="pz-rot">Sigla</span>
          <input value={sigla} onChange={(e) => setSigla(e.target.value.toUpperCase())} maxLength={4} required
            autoCapitalize="characters" autoCorrect="off" spellCheck={false} aria-invalid={!!sigla && !!erros.sigla} />
        </label>
      </div>
      {nome && erros.nome && <small className="erro-campo">Nome: {erros.nome}</small>}
      {sigla && erros.sigla && <small className="erro-campo">Sigla: {erros.sigla}</small>}

      <label className="campo">
        <span className="pz-rot">Descrição <small className={erros.descricao ? 'invalido' : undefined}>{descricao.length}/{maxTexto}</small></span>
        <textarea value={descricao} onChange={(e) => setDescricao(e.target.value)} rows={3} maxLength={maxTexto + 20}
          placeholder="Opcional" aria-invalid={!!erros.descricao} />
      </label>

      <div className="campo">
        <span className="pz-rot">Como entrar</span>
        <div className="pz-seg" role="group" aria-label="Modo de entrada">
          {MODOS_ENTRADA.map((m) => (
            <button key={m} type="button" aria-pressed={modo === m} onClick={() => setModo(m)}>{NOME_MODO_ENTRADA[m]}</button>
          ))}
        </div>
        <small className="pz-dica">{EXPLICA_MODO_ENTRADA[modo]}</small>
      </div>

      <label className="campo">
        <span className="pz-rot">Requisitos <small className={erros.requisitos ? 'invalido' : undefined}>{requisitos.length}/{maxRequisitos}</small></span>
        <textarea value={requisitos} onChange={(e) => setRequisitos(e.target.value)} rows={2} maxLength={maxRequisitos + 20}
          placeholder="Opcional · ex.: inscrito no meu canal" aria-invalid={!!erros.requisitos} />
      </label>

      <div className="barra-acao pz-barra">
        {salvar.erro && <Erro>{salvar.erro}</Erro>}
        <button className="botao largo" disabled={salvar.enviando || !valido}>
          {salvar.enviando ? 'Salvando…' : 'Criar paddock'}
        </button>
        <small className="pz-dica">Fundo, cor, links e moderadores depois, em Personalizar.</small>
      </div>
    </form>
  );
}
