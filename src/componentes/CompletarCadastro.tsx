import { useState, type FormEvent } from 'react';
import { rpc } from '../lib/supabase';
import { useSessao } from '../lib/sessao';
import { useAcao } from '../lib/usarDados';
import { NOME_GT7_MAX, requisitosNomeGt7 } from '../lib/nomeGt7';
import { Erro } from './comuns';
import { cumpre, Requisitos } from './Senha';

/**
 * Contas criadas antes do nome no GT7 passar a ser obrigatório: o site pede
 * o nome logo depois do login, antes de qualquer outra tela.
 */
export function CompletarCadastro() {
  const { piloto, recarregarPiloto, sair } = useSessao();
  const [nome, setNome] = useState('');
  const salvar = useAcao();
  const regras = requisitosNomeGt7(nome);

  const enviar = async (e: FormEvent) => {
    e.preventDefault();
    if (!cumpre(regras)) return;
    if (await salvar.executar(() => rpc('definir_nome_gt7', { p_nome: nome }))) await recarregarPiloto();
  };

  return (
    <form className="pilha" onSubmit={enviar} style={{ maxWidth: 440, margin: '0 auto' }}>
      <h1>Complete seu cadastro</h1>
      <p className="fraco">
        Olá, <b>{piloto?.psn_id}</b>! Agora o Racing Ignition também guarda o seu <b>nome no GT7</b>, o que aparece para os
        outros na tela de resultado da corrida. O host usa esse nome para lançar o resultado.
      </p>
      <label className="campo">
        <span>Nome no GT7</span>
        <input value={nome} onChange={(e) => setNome(e.target.value)} maxLength={NOME_GT7_MAX + 10} required autoFocus
          autoCapitalize="off" autoCorrect="off" spellCheck={false} aria-describedby="dica-gt7 regras-gt7" />
        <small id="dica-gt7">Se for igual ao seu ID da PSN, repita aqui. Dá para mudar depois no perfil.</small>
        {nome && <Requisitos lista={regras} id="regras-gt7" />}
      </label>
      {salvar.erro && <Erro>{salvar.erro}</Erro>}
      <button className="botao largo" disabled={salvar.enviando || !cumpre(regras)}>
        {salvar.enviando ? 'Salvando…' : 'Salvar e continuar'}
      </button>
      <button type="button" className="link-botao" onClick={() => sair()}>Sair da conta</button>
    </form>
  );
}
