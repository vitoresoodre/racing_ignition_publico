# Racing Ignition — Especificação funcional

Versão 1.3 · 26/09/2026 (nome no GT7 em 28/09) · Regras fechadas, pronto para modelagem de banco e implementação.

> **Módulo PI religado em 02/10/2026** (pedido do Vitor), depois de ficar desligado de 28/09 a 02/10. Valem todas as regras de PI, ranking, resultado e comissário. A **seção 0** descreve como o app fica se o parâmetro `modulo_pi` voltar a 0.

> **Versão do cálculo do PI em vigor: 4.0** (histórico em `docs/versoes-pi.md`): pontos de 25 a 0 só entre quem terminou; DNF e DSQ −15; DNS −25 (seção 32).

> **Pontos de 25 a 0 por corrida desde 05/10/2026** (seção 31): o 1º leva 25, o último 0, proporcionalmente; quem corre não perde pontos; DNS −25. O Elo das seções 10.2 a 10.5 fica como modelo antigo (`modo_pontos` = 0).

> **PI por turnos desde 05/10/2026** (seção 30): PI inicial 1300, ranking com 1 corrida nos últimos 30 dias, divisões por decil no fechamento de cada turno de 30 dias e reinício suave do PI. As seções 10.6 (último passo), 12, 13 e 15 ficam como o modelo antigo (`modo_divisao` = 0).

Plataforma online para organizar lobbies (salas) de corrida do **Gran Turismo 7**. Pilotos encontram e entram em lobbies, o host publica o resultado ao final, e cada corrida competitiva atualiza o rating dos participantes: o **PI (Pontos Ignition)**.

---

## 0. Módulo PI desligado

Parâmetro `modulo_pi` (1 ligado, 0 desligado; hoje **1**, religado em 02/10). Nada é apagado: com ele ligado, tudo volta a ser como descrito nas outras seções.

Com o módulo desligado:
- **Só lobby amistoso.** A escolha competitiva/amistosa some do "Criar lobby" (o banco recusa competitiva); carro, BoP, pneus, paradas e demais opções da amistosa continuam. Lobbies competitivos agendados na hora da mudança viraram amistosos.
- **Sem resultado.** Depois do início, o lobby fica **"Na pista"** e passa a **"Encerrado"** sozinho **2 h depois** (parâmetro `encerramento_auto_horas`). O host pode tocar em **"Encerrar lobby"** a qualquer momento depois do início. Não há prazo de 48 h (comissário) nem cancelamento automático de 7 dias, nem DNS.
- **Escondido para pilotos e comissários:** PI, divisões, ranking (menu, página e guia do PI), gráfico e números do perfil, faltas, tela de resultado e painel do comissário. No menu de baixo, Avisos ocupa o lugar do Ranking.
- **O administrador continua vendo tudo** (PI, divisões, ranking, perfil completo e painel do comissário).
- **Competitiva de teste do administrador** (02/10): só ele pode criar lobby competitivo. A corrida segue as regras da competitiva (print obrigatório para o host, contestação pelos pilotos do resultado, painel do comissário), mas a publicação **não mexe no PI nem gera DNS** enquanto o módulo estiver desligado. Aparece com o selo "Competitiva de teste, sem PI". O administrador também vê "Enviar resultado" nos lobbies que começaram.
- **Minhas corridas:** "Corridas que participei" lista os lobbies encerrados em que o piloto estava no grid; nos lobbies criados, os que estão na pista pedem para o host encerrar.

---

## 1. Escopo

### Dentro (versão 1)
- Somente Gran Turismo 7 (PS4 e PS5 jogam juntos; sem filtro de plataforma). **Desde 26/10, lobby de F1 25, com crossplay pelo EA ID (seção 62); amistoso e, desde 28/10, também competitivo, no mesmo PI (62.11).**
- Piloto identificado pelo **ID da PSN**, digitado no cadastro, junto com o **nome no GT7**.
- Site pensado primeiro para o celular, instalável na tela inicial (PWA), com notificações do navegador.
- Lobbies competitivos (valem PI) e amistosos (não valem PI), com grid, fila de espera, confirmação de presença, adiamento e cancelamento.
- Resultado enviado pelo host via CSV ou ordem manual.
- PI único por piloto, divisões, ranking e perfil.
- Qualquer piloto entra em qualquer lobby, independentemente da divisão.
- Tipos de usuário: piloto, comissário, administrador.

### Fora (versão 1)
- Confirmação do resultado pelos pilotos e contestações.
- Campeonatos e pontos de campeonato.
- Login integrado com a PSN (a Sony não oferece publicamente).
- Mensagens externas (e-mail, Discord, WhatsApp).
- Outros jogos (desde 26/10, a exceção é o lobby amistoso de F1, seção 62).

---

## 2. Glossário

| Termo | Significado |
|---|---|
| Lobby | Sala de corrida criada no app, com pista, categoria, horário e regras. |
| Host | Piloto que cria o lobby. Abre a sala no jogo, publica o resultado, aplica DSQ, pode adiar/cancelar. |
| PI (Pontos Ignition) | Rating de habilidade do piloto. Começa em 1500. Não confundir com o PP do GT7 (desempenho do carro) nem com DR/SR oficiais. |
| Rating × Ranking | Rating é o número (1623 PI). Ranking é a posição na lista (12º). |
| BoP | *Balance of Performance*. Equaliza os carros de uma categoria; com ele ligado, o jogo bloqueia modificações. |
| Categoria Gr. | Categorias de corrida do GT7 (Gr.1, Gr.3, Gr.4…). Únicas usadas em competitivas. |
| Provisório | Piloto com menos de 8 corridas competitivas. |
| Estabelecido | Piloto com 8 ou mais corridas competitivas. |
| K | Fator que define a variação máxima de PI numa corrida. |
| Confronto | Comparação entre dois pilotos da mesma corrida. |
| Snapshot | Cópia dos PIs de todos antes do cálculo; toda a corrida usa esses valores. |
| Divisão | Faixa de PI: Faísca, Chama, Combustão, Ignição. |
| Comissário | Usuário escolhido pelo administrador para resultados pendentes e correções. |
| Código da sala | Código da sala no GT7, informado pelo host. No máximo 6 caracteres (limite do jogo). |
| Confirmação de presença | Clique indicando que o piloto está na sala do jogo. Abre 30 min antes. |
| Fila de espera | Pilotos aguardando vaga num lobby lotado, por ordem de chegada. |
| Início do lobby (largada) | Horário marcado do lobby, quando os pilotos entram na sala. **Todos os prazos contam dele.** Nesta especificação "largada" significa esse horário; na tela e nos avisos o termo usado é "início do lobby". |
| Início da corrida | Hora em que a corrida começa de fato no jogo. Só informativo, nenhuma regra usa. |
| Nome no GT7 | Nome que aparece para os outros dentro do GT7 (na tela de resultado). Pode ser diferente do ID da PSN. |

---

## 3. Usuários e cadastro

| Tipo | Pode fazer |
|---|---|
| Piloto | Entrar e criar lobbies; como host, publicar/corrigir o resultado dos próprios lobbies, adiar e cancelar; ver ranking e perfis. |
| Comissário | Tudo do piloto + ver corridas pendentes há mais de 24 h, publicar/corrigir resultado no lugar do host, aplicar DSQ, mudar o tipo da corrida (competitiva → amistosa, anulando o efeito no PI), ver o registro de edições. **Não pode cancelar lobby.** |
| Administrador | Tudo do comissário + escolher comissários (individualmente). |

### Cadastro
- O piloto digita o **ID da PSN**, que é o nome dele no app, e o **nome no GT7** (obrigatório; se for igual ao ID da PSN, repete).
- Cada ID da PSN só pode estar em uma conta. O nome no GT7 **pode repetir** entre contas.
- **Nome no GT7:** 1 a 30 caracteres, espaços e acentos permitidos, sem `;` nem `,` (atrapalhariam o CSV). O piloto muda no "Editar perfil". Aparece abaixo do ID da PSN no grid e na fila do lobby, na ordem manual do resultado e no perfil (quando diferente do ID).
- **Contas antigas** (de antes do nome no GT7): logo depois do login, o site mostra "Complete seu cadastro" e só libera o resto depois de preenchido. Sem ele, o banco também não deixa entrar em lobby, na fila nem criar lobby.
- Sem verificação automática do ID. Só o formato é conferido: 3 a 16 caracteres, começando com letra, apenas letras, números, `-` e `_`.
- **E-mail:** qualquer e-mail válido do piloto (não precisa ser o da PSN). Recebe o link de confirmação e o de nova senha.
- **Conferir o e-mail** (27/10, v2.16.0): a janela do aceite dos termos mostra o e-mail digitado, em destaque, para conferir antes de criar a conta ("Voltar" para corrigir). **Conta que nunca confirmou o e-mail não segura o ID** (seção 47.2a): quem errou o e-mail cria a conta de novo com o mesmo ID e o e-mail certo.
- **Olhe no spam** (17/11, v2.79.2; esboço `docs/prototipo/aviso-spam-cadastro.html`): aviso grande em laranja, com as pastas Spam, Lixo eletrônico e Promoções, em três lugares: no topo do formulário de criar conta, menor na janela do aceite dos termos e, depois de criar, embaixo do "Conta criada!" na tela de entrar (até trocar de tela). Quem só entra não vê. Só na tela (`AvisoSpam` em `src/paginas/Entrar.tsx`).
- **Senha:** pelo menos 8 caracteres, com pelo menos uma letra e um número. Vale no cadastro e na nova senha. A tela mostra os requisitos e só libera o botão quando todos forem cumpridos.

### Perfil
- Foto (opcional; o piloto escolhe o trecho num visor com círculo, arrastando e aproximando, e o site grava em 256×256; sem foto, mostra as iniciais) e frase de status (opcional, até 80 caracteres). Cada piloto edita as suas no próprio perfil. A foto também aparece no grid e na fila do lobby, nas vagas da prévia e no ranking.
- Ordem da tela: identidade (foto, nome, frase, selos de divisão e papel; "Editar perfil" abre uma tela **em foco**, sem o resto do perfil, com foto (prévia antes de gravar), nome no GT7 e frase, gravados juntos em "Salvar alterações" ou descartadas em "Cancelar") → PI (com a posição no ranking; para provisório, uma barra de 8 segmentos explicando quantas competitivas faltam e que amistosas e faltas não contam) e gráfico → números (Corridas, Vitórias e Pódios em destaque; DNF, DSQ e faltas numa linha menor) → últimas corridas → Conta (só no próprio perfil: Avisos e notificações, **Trocar senha** (tela em foco; pede a senha atual e a nova com os mesmos requisitos do cadastro), Painel do comissário, Usuários, e "Sair da conta" separado).
- ID da PSN, PI e divisão (ou "Provisório X de 8"), posição no ranking (se ativo).
- Gráfico de evolução do PI.
- Corridas, vitórias, pódios, DNFs, DSQs e faltas (DNS em competitivas).
- Últimas corridas com posição e variação de PI.

---

## 4. Páginas

| Página | Conteúdo |
|---|---|
| Login / Cadastro | E-mail e senha, "Esqueci a senha", cadastro com ID da PSN. Luzes de largada no topo: em loop quando paradas; ao entrar, acendem enquanto o login é conferido e apagam juntas quando dá certo (piscam se der erro); um toque nelas dá uma largada. |
| Início (painel) | Home depois do login (o login leva sempre para cá, mesmo vindo de um link de lobby): saudação com o PI e a divisão do piloto e atalhos para Lobbies, Criar lobby, Minhas corridas, Ranking, Meu perfil, Avisos (com não lidos) e, para comissários, o Painel do comissário. O ícone do topo e o botão central em destaque da barra de baixo (celular) sempre levam para cá; no menu do computador, Início é o primeiro item. |
| Lobbies | Lista com nome, host, pista, categoria, tipo, vagas, horário, status. Busca e filtros (região, só com vaga, tipo). Tocar num lobby abre a página do lobby (a prévia, folha no celular e painel ao lado no computador, saiu em 13/11, v2.69.1, a pedido do Vitor, para ter menos consultas ao banco). A página do lobby mostra o traçado da pista quando houver (Interlagos, Monza, Spa, Nürburgring GP; créditos em `docs/creditos-pistas.md`); as demais usam um desenho padrão. |
| Detalhe do lobby | Cada informação aparece uma vez e só o que vale agora (conforme o horário e o papel). **Cabeçalho compacto:** status, tipo e ícone de compartilhar; nome; "horário · dia, em quanto tempo · Host". **Cartão da pista:** traçado, pista, categoria/carro e BoP, e as regras principais numa linha (duração, pneus, obrigatórios, paradas); clima, dano, desgaste, combustível, velocidade de reabastecimento, multiplicador do Sistema de Ultrapassagem e região em "Ver todas as regras". **Código da sala** (**visível só para o host e para quem está no grid**): host sem código vê o aviso "Informe o código até HH:MM" com o campo; com código, o código e "Trocar"; piloto do grid vê o código com Copiar, ou "O código aparece aqui até HH:MM"; os demais não veem nada. **Grid** com as vagas em luzes (ex.: 1/16), "Host ✓" na linha do host e, a partir da confirmação, "✓ Confirmado" ou "Aguardando"; o host confirma por um piloto na linha dele. "Sair do grid"/"Sair da fila" ficam discretos embaixo do grid (com o aviso de DNS quando valer); a fila vem abaixo, mais apagada. **Gerenciar lobby** (só host, recolhido, some na largada): adiar e **Cancelar lobby** (para o host, sair é cancelar; pede confirmação). **Barra fixa embaixo com uma única ação**: entrar no grid/fila, informar código (host), confirmar presença, copiar código ou enviar resultado; sem ação, a barra não aparece. |
| Criar lobby | Nome, pista, tipo, categoria Gr. (competitiva) ou carro livre (amistosa; desde 05/10 o campo "Carro ou marca única" sugere, enquanto digita, as marcas do GT7 como "Porsche (marca única)", e o texto continua livre), BoP (fixo ligado na competitiva), **início do lobby** (o horário de sempre: todos os prazos contam dele) e **início da corrida** (obrigatório na tela, só informativo, até 4 h depois do início do lobby; guardado como diferença em minutos, então acompanha um adiamento), voltas/tempo, vagas, **regras do host** (opcional: uma por linha, até 5 regras de 120 caracteres, configurável; aparecem numa faixa laranja no cartão da pista — a primeira e "+N regras" —, com selo "Regras extras" na lista de lobbies e o aviso "Ao entrar, você aceita as regras do host" no botão de entrar; o host edita em "Editar lobby" até o início do lobby (5.7), e grid e fila são avisados; quebrar uma regra do host é motivo de DSQ), pneus permitidos, parada obrigatória nos boxes, desgaste, combustível, **velocidade de reabastecimento** e **multiplicador do Sistema de Ultrapassagem** (02/10: opcionais, campo livre de até 20 caracteres, o host digita como aparece no GT7), clima, dano (Nenhum, Leve, Pesado ou Campeonato, o mais forte do jogo), horário, código da sala (opcional na criação; **no máximo 6 caracteres**, limite do GT7, conferido também no banco). **Pneus** em lista, por grupo do GT7: Conforto, Esportivo e Corrida (Duro, Médio, Macio), Terra e Neve. Intermediário e Chuva forte não entram na lista: são sempre liberados, em qualquer corrida. O host pode marcar, entre os permitidos, **pneus obrigatórios** (cada piloto usa cada um pelo menos uma vez na corrida; opcional). Na **competitiva**, os pneus permitidos e a parada obrigatória (sem parada até o máximo configurável, hoje 3 paradas) são obrigatórios, e só entram pneus de Corrida; na amistosa, são opcionais e vale qualquer grupo. O banco recusa lobby fora dessas regras. |
| Resultados | Host: CSV ou ordem manual → conferência com avisos → publicação. Mostra a variação de PI. |
| Ranking | Estabelecidos ativos nos últimos 60 dias, filtro por divisão (botões nas cores das divisões, animados). Botão **"Como funciona o PI"** baixa o guia em PDF (`docs/guia-pi/`), guardado num espaço privado: só quem tem login baixa. Mostra a data da última atualização da lista e, em cada piloto, quando o PI dele mudou pela última vez. Exige login. |
| Perfil | Ver seção 3 para os dados. Ordem da tela: identidade → **Paddocks** (linha com rótulo e chips de escudo, sigla/nome e papel, com rolagem horizontal; some sem paddock) → **Participação** (lobbies disputados, lobbies criados, membro desde; vale com o módulo PI desligado) → **Desempenho** (PI, barra do provisório com "X/8", gráfico e números; sem competitivas, só "Ainda sem corridas competitivas."; com o módulo PI desligado, só o administrador vê, com o aviso "Visível só para você") → Últimas corridas → **Conta** (Avisos e notificações, Trocar senha) → **Administração** (Painel do comissário, Usuários; só para quem tem o papel) → Sair da conta. Exige login. |
| Minhas corridas | Em evidência só o que vale agora; o resto fica num **histórico recolhido**, que só carrega ao ser aberto, com filtro de **período** (30 dias, 3 meses, 12 meses, tudo) e "Carregar mais" (20 por vez). Aba **Corridas que participei**: próximas (inscrito ou na fila), as 3 mais recentes (posição e variação de PI) e o histórico. Aba **Lobbies criados**: aguardando você (na pista, aguardando resultado, com os comissários, com prazo), próximos, os 3 mais recentes encerrados e o histórico. |
| Painel do comissário | Corridas pendentes há mais de 24 h e correção de qualquer resultado. |
| Usuários (só administrador) | Topo com o resumo (contas, admins, comissários, líderes) e "+ Incluir". Busca (ID da PSN ou e-mail), filtro com contadores (Todos, E-mail não confirmado, Nunca entraram, Novos em 7 dias, Comissários, Líderes do paddock, Administradores) e ordem (Mais recentes, Último acesso, A–Z) numa linha; **nada é carregado até escolher um filtro ou buscar**, 50 por vez com "Carregar mais" (até 200). Lista compacta, uma linha por conta e sem botões: foto, ID da PSN, selos (Admin, Comissário, Líder), e-mail, criação e último acesso, alertas "e-mail pendente" e "nunca entrou" (PI e competitivas só com o módulo PI). Tocar numa conta abre a folha **Gerenciar usuário** (como a prévia do lobby): papel piloto/comissário, Líder do paddock (tirar suspende o paddock dele), **definir senha nova** e **trocar o e-mail de login** (já confirmado), **confirmar o e-mail** (se pendente), ver perfil e, numa zona de perigo, excluir (pede um segundo toque). Incluir conta: ID da PSN, nome no GT7, e-mail e senha inicial (e-mail já confirmado). Só exclui conta sem histórico (lobbies, inscrições, resultados, PI); administradores não são excluídos nem mudam de papel por aqui, e a própria conta não se exclui. |
| Apoie o criador (pública) | **Fora do ar desde 20/10** (pedido do Vitor: sem link na v1.86.2 e sem a página na v1.86.3; `/apoie` cai em "Página não encontrada"). O código continua em `src/paginas/Apoie.tsx` e `public/apoie/pix.svg`: para voltar, é recolocar a rota no `src/App.tsx`. Mostra o QR code do Pix (chave aleatória do criador) e o botão "Copiar código Pix" (copia e cola). O QR fica em `public/apoie/pix.svg`, gerado a partir do código. |

---

## 5. Ciclo de vida do lobby

```
CRIAÇÃO → pilotos entram no grid; com o grid cheio, entram na fila de espera
  ↓ sair do grid antes de 15 min da largada: sem penalidade
30 MIN ANTES
  → código da sala obrigatório (se faltar: aviso ao host e aos pilotos)
  → abre a confirmação de presença (piloto confirma, ou o host confirma por ele)
15 MIN ANTES
  → sair do grid a partir daqui: DNS (só competitiva), menos se tiver alguém na fila: aí a vaga vai para o 1º da fila e quem sai não leva DNS (seção 5.1b)
10 MIN ANTES
  → lembrete a quem está no grid e ainda não confirmou: a confirmação está acabando (seção 5.1a)
5 MIN ANTES
  → quem não confirmou perde a vaga (DNS em competitiva); 1º da fila entra e é notificado
  → só sai quem tiver alguém da fila para ocupar a vaga; se a fila estiver vazia, ninguém é removido
  → com mais não confirmados do que pilotos na fila, perde a vaga primeiro quem entrou no grid por último
LARGADA
  → sem código da sala: lobby cancelado pelo sistema; na competitiva com o mínimo de pilotos no grid, o host perde 25 PI (seção 5.11)
  → sala fecha: sem inscrições, fila encerrada (sem penalidade), grid congelado
  → tipo competitiva/amistosa travado
  → host não pode mais adiar nem cancelar
1 H APÓS A LARGADA
  → status passa de "Na pista" para "Aguardando resultado" (host já pode publicar antes)
FIM DA CORRIDA
  → host envia o resultado → confere → publica → PI calculado
  → sem resultado 24 h após a largada → vai para o comissário
  → sem ação 7 dias após a largada → cancelada automaticamente (ninguém tem o PI alterado)
```

### 5.1 Fila de espera
- Ordem de chegada. Vaga aberta antes da largada → 1º da fila entra automaticamente e é notificado.
- **Quem sobe da fila já entra com a presença confirmada** (desde 20/10, pedido do Vitor: "assim não temos problemas de puxar alguém e ele não estar confirmado"; migration `20261020020000_fila_entra_confirmado.sql`). Vale para todo caminho que puxa da fila (saída, remoção, vaga a mais no Editar, remoção dos 5 min, suspensão, troca de classe, exclusão de conta), que passam por `promover_fila`; `confirmado_por` = 'piloto'. O aviso diz "…você entrou no grid de "…", já com a presença confirmada." e o aviso dos 30 min não vai para ele. Na remoção dos 5 min, quem subiu da fila não perde mais a vaga. Quem já tinha subido sem confirmar, em lobby aberto, foi confirmado na migration (3 pilotos). Antes (até 20/10): quem entrava pela fila também precisava confirmar. O lobby secundário (seção 53) não é "subir da fila": o piloto entra no outro lobby pelas regras normais.
- **Lembrete da confirmação acabando** (5.1a; 23/10, pedido do Vitor): `lembrete_confirmacao_min_antes` (10) minutos antes da largada, quem está no grid e ainda não confirmou recebe um aviso com push (tipo `confirmacao_acabando`). Com fila: "A confirmação de presença de "…" acaba às HH:MM. Confirme agora ou a vaga vai para a fila." (HH:MM = o momento da remoção, 5 min antes). Sem fila: "Você ainda não confirmou a presença em "…". Confirme até HH:MM." O host não recebe; etapa de campeonato "A completar" fica de fora. Uma vez por horário de largada (`lobby.lembrete_confirmacao_para`): depois de um adiamento, vale de novo. Função `lembrete_confirmacao()`, fora do `tick()`, chamada a cada minuto pela tarefa `racing-ignition-lembrete` (migration `20261023000000_lembrete_confirmacao.sql`). 0 no parâmetro desliga.
- Na remoção de 5 min antes, cada piloto da fila substitui um não confirmado, começando por quem entrou no grid por último (`entrou_grid_em` mais recente). Não confirmados que sobram sem substituto continuam no grid.
- Quem entra pela fila a **menos de 30 min da largada** fica isento de DNS: pode sair sem DNS e, se ficar no grid e não largar, fica fora do resultado (sem DNS e sem PI; desde 07/10, v1.20.2). Se correr, entra no resultado normalmente.
- Na largada, a fila é encerrada e avisada, sem penalidade.
- **Saída do grid: janela de 15 min e saída livre com fila** (5.1b; 06/11, pedido do Vitor; migration `20261106000000_saida_com_fila_sem_dns.sql`). Na competitiva, quem sai do grid só leva DNS a partir de **15 min** antes da largada (`saida_sem_penalidade_min_antes` = 15; até 06/11 eram 30). E, mesmo dentro dos 15 min, **quem sai com alguém na fila não leva DNS**: a vaga vai para o 1º da fila (no multiclasse, só conta a fila da classe de quem sai). Basta um piloto na fila. Vale para o "Sair do grid" e para quem sai do paddock (`saida_voluntaria_gera_dns`, que usa `saida_gera_dns` e `saida_tem_fila`). **Não vale** para quem perde a vaga 5 min antes por não confirmar presença (essa remoção só acontece com fila e continua dando DNS) nem para a Corrida 2 do lobby estruturado depois da largada da Corrida 1 (seção 61.3). A confirmação de presença continua abrindo 30 min antes e a isenção de quem sobe da fila continua em 30 min (`isencao_fila_min_antes`). Na página do lobby, o aviso vermelho do DNS só aparece sem fila; com fila, "Tem piloto na fila: se sair agora, a vaga vai para ele e você não leva DNS." Teste: `supabase/tests/saida_com_fila.sql` ("OK: saída com fila passou").

### 5.2 Adiamento
- Só o host, só até a largada. Novo horário posterior ao atual. Sem limite de adiamentos (por enquanto).
- Grid e fila notificados; selo **Adiado** com horário antigo → novo.
- Grid e fila mantidos; código da sala continua (host pode trocar).
- **Quem já confirmou a presença continua confirmado** e não precisa confirmar de novo (desde 12/10, v1.50.0, pedido do Vitor depois de um problema num lobby adiado; antes o adiamento zerava as confirmações; migration `20261012110000_adiar_mantem_presenca.sql`). Para quem ainda não confirmou, o ciclo de 30 min / 5 min recomeça pelo novo horário. O aviso do adiamento diz que quem já confirmou continua confirmado, e o aviso "confirmação aberta" dos 30 min vai **só para quem ainda não confirmou** (v1.50.1, migration `20261012120000_aviso_confirmacao_so_pendentes.sql`; o host, que entra confirmado, também deixa de receber).
- Após um adiamento, **qualquer piloto sai sem penalidade até o novo horário**, inclusive quem perde a vaga por não confirmar presença.

### 5.3 Cancelamento
- Só o host, só até a largada. Ninguém é punido. Grid e fila notificados.
- Depois da largada, só existe o cancelamento automático do sistema (7 dias sem resultado).

### 5.4 Status do lobby

| Status | Quando |
|---|---|
| Aberto | Aceitando inscrições. |
| Lotado | Grid cheio; só fila. |
| Adiado (selo) | Junto com Aberto/Lotado, com o novo horário. |
| Na pista | Da largada até 1 h depois; inscrições fechadas. |
| Aguardando resultado | A partir de 1 h após a largada, sem resultado publicado. |
| Com comissário | Mais de 24 h desde a largada sem resultado. |
| Publicado | Resultado oficial; PI calculado. |
| Cancelado | Pelo host (antes da largada) ou pelo sistema (7 dias sem resultado). |

### 5.5 Host no grid e reentrada
- O host entra no grid automaticamente ao criar o lobby, com a **presença já confirmada** (o adiamento não mexe nas confirmações, seção 5.2), e nunca perde a vaga.
- **O host não sai do lobby que criou.** Para sair, ele desfaz o lobby: é o mesmo que cancelar (só até a largada; grid e fila são avisados; ninguém é punido).
- Quem sai (ou perde a vaga) pode entrar de novo enquanto o lobby estiver aberto, no grid se houver vaga ou no fim da fila. Um DNS já gerado **não é apagado** pela reentrada: só deixa de valer se o piloto estiver no grid na largada.
- **Sair com a presença confirmada** (01/10): o "Sair do grid" abre uma **janela de aviso** ("Sair com presença confirmada?": o host conta com você, a vaga vai para o 1º da fila, para voltar precisa entrar e confirmar de novo; e o aviso de DNS quando valer). Sem presença confirmada, continua o segundo toque simples.

### 5.6 Host remove piloto (01/10)
- O host (em lobby de paddock, também o líder e os moderadores com a permissão "Cancelar e adiar lobbies"; o administrador sempre) pode **remover** qualquer piloto do grid até a largada, **mesmo com a presença confirmada**. Botão "Remover" na linha do piloto no grid. O host não pode ser removido.
- Piloto **confirmado**: abre uma **janela de aviso** ("Remover piloto confirmado?") antes de remover. Não confirmado: segundo toque ("Remover mesmo").
- **Sem penalidade** (não gera DNS). A vaga vai para o 1º da fila. O piloto recebe o aviso "Você foi removido de "…" pelo host" ("pela organização", quando quem remove não é o host).
- O removido **não pode entrar de novo** naquele lobby; a tela mostra "O host removeu você deste lobby". (Função `remover_piloto_lobby`, coluna `inscricao.removido_pelo_host`.)

### 5.7 Host edita o lobby (03/10)
- O host (em lobby de paddock, também o líder e os moderadores com a permissão "Cancelar e adiar lobbies"; o administrador sempre) pode **editar o lobby até o início do lobby** (largada), em "Gerenciar lobby" → "Editar lobby" (`/lobby/:id/editar`, o mesmo formulário do Criar lobby, preenchido).
- **Muda:** nome, pista, região, categoria (competitiva) ou carro, BoP e "Só carros de rua" (amistosa), vagas, duração, desgaste, combustível, velocidade de reabastecimento, Sistema de Ultrapassagem, clima, dano, fantasma, pneus permitidos e obrigatórios, trocar de composto, parada obrigatória, regras do host e início da corrida (informativo).
- **Não muda:** o **tipo** (amistosa/competitiva), o **início do lobby** (só pelo adiamento, 5.2), o lugar (público ou paddock) e o código da sala (tem o próprio campo).
- **Código da sala depois da largada** (19/10, pedido do Vitor; v1.85.0): o código continua podendo ser trocado depois que a corrida começa (a sala caiu e o host abriu outra), pelo "Trocar" do cartão do código, até o lobby terminar (resultado publicado, encerrado ou cancelado). Quem troca é o mesmo de antes (host; em lobby do paddock, também quem tem a permissão "sala"). Toda troca de código, antes ou depois da largada, avisa o grid: "O código da sala de "…" mudou: NOVO." (o primeiro código continua "está disponível"; v1.85.2). (Função `definir_codigo_sala`.)
- As regras da competitiva continuam valendo na edição (categoria Gr., BoP ligado, só pneus de Corrida, parada obrigatória informada).
- **Vagas só aumentam** (05/10, pedido do Vitor; antes podiam diminuir até o tamanho do grid), até o máximo de 16; vagas a mais puxam a fila na hora.
- **Só aviso:** grid e fila recebem "“…” mudou (pista, vagas, …). Confira antes da corrida." (o que mudou, em lista). Presenças confirmadas **continuam valendo**; quem não gostar sai pelas regras de sempre (5). Salvar sem mudança não gera aviso. (Função `editar_lobby`.)

---

### 5.8 Amistosa sem resultado obrigatório (05/10, pedido do Vitor)
Com o módulo PI ligado, **só a competitiva precisa de resultado**. A amistosa (parâmetro `amistosa_exige_resultado` = 0) segue o mesmo ciclo do módulo PI desligado (seção 0):
- Depois do início, fica **"Na pista"** e passa a **"Encerrado"** sozinha **2 h depois** (`encerramento_auto_horas`), ou quando o host (ou, em lobby de paddock, quem tem "gerenciar_lobby") toca em **"Encerrar lobby"**.
- **Sem** "Aguardando resultado", prazo de 24 h (comissários) e cancelamento automático de 7 dias.
- **Resultado opcional:** até encerrar, o host pode tocar em "Enviar resultado (opcional)" e publicar a ordem de chegada (histórico, sem PI). Depois de encerrada, só o comissário publica ou corrige.
- Amistosas que esperavam resultado ou estavam com os comissários na mudança foram **encerradas** (05/10; era só uma, de 02/10).
- Em Minhas corridas, o piloto vê "Na pista agora" na primeira hora e depois "Aguardando o host encerrar"; o host vê "Encerre o lobby quando a corrida acabar. Na amistosa, o resultado é opcional."
- Com o parâmetro em 1, a amistosa volta a ter o ciclo da competitiva (24 h → comissários; 7 dias → cancelada).

### 5.9 Host não pontua (15/10, pedido do Vitor; v1.68.0)
- O host que **só quer organizar** marca no **Gerenciar lobby**: "Você vai correr?" → **"Só vou organizar (não pontuo)"** (e volta com "Vou correr e pontuar"). Liga e desliga **até o início do lobby**. Vale em qualquer lobby.
- **Efeito:** o host fica no grid (ocupa a vaga dele na sala), com a etiqueta **"não pontua"**, mas **fora do resultado e sem DNS**; não aparece na lista do Enviar resultado e não conta para o mínimo de 6 pilotos da competitiva.
- É a mesma marca do host suspenso (`inscricao.nao_pontua`, seção 26.11): suspenso de competitivas não desliga numa competitiva.
- **Passar o host** (seção 44): o antigo host volta a pontuar como piloto do grid.
- Quem marca: o host e o administrador. Liberado pelo parâmetro `modulo_host_nao_pontua` (0 só o administrador; 1 todos; **hoje 1, liberado para todos em 15/10**, migration `20261015070000_host_nao_pontua_todos.sql`).
- **Implementação:** migration `20261015060000_host_nao_pontua.sql` (`definir_host_nao_pontua`, gatilho `host_trocado_volta_a_pontuar`); site em `LobbyDetalhe.tsx` (`usePodeHostNaoPontua`). Teste `supabase/tests/host_nao_pontua.sql` ("OK: host não pontua passou").
- **Decisões tomadas pelo Claude (revisar):** o host continua ocupando a vaga; vale em qualquer lobby (inclusive amistosa e etapa de campeonato); muda só até o início; o grid e a fila não são avisados.

### 5.10 Competitiva que larga com menos de 6 vira amistosa (15/10, pedido do Vitor; v1.74.0; cálculo do PI 4.6)
- **Na largada**, se o grid que pontua (pilotos no grid, sem o host que "não pontua", seção 5.9) for menor que `minimo_pilotos_competitiva` (6), a competitiva **vira amistosa na hora**: os 6 não vão mais aparecer.
- Como amistosa: **não vale PI**, **ninguém leva DNS** (nem quem saiu em cima da hora), o **resultado é opcional** (sem print) e o lobby **encerra sozinho** 2 h depois do início, sem ir para o comissário nem ser cancelado aos 7 dias.
- Grid e host recebem o aviso ("começou com N pilotos (o mínimo é 6) e virou amistosa…"); a tela do lobby mostra a faixa "virou amistosa"; o registro do lobby (seção 45) anota "VIROU AMISTOSA NA LARGADA".
- **Com 6 ou mais no grid na largada, nada muda:** se menos de 6 correrem de fato, o resultado decide e os DNS valem (seção 7).
- Motivo (Vitor, 15/10): o lobby "Spa" de 12/10 largou com 4 pilotos e ficou parado esperando resultado; virando amistosa na largada, "não teremos impacto na pontuação".
- Na migration, as competitivas que já tinham largado com menos de 6 e esperavam resultado também viraram amistosa.
- **Banco:** migration `20261015100000_competitiva_curta_vira_amistosa.sql` (coluna `lobby.virou_amistosa_em`, também na visão `lobby_status`; função `competitiva_curta_vira_amistosa`, chamada pelo `tick()` na largada; `versao_calculo_pi` = 4.6). **Teste:** `supabase/tests/competitiva_curta.sql` ("OK: competitiva curta passou").

### 5.11 Host sem código da sala no início (18/10, pedido do Vitor; v1.77.0; cálculo do PI 4.7)
- Pedido do Vitor (18/10): "punir o host que cria uma sala e não coloca o código; se quando der o horário do lobby ele não tiver código de sala, o lobby é fechado e somente o host toma uma punição de 25".
- **No início do lobby** (horário do lobby), se a sala **ainda não tem código**, o lobby é **cancelado pelo sistema** (`cancelado_por` = sistema, `lobby.sem_codigo_em`). Vale para competitiva e amistosa, público ou de paddock, inclusive etapa de campeonato.
- **Ninguém do grid é punido:** sem DNS, sem PI; grid e fila recebem "foi cancelado: o host não informou o código da sala até o início. Ninguém do grid é punido."
- **Só a competitiva com o mínimo de pilotos pune (24/10, pedido do Vitor; cálculo do PI 4.8):** o host só perde os 25 PI se o lobby for **competitivo** e tiver no grid, no início, pelo menos `minimo_pilotos_competitiva` (6) pilotos, contados como na seção 5.10 (sem o host que não pontua; no multiclasse, a classe mais cheia; função `grid_que_pontua`). A **competitiva abaixo do mínimo** (que viraria amistosa) e a **amistosa** continuam canceladas, mas **sem punição** (a amistosa por decisão do Vitor em 24/10, revendo a decisão do Claude de 18/10). O host da competitiva curta recebe "…Como o grid não tinha os 6 pilotos da competitiva, você não perdeu PI."; o registro anota "grid com N de 6 pilotos, host sem punição". Os avisos aos 30 e aos 5 min e a tela do lobby dizem "…e, com 6 ou mais pilotos no grid, você perde 25 PI." só na competitiva (`sem_codigo_consequencia`); na amistosa, só "o lobby é cancelado". A faixa do lobby cancelado diz "Ninguém do grid foi punido." Migration `20261024010000_host_sem_codigo_minimo.sql`.
- **Só o host perde 25 PI** (`punicao_host_sem_codigo`; 0 = só cancela), com o módulo PI ligado e nas condições acima. Vira um **evento do PI** (`pi_evento`, tipo `sem_codigo`, com o `lobby_id`) depois da última corrida da fila, refeito na correção como a penalidade de conduta (26.9). No perfil aparece como "Lobby sem código da sala". O host é o responsável mesmo quando o lobby é de paddock (onde líder e moderadores também podem informar o código).
- **Avisos ao host:** aos 30 min ("Informe o código da sala… Sem ele no início, o lobby é cancelado e você perde 25 PI."), de novo aos 5 min, e a tela do lobby mostra a consequência junto do campo do código. Depois do cancelamento, a página do lobby mostra "Cancelado no início: o host não informou o código da sala". O registro do lobby (seção 45) anota "CANCELADO NO INÍCIO: SALA SEM CÓDIGO".
- Liga e desliga pelo parâmetro `modulo_host_sem_codigo` (0 = o lobby começa sem código, como antes; 1 = ligado). Publicada desligada em 18/10; **ligada no mesmo dia (19:45)**, logo depois do aviso de novidade a todos os pilotos (migration `20261018010000_host_sem_codigo_ligado.sql`).
- **Banco:** migration `20261018000000_host_sem_codigo.sql` (função `lobby_sem_codigo_cancelar`, chamada pelo `tick()` no início; `pi_aplicar_evento` com o tipo `sem_codigo`; coluna `sem_codigo_em` também na visão `lobby_status`; `versao_calculo_pi` = 4.7). **Teste:** `supabase/tests/host_sem_codigo.sql` ("OK: host sem código passou"). Os testes que chegam ao início sem código desligam a regra no começo.
- **Decisões tomadas pelo Claude (revisar):** ~~vale também na amistosa~~ (saiu em 24/10: a amistosa só cancela); o host que "não pontua" (5.9) e o host recém-trocado (44) também são punidos; o PI pode ficar abaixo do de entrada; não conta na ficha de conduta nem na suspensão; não há como o comissário desfazer pela tela (só pelo banco).

## 6. Notificações

- Site instalável (PWA), mobile-first, sem loja de aplicativos.
- Notificações do navegador (Web Push), sem custo por envio; o piloto precisa autorizar.
- **Android:** funcionam pelo navegador. **iPhone:** só com o site adicionado à tela inicial — o app mostra um passo a passo apenas para iPhone.
- **Sininho** dentro do site guarda todos os avisos (reserva para quem não autorizar).

| Evento | Quem recebe |
|---|---|
| Lembrete / confirmação de presença aberta (30 min antes) | Grid |
| Confirmação acabando (10 min antes, seção 5.1a) | Quem está no grid e não confirmou |
| Código da sala disponível | Grid |
| Código da sala ainda não informado (30 min antes) | Host e grid (o host também aos 5 min, com a punição da seção 5.11) |
| Lobby cancelado no início sem código da sala (5.11) | Grid, fila e host |
| Abriu vaga: você entrou no grid | Quem saiu da fila |
| Removido do lobby pelo host | O piloto removido |
| Lobby editado (o que mudou) | Grid e fila (menos quem editou) |
| Lobby adiado | Grid e fila |
| Lobby cancelado | Grid e fila |
| Fila encerrada na largada | Quem ficou na fila |
| Resultado publicado (com variação de PI) | Pilotos da corrida |
| PI recalculado por correção | Pilotos com PI alterado pelo reprocessamento |
| Prazo do resultado | Host |

---

### 6.1 Aviso de novidade com link (pedido do Vitor em 12/10; v1.43.0)
- O **administrador** manda um aviso (sininho e push) para **todos os pilotos ativos** ou para **um só** (para testar no próprio usuário antes de mandar para todos), com um **link para uma tela do site** (ex.: `/perfil`, onde ficam as insígnias).
- Texto de 5 a 240 caracteres. O link é opcional e só aceita caminho do site (começa com `/`); endereço de fora é recusado.
- Tocar no push ou no aviso da lista abre o link. Sem link, o aviso só aparece na lista.
- **Por enquanto não tem tela:** é a função `enviar_novidade(texto, url, piloto)`, chamada pelo Claude a pedido do Vitor. Uma tela em Administração fica para quando o uso pedir.
- **Banco:** migration `20261012040000_novidade_push.sql`: coluna `notificacao.url`, `push_reservar` (entrega o link) e `enviar_novidade` (tipo `novidade`). **Edge Function** `enviar-push` usa o link do aviso quando existe. **Site:** `src/paginas/Avisos.tsx`. **Teste:** `supabase/tests/novidade.sql`

### 6.2 Tela de novidade (modal de novidade; 02/11, v2.29.0)
- Quadro por cima do app (modal), **uma vez por piloto**, contando uma novidade, com um botão que leva à tela dela e "Agora não"; qualquer botão marca como vista. Quem criou a conta depois da data da novidade não vê.
- Genérica: cada novidade tem uma chave e a data em `src/lib/novidades.ts`; o banco guarda as vistas em `piloto.novidades_vistas` (`{"chave": "quando"}`, coluna privada, lida por `meu_piloto_privado()`) e `marcar_novidade_vista(chave)` marca. Novidade nova = componente novo e uma linha em `src/lib/novidades.ts`, sem migration.
- Uma por vez, na ordem do `ComLogin` (`src/App.tsx`): pesquisa de equipamento, novidades da F1, plano pelo apoio e, por último, as genéricas. Prévia para o administrador em `/admin/previa-novidade-<nome>`.
- As telas de antes (F1, competitiva de F1, plano pelo apoio) continuam com coluna própria.
- Primeira: **traçados** (`tracados_2026_11`, `src/componentes/NovidadeTracados.tsx`, prévia `/admin/previa-novidade-tracados`), seção 66. ("OK: novidade passou").
- **Fim do Turno 1** (05/11, v2.39.0, pedido do Vitor): duas telas em `src/componentes/NovidadeTurno.tsx`, logo depois da pesquisa de equipamento (antes das outras novidades), para quem tinha conta em 05/11 00:00:
  1. **Parabéns** (`fim_turno_1`, prévia `/admin/previa-fim-turno`): a raposa comemorando, "Parabéns, pilotos!", os números do turno (competitivas, largadas e pilotos no ranking; fixos em `NUMEROS_TURNO_1`, conferidos no banco no fechamento), os troféus (divisões, Corujas e Copa Stock) e o Turno 2 com o reinício suave; botões "Ver os campeões" (`/trofeus`) e "Continuar". Para todos.
  2. **Retrospectiva** (`retrospectiva_turno_1`, prévia `/admin/previa-novidade-retrospectiva`): "A sua retrospectiva do Turno 1 está pronta", o que tem nos cartões e o presente do primeiro turno (seção 69.3); botões "Ver a minha retrospectiva" e "Depois". Só para quem correu (está em `turno_classificacao` do Turno 1) e com `modulo_retrospectiva` = 1.

---

### 6.3 Aviso de lobby novo para todos (decidido com o Vitor em 28/11; v2.84.0)
- Todo **lobby público** criado (competitiva ou amistosa; GT7, F1 ou ACC) manda um aviso, no sininho e no push, para **todos os pilotos ativos**, menos quem criou. Texto: 🏁 Lobby novo · Competitiva GT7: "Nome", 28/11 às 21:00. O toque abre o lobby.
- Cada piloto desliga na tela **Avisos** (chave "Lobby novo"; nasce ligada; `piloto.aviso_lobby_novo`, coluna privada, `definir_aviso_lobby_novo`, lida por `meu_piloto_privado`).
- Não avisam: o lobby do paddock (continua com o aviso só para os membros, seção 18), o lobby secundário (a fila já recebe o convite, seção 53), a Corrida 2 do lobby estruturado (o bloco avisa uma vez) e a etapa de campeonato.
- O gatilho `lobby_aviso_novo` (constraint trigger adiado para o fim da transação, `avisar_lobby_novo`) roda com o lobby já completo; se a criação falhar, ninguém é avisado.
- Parâmetro `modulo_aviso_lobby_novo` (1 liga, 0 desliga para todos). Migration `20261128010000_aviso_lobby_novo.sql`; teste `supabase/tests/aviso_lobby_novo.sql` ("OK: aviso lobby novo passou"); Ajuda, tópico das notificações.

### 6.4 Menu "Mais" na barra de baixo (pedido do Vitor em 29/11)
- A barra de baixo do celular ganha o item **Mais** (☰), no fim. Desde 29/11 (v2.86.1, pedido do Vitor: com 6 itens o Início saía do meio) a barra tem 5 itens com o Início no centro: **Lobbies · Ranking · Início · Paddock · Mais** (sem Ranking ou Paddock, Perfil e Avisos no lugar, como antes); **Minhas corridas saiu da barra** e fica no Início e no menu de cima. O ícone de Lobbies virou um **carro** (também no menu de cima e no Início).
- O toque abre uma folha (a mesma das outras, com a alça e o ✕; fecha ao tocar fora, ao arrastar para baixo, com Esc ou ao trocar de tela) com:
  - **Redes**, em cartões coloridos: **Instagram** (@racingignition) e **Discord** (convite da comunidade, seção 57.2) em cima e, desde a v2.89.0 (29/11), **YouTube**, **TikTok** (@racing.ignition) e o **grupo do WhatsApp** em três cartões menores embaixo; abrem em outra aba.
  - **Links da plataforma**, em lista: Ajuda, Regras da pista, Avisos, Configurações, Termos de uso e Privacidade.
  - A versão do site embaixo.
- No computador a barra de baixo não aparece; lá o Instagram segue no rodapé e o Discord no Início e nos lobbies.
- Componente `src/componentes/MenuMais.tsx` (`IconeInstagram`, `INSTAGRAM`), botão em `Layout.tsx`, estilo `.menu-mais`, `.mm-*` e `.nav-baixo > button`. Só site.

### 6.3a Lobby novo no canal do Discord (pedido do Vitor em 29/11)
- Todo lobby que avisa no sininho (seção 6.3, mesmos filtros) manda também um cartão para o **canal de lobbies do Discord**, por um webhook: título com o nome do lobby (link), "Entrar no lobby", tipo e jogo, largada (no horário de quem lê, com "em 2 horas"), pista, categoria (sem categoria, "Livre"), vagas e host. Cor laranja `#D9731A`, sem marcar ninguém (`allowed_mentions` vazio).
- O link é `https://racingignition.com.br/lobby/<id>`; quem não tem conta cai no entrar.
- No Discord, o canal fica só para o robô: `@everyone` sem "Enviar mensagens" (o webhook não depende dessa permissão).
- Gatilho `lobby_discord_novo` (constraint trigger adiado, `discord_lobby_novo`). Parâmetro `modulo_discord_lobby_novo` (nasce 0; 1 liga). Migration `20261129030000_discord_lobby_novo.sql`; teste `supabase/tests/discord_lobby_novo.sql` ("OK: discord lobby novo passou").

### 6.5 Cabeçalho do celular só com a foto e o sino (pedido do Vitor em 29/11)
- No celular, o topo tem só a **foto do perfil, à esquerda**, e o **sino, à direita**, sem faixa nem borda (o fundo do app aparece por trás) e sem ficar preso ao rolar. Saem do topo o símbolo, o nome "Racing Ignition" e o "?" da Ajuda (a Ajuda está no menu Mais, seção 6.4).
- A foto tem um **anel na cor da divisão** do piloto (sem divisão, laranja), que se **enche com o andamento do turno** aberto (uma leitura de `turno` ao abrir o app; sem turno ou com o PI escondido, o anel fica cheio). O toque abre o perfil.
- O sino fica numa bolha de vidro, com o número de não lidos em vermelho.
- No computador (a partir de 760 px) o topo não muda: símbolo e nome, o menu, o "?", o sino e a foto.
- Esboço: `docs/prototipo/cabecalho-tela.html` (opção 1). Site: `Layout.tsx` (`useAndamentoTurno`) e `src/estilo.css` (`@media (max-width: 759px)` do `.topo`). Só site.

## 7. Tipos de corrida

Escolhido na criação; **travado no horário da largada**. Única exceção: o comissário pode mudar de competitiva para amistosa a qualquer momento, inclusive depois de publicada; isso anula todo o efeito no PI (inclusive DNS) e reprocessa as corridas seguintes (seção 10.7).

| | Competitiva | Amistosa |
|---|---|---|
| Altera o PI | Sim | Não |
| Carros | Uma categoria Gr.; todos na mesma | Livre (opção "Só carros de rua") |
| BoP | Obrigatoriamente ligado | Livre |
| Mínimo de pilotos | 6 com conta, sem contar DNS | Sem mínimo |
| Pilotos sem conta | Bloqueia a publicação até o host vincular | Permitido |
| Faltas (DNS) | Contam (−2 PI e contador) | Não contam |

- Competitiva que não cumpre os requisitos é tratada como amistosa, **mas os DNS continuam valendo** (−2 PI e contador de faltas). **Exceção (15/10, seção 5.10):** a que já larga com menos de 6 pilotos no grid vira amistosa na largada, sem DNS.
- O app não verifica o jogo (BoP, carros): é responsabilidade do host.
- **Só carros de rua** (amistosa; 05/10, pedido do Vitor): caixa no Criar/Editar lobby, ao lado de "BoP ligado". Marcada, o lobby aceita só carros de rua (sem Gr.1 a Gr.4 nem Gr.B); combina com o campo "Carro ou marca única". Aparece na lista de Lobbies e no cartão da pista ("Só carros de rua"). Guardada em `configuracoes.so_carros_rua`; na competitiva não existe.
- **Fantasma** (competitiva e amistosa; 08/10, pedido do Vitor): campo opcional em "Especificações da pista" do Criar/Editar lobby, ao lado do Dano: "Não informar" | "Com fantasma" | "Sem fantasma" (com fantasma, os carros atravessam uns aos outros). Aparece no cartão da pista da página do lobby ("Fantasma: Com fantasma") e no aviso de edição ("fantasma"). Guardado em `configuracoes.fantasma` (true/false; sem a chave = não informado); o banco recusa outro valor. Migration `20261008010000_fantasma.sql`, teste `supabase/tests/fantasma.sql` ("OK: fantasma passou").
- **Trocar de composto** (competitiva e amistosa; 24/10, pedido do Vitor): campo opcional na etapa "Corrida" do Criar/Editar lobby, depois dos pneus, com os botões "Sim" e "Não" (tocar de novo = não informado). Sim: cada piloto tem de usar pelo menos dois compostos na corrida (só informativo; o app não confere, como o resto da configuração). Aparece no cartão da pista e na configuração da página do lobby ("Trocar de composto: Sim/Não"). Guardado em `configuracoes.troca_composto` (true/false; sem a chave = não informado). O banco recusa outro valor e o aviso de edição cita "trocar de composto". Migration `20261024080000_troca_composto.sql`, teste `supabase/tests/troca_composto.sql` ("OK: troca de composto passou"); v2.12.0.

---

## 8. Envio de resultados

Formas (desde 02/10): **rascunho lido do print** por IA (seção 20.2), que o host confere e ajusta, ou **ordem manual** (o host põe o grid em ordem com as setas ▲ ▼ e escolhe o status de cada um). **O envio por CSV saiu da tela** (pedido do Vitor, 02/10). O formato abaixo continua valendo por dentro: é como a leitura da IA é conferida, com a mesma validação dos nomes. Na correção pela ordem manual, a melhor volta já publicada é mantida.

**Print da tela de resultado do GT7** (seção 20.1): obrigatório para o host publicar uma **competitiva** (opcional para comissários). **Amistosa não tem print** (desde 02/10). Fica como prova por 30 dias após a publicação.

### Formato do CSV
```
posicao;piloto;status;melhor_volta
1;Rafa_Kazuo;FIN;2:17.904
2;Carol_Apex;;2:17.655
3;TNT_Lucas;;
4;Pedro_GT;;2:18,341
5;Ferrugem;DNF;
6;Bia_Oval;DSQ;2:19.480
7;Zeca_Box;DNS;
```

| Coluna | Obrigatória | Regra |
|---|---|---|
| `posicao` | Recomendada | Posição de chegada; se ausente, vale a ordem das linhas. |
| `piloto` | Sim | **Nome no GT7 ou ID da PSN**; comparação sem diferenciar maiúsculas/minúsculas nem acentos, com espaços repetidos contando como um. |
| `status` | Não | FIN, DNF, DSQ, DNS. **Vazio = FIN.** |
| `melhor_volta` | Não | `m:ss.mmm`, ponto ou vírgula. Só histórico; não entra no PI. |

### Validação
- Separador detectado automaticamente: `;`, `,` ou tabulação. Cabeçalho opcional, reconhecido pelos nomes.
- Nome com até **2 letras** de diferença do nome no GT7 ou do ID da PSN de um piloto do grid: corrigido com aviso.
- Nome que serve exatamente para **dois pilotos do grid** (nome no GT7 repetido, ou o nome no GT7 de um igual ao ID da PSN de outro): bloqueia; o host usa o ID da PSN nessa linha.
- O resultado guarda o ID da PSN do piloto reconhecido; a conferência mostra entre parênteses o nome como veio no CSV.
- Nome fora do grid: aviso; em competitiva, bloqueia a publicação.
- Piloto ou posição repetidos, melhor volta fora do formato: aviso.
- Piloto do grid ausente no CSV: entra como **DNS**, com aviso.
- "Copiar modelo com o grid": CSV pré-preenchido com o nome no GT7 de cada inscrito.

### Publicação e correção
- Oficial **ao publicar**; PI calculado na hora.
- Host (ou comissário) pode corrigir depois → PI **reprocessado** (seção 10.7).
- Toda publicação/edição registrada (quem, quando, o quê); não exibido aos pilotos na v1.

---

## 9. Siglas de status

> **Atualizado pela seção 31 em 05/10/2026:** DNF e DSQ não têm mais desconto (ficam no fim da ordem e levam os pontos da posição); DNS perde 25. As penalidades abaixo valem só no modelo Elo (`modo_pontos` = 0).

| Sigla | Inglês | Significado | Quando | Efeito no PI |
|---|---|---|---|---|
| **FIN** | Finished | Terminou | Recebeu a bandeirada. | Pela posição de chegada. |
| **DNF** | Did Not Finish | Não terminou | Largou e caiu/saiu/desistiu. | Atrás de todos os FIN; empata com outros DNF; **−3 PI** extra. |
| **DSQ** | Disqualified | Desclassificado | Punido pelo host/comissário (inclusive por quebrar as regras do host). | Atrás de todos, inclusive DNF; empata com outros DSQ; **−10 PI** extra. |
| **DNS** | Did Not Start | Não largou | Saiu a menos de 15 min sem ninguém na fila (seção 5.1b), perdeu a vaga por não confirmar, ou estava no grid e não correu. | Fora dos confrontos; não conta como corrida; **−2 PI**. |

- DNS só existe em competitivas; em amistosas, faltas não contam. Exceção: competitiva que vira amistosa por não cumprir os requisitos mantém os DNS (menos a que já largou com o grid abaixo do mínimo, que vira amistosa na largada e não tem DNS; seção 5.10).
- **Não recebem DNS:** quem sai antes de 15 min da largada, quem sai com alguém na fila para ficar com a vaga (seção 5.1b), quem sai ou perde a vaga por não confirmar após um adiamento, quem entrou pela fila a menos de 30 min da largada.

Ordem usada no cálculo: `FIN (posição) → DNF (empatados) → DSQ (empatados)`; DNS fora.

---

## 10. Cálculo do PI

> **Substituído pela seção 31 em 05/10/2026** (pontos de 25 a 0 por posição; sem confrontos, K nem penalidade de DNF/DSQ; DNS −25). O texto abaixo vale como **"Modelo Elo (`modo_pontos` = 0)"**, que deixou de valer em 05/10. Snapshot, fila única e reprocessamento (10.1 e 10.7) continuam.

Adaptação do Elo para corridas multi-piloto (mesma ideia do iRacing): N pilotos → confrontos um contra um.

### 10.1 Snapshot
Copiar o PI de todos antes de calcular. Nunca usar o PI novo de um piloto no cálculo de outro.

### 10.2 Confrontos
Cada piloto (exceto DNS) contra cada outro. 16 pilotos → 120 confrontos (15 por piloto).
- À frente: S = 1 · Atrás: S = 0 · Empate (DNF×DNF, DSQ×DSQ): S = 0,5

### 10.3 Expectativa
```
E_A = 1 / (1 + 10^((PI_B − PI_A) / 400))
```
1600 × 1400 → E ≈ 0,76.

### 10.4 Média ponderada
```
media = Σ(peso × (S − E)) / Σ(peso)
```
- Piloto provisório: peso 1 contra todos.
- Piloto estabelecido: peso 1 contra estabelecidos, **0,5 contra provisórios**.

A média mantém a variação dentro de ±K, qualquer que seja o tamanho do lobby (sem necessidade de teto).

### 10.5 K e variação
```
variacao = K × media + penalidade_status
```
| Situação | K |
|---|---|
| Provisório | 64 |
| Estabelecido | 32 |

Penalidades (somadas fora dos confrontos): DNF −3, DSQ −10, DNS −2.

### 10.6 Fluxo
```
HOST PUBLICA O RESULTADO
  ↓ competitiva?  não → encerra (amistosa)
  ↓ cumpre requisitos?  não → aplica só os DNS (−2 e faltas) → encerra (amistosa)
  ↓ ordem: FIN (posição) → DNF → DSQ ; separar DNS
  ↓ snapshot dos PIs
  ↓ para cada piloto (exceto DNS): confrontos, S = 1 / 0,5 / 0
  ↓ expectativa E de cada confronto
  ↓ média ponderada de (S − E)
  ↓ variação = K × média  (64 provisório, 32 estabelecido)
  ↓ + penalidade de status
  ↓ gravar HistoricoPI e atualizar o PI
  ↓ corridas_competitivas += 1 (FIN, DNF, DSQ) → 8? vira estabelecido
  ↓ recalcular a divisão de quem correu (margem de 20 PI)
```

> **Substituído pela seção 30 em 05/10/2026** (só o último passo): com `modo_divisao` = 1 a corrida não mexe na divisão; ela muda só no fechamento do turno. O fluxo acima, com o último passo, vale como **"Modelo de divisão por faixa (`modo_divisao` = 0)"**.

### 10.7 Ordem e reprocessamento
- Fila única, pela ordem de publicação do resultado.
- Correção de uma corrida publicada (ou mudança de tipo pelo comissário): desfazer ela e todas as publicadas depois, recalcular em ordem a partir do histórico.
- Para desfazer, cada piloto volta ao estado gravado no HistoricoPI da primeira corrida afetada: PI, corridas competitivas, status (provisório/estabelecido), divisão, faltas e data da última competitiva. Por isso o histórico guarda o "antes" de todos esses campos, não só o PI.
- A correção pode mudar o PI de quem nem correu a corrida corrigida (se correu depois contra alguém afetado). Todos os pilotos com PI alterado pelo reprocessamento são notificados.
- PI armazenado com 2 casas decimais; exibido arredondado (1521). A variação é exibida com uma casa e sinal (+21,3; −35).

---

## 11. Exemplos (casos de teste)

> Casos de teste do **modelo Elo** (`modo_pontos` = 0), que continuam em `tests/pi.test.ts`. Os exemplos do cálculo de hoje estão na seção 31.3.

### 11.1 Zebra — 4 estabelecidos, K = 32 (didático; competitiva real exige 6)
| Chegada | Piloto | PI antes | Média (S−E) | Variação | PI depois |
|---|---|---|---|---|---|
| 1º FIN | Lucas | 1200 | +0,879 | +28,14 | 1228,14 |
| 2º FIN | Pedro | 1400 | +0,303 | +9,70 | 1409,70 |
| 3º FIN | Carlos | 1600 | −0,303 | −9,70 | 1590,30 |
| 4º FIN | João | 1800 | −0,879 | −28,14 | 1771,86 |

Lucas: vs Pedro E=0,240 (+0,760); vs Carlos E=0,091 (+0,909); vs João E=0,031 (+0,969) → média +0,879 → ×32 = +28,14.

### 11.2 Com DNF, DSQ e DNS — todos 1500, estabelecidos, K = 32
| Chegada | Piloto | V/E/D | Média | Confrontos | Penalidade | Variação |
|---|---|---|---|---|---|---|
| 1º FIN | A | 5/0/0 | +0,50 | +16,0 | — | +16,0 |
| 2º FIN | B | 4/0/1 | +0,30 | +9,6 | — | +9,6 |
| 3º FIN | C | 3/0/2 | +0,10 | +3,2 | — | +3,2 |
| 4º FIN | D | 2/0/3 | −0,10 | −3,2 | — | −3,2 |
| DNF | E | 1/0/4 | −0,30 | −9,6 | −3 | −12,6 |
| DSQ | F | 0/0/5 | −0,50 | −16,0 | −10 | −26,0 |
| DNS | G | — | — | — | −2 | −2,0 |

O DNF vence o DSQ. Dois DNF empatam (S = E = 0,5, sem efeito). DNS não conta para o mínimo de 6 nem como corrida.

---

## 12. Provisório e estabelecido

> **Substituído pela seção 30 em 05/10/2026** (PI inicial 1300; o provisório entra no ranking com 1 corrida e ganha divisão no fechamento do turno; K 64 nas 8 primeiras continua). O texto abaixo vale como **"Modelo de divisão por faixa (`modo_divisao` = 0)"**, que deixou de valer em 05/10.

- Início: 1500 PI, Provisório, 0 corridas.
- 8 primeiras competitivas com K = 64. Contam FIN, DNF, DSQ; **DNS não**.
- Ao completar 8: Estabelecido, K = 32, recebe a divisão da faixa do PI atual (sem margem; a margem só vale depois, para descer).
- Provisório aparece como "Provisório" (sem divisão) e não entra no ranking.
- **Pilotos fundadores (02/10/2026, decisão do Vitor):** os pilotos cadastrados até a volta do módulo PI começaram **estabelecidos** (1500, K = 32, divisão Chama), sem as 8 corridas de provisório. O período de provisório vale para quem se cadastrou depois.

---

## 13. Divisões e ranking

> **Substituído pela seção 30 em 05/10/2026** (divisões por decil no fechamento de cada turno de 30 dias; ranking com 1 competitiva nos últimos 30 dias; reinício suave do PI a cada turno). O texto abaixo vale como **"Modelo de divisão por faixa (`modo_divisao` = 0)"**, que deixou de valer em 05/10.


| Divisão | PI |
|---|---|
| Faísca | < 1400 |
| Chama | ≥ 1400 e < 1600 |
| Combustão | ≥ 1600 e < 1800 |
| Ignição | ≥ 1800 |

- Faixas fixas (não por posição no ranking): ninguém cai sem correr.
- Margem de 20 PI: sobe ao atingir o limite, só desce 20 abaixo (ex.: Combustão só volta a Chama abaixo de 1580). Divisão atual fica gravada.
- Ranking: estabelecidos com competitiva nos últimos **60 dias**. Inativos não perdem PI; só saem da lista.
- Só conta como atividade correr de fato (FIN, DNF ou DSQ). **DNS não mantém o piloto no ranking.**
- Divisões não restringem a entrada em lobbies.

---

## 14. Modelo de dados

Modelo conceitual. O modelo físico fica em `supabase/migrations/` e tem estas diferenças:
- O status exibido do lobby é **calculado** a partir dos horários (visão `lobby_status`); a tabela guarda só `estado` (agendado, publicado ou cancelado).
- A ordem da fila vem de `entrou_fila_em`, e não de um campo `posicao_fila`.
- `Corrida` só existe depois da primeira publicação. Ela tem uma `ordem` fixa, que define a fila do PI e não muda na correção.
- Saídas e remoções que geram DNS ficam marcadas na inscrição (`gera_dns`) e entram automaticamente no resultado.
- `ResultadoCorrida` aceita piloto sem conta (só em amistosa) e guarda o nome como veio no CSV.
- O código da sala fica numa tabela à parte (`lobby_codigo`), legível só pelo host e pelo grid.

```
Usuario / Piloto
├── id
├── psn_id                     único; nome do piloto no app
├── email, senha (hash)
├── papel                      piloto | supervisor | administrador   (supervisor = comissário na tela)
├── pi                         decimal(7,2), inicia em 1500.00
├── corridas_competitivas      inicia em 0
├── status_pi                  provisório | estabelecido
├── divisao                    faísca | chama | combustão | ignição | null
├── faltas                     contador de DNS (só competitivas)
└── ultima_competitiva_em      data (ranking de 60 dias); só FIN, DNF ou DSQ, DNS não atualiza

Lobby
├── id, host_id, nome, pista, regiao
├── horario_largada            atual (muda com adiamento)
├── horario_original
├── status                     aberto | lotado | na_pista | aguardando_resultado
│                              | com_supervisor | publicado | cancelado
├── cancelado_por              host | sistema | null
├── codigo_sala                opcional; obrigatório até 30 min antes; só host e grid veem
├── tipo                       competitiva | amistosa (travado na largada)
├── categoria                  ex.: Gr.3
├── bop                        booleano (true obrigatório se competitiva)
└── vagas, configurações do jogo (pneu, combustível, clima…)

Inscricao                      (piloto × lobby)
├── lobby_id, piloto_id
├── situacao                   grid | fila | saiu | removido | fila_encerrada
├── posicao_fila
├── entrou_em                  (isenção de quem sai da fila perto da largada)
├── presenca_confirmada_em     null até confirmar; o adiamento mantém (desde 12/10)
├── confirmado_por             piloto | host
├── saiu_em                    (define se a saída gera DNS)
└── removido_pelo_host         removido pelo host (seção 5.6): não volta ao lobby

Corrida
├── id, lobby_id
├── tipo_final                 competitiva | amistosa (após validar requisitos)
├── categoria
├── publicado_em               ordem de processamento do PI
└── status                     aguardando | publicado

ResultadoCorrida               (uma linha por piloto)
├── corrida_id, piloto_id
├── posicao
├── status                     FIN | DNF | DSQ | DNS
└── melhor_volta               opcional

HistoricoPI                    (piloto × corrida competitiva, inclusive DNS)
├── corrida_id, piloto_id
├── pi_antes, status_pi_antes, k_usado
├── corridas_competitivas_antes, divisao_antes
├── faltas_antes, ultima_competitiva_em_antes   (estado "antes" completo, para reprocessar)
├── media_confrontos, delta_confrontos
├── penalidade, delta_total
└── pi_depois

LogEdicaoResultado
├── corrida_id, usuario_id, data_hora
└── alteracao                  (antes / depois)

Notificacao
├── usuario_id, tipo, lobby_id
├── texto, criada_em, lida_em
└── (assinaturas Web Push por aparelho)
```

---

## 15. Parâmetros configuráveis

Ficam em configuração, não fixos no código. Revisar após ~50 corridas reais.

> **Atualizado pela seção 31 em 05/10/2026:** pontos de 25 (1º) a 0 (último) e DNS −25 (`modo_pontos`, `pontos_maximo`, `pontos_dns`, seção 31.5); K, peso e penalidades abaixo só valem com `modo_pontos` = 0.

> **Atualizado pela seção 30 em 05/10/2026:** PI inicial **1300**, janela do ranking **30 dias**; limites das divisões e margem só valem com `modo_divisao` = 0. Parâmetros novos (turno, compressão, fatias, modo) na seção 30.10.

| Parâmetro | Valor |
|---|---|
| PI inicial | 1500 |
| K provisório / estabelecido | 64 / 32 |
| Corridas até estabelecido | 8 |
| Peso estabelecido × provisório | 0,5 |
| Penalidade DNF / DSQ / DNS | −3 / −10 / −2 |
| Mínimo de pilotos em competitiva | 6 |
| Limites das divisões | 1400 / 1600 / 1800 |
| Margem para descer de divisão | 20 PI |
| Janela do ranking | 60 dias |
| Tolerância de digitação no CSV | 2 letras |
| Abertura da confirmação / prazo do código da sala | 30 min antes |
| Lobby sem código no início: cancelado; punição do host | 25 PI (`punicao_host_sem_codigo`; liga em `modulo_host_sem_codigo`) |
| Lembrete a quem não confirmou (`lembrete_confirmacao_min_antes`) | 10 min antes (0 desliga) |
| Remoção de não confirmados | 5 min antes |
| Saída sem penalidade até | 15 min antes (e a qualquer momento com fila, seção 5.1b) |
| Isenção de DNS para quem sai da fila | < 30 min antes |
| Duração do status "Na pista" | 1 h após a largada |
| Prazo do host para o resultado | 24 h após a largada (48 h até 17/11; só competitiva desde 05/10; seção 5.8) |
| Cancelamento automático | 7 dias após a largada |
| Módulo PI (`modulo_pi`) | 0 = desligado (seção 0) |
| Encerramento automático sem o módulo PI | 2 h após a largada |
| Prints do resultado por corrida (`prints_max`) | 3 |
| Guarda dos prints (`prints_retencao_dias`) | 30 dias após a publicação |
| Leituras do print por corrida (`leitura_print_por_lobby`) | 3 |
| Imagens lidas por dia, no total (`leitura_print_por_dia`) | 100 |
| Print e leitura também em amistosa (`print_amistosa`) | 0 = só competitiva |
| Leitura do print por IA (`modulo_leitura_print`) | 2 = todos (desde 02/10; seção 20.2) |
| Prazo para contestar (`contestacao_prazo_horas`) | 48 h após a publicação |
| Motivo da contestação e resposta (`contestacao_texto_max`) | 280 caracteres |
| Carta do Piloto (`modulo_carta`) | 1 = todos (seção 48; liberada em 14/10) |

---

## 16. Futuro (fora da v1)
- Confirmação do resultado pelos pilotos. (Contestação do resultado entrou na seção 20.)
- Moderação de contestações envolvendo o host.
- Campeonatos (etapas, pontos, descartes).
- PI por categoria (a categoria já é gravada em cada corrida).
- Restrição de lobby por divisão.
- Verificação do ID da PSN / login integrado.
- Mensagens externas.
- Limite de adiamentos.

---

## 17. Registro de decisões

| Decisão | Motivo |
|---|---|
| Somente GT7 | Foco; simplifica regras, contas e rating. |
| Resultado pelo rascunho lido do print por IA ou pela ordem manual; CSV saiu da tela em 02/10 (seção 20) | O GT7 não exporta resultados. A IA (Cloudflare Workers AI, cota grátis) só preenche um rascunho que o host confere; nada é publicado sozinho. |
| CSV só com posição, status e melhor volta opcional | Registrar voltas de todos seria trabalhoso para o host. |
| Média dos confrontos | Variação limitada a ±K; dispensa teto de ±40. |
| K 64 / 32 | Com a média, 40/20 era lento demais. |
| Peso 0,5 contra provisórios | PIs não calibrados não devem mover demais os estabelecidos. |
| Cadastrados até 02/10/2026 começam estabelecidos (seção 12) | Quem já estava na comunidade na volta do PI entra direto no ranking e nas divisões; o provisório fica para os novos. |
| Pontos de 25 a 0 por posição, sem negativos para quem corre, DNS −25 (seção 31, 05/10) | Regra simples de entender (posição vale pontos, como num campeonato); punir quem se inscreve e não aparece; o Elo fica guardado (`modo_pontos` = 0). |
| Turnos de 30 dias, divisões por decil, reinício suave e ranking com 1 corrida (seção 30, 05/10) | Com todos perto de 1500, as faixas fixas deixavam quase todos na Chama. Por decil, sempre há gente em todas as divisões; o reinício mantém a disputa aberta a cada turno. O modelo antigo fica guardado (`modo_divisao` = 0). |
| Competitiva: BoP ligado e uma categoria Gr. | O GT7 não tem sistema multiclasse; BoP iguala os carros e bloqueia modificações. |
| PI único | Habilidade entre categorias é parecida; separar diluiria a base. |
| Nome PI — Pontos Ignition | Distancia do iRating (iR); alinhado à marca. |
| Divisões temáticas com faixas fixas | Identidade; estabilidade. |
| Siglas FIN/DNF/DSQ/DNS | Padrão do automobilismo. |
| DSQ pelo host (e comissário) | Sem moderação na v1. |
| DNS com penalidade mínima | Desestimular faltas sem bloquear ninguém. |
| Contestação do resultado só em competitiva, decidida pelo comissário; sem confirmação pelos pilotos e sem campeonatos | O resultado vale na hora; quem discorda pede revisão em 48 h, com o print como prova (seção 20). |
| Sem restrição de divisão nos lobbies | Todos correm juntos. |
| ID da PSN digitado | Sem login oficial da Sony; APIs não oficiais violam os termos. |
| Tudo exige login (v1.3; antes, ranking e perfis eram públicos) | Comunidade fechada: só quem tem conta vê pilotos, ranking e lobbies. Sem login, só as telas de entrar, cadastro, nova senha e a página Apoie o criador. |
| "Comissário" no lugar de "supervisor" (v1.3) | Nome usado nas corridas de verdade. Só muda o que aparece na tela e nos avisos; no banco e no código o papel continua `supervisor`. Conta nova nasce sempre como piloto; só o administrador nomeia comissários. |
| Host não sai do próprio lobby e já entra confirmado (v1.3) | Quem abre a sala no jogo precisa estar lá. Sair, para o host, é desfazer o lobby. |
| ID da PSN como nome no app, mais o nome no GT7 | O nome que aparece no GT7 pode ser diferente do ID da PSN; o host copia para o CSV o que vê no jogo e o site reconhece os dois. |
| PWA com Web Push | Uso principal no celular; sem custo; sem loja. |
| Campo único "código da sala" | Suficiente para achar a sala no GT7. |
| Confirmação 30 min antes, remoção 5 min antes | Libera vagas para a fila antes da largada. |
| Na remoção, sai primeiro quem entrou no grid por último | Premia quem se inscreveu cedo. |
| Sala fecha na largada | Grid estável. |
| Só o host adia/cancela, até a largada | Evita cancelar para fugir de resultado ruim. |
| Adiamento mantém as confirmações já feitas (desde 12/10; antes zerava) e libera saída sem penalidade | A mudança foi do host; quem já confirmou não deve perder a vaga por não confirmar de novo. |
| Host remove piloto sem penalidade, e o removido não volta (5.6) | A decisão foi do host; sem o bloqueio, a remoção não teria efeito. |
| Host edita o lobby até o início, sem mudar tipo nem horário; só aviso, sem zerar confirmações (5.7) | Corrigir um erro de configuração sem cancelar e recriar; tipo e horário têm regras próprias (PI, adiamento). |
| Comissário e administrador | Resolver pendências de 24 h sem depender só do host. |
| Cancelamento automático em 7 dias | Nenhuma corrida pendente para sempre. |
| Prazos contados da largada; "Na pista" dura 1 h fixa | Não há fim de corrida informado; evita pedir duração ao host. |
| Faltas em amistosas não contam | Amistosa não tem compromisso. |
| Histórico guarda o estado "antes" completo (PI, corridas, divisão, faltas, última competitiva) | Correção pode mudar status e divisão nas corridas seguintes; só o PI não basta para reprocessar. |
| DNS não conta como atividade para o ranking | Evita ficar no ranking só se inscrevendo e faltando. |
| DNS vale mesmo se a competitiva virar amistosa por falta de pilotos | Quem faltou causou a queda; senão faltar compensaria. Desde 15/10 (seção 5.10), não vale quando o grid já larga com menos de 6: ninguém causou a queda depois da largada. |

---

## 18. Implantação Paddock

> **Estado: implementado em 28/09; `modulo_paddock` = 1 (teste fechado) desde 29/09; **2 (liberado para todos) desde 05/10**.** Regras fechadas com o Vitor em 28/09. Esta seção continua **separada** do resto da especificação e vale por cima das seções 3 a 6 nos lobbies de paddock. Código: migration `20260929000000_paddock.sql`, teste `supabase/tests/paddock.sql`, telas em `src/paginas/Paddock*.tsx`, `ConviteLink.tsx` e `AdminPaddocks.tsx`.

### 18.1 O que é
Um **Paddock** é um grupo fechado de pilotos, com um **líder**, que marca **lobbies do paddock**: todos veem, mas só os membros entram (desde 06/10; antes só os membros viam). Serve para ligas, grupos de amigos e comunidades de canais. No futuro, o papel de líder será uma **licença paga** (mensalidade, ainda não definida).

**Fase de teste:** a liberação é uma chave (parâmetro `modulo_paddock`), como o `modulo_pi`, com três valores:
- **0 — só administrador** (valor inicial): toda a funcionalidade (menu, telas, filtros e avisos) fica visível só para o administrador da plataforma.
- **1 — teste fechado:** além do administrador, veem os líderes (papel concedido) e os membros dos paddocks existentes. Serve para testar com pilotos de verdade sem abrir para todos.
- **2 — liberado:** todos os pilotos.

### 18.2 Papéis
Os papéis do paddock valem **só dentro daquele paddock**; fora dele, todos são pilotos comuns.

| Papel | Quem define | Pode fazer |
|---|---|---|
| **Líder do paddock** | O administrador concede o papel (tela Usuários); o líder cria o paddock | Tudo do moderador + editar e **excluir** o paddock, **nomear e remover moderadores**, gerar o **link de convite**, remover qualquer membro |
| **Moderador** | O líder escolhe entre os membros (até 3) | Criar, **cancelar e adiar qualquer** lobby do paddock; informar o código da sala, confirmar presença e editar as regras do host no lugar do host (só em lobby do paddock); convidar pelo ID da PSN; copiar o link de convite; aprovar/recusar pedidos de entrada; remover **membros comuns**; publicar o recado |
| **Membro** | Convidado e aceito, ou pedido aprovado | Ver e entrar nos lobbies do paddock; sair; silenciar avisos |
| *Administrador da plataforma* | — | **Vê e pode tudo, sempre** (regra universal) |

- **Não existe transferir liderança.** O paddock é sempre de quem o criou; o líder não sai do próprio paddock (só exclui). Casos excepcionais ficam com o administrador.
- "Host" continua sendo só quem abre a sala de cada lobby.

### 18.3 Estados do paddock
| Estado | Quando | Efeito |
|---|---|---|
| **Ativo** | Normal | Tudo funciona. |
| **Suspenso** | O administrador suspende, com **motivo** (licença não paga, mensagens de ódio ou ofensivas, outro com texto). Tirar o papel de Líder também suspende o paddock dele. | Continua na lista de "Meus paddocks", mas **membros não abrem** ("Paddock indisponível no momento"); **líder e moderadores** veem o aviso **com o motivo**. **Todos os lobbies que ainda não largaram são cancelados**, com aviso ao grid e à fila, sem punição; os que já largaram seguem o fluxo normal (resultado, prazos). Não aparece em Explorar. Nada é apagado; **só o administrador reativa** (devolver o papel de Líder **não** reativa sozinho, para uma suspensão por conduta não se desfazer por acidente). |
| **Arquivado** | O líder exclui (digitando o nome do paddock) | Some para todos (inclusive de Explorar); lobbies que ainda não largaram são cancelados com aviso (os que já largaram seguem o fluxo normal); passados ficam no histórico dos pilotos como "paddock encerrado"; membros avisados. O **administrador restaura em até 30 dias** (lobbies cancelados continuam cancelados). |

**Histórico nunca some:** quem esteve no **grid** de um lobby de paddock sempre vê aquele lobby (em Minhas corridas e no próprio perfil), mesmo depois de sair ou ser removido do paddock, ou com o paddock suspenso ou arquivado. Desde 06/10, com o paddock **ativo**, todos que enxergam o Paddock veem os lobbies dele (seção 18.7); com o paddock suspenso ou arquivado, volta a valer "só membros veem" para os lobbies ainda não largados e para a lista de Lobbies.

### 18.4 Criação e identidade
- **Nome**: obrigatório, 3 a 30 caracteres, **único** na plataforma (sem diferenciar maiúsculas).
- **Sigla**: obrigatória, 2 a 4 letras/números em maiúsculas, **única**. Usada no selo **🔒 SIGLA** dos lobbies.
- Nome e sigla de um paddock **arquivado** continuam reservados enquanto ele pode ser restaurado (30 dias); depois ficam livres.
- **Escudo**: opcional, mesmo recorte quadrado da foto de perfil; sem escudo, mostra a sigla.
- **Descrição**: opcional, até 280 caracteres.
- **Modo de entrada**: **Só convite** (padrão) ou **Aceita pedidos**. Não existe entrada livre.
- **Requisitos para entrar**: texto opcional do líder, com limite de caracteres (proposta: 200), mostrado no cartão (ex.: "precisa ser inscrito no meu canal"). *Campo de link separado: pendente.*
- Ao criar, o líder vira o **primeiro membro**. **Editar**: só o líder.
- **Página do paddock**: escudo, nome, sigla, descrição, líder; recado fixo (18.7); nº de membros e de lobbies realizados (os que largaram; cancelados não contam); próximos lobbies (com "Criar lobby do paddock" para líder e moderadores); lista de membros com o papel; pedidos pendentes (líder e moderadores); ações conforme o papel (líder: Editar, Convidar e o menu ⋯ com excluir e link de convite; membro: Sair, Silenciar).
- **Perfil do piloto**: os paddocks de que ele participa aparecem **para todos**. Quem não é membro, ao tocar, vê só o cartão resumido.
- **Corridas de paddock no perfil**: desde 06/10 aparecem normais para todos enquanto o paddock está ativo. Com o paddock suspenso ou arquivado (ou para quem não enxerga o Paddock), para quem não é membro daquele paddock, as "Últimas corridas" mostram **"🔒 SIGLA · lobby privado"** no lugar do nome e da pista, **sem link**; posição e variação de PI continuam aparecendo.

### 18.5 Menu Paddock e descoberta
- Item **Paddock** na barra de baixo, no lugar de Avisos (o sininho continua no topo). Quem também vê o Ranking (módulo PI ligado, ou o administrador) fica com o Ranking no menu do topo e nos atalhos do Início, e o Paddock na barra de baixo. Abas:
  - **Meus paddocks**: os paddocks de que participo, com escudo, papel e próximo lobby. O líder sem paddock vê **"Criar paddock"**.
  - **Convites**: convites recebidos, com **contador** de pendentes e Aceitar/Recusar.
  - **Explorar**: todos os paddocks **ativos**, com busca por nome, sigla ou líder; cada item com escudo, nome, sigla, líder, nº de membros e o modo de entrada. Tocar abre o **cartão resumido** (escudo, nome, sigla, líder, nº de membros, descrição, requisitos e o botão conforme o modo). Quem não é membro **nunca** vê lobbies nem a lista de membros.

### 18.6 Membros
- **Convidar pelo ID da PSN**: líder e moderadores. O convite **vence em 7 dias** sem resposta; dá para convidar de novo. ID da PSN sem conta: aviso "Piloto não cadastrado; ele precisa criar a conta primeiro" (a sugestão é enviar o link de convite).
- **Link de convite**: **só o líder** gera; quem abre, já logado, entra direto (sem login, o site guarda o link e volta a ele depois de entrar). O líder pode gerar um novo, invalidando o anterior. **Moderadores copiam** o link atual.
- **Pedido de entrada** (modo "Aceita pedidos"): mensagem opcional de até **140 caracteres**; **líder e moderadores** aprovam ou recusam; o piloto é avisado nos dois casos (recusa com texto neutro). Depois de uma recusa, só pode pedir de novo **após 7 dias**.
- **Sair**: o membro sai quando quiser. Se estiver no grid de um lobby futuro do paddock, sai dele com as **regras normais de saída** (seção 5).
- **Remover**: o líder remove qualquer membro; o moderador remove só membros comuns. O removido sai dos grids futuros do paddock **sem penalidade**, recebe aviso neutro e **não pode pedir para entrar de novo** (só volta por convite).
- **Moderadores**: só o líder promove e rebaixa; até 3.
- Um piloto pode ser membro de **vários paddocks**.
- **Paddock cheio** (limite de membros): convites e pedidos pendentes **não reservam vaga**. Com o paddock cheio, aceitar convite, aprovar pedido ou entrar pelo link falha com o aviso **"Paddock cheio"**; o convite ou pedido continua pendente até vencer ou abrir vaga.
- **Host que deixa de ser membro** (sai, é removido ou o paddock perde o moderador que criou o lobby): os lobbies dele no paddock que ainda não largaram **continuam**, e o **líder passa a ser o host**, com presença confirmada (se não estava no grid, ocupa a vaga do antigo host; se estava, a vaga do antigo host vai para o 1º da fila). O grid e a fila são avisados da troca. Ser rebaixado de moderador não tira o host do próprio lobby (ele continua membro).

### 18.7 Lobbies do paddock e comunicação
- No **Criar lobby**, líder e moderadores escolhem **Onde: Público ou Paddock**. Também dá para criar pela página do paddock, já com ele escolhido. **Membro comum não cria** lobby do paddock (continua criando públicos). O **"Onde" não muda depois de criado** (um público pode ter no grid quem não é membro).
- Quem cria é o **host**; valem todas as regras atuais do lobby (grid, fila, confirmação, código da sala, adiamento, encerramento).
- **Todos veem, só membros entram** (06/10, pedido do Vitor; antes só os membros viam). Quem enxerga o Paddock vê os lobbies de paddock **ativo** na lista de Lobbies (com o selo 🔒 SIGLA), a prévia, a página do lobby, o grid, a fila e o resultado. Quem não é membro não vê o **código da sala** e, no lugar de "Entrar", vê "Lobby do paddock SIGLA: só os membros entram" e o botão **"Ver o paddock"** (cartão resumido, com pedir para entrar quando o paddock aceita pedidos). O banco recusa a entrada: "Só membros do paddock SIGLA entram neste lobby." A página do paddock continua fechada: a aba Lobbies e a lista de membros são só para membros.
- **Líder e moderadores** podem cancelar e adiar qualquer lobby do paddock e, **só em lobby do paddock**, informar o código da sala, confirmar presença e editar as regras do host no lugar do host. Em lobby público, continua só o host.
- **Não existe lobby misto.**
- Lista de **Lobbies**: filtro a mais, sem tirar os atuais: *Todos* (padrão, inclui lobbies de qualquer paddock) · *Públicos* · *Meus paddocks* (só dos paddocks de que sou membro); lobbies de paddock com o selo **🔒 SIGLA**.
- **Avisos (sininho e push):**

| Evento | Quem recebe |
|---|---|
| Lobby novo no paddock | Todos os membros (menos quem silenciou) |
| Recado do paddock publicado | Todos os membros (menos quem silenciou) |
| Convite recebido | O convidado |
| Pedido de entrada novo | Líder e moderadores |
| Pedido aprovado / recusado | Quem pediu |
| Removido do paddock | O piloto (texto neutro) |
| Virou / deixou de ser moderador | O piloto |
| Host do lobby trocado para o líder | Grid e fila do lobby |
| Paddock arquivado ou suspenso; lobbies cancelados | Membros (e grid/fila dos lobbies) |

- **Silenciar paddock**: o membro deixa de receber **só** os avisos de lobby novo e de recado; os avisos dos lobbies em que entrou continuam (evitam falta).
- **Recado do paddock**: líder e moderadores publicam um recado fixo no topo da página (um por vez, o novo substitui; até 280 caracteres), que gera notificação.

### 18.8 PI
- Enquanto `modulo_pi = 0`, lobbies de paddock são **amistosos**, como todos.
- Ao religar o PI, decidir entre: (a) só amistoso; (b) vale PI com as regras da competitiva (recomendado); (c) vale PI só a partir de um tamanho mínimo de paddock.
- Decidir junto: se **líder e moderadores** também podem publicar/corrigir o resultado de um lobby do paddock no lugar do host (hoje, só host e comissário).

### 18.9 Gestão pelo administrador
- Concede e retira o papel de **Líder do paddock** na tela Usuários (retirar suspende o paddock; devolver não reativa, o administrador reativa na tela Paddocks).
- Tela **"Paddocks"** (só administrador): todos os paddocks (ativos, suspensos, arquivados), com líder, nº de membros e data de criação; agir como líder em qualquer um; **suspender com motivo** e reativar; **restaurar** arquivados em até 30 dias.

### 18.10 Parâmetros (valores iniciais; no futuro, por plano)
| Parâmetro | Valor |
|---|---|
| Paddocks por líder | 1 (um arquivado ainda restaurável conta) |
| Membros por paddock | **Sem limite desde 22/10** (v1.99.0, seção 60.6; o limite passou a ser de **apoiadores**: `paddock_apoiadores_max` = 32, `paddock_apoiadores_max_lider_plus` = 64). Antes: **32**; **64** com o líder no plano Líder do Paddock Plus (`paddock_membros_max_lider_plus`, seção 29.8) (parâmetro `paddock_membros_max`; eram 30 até 09/10, subiu para caber 2 lobbies de 16 no campeonato; migration `20261009010000_paddock_32_membros.sql`) |
| Moderadores por paddock | 3 |
| Validade do convite | 7 dias |
| Espera para novo pedido após recusa | 7 dias |
| Mensagem do pedido de entrada | 140 caracteres |
| Descrição do paddock / recado | 280 caracteres |
| Requisitos para entrar | 200 caracteres (proposta) |
| Restauração de paddock arquivado | 30 dias |
| Liberação (`modulo_paddock`) | 0 = só administrador (inicial) · 1 = teste fechado · 2 = todos |

### 18.11 Esboço técnico (a detalhar na implementação)
- `paddock` (id, nome, sigla, lider_id, escudo_caminho, descricao, modo_entrada, requisitos, recado, recado_em, estado ativo/suspenso/arquivado, motivo_suspensao, arquivado_em, link_convite_token, criado_em).
- `paddock_membro` (paddock_id, piloto_id, papel lider/moderador/membro, silenciado, entrou_em).
- `paddock_convite` (paddock_id, piloto_id, convidado_por, criado_em, vence_em, estado) e `paddock_pedido` (paddock_id, piloto_id, mensagem, criado_em, estado, respondido_por, respondido_em); removidos marcados para bloquear novos pedidos.
- `lobby.paddock_id` (nulo = público). RLS de leitura do lobby: público, ou membro de paddock ativo, ou quem esteve no grid (histórico), ou administrador; desde 06/10 também qualquer um que enxergue o Paddock, se o paddock estiver ativo (`pode_ver_lobby_paddock`, migration `20261006040000_lobby_paddock_visivel.sql`). A entrada continua barrada pelo gatilho `exigir_membro_paddock`. O perfil de outro piloto recebe as corridas de paddock mascaradas (sigla, posição e PI) por função SQL, sem expor o lobby.
- Papel de líder concedido pelo administrador (novo valor de papel ou marcação no piloto). Todas as escritas por funções SQL, como o resto do app; gatilhos de aviso seguindo a tabela da seção 18.7.

### 18.12 Fora desta implantação (futuro)
- Campo de **link** nos requisitos para entrar.
- **Estatísticas, ranking e campeonato do paddock** (dependem do PI; candidatos a plano pago).
- **Cobrança da licença** (mensalidade) e suspensão automática por falta de pagamento.
- Modelo de configurações do paddock e **lobby recorrente** ("toda sexta 21h").

### 18.13 Registro de decisões (Paddock)
| Decisão | Motivo |
|---|---|
| Nome "Paddock"; líder "Líder do paddock"; papel do meio "Moderador" | Paddock é o lugar da comunidade no automobilismo; "Equipe" fica reservado para times num futuro campeonato; "Team Principal" confundiria; "Moderador" é o termo do dia a dia; "admin" fica só para o administrador da plataforma. |
| Grupo fixo com membros, e não lista por lobby | O líder não repete a lista a cada corrida. |
| Líder concedido só pelo administrador | Controle e base para a licença paga. |
| Sem transferência de liderança | Evita bagunça; exceções com o administrador. |
| Suspensão com motivo, cancelando os lobbies marcados | Serve tanto para licença não paga quanto para conduta; ninguém fica esperando corrida que não vai acontecer. |
| Paddocks listados em Explorar e no perfil, mas fechados | Vitrine para atrair pilotos sem abrir mão do controle do líder. |
| Só convite como padrão; sem entrada livre | Mais seguro; o líder abre se quiser. |
| Moderador administra lobbies e membros comuns | O paddock não trava quando o líder some. |
| Silenciar só lobbies novos e recados | Menos barulho sem arriscar faltas nos lobbies em que o piloto entrou. |
| Liberação em três etapas (só admin → teste fechado → todos) | Validar sozinho, depois com pilotos de verdade, antes de abrir para todos. |
| Quem esteve no grid sempre vê o lobby; perfil mostra corrida de paddock mascarada | Ninguém perde o próprio histórico; o lobby privado não vaza para quem não é membro. (Desde 06/10, a máscara só vale com o paddock suspenso ou arquivado.) |
| Lobby de paddock visível para todos, entrada só para membros (06/10) | Vitrine: quem é de fora vê o movimento do paddock e pede para entrar. O código da sala continua só com o grid. |
| Host que deixa o paddock: lobby continua com o líder como host | O grid não é punido pelo que aconteceu com o host. |
| Pendentes não reservam vaga; paddock cheio recusa na entrada | Regra simples, sem vagas presas por convites esquecidos. |
| Suspensão/arquivamento cancelam só lobbies não largados | Corrida já disputada segue o fluxo normal de resultado. |
| "Onde" (Público/Paddock) fixo depois de criado | Um público pode ter no grid quem não é membro. |
| Arquivado conta no limite e segura nome/sigla por 30 dias | Evita arquivar, criar outro e depois restaurar o antigo. |
| Devolver o papel de Líder não reativa o paddock | Suspensão por conduta não se desfaz por acidente. |
| Moderador copia o link de convite (só o líder gera e invalida) | Sem isso, o moderador não teria o que mandar para quem ainda não tem conta. |

### 18.14 Redesenho da tela do paddock (desenhado e implementado em 29/09)

> Tela desenhada com o Vitor numa ferramenta de montagem. **Referência visual:** `docs/prototipo/paddock-tela.html` (abrir no navegador; é um esboço interativo, não é código do app) e o artefato https://claude.ai/artifact/4UuZn15VtfoK6nNKV2rsaU (privado, do Vitor). A ferramenta tem blocos arrastáveis, "Ver como" Líder/Moderador/Membro e um texto de resultado; **arrastar blocos é só da ferramenta de desenho, não é função do app**: a ordem final está abaixo. Esta seção vale por cima de 18.2, 18.4 e 18.5 no que for diferente.

#### Página do paddock (`PaddockPagina`)
Ordem, de cima para baixo:
1. **Cabeçalho travado** (não se move; todos veem):
   - **Banner** (imagem de fundo) ocupando a largura, com escurecimento em degradê na base para o texto ficar legível.
   - **Escudo sobreposto** na base do banner, **nome** ao lado e, só para o líder, o botão **"Personalizar"**.
   - Abaixo: selos (sigla, papel), "Líder *ID*", **descrição**, a linha **"N membros · N lobbys realizados"** e os **links** (até 3) como botões pequenos que abrem em nova aba.
   - O cabeçalho **não mostra a forma de entrada** (Só convite / Aceita pedidos); isso só aparece para quem vê de fora (cartão em Explorar).
2. **Recado fixo** do paddock: visível para **todos**, inclusive membros comuns.
3. Botão **"Publicar recado"**: líder e moderadores com a permissão "Publicar o recado".
4. **Abas em carrossel estático** (nada gira sozinho), nesta ordem: **Lobbies · Membros · Convidar · Pedidos (N) · Minhas opções**.
   - A aba escolhida fica no centro, maior e em laranja; as vizinhas menores e apagadas, sumindo nas bordas; setas ‹ › nos lados; pontinhos embaixo; dá para arrastar a faixa com o dedo (encaixa numa aba).
   - Cada papel só vê as abas que pode usar: **Convidar** e **Pedidos** somem para o membro comum e para o moderador sem a permissão correspondente; **Pedidos** só existe com o modo "Aceita pedidos" (decisão do Claude, confirmar).
   - **Lobbies:** próximos lobbies + "Criar lobby do paddock" (líder e moderador com permissão de criar).
   - **Membros:** lista com o papel de cada um.
   - **Convidar:** **uma aba só** com o convite pelo ID da PSN e, embaixo, "Ou mande o link de convite" (copiar; **gerar novo link só o líder**; o moderador só copia, como em 18.13).
   - **Minhas opções:** silenciar avisos de lobby novo e de recado.
5. **Excluir paddock sai da página** (vai para a Zona de perigo do Personalizar).
6. A **Cor do paddock** (cor de destaque, abaixo) brilha no topo e marca os detalhes.

#### Tela "Personalizar paddock" (só líder; tela à parte, com ‹ para voltar)
Nada de personalização fica na página do paddock. A tela tem a **prévia do cabeçalho** no topo e depois uma **lista** (uma linha por assunto, com resumo à direita; toca e abre embaixo, uma por vez):

| Linha | Resumo | Conteúdo |
|---|---|---|
| **Imagem de fundo** | "Imagem enviada" ou "Fundo pronto: X" | Enviar/Trocar imagem (abre o recorte), Tirar imagem, 5 fundos prontos (Asfalto, Bandeira, Ignição, Noite, Zebra), controle **Escurecer** (0–90%). |
| **Cor do paddock** | "Automática (do banner)" ou o nome da cor | Automática + 8 cores (abaixo). |
| **Nome e descrição** | O nome | Nome (até 30) e descrição (até 280). |
| **Entrada** | "Só convite" / "Aceita pedidos" | Modo de entrada e requisitos para entrar (até 200); avisa que aparecem para quem vê de fora, em Explorar. |
| **Links** | "N de 3" | Até **3 links**, cada um com **nome** (até 30) e **endereço** (precisa começar com `https://`; incompleto mostra aviso e não aparece no cabeçalho). |
| **Moderadores** | "N de 3" | Ver abaixo. |

Depois da lista, o botão **Salvar**. Separada, com borda vermelha, a linha **Zona de perigo**, que abre o **Excluir paddock** (explica as consequências e pede para digitar o nome, como em 18.3).

**Recorte do banner:**
- Formato **10:3**, gravado em **1200 × 360 px** (JPEG). Aceita JPG, PNG ou WebP de até **10 MB** no envio; o app reduz.
- Ao escolher a imagem, abre **"Recortar imagem"**: quadro laranja em 10:3 com a foto dentro; **arrastar** para enquadrar e **zoom** (1× a 3×); a foto sempre cobre o quadro (sem espaço vazio). "Aplicar recorte" grava; "Cancelar" mantém o fundo anterior.
- Imagem com menos de **600 px** de largura: aviso de que pode ficar borrada (o recorte continua permitido).
- A especificação do banner aparece escrita na tela.
- Seguir o mesmo espírito do recorte da foto de perfil que já existe; banner fica no Storage (espaço próprio ou pasta do paddock), com limite de tamanho no servidor.

**Cor do paddock = cor de destaque** (todos veem; redesenhada em 29/09 depois de comparar três caminhos no esboço https://claude.ai/artifact/WneL9MrTZhLXfupv2u2USx: a estampa com 2 cores e intensidade, publicada primeiro, ficou poluída e foi retirada):
- **Uma cor só:** **Automática** (padrão) ou uma de Vermelho `#e0452b`, Laranja `#ee8a2c`, Amarelo `#f2c230`, Verde `#3fae5a`, Azul `#3a7bd5`, Roxo `#8a5cf5`, Branco `#f6eee3`, Grafite `#6b625b`.
- **Automática:** a cor que mais aparece no banner (ignora o muito escuro, o muito claro e o sem cor). É calculada no aparelho do líder ao recortar a imagem e gravada no paddock; cada fundo pronto tem a sua. Sem cor na imagem, vale a laranja.
- **Onde aparece:** um **brilho** escuro da cor atrás do banner, que continua abaixo do cabeçalho e some no fundo escuro do app (o banner se funde com ele, sem emenda); e nos **detalhes**: aba escolhida do carrossel, pontinhos, recado (borda e rótulo), contorno dos links, anel do escudo e o sublinhado do título da aba. **Nada de estampa atrás do conteúdo**; os cartões continuam com o fundo normal.
- **Legibilidade:** o app ajusta o brilho da cor (nem apagada, nem estourada) e escolhe texto claro ou escuro por cima dela.
- Os botões principais do app (ex.: "Criar lobby do paddock") continuam no laranja da marca.
- Vale na página do paddock, no cartão de quem é de fora (Explorar) e no link de convite.

**Moderadores com permissões individuais** (substitui os poderes fixos da tabela 18.2):
- Continua o limite de **3 moderadores**.
- Os **moderadores atuais** ficam sempre à vista, cada um com as **suas** caixas de permissão. Os **demais membros não aparecem de cara**: surgem ao **buscar pelo ID da PSN** ou ao tocar em **"Ver todos os membros"** (vira "Esconder membros"); cada um com "Tornar moderador". Com 3 moderadores, aparece o aviso de limite e os botões travam.
- Permissões, marcadas **por moderador** (quem vira moderador começa com todas marcadas; quem deixa de ser perde as permissões):
  1. Criar lobbies do paddock
  2. Cancelar e adiar lobbies do paddock
  3. Informar o código da sala e confirmar presença
  4. Convidar pilotos pelo ID da PSN
  5. Aprovar e recusar pedidos de entrada
  6. Remover membros comuns
  7. Publicar o recado do paddock
- **Nunca** do moderador: gerar/invalidar o link de convite, editar o paddock, escolher moderadores, excluir.
- As permissões precisam ser **conferidas no banco** (funções SQL), não só escondidas na tela.

#### O que mudou no banco (migration `20260930000000_paddock_personalizar.sql`)
- `paddock`: `banner_caminho` (espaço `banners` do Storage, público, 1 MB, na pasta do paddock), `banner_fundo` (asfalto, bandeira, ignicao, noite, zebra; padrão ignicao), `banner_escurecer` (0–90, padrão 55), `cor_destaque` (`auto` ou uma das 8 cores; padrão `auto`), `banner_cor` (cor tirada do banner enviado), `links` (lista de `{nome, url}`). As colunas `estampa`, `cores` e `intensidade` da primeira versão saíram na migration `20260930010000_paddock_cor_destaque.sql` (quem tinha escolhido uma estampa ou cor ficou com a 1ª cor).
- `paddock_membro.permissoes`: as 7 marcações (`criar_lobby`, `gerenciar_lobby`, `sala`, `convidar`, `pedidos`, `remover`, `recado`), só em moderador. Os moderadores que já existiam ficaram com todas.
- Funções: `pode_no_paddock` (líder e administrador podem tudo; moderador, o que estiver marcado), `permissoes_no_paddock` (para a tela), `definir_permissoes_moderador` (só o líder), `personalizar_paddock` (salva tudo da tela Personalizar numa vez, com a validação de 18.4, dos links e da cor), `definir_banner_paddock` (caminho e cor do banner). `meus_paddocks` devolve as permissões.
- Conferem a permissão: `criar_lobby` (criar), `adiar_lobby`, `cancelar_lobby`, `encerrar_lobby`, `editar_lobby` e `editar_regras_host` (gerenciar_lobby), `definir_codigo_sala`, `confirmar_presenca` e a leitura do código (sala), `convidar_paddock`, `cancelar_convite_paddock` e a leitura de convites e do link (convidar), `responder_pedido_paddock`, a leitura dos pedidos e o aviso de pedido novo (pedidos), `remover_membro_paddock` (remover), `publicar_recado_paddock` (recado).
- Parâmetro novo: `paddock_links_max` (3). (`paddock_cores_max` saiu junto com a estampa.) O tamanho do banner é limitado pelo espaço do Storage (1 MB; o app grava 1200 × 360 em JPEG).

#### Decisões tomadas na implementação (revisar)
- **Mudar as regras do host e encerrar o lobby** entram na permissão "Cancelar e adiar lobbies do paddock" (mexer no lobby). Informar código e confirmar presença ficam em "Informar o código da sala e confirmar presença".
- **Aba Pedidos** aparece com "Aceita pedidos" e também com "Só convite" se ainda houver pedido pendente (para não ficar pedido sem resposta).
- **Moderadores e permissões gravam na hora** (cada toque), com aviso ao piloto ao virar ou deixar de ser moderador, como antes; mudar só as permissões **não** avisa o moderador. O resto da tela Personalizar só grava no **Salvar**.
- **Link incompleto segura o Salvar** (o item Links fica marcado com ⚠), em vez de gravar e esconder. Link sem nome mostra o endereço sem o `https://`. Só `https://` (não `http://`).
- **Escudo:** item próprio, o primeiro da lista do Personalizar, "Imagem do paddock (escudo)" (desde 13/10, v1.52.1; antes ficava dentro de "Nome e descrição" e os líderes não achavam). A **sigla** fica em "Nome e descrição". "Editar paddock" deixou de existir: o endereço antigo leva ao Personalizar. Criar paddock continua com nome, sigla, escudo, descrição e entrada.
- **Escolher um fundo pronto** tira a imagem enviada (fica valendo o fundo pronto).
- **Tornar e tirar moderador** saíram da aba Membros: ficam só em Personalizar → Moderadores. Na aba Membros fica só o Remover.
- O cabeçalho não fica grudado no topo ao rolar ("travado" era só da ferramenta de desenho).
- A aba escolhida fica no endereço (`?aba=membros`), para voltar a ela depois de abrir um lobby.
- **Cartão resumido (quem é de fora, pelo Explorar)** usa o mesmo cabeçalho: banner, escudo, nome, selos (sigla e modo de entrada), líder, descrição, nº de membros e os links; embaixo, na cor do paddock, os requisitos e o botão de entrada (pedido Vitor, 29/09: "cara ficar com vontade de entrar"). Lobbies e membros continuam só para membros.

### 18.15 Reestilização da tela do paddock (22/10; esboço `docs/prototipo/paddock-apoiadores-tela.html`)
Em 4 partes (A a D), por cima da 18.14. Ajustes ao esboço combinados com o Vitor: nada na tela fala de plano (regra de 12/10), sem validade do apoiador (60.6, item 5) e quem é de fora não vê a lista de membros (só o número).
- **Parte A (v2.1.0):** no cabeçalho, a **minha categoria** (Líder, Moderador, ★ Apoiador, Piloto; Administrador para quem não é membro), com a dica "Os lobbies ⭐ Exclusivos são só dos pilotos apoiadores" para o Piloto quando há exclusivos; o **sino** abre "Minhas opções do paddock" (silenciar e sair), que deixa de ser aba. As abas viram **abas placar** na cor do paddock, com o resumo embaixo: Lobbies (N · N ⭐), Campeonato (inscrições / em andamento / nenhum agora), Membros (N · N apoiadores) e **Gestão** (para o líder e os moderadores com convidar ou pedidos; bolinha com os pedidos pendentes), que junta o modo de entrada, os pedidos, o convidar (ID da PSN e link) e o atalho para Personalizar. Endereços antigos `?aba=convidar` e `?aba=pedidos` abrem a Gestão.
- **Parte B (v2.2.0):** aba Lobbies com "+ Criar lobby", filtros Todos / Paddock / ⭐ Exclusivos (só quando há exclusivo, com a contagem), etiquetas ⭐ Exclusivo e Competitiva/Amistosa e faixa dourada à esquerda no exclusivo. Lobby em que não posso correr fica trancado ("🔒 Só apoiadores"; "🔒 Só membros" para quem é de fora, parte D) no lugar das vagas; ao tocar, abre uma folha com o que fazer (`bloqueioDoLobby`: entrar no paddock aberto, o link de apoio ou falar com o líder) e "Ver o lobby". O líder vê a dica "Só você cria o lobby ⭐ Exclusivo".
- **Parte C (v2.3.0):** aba Membros com busca pelo ID da PSN, filtros Todos / Moderação / Apoiadores / Pilotos (com a contagem), borda do avatar e selo pela categoria (líder na cor do paddock, moderador roxo, apoiador dourado) e a linha de cada um ("Líder do paddock", "Moderador · convida, pedidos", "Apoiador desde 12/10", "Piloto · entrou em 08/10"). Menu "⋯" conforme quem olha: ★ Tornar apoiador / Tirar de apoiador (com a permissão), Tornar moderador / Deixar de ser moderador e Permissões (só o líder; também continuam no Personalizar) e Remover do paddock (regra de sempre). No rodapé, "N membros (sem limite) · X de N apoiadores" para quem marca.
- **Menu Paddock no mesmo estilo (v2.6.0):** a tela `/paddocks` ganha as abas placar, na ordem Explorar · Convites · Meus paddocks (pedido do Vitor: Explorar sempre primeiro), com o resumo embaixo e a bolinha nos convites; sem `?aba`, abre Meus paddocks para quem é membro de algum e Explorar para quem não é. A lista vira cartões (escudo maior, nome em itálico, sigla, selo do papel, faixa à esquerda pela cor do papel e dourada no convite de apoiador, próximo lobby em laranja; no Explorar, a descrição e o modo de entrada).
- **Sair do paddock à vista (v2.5.1, pedido do Vitor):** o botão "Sair do paddock" fica no fim da aba Membros (desde a v2.5.2; na 2.5.1 ficava no fim da página), para quem não é o líder (com confirmação e o aviso de que sai dos lobbies do paddock que não começaram e, se for apoiador, deixa de ser); o sino fica só com o silenciar.
- **Parte D (v2.4.0):** quem é de fora vê a página do paddock no lugar do cartão resumido: o mesmo cabeçalho com "Você não é membro" e o modo de entrada, "Entrar no paddock" no cabeçalho quando o paddock é aberto, os requisitos e a caixa de entrada (convite, pedido, aberto, só convite), e a lista dos próximos lobbies do paddock, todos trancados ("🔒 Só membros"; ao tocar, a folha com "Entrar no paddock" no aberto e "Ver o lobby"). A lista de membros e o recado continuam só para os membros.
- Atualiza a 18.14 ("Cartão resumido… Lobbies e membros continuam só para membros"): desde a v2.4.0 os lobbies aparecem para quem é de fora, trancados.

### 18.16 Telas do paddock enxutas (15/11; esboço `docs/prototipo/paddock-revisao.html`)
Pedido do Vitor: telas mais fluidas e menos poluídas (regra das telas com pouco texto). Por cima da 18.15, sem mudar regra nem banco:
- **Cabeçalho:** sem o selo da sigla (fica no escudo) e sem a dica dos exclusivos; o papel e o líder numa linha, a descrição em 2 linhas com "ver mais" e os números numa linha ("N membros · N lobbies"). O sino e o botão Personalizar viram um **"⋯"** que abre uma folha com Silenciar avisos, Personalizar (só o líder), **Compartilhar paddock** (novo: compartilha ou copia o endereço da página) e Sair do paddock (para quem não é o líder; sai da aba Membros). A explicação do sair vai para o botão de confirmação.
- **Recado:** "📌" e o texto; quem tem a permissão edita pelo **lápis**, numa folha (Publicar e Tirar recado). Sem recado, "Recado do paddock · Publicar" na Gestão (o moderador com o recado e sem a Gestão continua com o botão acima das abas).
- **Abas:** sem o título repetido dentro de cada uma e sem as frases de rodapé ("Todos da plataforma veem…", "Só você cria o lobby ⭐…", "A marca de apoiador é feita à mão…", as do menu "⋯" do membro). Lobbies: "+ Lobby" na linha dos filtros; o trancado mostra só o 🔒 e, ao tocar, uma linha ("Só membros" ou "Só apoiadores") com o botão (Entrar no paddock, Apoiar ↗ ou Ver). Campeonato: "+ Campeonato" e "Nenhum campeonato agora". Membros: menu com ★ Apoiador / Tirar de apoiador (agora com confirmação: "Tirar (sai dos exclusivos)"), Moderador / Tirar moderador, Permissões e Remover ("Remover (sai dos lobbies do paddock)"); rodapé só com "X de N apoiadores" para quem marca. Gestão: recusar pedido vira "✕".
- **Quem é de fora:** um botão só no cabeçalho conforme a entrada (Entrar; Pedir para entrar, que abre uma folha com a mensagem opcional; ou os selos Só convite, Pedido enviado, Só por convite para o removido, Pedir de novo em…); sem os selos "Você não é membro" e do modo de entrada, sem a caixa de entrada e sem o rodapé da lista de membros; requisito numa linha (fora do paddock aberto).
- **Menu Paddock (`/paddocks`):** duas abas, **Meus** e **Explorar** (a aba Convites sai; os convites viram cartões no topo de Meus, com a bolinha na aba; `?aba=convites` abre Meus). Sem `?aba`, abre Meus para quem é membro de algum ou tem convite. No cartão, "Próximo dia hora" só quando há lobby; no Explorar, a descrição em 1 linha.
- **Visual (v2.75.1):** papel (chip cheio: líder na cor do paddock, moderador laranja, apoiador dourado) e líder sob o nome; abas em barra segmentada (a escolhida mais clara, com o traço na cor do paddock) e o painel sem caixa; filtros em pílulas; lobbies em cartões (hora, nome, etiquetas e vagas com a barrinha, ou o 🔒); membros com o anel do papel no avatar; Gestão e campeonato em cartões baixos; na lista de paddocks, cartões sem a faixa, escudo menor, nome sem itálico e sem a sigla, papel em chip.
- As explicações que saíram da tela estão na Ajuda, tópico Paddock ("Como saio de um paddock? E como silencio os avisos?" e "Como funciona o recado do paddock?").
- **Parte 2 (esboço `docs/prototipo/paddock-revisao-2.html`):** **Personalizar** com a prévia do cabeçalho igual à página, os itens em grupos (Visual: escudo, fundo, cor; Informações: nome e sigla, descrição, links; Entrada: como entrar, requisitos, link de apoio; Equipe: moderadores), o valor de cada um à direita, as permissões dos moderadores em pílulas (gravam na hora), "Excluir paddock" numa linha vermelha no fim e o **Salvar fixo embaixo** (o Cancelar vira o ‹ do topo). **Criar paddock** com o escudo no centro, nome e sigla lado a lado, contadores no rótulo, "Como entrar" em botões e o Criar fixo embaixo. **Convite pelo link** com o cabeçalho da página e a caixa centrada (selo dourado, "Você foi convidado", botão dourado). **Criar campeonato** com no máximo uma linha embaixo de cada pergunta e o visual dos cartões, do contador e da revisão no estilo novo. As explicações de entrada ficaram curtas (`EXPLICA_MODO_ENTRADA`) e as do campeonato foram para a Ajuda.

## 19. Redesenho da tela de perfil (desenhado e implementado em 29/09)

> Tela desenhada com o Vitor numa ferramenta de montagem, em 29/09. **Princípio: o perfil é a vitrine do piloto**; tudo que é configuração vai para telas à parte. Esta seção vale por cima da seção 3 ("Perfil") e da linha "Perfil" da seção 4 no que for diferente. O recorte do banner é o mesmo do paddock (18.14).

### 19.1 Página do perfil (`/piloto/:id`)
**Cabeçalho** (fixo no layout; todos veem):
- **Banner 10:3** (1200 × 360 px), com escurecimento em degradê na base. **Foto redonda** sobreposta na base do banner; ao lado, o **ID da PSN** e **"GT7: nome"**.
- Abaixo: **frase de status**, **selos** (Provisório X de 8 ou a divisão; papel) e os **paddocks** do piloto como chips (escudo, nome, papel; toca e abre o paddock).
- Botão **"Editar perfil"** só no próprio perfil; abre uma tela à parte.

**Na página**, de cima para baixo:
1. **Números de participação** (Disputados, Criados, Desde): todos veem.
2. **Desempenho (PI)**: todos veem. Com o módulo PI desligado, só o administrador vê, com o aviso "Visível só para você".
3. **Últimas corridas**: todos veem.
4. Linha **"⚙ Configurações"** (resumo: "Avisos, senha, administração e sair"): só no próprio perfil.

O perfil **não mostra mais** as seções Conta e Administração nem o botão Sair (foram para Configurações).

**Guardado para depois (não fazer agora):** Forma recente, Você x ele, Conquistas.

### 19.2 Tela "Editar perfil" (`/piloto/:id/editar`)
Só o próprio piloto (e o administrador). **‹** para voltar; **prévia do cabeçalho** no topo; **lista** com uma linha por assunto e o resumo à direita (toca e abre embaixo, uma de cada vez):

| Linha | Resumo | Conteúdo |
|---|---|---|
| **Foto** | "Foto enviada" ou "Sem foto (iniciais)" | Enviar/Trocar abre o **recorte 1:1** (gravado em **512 × 512 px**, mostrado em círculo), com arrastar e zoom; **Tirar foto**. |
| **Banner** | "Imagem enviada" ou "Fundo pronto: X" | Enviar/Trocar abre o **recorte 10:3** (**1200 × 360 px, JPEG**), arrastar e zoom de **1× a 3×**, a imagem sempre cobrindo o quadro; aviso se a imagem tiver menos de **600 px** de largura. **Tirar imagem**, **fundos prontos** (Asfalto, Bandeira, Ignição, Noite, Zebra) e **Escurecer** (0–90%). O formato do banner aparece escrito na tela. |
| **Frase de status** | A frase ou "Sem frase" | Até **80** caracteres. |
| **ID da PSN** (ou Gamertag) | O ID | Troca da seção 72 (desde 05/11, v2.45.0). |
| **Nome no GT7** | O nome | Até **30** caracteres. |

- Arquivos: **JPG, PNG ou WebP, até 10 MB** no envio; o app reduz. Mesmo recorte do banner do paddock (18.14).
- Botão **Salvar**, que grava tudo e volta ao perfil. Nada é gravado antes disso.

### 19.3 Tela "Configurações" (`/perfil/configuracoes`)
Aberta pela linha ⚙ do perfil; só o próprio piloto.
- **Conta:** Avisos e notificações; Trocar senha (abre em foco, pede a senha atual).
- **Administração:** cada um vê só o que o seu papel permite. O comissário vê o Painel do comissário; o administrador vê tudo (Painel do comissário, Usuários, Paddocks).
- **Sair da conta**, separado, em vermelho.

### 19.4 O que mudou no banco (migration `20260930020000_perfil_banner.sql`)
- `piloto`: `banner_caminho` (espaço **`banners-pilotos`** do Storage, público, **1 MB** por arquivo, pasta por piloto), `banner_fundo` (asfalto, bandeira, ignicao, noite, zebra; padrão ignicao) e `banner_escurecer` (0–90, padrão 55). `frase` (até 80) e `nome_gt7` (até 30) já existiam.
- Funções: `personalizar_perfil` (nome no GT7, frase, fundo e escurecimento numa vez, com a validação no servidor), `definir_banner_piloto` e `definir_foto_piloto` (caminho dentro da pasta do piloto). As três valem para o próprio piloto e, para o **administrador**, para qualquer um. `definir_avatar`, `definir_frase` e `definir_nome_gt7` continuam existindo (o "Complete seu cadastro" usa a última).
- Storage: no `banners-pilotos`, só o dono grava na própria pasta, e o administrador em qualquer uma. Nas fotos (`avatares`), o administrador também passou a poder gravar e apagar.
- Teste: `supabase/tests/perfil.sql` ("OK: perfil passou").

### 19.5 Decisões tomadas na implementação (revisar)
- **Administrador edita qualquer perfil**: vê "Editar perfil" também no perfil dos outros (regra "o administrador pode tudo"), com o aviso "Editando o perfil de X como administrador". Configurações continua só para a própria conta.
- **Desempenho com o PI desligado**: o administrador vê em qualquer perfil (não só no dele), com o aviso "Visível só para você".
- **Últimas corridas com o PI desligado** (ou sem resultado publicado): como não há resultado, a lista mostra os **últimos 10 lobbies disputados** (nome, pista, dia, "Amistosa"), sem posição nem PI. Com o PI visível e resultados, continua a lista com posição e variação de PI.
- **"GT7: nome"** aparece sempre que o piloto tiver o nome no GT7, mesmo igual ao ID da PSN (antes só aparecia quando diferente).
- **Chips de paddock** mostram o papel também para membro ("· Membro"), e não mais a sigla.
- O cabeçalho **não gruda no topo** ao rolar ("travado" era da ferramenta de desenho, como em 18.14). O banner do perfil **não tem cor de destaque** (a moldura da foto usa o laranja da marca).
- A foto passou de 256 para **512 × 512 px**; isso vale também para o escudo do paddock, que usa o mesmo recorte.
- "Números de participação" ficaram sem título de seção, logo abaixo do cabeçalho, com os rótulos curtos Disputados, Criados e Desde (mês e ano).

---

## 20. Print do resultado e contestação (aprovada em 01/10)

> Vale só com o módulo PI ligado (seção 0). Com `modulo_pi` = 0, nada disto aparece, menos para o administrador, que vê e pode tudo.

### 20.1 Print como prova
- **Competitiva:** o host só publica o resultado com **pelo menos 1 print** da tela de resultado do GT7. **Amistosa: sem print nem leitura por IA** (02/10, pedido do Vitor: o print é o documento das corridas que valem PI); o resultado da amistosa é pela ordem manual. O parâmetro `print_amistosa` (hoje 0) religa o print na amistosa sem código.
- Até **3 prints** por corrida (parâmetro `prints_max`), para grids que não cabem numa tela.
- O CSV e a ordem manual continuam existindo; o print vai junto como prova.
- O site **reduz e comprime em JPEG no aparelho** antes de enviar (lado maior até 1920 px). O servidor recusa arquivo acima de **1,5 MB** ou que não seja JPEG.
- **Comissário e administrador** podem publicar ou corrigir sem print (eles já são a instância de controle) e podem anexar print também.
- Na correção pelo host, os prints continuam valendo; ele pode trocar ou acrescentar (até o limite).
- **Quem vê os prints:** o host, os pilotos que estão no resultado (inclusive DNS), os comissários e o administrador. Aparecem na tela do lobby, junto do resultado, enquanto existirem.
- **Guarda:** **30 dias após a publicação** (`prints_retencao_dias`). Depois o arquivo é apagado e o resultado fica, com a marca "print apagado em DD/MM". Print de corrida com **contestação aberta** só é apagado depois da decisão.

### 20.2 Leitura automática do print (rascunho)
- Com o print anexado, o host toca em **"Ler o print"**. A IA devolve as linhas no formato do CSV (`posicao;piloto;status;melhor_volta`).
- O resultado da leitura é só um **rascunho**: passa pela **mesma validação do CSV** (seção 8: só pilotos do grid daquele lobby, até 2 letras de diferença com aviso, nome que serve para dois pilotos bloqueia, ausente vira DNS) e abre a **tela de conferência/ordem manual já preenchida**. O **host confere e publica**. **Nada é publicado sozinho.**
- Linhas que a IA não conseguiu ler, ou nomes sem par no grid, aparecem marcadas para o host corrigir.
- **Piloto do grid não encontrado no print** (02/10): diferente do CSV, **não vira DNS sozinho**. Aparece um **erro na tela** ("Antes de publicar, resolva") que bloqueia a publicação até o host **incluir manualmente**: "Incluir na ordem" (entra no fim, o host ajusta a posição) ou "Não largou (DNS)" (na amistosa, "Deixar de fora").
- **Nome do print que não é do lobby** (não está no grid): o host escolhe quem é ou marca **"Não estava no lobby"** (04/10). Na lista de escolha, **"Não estava no lobby" vem primeiro**, logo abaixo de "quem é?", antes dos pilotos do grid (05/10), para o host não colocar quem correu sem se inscrever no lugar de um piloto do grid; ao trocar o piloto de uma linha já reconhecida, a opção continua no fim. A linha continua visível no rascunho, apagada, com o aviso "Reconhecido no print, mas não estava no lobby: fica fora do resultado e o PI dele não muda". Esses nomes não entram no resultado nem no PI (como os confrontos são em pares, tirá-los não muda o PI de quem estava no lobby) e ficam **registrados na corrida** (`corrida.fora_do_lobby`, até 16 nomes de 40 caracteres), aparecendo abaixo do resultado publicado: "Também aparece(m) no print, mas não estava(m) no lobby (fora do resultado, PI não afetado)". A lista é regravada a cada publicação feita pelo rascunho do print; a correção pela ordem manual mantém a lista publicada.
- **O print deve ser tirado no fim da corrida**, com todos já tendo terminado. Se mesmo assim vier piloto "Correndo…", a linha entra no rascunho **sem status, marcada para o host escolher** (FIN ou DNF); nada é presumido.
- Dica na tela de envio: "No GT7, aperte o botão de **alternar entre apelido/ID** para mostrar o ID da PSN antes do print" (o nome casa direto com o cadastro).
- Se a leitura falhar, o limite acabar ou o serviço estiver fora, aparece "Não deu para ler o print. Preencha o resultado na mão." O host preenche como hoje e o print continua anexado.
- **Limites:** `leitura_print_por_lobby` (3 leituras por corrida) e `leitura_print_por_dia` (100 **imagens lidas** por dia no total, para ficar dentro da cota grátis do fornecedor: cada imagem gasta cerca de 85 de 10.000 "neurons" diários). Uma leitura com 3 prints conta 1 no limite da corrida e 3 no limite do dia. **O administrador não entra em nenhum dos dois limites** (11/10, pedido do Vitor; v1.32.1): lê quantas vezes quiser, a tela não mostra a contagem, e as leituras dele continuam registradas e somam no total do dia dos outros.
- **Modelo:** Llama 4 Scout 17B (Cloudflare Workers AI); se falhar, Mistral Small 3.1 24B. Testado em 01/10 numa foto da TV: 12 de 12 linhas certas (posição, nome e tempo).
- **Liberação:** parâmetro `modulo_leitura_print` (0 = só administrador, 1 = teste fechado, 2 = todos), como o `modulo_paddock`. Teste fechado: administrador e comissários. Sem liberação, o botão não aparece; o print continua obrigatório na competitiva.
- A chamada ao modelo roda **no servidor**, que confere que quem pediu é o host daquele lobby (ou comissário/administrador). Cada leitura fica registrada (lobby, quem, quando, sucesso ou erro, resposta da IA) e a resposta é apagada junto com o print.

### 20.3 Contestação (só competitiva)
- **Quem:** qualquer piloto que está no resultado (inclusive DNS), menos o host da corrida.
- **Até quando:** **48 h após a publicação** (`contestacao_prazo_horas`). Correção do resultado não reabre o prazo.
- **Como:** botão "Contestar resultado" na tela do lobby, com **tipo** (Ordem errada, Status errado, Outro) e **motivo** em texto curto (até 280 caracteres, `contestacao_texto_max`).
- **Uma contestação aberta por piloto por corrida.** Depois da decisão, ele pode abrir outra se ainda estiver no prazo.
- **Cota semanal por plano** (decidido em 05/10, vale quando a cobrança começar; documento interno): **Piloto 0**, **Plus 1**, **Elite 3**, **Líder do Paddock 9** por semana (`contestacao_cota_semana_*`). Contestação decidida como "corrigida" não gasta a cota. Sem cota disponível, o botão mostra quando a próxima libera (ou, no grátis, "Contestar resultado é do plano Plus em diante"). Até a cobrança, todos contestam, como hoje.
- **O resultado vale enquanto isso.** PI, ranking e avisos seguem normalmente.
- **Avisos:** comissários recebem "Nova contestação em …". Na decisão, quem contestou e o host são avisados, com a resposta do comissário.

### 20.4 Painel do comissário
- Nova lista **Contestações abertas**, a mais antiga primeiro.
- Cada contestação abre com os **prints e o resultado lado a lado** (no celular, um embaixo do outro), o tipo, o motivo e quem contestou.
- Decisão:
  - **Manter:** fecha com uma resposta curta (obrigatória).
  - **Corrigir:** abre a correção do resultado (seção 8). Ao publicar a correção, o PI é reprocessado (seção 10.7) e a contestação fecha como "corrigida", também com resposta.
- Comissário que estava no **grid** daquela corrida não decide a contestação dela (outro comissário ou o administrador decide).
- Contestações abertas da mesma corrida podem ser resolvidas juntas (uma correção fecha todas, cada uma com a resposta).

### 20.4a Comissário tira o DNS de um piloto (pedido do Vitor em 12/10; v1.40.0)
- Na tela de corrigir (ou publicar) o resultado de uma **competitiva**, o **comissário** pode pôr um piloto que está como **DNS** em **"Sem DNS"**, no quadro tracejado abaixo da ordem de chegada: o piloto **sai do resultado** e **não perde os 25 pontos** (nem ganha falta). Serve para o caso em que o comissário entende que o DNS não deve valer.
- **Como:** tocar no selo DNS da linha e escolher **"FORA · sem DNS"** (a opção só aparece para o comissário, em linha com DNS). Para quem saiu perto do início do lobby (DNS automático, que não aparece na lista), o botão **"tirar o DNS"** fica ao lado do nome, no aviso "Entram como DNS automaticamente". **"desfazer"** devolve o piloto à lista como DNS.
- A decisão fica gravada na inscrição (`inscricao.dns_dispensado`) e **vale nas correções seguintes**, até o comissário desfazer. Se o piloto entrar na ordem de chegada com outro status (FIN, DNF, DSQ), vale o status.
- O **host não tem** essa opção; ele vê o quadro "Sem DNS" quando corrige o resultado, sem o "desfazer".
- Como toda correção, refaz o PI da corrida e das seguintes, e quem tiver o PI alterado é avisado. Anotado no registro do lobby (seção 45) como "teve o DNS retirado" e "voltou a poder ser DNS".
- **Banco:** migration `20261012000000_dispensar_dns.sql`: coluna `inscricao.dns_dispensado`, função `dispensar_dns(lobby, pilotos)` (só comissário; recebe a lista inteira) e `publicar_resultado` (dispensado não vira DNS automático e, marcado DNS, fica fora). **Site:** `src/paginas/Resultado.tsx`. **Teste:** `supabase/tests/dispensar_dns.sql` ("OK: dispensar passou").

### 20.4b Comissário invalida o lobby (pedido do Vitor em 19/10; v1.79.0)
- Para a corrida que **não aconteceu** e ficou sem resultado: no painel do comissário, no cartão "Sem resultado", o comissário escreve o **motivo** e toca **"Invalidar o lobby"** (com confirmação). Não precisa esperar os 7 dias do cancelamento automático.
- O lobby fica **cancelado** (`cancelado_por` = `comissario`) e **ninguém é afetado**: sem resultado não há corrida, PI, DNS nem falta. O grid e o host recebem o aviso com o motivo; a página do lobby mostra "Invalidado pelo comissário".
- Só depois do início do lobby e enquanto ele está sem resultado (antes do início, quem cancela é o host; com resultado publicado, o caminho é "Mudar para amistosa", seção 20.4).
- Anotado no registro do lobby (seção 45) como "LOBBY CANCELADO (invalidado pelo comissário: motivo)".
- **Banco:** migration `20261019000000_invalidar_lobby.sql`: valor `comissario` em `origem_cancelamento`, função `invalidar_lobby(lobby, motivo)` (só comissário) e o gatilho do registro. **Site:** `src/paginas/Supervisor.tsx` (`DecisaoSemResultado`), `src/paginas/LobbyDetalhe.tsx`.

### 20.4c Aviso aos comissários do lobby sem resultado (pedido do Vitor em 31/10; v2.24.0)
- Quando uma competitiva passa do prazo (`prazo_resultado_horas`, 24 h desde 17/11; antes 48 h) sem resultado e vai para o painel, **os comissários e o administrador recebem um aviso** (sininho e push): "\"Nome do lobby\" ficou sem resultado no prazo e foi para os comissários.", com link para o painel. Uma vez por lobby. Antes, só a contestação e o incidente avisavam.
- O status "com os comissários" é calculado pelo horário, sem um momento gravado: a função `aviso_sem_resultado()` roda a cada 5 min (tarefa `racing-ignition-sem-resultado`) e marca `lobby.comissario_avisado_em`. Os lobbies que já estavam com os comissários em 31/10 ficaram marcados, sem aviso.
- O registro do lobby (quem entrou, saiu e confirmou) aparece no cartão do painel: seção 45.4.
- **Banco:** migration `20261031050000_comissario_aviso_registro.sql`. **Teste:** `supabase/tests/aviso_sem_resultado.sql` ("OK: aviso sem resultado passou").
- **Decisão tomada pelo Claude (revisar):** o aviso vai para todos os comissários, inclusive quem estava no grid daquela corrida.

### 20.4d Administrador libera no resultado quem correu fora da lista (pedido do Vitor em 04/11)
- A regra continua: quem correu sem estar na lista do lobby fica fora do resultado, com 0 (seção 31). A exceção é para problema de organização do lobby (ex.: lobby atrasado, o piloto saiu da lista perto da largada para não levar penalidade e correu na vaga de outro).
- **Só o administrador**, na tela de correção do resultado (bloco "Administrador · correu fora da lista"): escolhe um piloto que passou pelo lobby e não está no grid (saiu, removido, fila) e escreve o motivo (ao menos 10 letras). O piloto passa a contar como se estivesse no grid naquela tela e na publicação; o PI é calculado normalmente, e a correção reprocessa as corridas seguintes.
- Fica anotado na inscrição (`inscricao.liberado_resultado_em`, `_por`, `_motivo`) e no registro do lobby (evento `liberado_resultado`, com o motivo). "desfazer" só enquanto o piloto não estiver no resultado publicado.
- Primeiro uso: "Corrida dos Membros 2" (03/11), vitorsoodre, que saiu 3 min antes da largada do lobby adiado e correu na vaga do FW_Speedkid.
- **Banco:** migration `20261104020000_liberar_no_resultado.sql` (`liberar_no_resultado`, e `publicar_resultado` aceitando o liberado).

### 20.4e Substituto pelo print (pedido do Vitor em 10/11; v2.60.0)
- Para quem entrou na sala para **quebrar o galho** e não estava no lobby. Na leitura do print, ele cai em "Fora do resultado" como antes (0, PI não muda); o host ou o comissário **decide** se ele entra: botão "incluir como substituto". Desde a v2.67.3 (11/11), o "quem é?" da linha do nome não reconhecido também tem a opção "Entrou para completar a sala: incluir como substituto", que faz a mesma coisa num toque.
- **REGRA SUPREMA: só entra quem está no print.** O banco confere o nome lido na resposta guardada da leitura da IA deste lobby (`leitura_print`, campo `"piloto"`, sem a leitura da classificação; `nome_no_print`). Ninguém é incluído à mão, nem pela ordem manual, nem por fora da tela.
- **Só quem tem conta:** o nome lido precisa ser igual (sem diferença de maiúsculas e espaços) ao ID da PSN, ao nome no GT7 ou ao EA ID de um piloto. Sem conta, continua fora do resultado.
- Entra nas posições e o **PI é calculado normalmente** (competitiva: conta para o mínimo de 6). Não leva DNS automático (não estava no grid). Suspenso de competitivas não entra na competitiva.
- Vale em todo lobby com leitura do print (competitiva, F1, dupla, campeonato), menos o **multiclasse** (a classe vem da inscrição).
- Banco: `incluir_substituto_print(lobby, nome, incluir)`; usa a marca da liberação do administrador (20.4d, `liberado_resultado_*`) mais `inscricao.substituto_print`; quem nunca passou pelo lobby ganha uma inscrição `saiu` só para o resultado. "tirar" só enquanto não estiver no resultado publicado. Registro do lobby: `substituto_print` / `substituto_desfeito`.
- Migration `20261110020000_fast_lobby_substituto_print.sql`; teste `supabase/tests/fast_lobby_substituto.sql` ("OK: fast lobby e substituto passou").
- Achado no teste: na **amistosa**, `publicar_resultado` não confere se o piloto estava no grid (só a competitiva confere). A tela não deixa, mas o banco aceitaria por fora; a decidir.

### 20.4f Tela do caso e aviso aos comissários (pedido do Vitor em 11/11)
- **Tela do caso:** no Painel do comissário, tocar num cartão da fila (contestação, incidente ou sem resultado) abre uma tela só daquele caso (`/comissario?item=<tipo>:<id>`; o "voltar" do aparelho volta para a fila), com o relato **inteiro** (no cartão ele é cortado em 2 linhas), quem abriu, o lobby, o prazo e, embaixo, a decisão de sempre e o registro do lobby. Se o caso já foi decidido por outro comissário, a tela diz que não está mais pendente e aponta o Histórico.
- **Aviso aos outros comissários:** quando uma contestação é decidida (mantida ou corrigida), cada comissário e administrador que **não** decidiu recebe o aviso "Contestação do resultado resolvida por <ID>: "<lobby>", resultado mantido/corrigido. Não está mais pendente." (tipo `contestacao_resolvida`, link para `/comissario`). Quem já foi avisado como autor da contestação ou host não recebe o segundo aviso. O caso sai da fila de todos e fica no Histórico com quem decidiu.
- **Correção por fora da contestação:** se o comissário corrige o resultado pela aba Publicadas ou pela página do lobby e a corrida tem contestação aberta, a tela da correção pede a resposta e, ao publicar, fecha todas as abertas da corrida como "resultado corrigido" (antes ficavam pendentes). Não vale para o comissário que correu nesta corrida (ele não decide a contestação). O link de uma contestação que outro comissário já decidiu é ignorado.
- Migration `20261111000000_contestacao_aviso_comissarios.sql` (`decidir_contestacao` refeita, mesma regra e o aviso a mais); teste em `supabase/tests/print_contestacao.sql`.

### 20.5 Parâmetros (seção 15)
| Parâmetro | Valor |
|---|---|
| `prints_max` | 3 por corrida |
| `prints_retencao_dias` | 30 dias após a publicação |
| `leitura_print_por_lobby` | 3 |
| `leitura_print_por_dia` | 100 |
| `modulo_leitura_print` | 1 (teste fechado) |
| `contestacao_prazo_horas` | 48 |
| `contestacao_texto_max` | 280 |

O tamanho máximo do arquivo (1,5 MB) e o formato JPEG ficam na configuração do espaço do Storage, não na tabela de parâmetros.

### 20.6 Técnico (resumo)
- Storage: espaço **privado** `prints-resultado`, pasta por lobby (`<lobby_id>/<arquivo>.jpg`). Grava: host do lobby, comissário e administrador. Lê: quem está no resultado, host, comissário e administrador (link assinado). Apagar após 30 dias: o `tick()` marca os vencidos e uma Edge Function apaga pela API do Storage (o banco não apaga arquivo direto).
- Tabelas novas: `print_resultado` (lobby, caminho, enviado_por, enviado_em, apagado_em), `leitura_print` (lobby, pedido_por, em, ok, erro, resposta), `contestacao` (corrida, piloto, tipo, motivo, criada_em, estado aberta/mantida/corrigida, decidida_por, decidida_em, resposta).
- `publicar_resultado` passa a exigir print na competitiva quando quem publica é o host.
- Leitura: Edge Function `ler-print` (padrão das existentes): confere o login e o papel, conta os limites no banco, lê o print do Storage e chama o modelo de visão do **Cloudflare Workers AI** pela API REST. A conversão da resposta para linhas do CSV fica em `supabase/functions/_shared/`, testada no Vitest.

### 20.7 Implementação (02/10) e decisões tomadas pelo Claude
Feito: migration `20261002000000_print_resultado_contestacao.sql`, Edge Functions `ler-print` e `limpar-prints`, `supabase/functions/_shared/leitura.ts`, telas Resultado, Lobby e Painel do comissário. Testes: `supabase/tests/print_contestacao.sql` ("OK: print passou") e `tests/leitura.test.ts`.

- **O host não remove print depois da publicação** (é a prova); antes, pode trocar. Na correção, pode acrescentar até o limite. Comissário e administrador removem sempre.
- **Correção pelo host depois que os prints foram apagados** (30 dias) exige um print novo, como na primeira publicação.
- **Leitura que falha também conta** no limite da corrida e do dia (cada tentativa gasta a cota do fornecedor).
- O limite do dia segue o **dia em UTC** (mesma virada da cota do Cloudflare).
- **Rascunho do print** é um modo próprio da tela de resultado ("Rascunho do print"), ao lado de CSV e Ordem manual: uma linha por piloto lido, com o piloto e o status escolhíveis, subir/descer. O nome de cada linha é reconhecido pela mesma regra do CSV (seção 8). Na amistosa, linha não reconhecida pode entrar como "sem conta".
- **Nome ambíguo ou fora do grid** no rascunho fica como "— quem é? —" e bloqueia até o host escolher.
- **Leitura com vários prints** vai numa só chamada ao modelo (testado: foto cortada em duas, 12 de 12 linhas certas).
- Contestação **"corrigida"** exige uma correção do resultado (ou a anulação pelo comissário) publicada depois da contestação; o comissário escreve a resposta na própria tela de correção, e todas as abertas da corrida fecham juntas.
- Quem vê uma contestação: quem contestou, o host da corrida e os comissários. Outros pilotos da corrida não veem.
- O aviso "Nova contestação" vai para todos os comissários e o administrador e abre o Painel do comissário.
- Guarda: a limpeza roda uma vez por dia (pg_cron às 06:17 UTC, `vigiar_prints`), e a Edge Function só é chamada se houver print vencido.

---

## 21. Redesenho da tela de ranking (desenhado com o Vitor em 04/10)

> **Atualizado pela seção 30 em 05/10/2026:** quem entra no ranking, a linha do turno, o selo "Provisório", o "Top X%" e as listas "Inativos" e "Ainda sem corrida" estão na seção 30.3. Com `modo_divisao` = 1, a barra de quem está fora diz "Corra uma competitiva para entrar no ranking" (ou "voltar ao ranking").

> Esboço: `docs/prototipo/ranking-tela.html` (mesmo conteúdo do artefato https://claude.ai/artifact/KJ8Y1kodnTFHqqQA7oV9gy), com dados de exemplo; os botões "Você: no 3º / no 13º" do topo são só da ferramenta de desenho. As regras de quem entra no ranking continuam as da seção 13; com o módulo PI desligado, a tela segue a seção 0 (só o administrador vê).

### 21.1 Cabeçalho
- **"Ranking"** e uma linha só: "Estabelecidos ativos nos últimos 60 dias · atualizado hoje, 16:54" (o número vem do parâmetro `janela_ranking_dias`; a hora é a última atualização de PI entre os pilotos do ranking).
- Botão **"Como funciona o PI"** no canto: selo "PI" laranja inclinado + "Como funciona" / "Guia em PDF". Baixa o mesmo guia de antes (espaço privado `documentos`).

### 21.2 Filtro de divisões (abas estilo placar)
- Abas inclinadas: **Todas, Ignição, Combustão, Chama, Faísca**. Cada uma com uma faixa embaixo na cor da divisão (as cores do guia do PI) e a contagem ("12 pilotos").
- A aba escolhida fica preenchida com a cor da divisão, com brilho. A faixa rola de lado no celular.

### 21.3 Sem filtro: só o top 10
- **Pódio:** 1º num cartão largo com o **banner do piloto** (o do perfil, seção 19: imagem ou fundo pronto, com o escurecer escolhido), borda dourada, "1º" grande, foto, nome, divisão, variação e PI grande. 2º e 3º lado a lado, menores, bordas prata e bronze.
- **4º ao 10º:** linhas com o banner do piloto à esquerda, sumindo em degradê até o PI; mostram posição, foto, nome, divisão, PI e variação.
- Cartões e linhas abrem o perfil do piloto.
- No fim: "Para ver os outros N pilotos, use o filtro" (abre o filtro). Ao lado do botão Filtrar: "Top 10 de N pilotos". *(06/10, v1.15.2: virou "Mostrando X de N pilotos" com os botões "Carregar mais 10" e "Ver todos"; com tudo aberto, "Mostrar só o top 10". O filtro ganhou "Exibir: Top 10 / Todos". A barra "Sua posição" abre a lista até a sua linha, em vez de buscar pelo seu ID.)*
- Com uma divisão escolhida, o top 10 é **daquela divisão**: o número grande é a posição na divisão, com a posição geral pequena ao lado ("13º geral").

### 21.4 Botão Filtrar (abre uma caixa embaixo dele)
- **Piloto:** busca pelo ID da PSN enquanto digita (contém, sem diferenciar maiúsculas).
- **Última corrida competitiva:** Qualquer (janela do ranking) | Últimos 7 dias | Últimos 30 dias (`piloto.ultima_competitiva_em`).
- "Limpar filtros" e "Ver resultado". O botão mostra um contador laranja com quantos filtros estão ligados.
- Com filtro ligado, sai o pódio e entra uma **lista simples** com todos que batem com o filtro, inclusive abaixo do 10º, com a posição real no ranking. Cada linha mostra quando foi a última corrida ("ontem", "há 12 dias"). Sem resultado: "Nenhum piloto com esse filtro. Tente outro nome ou um período maior."
- O filtro de divisão continua valendo junto.

### 21.5 Variação ▲ ▼
- Mudança de PI na corrida competitiva mais recente do piloto (`historico_pi`): verde se subiu, vermelho se desceu, "=" se igual.

### 21.6 Barra "Sua posição"
- Fixa embaixo, acima da navegação: posição, foto, "Sua posição", "Faltam X PI para o Nº" (ou "Você lidera o ranking") e o PI.
- Tocar rola até a sua linha; se ela não está na tela (fora do top 10 ou de outra divisão), abre o filtro com o seu ID.
- Quem não está no ranking vê "Faltam N competitivas para entrar no ranking" (provisório) ou "Corra uma competitiva para voltar ao ranking" (estabelecido inativo).

### 21.7 Banco
- Migration `20261004010000_ranking_redesenho.sql`: a visão `ranking` ganha `banner_caminho`, `banner_fundo`, `banner_escurecer`, `posicao_divisao` e `variacao` (colunas novas no fim; os grants da visão continuam valendo).
- `variacao` vem da função `ultima_variacao_pi(piloto)`, que só devolve o número. A ordem das corridas está em `corrida`, cuja leitura segue a RLS do lobby; sem a função, a variação sumiria para quem não vê o lobby de paddock privado da última corrida do piloto.
- Os banners dos pilotos já ficam num espaço público do Storage (seção 19), então aparecem para todos.

### 21.8 Decisões tomadas na implementação (revisar)
- **Variação** com uma casa ("▲ 12,3"), como nos resultados (seção 17). Conta a corrida mais recente do piloto no histórico do PI, **inclusive DNS** (−2), porque é ela que explica o PI de agora.
- **"Faltam X PI"** arredondado para cima, em PI inteiro (mínimo 1). "Para o Nº" é quem está logo acima (o menor PI maior que o seu).
- **Empates:** o número mostra a posição real (dois "1º" se empatarem); a cor da borda do pódio segue a ordem da lista.
- **Estabelecido que nunca correu** (os fundadores de 02/10, seção 12) vê "Corra uma competitiva para entrar no ranking".
- A barra de quem está fora do ranking **não é tocável**.
- Ao tocar a barra com a própria linha fora da tela, o filtro de divisão volta para **Todas** (senão a busca pelo próprio ID podia não achar nada).
- Ranking vazio: "O ranking começa quando os primeiros pilotos correrem uma competitiva." (antes falava em 8 corridas; os fundadores já são estabelecidos).
- A data de atualização de cada piloto saiu da lista (o esboço não tem); a lista do filtro mostra a última corrida.

---

## 22. Redesenho da tela de enviar resultado (desenhado com o Vitor em 04/10)

> Esboço: `docs/prototipo/resultado-tela.html` (mesmo conteúdo do artefato https://claude.ai/artifact/3vnWak9aY9UNDCvVkVvxka), com dados de exemplo; os botões do topo (Ordem manual / Rascunho do print, Sem print / Com print) são só da ferramenta de desenho. **Só a tela muda:** as regras continuam as das seções 8 e 20 (print obrigatório na competitiva, limite de leituras, "quem é?", "sem conta" na amistosa, "não estava no lobby", ausentes com Incluir/DNS, DNS automáticos, mínimo de pilotos, módulo PI desligado, correção com resposta à contestação, prévia do PI com o cálculo do servidor).

### 22.1 Cabeçalho
- Link do lobby + **"Enviar resultado"** (ou "Corrigir resultado", com o aviso de que a correção refaz o PI).

### 22.2 Print (faixa curta, um cartão só)
- **Miniatura** do print (com a contagem quando há mais de um; toca e abre) + título curto ("Print enviado" / "Envie o print do resultado") + uma linha de explicação.
- Na mesma faixa: **"Ler o print"** (vira "Ler de novo" depois da primeira leitura; mostra "N de M leituras"), **"+ Outro"** e o link **"Dica"**, que abre o texto de antes (tirar no fim da corrida; alternar apelido/ID no GT7).
- Remover print continua com as mesmas regras (o × na miniatura).

### 22.3 Pendências (só no rascunho do print, quando houver)
- Quadro vermelho **"Antes de publicar, resolva N itens"**.
- Piloto do grid que não apareceu no print: uma linha curta (nome + "não apareceu no print") com **"Incluir"** e **"Não largou"** (na amistosa, "Deixar de fora").

### 22.4 Ordem de chegada (uma lista só; ela também é a conferência)
- Linha compacta (~46 px): alça ⠿, posição, nome (ID da PSN em negrito; embaixo "GT7: apelido" ou, no rascunho, "Lido: X" quando for diferente), selo de status e a **prévia do PI** na ponta (verde se sobe, vermelho se desce).
- **Arrastar para ordenar**, sem setas. No celular, segurar ~150 ms e arrastar (para não brigar com a rolagem); no computador, arrasta direto. Pelo teclado: foco na alça, espaço para pegar, setas para mover, espaço para soltar.
- **Status num toque:** o selo (FIN / DNF / DSQ / DNS) abre embaixo da linha as opções com o nome curto. DNS só na competitiva; na amistosa vira "Fora do resultado", como antes.
- Ao marcar DNF, DSQ ou DNS, a linha **desce sozinha** para o fim, na ordem da regra (FIN → DNF/DSQ → DNS), mantendo a ordem relativa. Essas linhas mostram "—" no lugar da posição; a posição numera só os FIN.
- No rascunho do print: a linha que a IA não reconheceu mostra a caixa **"— quem é? —"** (com o nome sugerido marcado) e "Lido no print: X" em vermelho; a linha sem status mostra o selo **"Status?"** em vermelho; linhas pendentes ficam com a borda vermelha.
- Quem **não estava no lobby** sai da lista e vai para um quadro tracejado no fim: "Fora do resultado (N): nomes… O PI dele não muda."
- As abas "Rascunho do print / Ordem manual" continuam quando há rascunho.
- Melhor volta: quando a leitura traz, aparece pequena embaixo do nome.

### 22.5 Conferência
- A tabela de conferência **saiu**. Os avisos ficam curtos, logo acima do botão: avisos da leitura, DNS automáticos, "vai valer como amistosa", módulo PI desligado e a nota da prévia na correção.

### 22.6 Barra fixa embaixo (acima da navegação)
- **"Publicar resultado" / "Publicar correção"** em largura total.
- Embaixo, o motivo de estar travado: "Envie o print do resultado para publicar." / "Resolva N itens para publicar." / "Escreva a resposta ao piloto para publicar."; liberado: "O resultado fica oficial ao publicar."
- A resposta à contestação (comissário) continua acima da barra.

### 22.7 Implementação (04/10) e decisões tomadas pelo Claude (revisar)
- Arrastar com **@dnd-kit** (`@dnd-kit/core`, `sortable`, `modifiers`, `utilities`): sensor de toque com 150 ms de espera e 6 px de tolerância, mouse a partir de 4 px, teclado pela alça. Botões, caixas de escolha e links dentro da linha não começam o arrasto. Componentes novos: `src/componentes/OrdemArrastavel.tsx` e `src/componentes/FaixaPrint.tsx`.
- **Trocar o piloto de uma linha reconhecida** (antes a caixa ficava sempre aberta): tocar no nome abre a mesma caixa "— quem é? —".
- **Nome sugerido:** quando o nome do print serve para mais de um piloto, os candidatos aparecem com "· sugerido" na caixa. Nome sem par nenhum não tem sugestão.
- **Vários prints:** a miniatura mostra o primeiro com a contagem; tocar abre todos embaixo, cada um com o seu × (com um só, o × fica na própria miniatura).
- O quadro de pendências também lista, em uma linha cada, os avisos que bloqueiam (nome sem piloto, piloto repetido, "ainda aparecia correndo").
- "Não estava no lobby" tem um **"desfazer"** no quadro tracejado, que devolve o nome para a lista.
- A posição enviada ao banco segue a mesma de antes (ordem da lista, sem contar DNS); como a lista sempre fica na ordem FIN → DNF/DSQ → DNS, os FIN ficam numerados de 1 em diante.
- A prévia do PI aparece assim que a ordem está completa, mesmo antes do print ou da resposta do comissário (o cálculo não depende deles).
- Na amistosa, a ordem manual continua sem a opção de deixar de fora (só o rascunho do print tem, como antes).
- Conferido no Chrome sem janela (390 px, toque e mouse emulados) com uma prévia local de dados de exemplo: toque rápido rola sem arrastar, segurar e arrastar muda a ordem, selo não arrasta, teclado move e mantém o foco, DNF/DNS descem sozinhos, pendências e publicação liberada no fim. **Falta conferir no iPhone (Safari).**

---

## 23. Redesenho da tela Minhas corridas (desenhado com o Vitor em 04/10)

> Esboço: `docs/prototipo/minhas-corridas-tela.html` (mesmo conteúdo do artefato https://claude.ai/artifact/FmgnaFUyZkZPug11s3DdF6), com dados de exemplo; o botão "Com algo a fazer / Sem pendência" do topo é só da ferramenta de desenho. **Só a tela muda:** nenhuma regra muda, e os links levam aos mesmos lugares de antes (lobby, enviar resultado). Mesmos conceitos do ranking (seção 21) e do enviar resultado (seção 22).

### 23.1 Topo
- "Minhas corridas" + abas estilo placar (as mesmas do filtro do ranking): **Participei | Criados**.
- A aba Criados mostra uma **bolinha vermelha** com o número de lobbies esperando ação do host (resultado pendente; com o PI desligado, lobby na pista para encerrar).

### 23.2 Resumo (4 números numa faixa, abaixo das abas)
- **Participei:** Corridas · Vitórias · Pódios · PI (soma da variação), nos últimos **30 dias** (`resumo_participei_dias`). Embaixo: "Nos últimos 30 dias · melhor resultado: 1º em Suzuka".
- **Criados:** Criados · Pilotos (que correram nos seus lobbies) · Média por lobby · Cancelados, nos últimos **60 dias** (`resumo_criados_dias`).
- Com o módulo PI desligado: sem PI, vitórias nem pódios. Participei mostra Corridas (lobbies encerrados em que esteve no grid) e Lobbies criados.

### 23.3 Cartão "Agora" (destaque laranja com ponto pulsando; só se houver algo; no máximo 1 por aba)
- **Participei:** a próxima corrida em que está no grid, se começar nas próximas horas. Contagem ("Começa em 1 h 12 min"), nome · horário, uma frase do momento (confirmação abre às X / confirme agora / código da sala disponível), "N de M no grid" e "Abrir lobby". Essa corrida sai da lista Próximas.
- **Criados:** o lobby mais urgente esperando o host: "Aguardando você · Envie o resultado com o print", "Prazo: amanhã, 21:00" e "Enviar resultado". Com o PI desligado: "Encerre o lobby quando a corrida acabar".
- O ponto pulsando para com `prefers-reduced-motion`.

### 23.4 Próximas (Participei) / Próximos lobbies (Criados)
- Cartões: horário grande + dia (Hoje, Sáb, 12/10), nome, etiquetas e o traçado da pista à direita.
- Etiquetas: Competitiva (laranja) / Amistosa; paddock (sigla, roxo); No grid (verde) / Na fila · Nº (amarelo, com a posição na fila); "11/14".
- Em Criados: "N de M no grid" com uma barrinha de ocupação e o atalho "+ Criar lobby" no título.
- Vazio: "Você não está inscrito em nenhum lobby." + Ver lobbies.

### 23.5 Resultados (Participei) / Encerrados (Criados)
- **Uma lista só**, no lugar de "Mais recentes" + "Histórico" recolhido: mostra as mais recentes e "Carregar mais" (por partes de 20).
- **Linha de corrida:** selo de posição inclinado (1º ouro, 2º prata, 3º bronze, demais neutro; DNF cinza, DSQ vermelho, DNS cinza), nome do lobby, "pista · categoria · data", etiquetas Competitiva/Amistosa e paddock; à direita a variação de PI grande (verde/vermelho; "sem PI" na amistosa) e a melhor volta pequena. Se foi a **volta mais rápida da corrida**, a volta fica em **roxo com ⚡**.
- **Linha de lobby criado:** número de pilotos no selo, nome, "pista · categoria · data", etiquetas e o estado (Publicado/Encerrado/Cancelado).
- Com o PI desligado: as linhas de lobby (sem posição nem PI), no mesmo visual.
- **Filtrar** (igual ao do ranking: contador laranja; ao lado "N no total" ou "X de N"): Lobby ou pista (busca enquanto digita), Período (30 dias | 3 meses | 12 meses | Tudo), Tipo (Todas | Competitivas | Amistosas), "Limpar filtros" e "Ver resultado". Vale para a aba escolhida e é **aplicado no banco**. Sem resultado: "Nada com esse filtro. Tente um período maior."
- Lobby de paddock que o piloto não enxerga continua escondido ("🔒 SIGLA · lobby privado", sem link).

### 23.6 Banco
- Migration `20261004020000_minhas_corridas.sql`: parâmetros `resumo_participei_dias` (30) e `resumo_criados_dias` (60); `perfil_corridas` ganha `volta_mais_rapida` (no fim); função nova `minhas_corridas_resumo()` (só do usuário logado). Teste `supabase/tests/minhas_corridas.sql` ("OK: minhas corridas passou").

### 23.7 Decisões tomadas na implementação (revisar)
- **"Próximas horas"** do cartão Agora = **3 horas** (constante na tela).
- Frase do momento: antes da confirmação, "A confirmação de presença abre às HH:MM"; na janela sem confirmar, "Confirme sua presença agora"; confirmado, "o código da sala já está no lobby" ou "aparece assim que o host informar".
- Cartão Agora de Criados: com o PI ligado, conta lobby **aguardando resultado** primeiro e depois **na pista** (o host já pode enviar); o mais antigo primeiro. Na pista: "A corrida está na pista. Quando acabar, envie o resultado". Com o PI desligado, o pé mostra "Encerra sozinho às HH:MM".
- Os **outros** lobbies criados que estão em andamento (além do que está no cartão Agora, inclusive "Com os comissários") aparecem em Próximos lobbies com uma etiqueta do estado, levando para o mesmo lugar de antes.
- Na aba **Participei**, os lobbies em que o piloto está no grid e que já começaram mas não têm resultado (na pista, aguardando resultado, com os comissários) aparecem em Próximas com a etiqueta do estado (05/10: antes não apareciam em lugar nenhum para quem não era o host). Não entram no cartão Agora.
- Resumo Participei: Corridas conta FIN, DNF e DSQ (DNS não); PI soma todas as variações do período, inclusive DNS. Criados: Pilotos conta quem correu (sem DNS); com o PI desligado, o grid dos lobbies encerrados. Média = pilotos ÷ lobbies que correram, com uma casa.
- Melhor resultado com lobby de paddock invisível mostra só a posição.
- A lista começa sem filtro (Tudo); antes o histórico abria em 30 dias.
- Variação com uma casa decimal, como no resto do app.
- Dia nos cartões: Hoje, Amanhã, Ontem, o dia da semana até 6 dias à frente, depois a data.

### 23.8 Ajuste de 05/10: "Aguardando resultado" separado de Próximas (pedido do Vitor)
- Motivo: na aba Participei, lobbies que já começaram apareciam em **Próximas** como se fossem acontecer (ex.: amistosa de 02/10 em Laguna Seca, em 05/10, com "Com os comissários", "No grid" e contando em "1 inscrição"). **Substitui** o item de 05/10 da 23.7 sobre lobbies começados em Próximas.
- **Próximas** fica só com o que ainda não começou (aberto/lotado, início do lobby no futuro); "N inscrições" conta só essas. O cartão Agora não muda.
- Seção nova **"Aguardando resultado"**, entre Próximas e Resultados, só quando houver: lobbies em que o piloto esteve **no grid** com status na pista, aguardando resultado ou com os comissários (o mais recente primeiro).
- Cartão no visual das próximas, sem cara de futuro: no lugar do horário grande, o **dia** da corrida (Hoje, Ontem, 02/10) com a hora pequena embaixo; etiqueta neutra **"Você correu"** no lugar de "No grid"; Competitiva/Amistosa e paddock como antes. Toque abre o lobby.
- Estado para o **piloto**:
  - na pista → **"Na pista agora"** (laranja);
  - aguardando resultado → **"Aguardando resultado"** (amarelo) + "O host tem até <data, hora> para enviar." (início + `prazo_resultado_horas`);
  - com os comissários → **"Aguardando resultado"** + "O host não enviou no prazo: os comissários vão publicar.";
  - com o módulo PI desligado: "Na pista agora" na primeira hora; depois **"Aguardando o host encerrar"** + "Encerra sozinho às HH:MM" (início + `encerramento_auto_horas`).
- Aba **Criados** não muda (o host continua vendo "Aguardando você" / "Com os comissários").
- Regra conferida, sem mudança: com o PI ligado, a **amistosa** segue o mesmo ciclo da competitiva (24 h sem resultado → comissários; 7 dias → cancelada). Só o PI desligado tira esses prazos (seção 0).

### 23.9 Ajuste de 05/10: amistosas encerradas no histórico
- Desde a seção 5.8 a amistosa encerra sem resultado. Com o PI ligado, a lista **Resultados** (Participei) mostrava só corridas publicadas, e a amistosa encerrada sumia do histórico do piloto.
- A lista passa a juntar as **corridas publicadas** e os **lobbies encerrados sem resultado** em que o piloto esteve no grid, do mais recente para o mais antigo (pelo início do lobby), com o mesmo filtro (lobby ou pista, período, tipo) e "Carregar mais".
- Linha do lobby encerrado: igual à linha de lobby (número de pilotos no selo, nome, "pista · categoria · data", etiquetas) e "Encerrado" à direita, sem posição nem PI.
- Resumo: "Corridas" (Participei) conta também esses lobbies; em Criados, Pilotos e Média contam o grid dos lobbies encerrados sem resultado.
- Lista vazia: "Nenhuma corrida ainda."
- Banco: migration `20261005010000_historico_amistosas.sql` (função `minhas_corridas_lista()`, só do usuário logado; `minhas_corridas_resumo()` ajustada). Teste em `supabase/tests/minhas_corridas.sql`.

## 24. Menu do celular: Ranking na barra (opção A, escolhida com o Vitor em 05/10)

> Esboço: `docs/prototipo/menu-inferior.html` (mesmo conteúdo do artefato https://claude.ai/artifact/XrxKd9mqgx9wSHjr5kwmdg), opção "A · Perfil vai para o topo". Só a navegação muda; nenhuma regra muda.

- Motivo: no celular o quarto lugar da barra era Paddock **ou** Ranking **ou** Avisos, e quem via o Paddock ficava sem o Ranking.

### 24.1 Topo (celular e computador)
- A **foto do piloto** fica no canto direito, depois do sininho: avatar redondo de 32 px com borda laranja fina (sem foto, as iniciais). Toque abre o próprio perfil; rótulo acessível "Meu perfil".
- Ordem: marca … (menu do computador) … sininho … foto.
- No computador, "Perfil" saiu do menu do topo (a foto faz esse papel).

### 24.2 Barra de baixo (celular)
- Cinco itens com o Início no meio: **Lobbies · Corridas · Início · Ranking · Paddock**.
- Quando um item não aparece para a pessoa:
  - sem o Paddock liberado: Lobbies · Corridas · Início · Ranking · Perfil;
  - sem o Ranking (PI desligado e não é administrador): Lobbies · Corridas · Início · Paddock · Perfil;
  - sem os dois: Lobbies · Corridas · Início · Avisos · Perfil.
- O perfil continua sempre acessível pela foto do topo.

### 24.3 Destaque do Ranking
- Ícone de **troféu** (o mesmo passa a valer no atalho do Início) em dourado (`#f2c230`) com um brilho leve; o texto "Ranking" em creme. Ativo: texto laranja, como os outros itens.
- **Selo inclinado com a posição** do piloto no ranking geral ("3º") sobre o canto do troféu: fundo dourado, texto escuro, itálico. Sem posição (provisório, inativo, fora do ranking): sem selo.
- A posição vem da visão `ranking` (só a linha do piloto), guardada na sessão do navegador e atualizada ao abrir o app e ao voltar ao foco. Não atrasa a abertura: sem resposta, aparece sem selo.

### 24.4 Atalhos do Início
- Sem mudança: os atalhos já listam todos os módulos que a pessoa vê (Paddock, Ranking, Meu perfil, Avisos); nenhum existia só para compensar a barra.

### 24.5 Decisões tomadas na implementação (revisar)
- Ranking ativo: o troféu continua dourado e só o texto fica laranja (o dourado é a marca do item).
- O selo usa a posição **geral** (não a da divisão).
- A foto do topo não tem estado "ativo" quando o perfil está aberto.

## 25. Redesenho da tela de Lobbies e imagem da pista (desenhado com o Vitor em 05/10)

> Esboço: `docs/prototipo/lobbies-tela.html` (mesmo conteúdo do artefato https://claude.ai/artifact/ESK9GStYpwZ9UjpNRBP5qa), com dados de exemplo e fundos desenhados no lugar das fotos. **Só a tela muda:** nenhuma regra muda; a prévia (folha no celular, painel ao lado no computador) continua igual.

### 25.1 Topo, abas e filtros
- "Lobbies" + "N marcados · atualizado agora" (ou "há N min"); à direita, botão redondo de atualizar (só o ícone, gira enquanto atualiza) e "+ Criar lobby" laranja.
- Abas estilo placar (as do ranking): **Todos · Competitivas · Amistosas**, com a contagem embaixo ("4 lobbies"). Com o módulo PI desligado, as abas somem.
- **Filtrar** (contador laranja de filtros ligados) + botão rápido **"Só com vaga"** (verde quando ligado). A caixa tem Buscar (nome, pista, categoria, carro ou host), Onde (Todos | Públicos | Meus paddocks; só para quem vê o Paddock), Região (Todas + as existentes), "Limpar filtros" e "Ver lobbies". Mesmos filtros de antes, reorganizados.

### 25.2 Lista
- **"Começa já":** o lobby em que estou no grid e que começa em até 60 min vem primeiro, com borda laranja e uma faixa no topo ("Começa em 25 min" · "Você está no grid"); ele sai do grupo do dia.
- **Agrupada por dia:** separadores "HOJE", "AMANHÃ 07/10", "SÁB 11/10" (dia em laranja + data, linha fina até o fim).
- **Cartão:** em cima, a **imagem da pista** em faixa 10:4 com degradê escuro embaixo; sobre ela, horário grande + dia (embaixo à esquerda), nome curto da pista + traçado em linha clara (embaixo à direita), "Na pista" (vermelho, ponto pulsando) e "Adiado" (amarelo) em cima à esquerda, sigla do paddock (roxo) e "Vale PI" (laranja, só com o PI ligado) em cima à direita. Embaixo: nome do lobby; etiquetas ("Competitiva · Gr.3" ou "Amistosa", o carro na amistosa, "⚠ Regras extras" em amarelo, região); host com a miniatura da foto; à direita, a ocupação ("11/14 no grid" / "Lotado · 3 na fila") com uma barra verde, laranja a partir de 75% e amarela quando lotado.
- Toque abre a página do lobby (desde a v2.69.1; antes abria a prévia). Imagem decorativa (alt vazio), carregamento preguiçoso e tamanho fixo (a lista não pula).
- A imagem da pista também aparece no topo da **prévia** e da **página do lobby**; na página, a linha "Foto: autor, licença" fica abaixo do cartão da pista.

### 25.3 Imagem da pista
- **Foto livre** (Wikimedia Commons; só CC0, domínio público, CC BY ou CC BY-SA, nada NC/ND) para as pistas reais da lista do Criar lobby, aprovada pelo Vitor numa folha de prévia. Processada para 1000×400 (10:4), WebP, em `public/pistas/<chave>.webp`; crédito em `docs/creditos-pistas.md`, na lista `FOTOS` de `src/lib/pistas.ts`, no `title` da imagem e na página do lobby. Nada do site oficial nem prints do jogo.
- **Fundo desenhado** para as pistas originais do GT7 (Kyoto, Dragon Trail, Deep Forest, Trial Mountain) e qualquer pista sem foto aprovada: degradê nas cores de cada pista (`PALETAS`; padrão: as cores da marca) + o traçado grande, claro e fraco (sem traçado, o desenho padrão), com o mesmo escurecimento embaixo das fotos.
- **Reconhecimento:** uma regra só (`chaveDaPista` em `src/lib/pistas.ts`) dá a chave usada pelo traçado, pela foto e pelo fundo. A Nordschleife usa a foto do Nürburgring enquanto não tiver a própria. Testes em `tests/tracados.test.ts`.

### 25.4 Decisões tomadas na implementação (revisar)
- A contagem das abas respeita os outros filtros ligados (busca, onde, região, só com vaga), para bater com o que aparece.
- "Começa já" não vale para lobby já na pista; é sempre o mais próximo.
- No cartão, o dia sobre a imagem é curto (Hoje, Amanhã, Sáb); a data completa fica no separador.
- Fundo desenhado: o traçado ocupa a metade direita da faixa, para não brigar com o horário.

---

## 26. Abertura de incidente de corrida e ficha de conduta (regras fechadas com o Vitor em 05/10; em 4 etapas desde 15/10, ver 26.6)

> **Dois conceitos separados (05/10):** **abertura de incidente de corrida** (esta seção) é o piloto reportar um lance que aconteceu ao longo da corrida (batida, corte, conduta); **contestação do resultado** (seção 20) é discordar do registro do resultado (ordem ou status). Cada um tem seu botão, sua lista no painel do comissário e sua cota por plano.

A **contestação** (seção 20) corrige o **registro** do resultado. O **incidente** trata da **conduta na pista** (batida, corte, regra do host desrespeitada). São coisas separadas, com listas separadas no painel do comissário.

### 26.1 Abrir um incidente
- **Só em competitiva** e nas **etapas de campeonato** (seção 27) (decidido em 05/10).
- **Quem:** quem estava no **grid** da corrida (inclusive o host), contra outro piloto do mesmo grid.
- **Até quando:** **24 h após a largada** (`incidente_prazo_horas`).
- **Botão** "Abrir incidente" na tela do lobby, com:
  - **piloto envolvido** (lista do grid);
  - **tipo:** Batida intencional · Empurrão para fora · Corte de pista · Bloqueio perigoso · Regra do host desrespeitada · Conduta antidesportiva · Outro;
  - **volta e trecho** (opcional, texto curto);
  - **descrição** até 280 caracteres (`incidente_texto_max`);
  - **vídeo do lance, obrigatório** (decidido em 05/10): **1 vídeo de no máximo 10 s** (`incidente_video_max_segundos`), MP4, WebM ou MOV (o vídeo do iPhone), até **20 MB** (decidido em 15/10; antes 30 MB; configuração do espaço no Storage). O site confere a duração antes de enviar e recusa vídeo mais longo ("Corte o vídeo para até 10 segundos"), e recusa também o MP4/MOV incompleto (download interrompido: falta o fim do arquivo e o índice; v1.96.1, depois do incidente de 21/10 com vídeo que não abria). Exceção: no tipo **Conduta antidesportiva** (chat, ofensa) vale **print** no lugar do vídeo.
  - Dica na tela: "No PS5, corte o clipe na Galeria (Editar → Cortar) e baixe pelo app PlayStation no celular."
- **Limite:** até **2 incidentes por piloto por corrida** (`incidente_max_por_corrida`).
- **Cota por plano** (decidido em 05/10, vale quando a cobrança começar; documento interno): Piloto **0** (não abre; decidido pelo Vitor em 15/10, antes 1 por mês), Plus 3 por mês, Elite 5 por mês, **Líder 10 por mês** (revisto pelo Vitor em 12/10; antes sem limite) (`incidente_cota_mes_piloto`, `incidente_cota_mes_plus`, `incidente_cota_mes_elite`, `incidente_cota_mes_lider`). **Incidente decidido com culpa do apontado não gasta a cota.** Elite e Líder têm **prioridade** na fila do comissário.
- **Guarda do vídeo:** espaço privado no Storage (pasta por corrida); veem só quem apontou, os comissários e o administrador (o apontado vê junto com a decisão). Apagado **30 dias após a decisão** (`incidente_video_retencao_dias`), como os prints da seção 20.
- **O apontado não é avisado** ao abrir; só na decisão. Quem vê: quem apontou, o apontado (depois da decisão) e os comissários.
- Igual para todos os planos (documento interno: segurança nunca é paga).

### 26.2 Decisão (comissário)
> **Revisto em 15/10 (seção 26.9):** a decisão é livre. O comissário diz se a reclamação é **procedente** e, se for, escolhe a punição e o valor (só advertência, N pontos de PI, N posições ou DSQ). A tabela abaixo é a regra de 05/10.

- Lista nova **"Incidentes abertos"** no Painel do comissário, a mais antiga primeiro, com o **vídeo do lance**, o print e o resultado da corrida.
- Comissário que estava no grid daquela corrida não decide (como na contestação).
- Decisões, sempre com resposta curta obrigatória:

| Decisão | Efeito |
|---|---|
| **Incidente de corrida** | Sem culpado; nada na ficha. |
| **Advertência** | Conta na ficha e no acúmulo (26.4). |
| **Penalidade de posição** | O apontado perde X posições; o resultado é corrigido e o PI reprocessado (seção 10.7). Conta também como advertência. |
| **DSQ** | Status DSQ (−15 no cálculo 4.0), PI reprocessado. Conta também como advertência. |

- Os dois pilotos são avisados da decisão, com a resposta. Apontar sem fundamento de forma repetida pode render advertência a quem apontou.

### 26.2a Recurso contra punição
- Quem recebeu **advertência, penalidade de posição, DSQ ou suspensão** e discorda pode pedir recurso pelo e-mail do projeto **ignitionracing769@gmail.com**, em até **7 dias após a decisão** (`recurso_prazo_dias`), informando o ID da PSN e a corrida.
- Quem revisa é o **administrador**; a decisão dele é final. Se mudar a decisão, ele corrige pelo painel (o PI é reprocessado quando for o caso) e o piloto é avisado.
- O recurso **não suspende** a punição enquanto é analisado.
- O aviso da decisão do comissário traz a linha "Discorda? Peça recurso em até 7 dias pelo e-mail …".

### 26.3 Ficha de conduta
- Baseada na **quantidade de corridas competitivas × incidentes** do piloto (decidido em 05/10). Proposta de cálculo: **índice = incidentes com culpa ÷ corridas competitivas e etapas de campeonato disputadas** nos últimos **60 dias** (`conduta_janela_dias`).
- **Incidente com culpa** = decisão Advertência, Penalidade de posição ou DSQ. Contam **só os confirmados pelo comissário**, nunca os apenas apontados, para um rival não conseguir sujar a ficha de alguém só apontando (decidido em 05/10).
- Faixas (proposta, parâmetros):

| Faixa | Índice |
|---|---|
| **Limpo** | 0 incidentes com culpa na janela |
| **Bom** | até 5% |
| **Atenção** | acima de 5% até 15% |
| **Risco** | acima de 15% |

- Com menos de **5 corridas** na janela (`conduta_min_corridas`), mostra "Poucas corridas" em vez da faixa.
- **Quem vê** (decidido em 05/10): a **faixa completa** só o próprio piloto, os comissários e o administrador. Para os outros, aparece apenas o selo **"Piloto limpo"** no perfil de quem está na faixa Limpo (com o mínimo de corridas); as demais faixas não aparecem para ninguém de fora.

### 26.4 Punição por acúmulo
- **3 advertências em 60 dias = suspensão de 2 dias** (decidido em 05/10; `conduta_advertencias_suspensao` = 3, `conduta_janela_dias` = 60, `conduta_suspensao_dias` = 2).
- Ao suspender, a contagem recomeça do zero.
- **O que a suspensão bloqueia** (decidido em 05/10): entrar e criar **competitiva** (inclusive na fila). Amistosa e paddock continuam liberados. Se o piloto estiver no grid ou na fila de uma competitiva que ainda não largou, sai **sem penalidade**, e o grid e a fila seguem as regras normais de vaga. O piloto recebe aviso com o motivo e a data de fim.
- O comissário (e o administrador) pode suspender direto em caso grave, com motivo.

### 26.5 Parâmetros
| Parâmetro | Valor |
|---|---|
| `incidente_prazo_horas` | 24 |
| `incidente_texto_max` | 280 |
| `incidente_max_por_corrida` | 2 |
| `incidente_video_max_segundos` | 10 |
| `incidente_video_retencao_dias` | 30 após a decisão |
| `recurso_prazo_dias` | 7 |
| `incidente_cota_mes_piloto` / `_plus` / `_elite` / `_lider` | 0 / 3 / 5 / 10 (quando a cobrança começar; Piloto 1 até 15/10; Líder sem limite até 12/10) |
| `conduta_janela_dias` | 60 |
| `conduta_min_corridas` | 5 |
| `conduta_advertencias_suspensao` | 3 |
| `conduta_suspensao_dias` | 2 |
| `modulo_incidente` | 0 = só o administrador (15/10); 1 = todos (**liberado em 20/10**, migration `20261020000000_incidente_liberado.sql`) |

### 26.6 Etapas da implementação (decidido com o Vitor em 15/10)
1. **Abrir e decidir (v1.63.0, 15/10):** "Abrir incidente" no lobby, vídeo no Storage, lista "Incidentes abertos" no painel do comissário com as decisões **Incidente de corrida** e **Advertência**, avisos aos dois pilotos (com a linha do recurso quando há culpa), cota do mês por plano e limpeza do vídeo.
2. **Decisão livre do comissário (v1.65.0, 15/10; seção 26.9):** procedente ou improcedente; se procedente, só advertência, pontos de PI, posições ou DSQ, com o valor escolhido; resultado e PI corrigidos sozinhos.
3. **Ficha de conduta** (26.3) e selo "Piloto limpo" (v1.66.0, 15/10; seção 26.10).
4. **Suspensão** por acúmulo e direta (26.4) (v1.67.0, 15/10; seção 26.11).

### 26.7 Como ficou a etapa 1 (15/10)
- **Tela do lobby:** bloco "Incidentes" depois que o lobby começa, para quem estava no grid de uma competitiva ou etapa de campeonato: "Abrir incidente" até 24 h após o início do lobby (piloto envolvido, o que aconteceu, volta e trecho, descrição, vídeo); a lista "Você apontou Fulano" com a decisão; e, para o apontado, "Incidente envolvendo você" depois da decisão, com o vídeo e a linha do recurso.
- **Vídeo:** o aparelho confere formato, tamanho e duração antes de enviar (se não conseguir ler a duração, deixa passar; o tamanho continua limitado pelo Storage). Em "Conduta antidesportiva" vale o print, comprimido em JPEG como o do resultado. Espaço privado `incidentes`, pasta `<lobby>/<quem abriu>/`.
- **Painel do comissário:** "Incidentes abertos" entre as contestações e as corridas sem resultado; Elite e Líder primeiro (29.2c); abrir mostra o vídeo, o link do lobby e a decisão com resposta obrigatória. Comissário que estava no grid (ou foi o host) não decide; o administrador decide sempre.
- **Avisos:** comissários e administrador recebem "Novo incidente em …" (abre o painel); na decisão, quem abriu e o apontado recebem o resultado com a resposta.
- **Cota do mês** (só com `modulo_planos` = 1): gatilho `exigir_cota_incidente`; o saldo aparece no formulário (`minhas_cotas` ganhou `incidente`).
- **Guarda:** `incidentes_vencidos` e `incidentes_marcar_apagados`; a Edge Function `limpar-prints` apaga também os vídeos 30 dias após a decisão (`vigiar_prints` olha os dois).
- **Implementação:** migration `20261015020000_incidente.sql` (tabela `incidente`, funções `abrir_incidente`, `decidir_incidente`, `pode_abrir_incidente`, `pode_ver_prova_incidente`, `incidente_liberado`); site em `src/lib/incidentes.ts` e `src/lib/incidentesRegras.ts`, `src/componentes/IncidentesLobby.tsx`, `src/componentes/IncidentesComissario.tsx`. Testes `supabase/tests/incidente.sql` ("OK: incidente passou") e `tests/incidentes.test.ts`.
- **Decisões tomadas pelo Claude (revisar), etapa 1:** o prazo de 24 h conta do início do lobby; vídeo MOV aceito (iPhone); o apontado também vê o vídeo depois da decisão (como na 26.1); o mesmo autor pode apontar o mesmo piloto duas vezes na mesma corrida (o limite é de 2 por autor).

### 26.9 Decisão livre do comissário (15/10, decisão do Vitor; v1.65.0; cálculo do PI 4.5)
- Pedido do Vitor (15/10): "deixar livre para o comissário decidir se foi procedente a reclamação e quanto o piloto réu será penalizado". Escolhas dele: o comissário escolhe o tipo da punição em cada caso; a ficha de conduta e a suspensão continuam (todo procedente conta como "com culpa").
- **Primeiro:** "A reclamação procede?" **Improcedente** (incidente de corrida, sem culpado, nada na ficha) ou **Procedente**.
- **Se procedente, a punição** (todas contam na ficha e no acúmulo para a suspensão; todas trazem a linha do recurso no aviso):

| Punição | O que acontece |
|---|---|
| **Só advertência** | Nada muda na corrida. |
| **Perde N pontos de PI** | De 0,01 a 100 (`incidente_pontos_max`). Só em competitiva que valeu PI. Vira um **evento do PI** (`pi_evento`, tipo `conduta`) logo depois da corrida: entra na fila na ordem certa e é refeito quando alguma corrida anterior é corrigida, como o reinício do turno. Aparece no gráfico do perfil como "Penalidade de conduta". |
| **Perde N posições** | De 1 a 30. Só para quem terminou (FIN): ele desce N posições entre os que terminaram (no máximo até o último), quem estava atrás sobe uma, e o PI da corrida é recalculado. |
| **DSQ** | O status dele vira DSQ (−15) e o PI da corrida é recalculado. |

- Posições e DSQ valem também na etapa de campeonato (mudam os pontos do campeonato, sem PI). Penalidade no resultado só depois que ele for publicado ("Aguarde o resultado ser publicado para aplicar a penalidade."); advertência e improcedente valem antes.
- A correção fica no registro do resultado (`log_edicao_resultado`, ação `correcao`), como a do comissário na contestação. Depois de decidir, o site aciona a fila do PI.
- **Aviso:** "Incidente em … envolvendo você: procedente, perde 2 posições. <resposta> Discorda? Peça recurso…"; para quem abriu, "…contra Fulano: procedente, perde 2 posições. <resposta>".
- **Implementação:** migration `20261015030000_incidente_penalidade.sql` (`decidir_incidente` com `p_posicoes` e `p_pontos`; `incidente.pontos_pi`; `pi_evento` com `piloto_id`, `valor` e `incidente_id`; `pi_aplicar_evento` com o ramo `conduta`; `versao_calculo_pi` = 4.5). Site: `argumentosDaDecisao` e `textoDaDecisao` em `src/lib/incidentesRegras.ts`, `src/componentes/IncidentesComissario.tsx`, `Perfil.tsx`. Teste `supabase/tests/incidente_penalidade.sql` ("OK: penalidade passou").
- **Guia do PI:** fica para quando o incidente for liberado (o guia é público e o recurso ainda está fechado).
- **Decisões tomadas pelo Claude (revisar):** teto de 100 PI; posições de 1 a 30 e só para quem terminou; quem já é o último dos que terminaram não pode perder posições (use pontos ou DSQ); pontos só em competitiva que valeu PI.

### 26.10 Ficha de conduta: como ficou (15/10; v1.66.0)
- **Conta:** incidentes **procedentes** contra o piloto (advertência, penalidade ou DSQ; nunca os só apontados nem os improcedentes) ÷ **corridas disputadas** (competitivas e etapas de campeonato em que ele terminou, abandonou ou foi desclassificado; DNS e amistosa fora), nos últimos **60 dias** pelo início do lobby (`conduta_janela_dias`).
- **Faixas:** **Limpo** (nenhum procedente), **Bom** (até 5%, `conduta_faixa_bom`), **Atenção** (até 15%, `conduta_faixa_atencao`), **Risco** (acima). Com menos de **5 corridas** na janela (`conduta_min_corridas`): **Poucas corridas**. Exemplos (testes): 1 em 5 = 20% Risco; 1 em 20 = 5% Bom; 2 em 20 = 10% Atenção.
- **Perfil:** o dono, os comissários e o administrador veem o bloco **"Ficha de conduta"** (faixa e "1 incidente procedente em 12 corridas nos últimos 60 dias (8,3%)."). Os outros veem só o selo **"✓ Piloto limpo"** ao lado dos selos do perfil, quando ele está na faixa Limpo (com o mínimo de corridas).
- **Painel do comissário:** ao abrir um incidente, a ficha do réu aparece embaixo do vídeo.
- **Só com o incidente liberado** (`modulo_incidente`; hoje só o administrador).
- **Implementação:** migration `20261015040000_ficha_conduta.sql` (`ficha_conduta(p_piloto)`, calculada na leitura; nada guardado); site em `src/lib/conduta.ts` (testes em `tests/conduta.test.ts`), `Perfil.tsx` e `IncidentesComissario.tsx`. Teste `supabase/tests/ficha_conduta.sql` ("OK: conduta passou").
- **Decisões tomadas pelo Claude (revisar):** a janela conta pelo início do lobby (corrida e incidente); a etapa de campeonato conta como corrida; o índice tem uma casa decimal; o selo "Piloto limpo" é verde e fica junto dos outros selos do perfil.

### 26.11 Suspensão: como ficou (15/10; v1.67.0)
- **Acúmulo:** quando o **3º incidente procedente** contra o piloto nos últimos 60 dias é decidido (`conduta_advertencias_suspensao`, `conduta_janela_dias`), ele é suspenso por **2 dias** (`conduta_suspensao_dias`). A contagem **recomeça do zero** depois de cada suspensão (só contam os decididos depois do início dela). Motivo gravado: "3 incidentes procedentes em 60 dias".
- **Direta:** o comissário (e o administrador) suspende pelo perfil do piloto, no bloco da ficha de conduta: **"Suspender de competitivas"**, com os dias (1 a 30, `suspensao_dias_max`) e o motivo, que o piloto recebe. Ninguém suspende a si mesmo nem o administrador.
- **Enquanto durar:** não entra (nem na fila) e não cria **competitiva**; a mensagem é "Você está suspenso de competitivas até 17/10 às 10:15. Amistosas e paddock continuam liberados." Amistosa e paddock continuam.
- **Ao suspender:** sai **sem penalidade** do grid e da fila das competitivas que ainda não largaram, e a fila anda. **Onde ele é o host, o lobby continua e ele "não pontua"** (decisão do Vitor, 15/10): fica no grid como organizador, com a etiqueta "não pontua", fora do resultado e sem DNS (nem a lista do Enviar resultado o mostra). Lobby que já largou não muda.
- **Aviso:** "Você está suspenso de competitivas até … Motivo: … Discorda? Peça recurso…", com link para o perfil. No perfil, o dono e os comissários veem a suspensão em vigor na ficha de conduta; os outros pilotos não veem.
- **Cancelar (recurso, 26.2a):** só o administrador, pelo mesmo bloco ("Cancelar suspensão"). O host volta a pontuar nos lobbies que ainda não largaram; quem saiu do grid não volta sozinho.
- **Implementação:** migration `20261015050000_suspensao.sql`: tabela `suspensao`; `suspenso_ate`, `aplicar_suspensao`, `suspender_piloto`, `cancelar_suspensao`; gatilhos `suspender_por_acumulo` (incidente), `barrar_suspenso_lobby` (lobby), `barrar_suspenso_inscricao` (inscrição) e `pular_quem_nao_pontua` (resultado); coluna `inscricao.nao_pontua`; `ficha_conduta` com a suspensão. Site: `src/componentes/SuspensaoPerfil.tsx`, `Perfil.tsx`, `LobbyDetalhe.tsx` (etiqueta) e `Resultado.tsx`. Teste `supabase/tests/suspensao.sql` ("OK: suspensão passou").
- **Botão "host não pontua"** (pedido do Vitor, 15/10): feito na v1.68.0, seção 5.9; usa a mesma marca `inscricao.nao_pontua`.
- **Decisões tomadas pelo Claude (revisar):** competitiva do paddock também fica bloqueada (a regra fala em "competitiva"); suspensão direta de 1 a 30 dias; só o administrador cancela; o administrador nunca é suspenso; se o host suspenso tinha a pole na classificação, o envio do resultado pede outra pole.

### 26.8 Relatar um problema: a primeira escolha (15/10, pedido do Vitor; v1.64.0)
- Um ponto de entrada só na tela do lobby, depois que ele começa: **"Relatar um problema"**. A primeira pergunta é **"Onde foi o problema?"**:
  - **No lançamento do resultado** (ordem de chegada ou status errado): abre a **contestação** (seção 20.3).
  - **Com um piloto na pista** (batida, empurrão, corte, bloqueio, regra do host, conduta): abre o **incidente** (26.1).
- A opção que não vale agora aparece **desligada, com o motivo**: "O resultado ainda não foi publicado.", "Como host, corrija o resultado direto.", "Você não está no resultado desta corrida.", "O prazo para contestar o resultado acabou.", "Você já tem uma contestação aberta nesta corrida.", "Só o resultado de competitiva pode ser contestado."; "Só quem estava no grid aponta um lance.", "O prazo para apontar um lance acabou.", "Você já abriu os 2 incidentes desta corrida.", "Lance com piloto só em competitiva e etapa de campeonato."; com as cotas valendo, a cota esgotada também desliga, com o texto do saldo.
- O bloco aparece para quem estava no grid ou está no resultado, quando ao menos uma opção vale (ou há incidente para mostrar). A lista das contestações continua embaixo do resultado; a dos incidentes fica no próprio bloco.
- **Só para quem enxerga o incidente** (`modulo_incidente`; hoje só o administrador). Os outros continuam com o "Contestar resultado" embaixo do resultado, como antes.
- **26.8a Regras antes do incidente** (15/10, pedido do Vitor; v1.72.0): ao tocar em "Com um piloto na pista", abre antes uma tela com as **regras de ultrapassagem** (documento "Regras de ultrapassagem", versão de 12/10/2026): a regra de ouro, o resumo de bolso (10 itens) e a tabela "Quem responde pelo contato", com a lembrança de que toque leve numa disputa justa é incidente de corrida, sem culpado. O botão "Li as regras, continuar" leva ao formulário; o "Voltar" do formulário volta para as regras. Não é aceite gravado no banco, só um passo da tela (`src/componentes/RegrasDaPista.tsx`). A contestação do resultado não passa por ela.
  - **Versão de 31/10/2026 do documento** (pedido do Vitor; v2.25.0): caso novo da **perda de aderência**: se o carro de dentro escorrega na saída e leva o de fora para fora da pista, responde quem estava por dentro (o espaço de quem está por fora vai até o fim da saída); e quem perde o controle e acerta outro responde pelo contato. A tela ganhou essas duas linhas em "Quem responde pelo contato" e o item 4 do resumo ("…até o fim da saída. Perdeu aderência por dentro e levou o outro? A culpa é sua."); o item 10 diz "pelo app". O documento ganhou desenhos em todos os tópicos e a seção 09 atualizada com o incidente pelo app (26.8), a perda de pontos de PI (26.9) e a suspensão por 3 procedentes (26.11). Fonte do PDF: `docs/regras-ultrapassagem/regras-ultrapassagem.html` (o PDF fica fora do git).
- **26.8b Redesenho: "Problemas na corrida"** (31/10, pedido do Vitor depois de um print do iPhone; v2.27.0; esboço `docs/prototipo/relatar-problema-tela.html`, artefato https://claude.ai/artifact/E9hsB3DhHSVFt1cp7ssBBz). Só a tela mudou; prazos, quem pode relatar, vídeo, votação, recurso e o que cada um vê continuam iguais.
  - **Título** "Problemas na corrida", abaixo do resultado e dos prints.
  - **Cartão de chamada** (laranja, ⚑): "Algo errado na corrida?" e, nos chips, os prazos que valem para a pessoa: "Na pista: até <dia hora>" (incidente, para quem estava no grid) e "No resultado: até <dia hora>" (contestação, para quem está no resultado de uma competitiva publicada, menos o host); vencido aparece riscado ("prazo encerrado"); os dois vencidos, o cartão some. Botão "⚑ Relatar um problema". Só aparece quando ao menos uma opção vale (como antes); sem nenhuma, só o convite para o Plus quando a cota é do plano.
  - **Folha de baixo** (no computador, janela no meio), com barrinha de progresso: passo 1 "Onde foi o problema?" (🏁 Com um piloto na pista / 📋 No lançamento do resultado; a que não vale fica desligada com o motivo); no incidente, as **regras de ultrapassagem** (26.8a) continuam como passo antes do formulário, por isso a barra tem 3 trechos no incidente e 2 na contestação. Formulário do incidente com chips ("Quem?" com o grid menos eu, "O que aconteceu?" com os tipos), "Onde?" (volta e curva, opcional), "Conte em uma frase", área de envio do vídeo (na conduta antidesportiva, vídeo ou print) e "Enviar para os comissários", liberado só com tudo. Contestação com chips para o que está errado e a explicação. "‹ Voltar", "✕", Esc e arrastar a alça fecham. Ao enviar, a folha fecha e aparece "✓ … enviado" em Meus relatos.
  - **Meus relatos · N**: um cartão por relato (incidentes que abri e as minhas contestações, na ordem de envio), com faixa e etiqueta na cor do estado: Aguardando o comissário (amarelo), Em votação (roxo), Procedente / Resultado corrigido (verde), Não procedente / Resultado mantido (neutro); tipo ("Incidente · com um piloto na pista" / "Contestação · resultado"), "Você apontou X", o tipo, a volta e a hora, a frase (2 linhas) e a barra de etapas Enviado → Com os comissários (ou Em votação) → Decidido. Em votação: o prazo da votação. Decidido: a decisão, a resposta e, na votação, "Ver os votos dos comissários" (quadradinhos e justificativas sem nome). O vídeo fica fechado: "▶ Ver vídeo" (ou "Ver o print"); o link assinado só é pedido ao tocar e o player abre no cartão, com "Fechar".
  - **Sobre você**: os incidentes contra mim, só depois de decididos (como antes, com o vídeo e o recurso quando procedente), com o título "Incidente envolvendo você" (sem o nome de quem abriu, como antes). Sem nenhum: "Nenhum relato decidido sobre você nesta corrida."
  - **Embaixo do resultado**, com o incidente liberado, a lista de contestações fica só para o host; as do piloto foram para Meus relatos.
  - **Decisões tomadas pelo Claude (revisar):** (1) o placar "X de Y" e os quadradinhos durante a votação não aparecem para quem abriu, porque hoje o piloto só vê a votação depois da decisão (seção 26.13); o cartão diz "Em votação" e o prazo; (2) as regras de ultrapassagem ficaram como passo da folha (a 26.8a é regra da tela); (3) o texto do vazio de "Sobre você" diz "Nenhum relato decidido" em vez de "Ninguém apontou você", porque um incidente aberto contra a pessoa não aparece para ela; (4) a nota do formulário fala da votação quando ela está ligada; (5) o botão do vídeo diz só "Ver vídeo" (a duração real não é guardada).
  - **Implementação:** `src/lib/relatos.ts` (prazos, "hoje/amanhã", estado e etapas de cada relato; testes em `tests/relatos.test.ts`), `src/componentes/ProblemasCorrida.tsx` (`FolhaRelatar`, `CartaoIncidente`, `CartaoContestacao`, `VideoDoRelato`), `ContestacaoResultado.tsx` (chips no `FormContestacao`; a lista do piloto saiu de lá), `IncidentesComissario.tsx` (quadradinhos no `VotosDoIncidente`), `RegrasDaPista.tsx` (`rolar`), `sessao.tsx` (`incidenteVotacaoHoras`) e `src/estilo.css` (`.relatar-*`, `.relato*`, `.folha-relato`). Sem mudança no banco.
- **26.8b1 Nome no jogo no "Quem?"** (05/11, pedido do Vitor; v2.42.2): cada piloto da lista mostra o ID da PSN e, embaixo, o nome dentro do jogo ("GT7: Davi Prado"; no lobby de F1, "EA: ..."), quando é diferente do ID. Motivo: um piloto apontou o vitorsoodre porque procurou "Davi Prado" (nome no GT7 do Moren1105) e não achou; o administrador trocou o apontado do incidente no banco.
- **26.8c Cortar o vídeo no site** (31/10, pedido do Vitor; v2.28.0): vídeo mais longo que `incidente_video_max_segundos` (10) — ou com mais de 20 MB — não é mais recusado: abre o painel **"✂ Corte o lance"** no lugar do botão de escolher. O piloto arrasta o começo do trecho (ou ajusta ±1 s), vê a faixa do trecho sobre o vídeo e "▶ Ver o trecho" (toca só os 10 s), e toca em **"Cortar e usar"**; "Escolher outro vídeo" volta.
  - O corte é feito **no aparelho**, com a biblioteca Mediabunny (nada vai para o servidor antes): primeiro copia o trecho **sem recodificar** (rápido, sem perder qualidade; o começo vai para o próximo quadro-chave dentro do trecho, até 1 s depois, para nunca passar dos 10 s; mais que isso, recodifica para o corte exato). Se o trecho ainda passar de 20 MB (vídeo 4K, por exemplo), **recodifica** em até 1280 px com taxa constante que cabe (`taxaParaCaber`), e, se ainda passar, com a metade da taxa em 960 px. Sai sempre um MP4 (`<nome>-cortado.mp4`), conferido de novo pelas regras do vídeo antes de enviar.
  - Vídeo cuja duração o aparelho não lê continua como antes (passa, limitado pelos 20 MB). MP4, MOV e WebM.
  - A biblioteca fica num pedaço separado do site (`cortarVideo-*`, ~150 kB comprimido), baixado só quando alguém corta, e fora da pré-carga do PWA.
  - **Implementação:** `src/lib/cortarVideo.ts`, `src/componentes/CortarVideo.tsx`, regras puras `precisaCortar`, `trechoDoCorte`, `taxaParaCaber`, `tempoCurto` em `src/lib/incidentesRegras.ts` (testes em `tests/incidentes.test.ts`); Ajuda "Como deve ser o vídeo?". Testado pelo Claude com vídeos gerados: MOV 35 s → MP4 de 10 s em 0,2 s, sem recodificar; 4K 144 MB → 7,7 MB em 1280 px em ~14 s (Chrome). **A conferir no iPhone** (Safari, vídeo da câmera em HEVC).
- **Implementação:** `src/lib/problemaCorrida.ts` (regras das duas opções, testes em `tests/problemaCorrida.test.ts`), `src/componentes/ProblemasCorrida.tsx` (antes `IncidentesLobby.tsx`), `FormContestacao` separado em `ContestacaoResultado.tsx` (que ganhou `soLista`). Sem mudança no banco.

---

## 27. Campeonato do paddock (regras fechadas com o Vitor em 05/10; implementado em 10/10, ver a seção 38)

### 27.1 Decidido (05/10)
- **Um campeonato por vez em cada paddock.** Enquanto o atual não terminar, o paddock não cria outro; terminado, pode abrir o seguinte (ex.: "Temporada 2").
- **Termina** quando a última etapa tiver resultado publicado (ou quando o líder encerrar antes, com confirmação). A classificação final fica guardada na página do paddock.
- Só **dentro do paddock**. Criam e gerenciam (etapas, inscritos, resultado): o **Líder** e os **moderadores**.
- **Prêmio do plano mais caro** (08/10): criar campeonato é exclusivo do **Líder do Paddock** e é o principal atrativo dele no **lançamento dos pagamentos**. Participar continua grátis para qualquer membro do paddock.
- **Pontos exclusivos do campeonato:** as **etapas** somam pontos só para a classificação dele e **não mexem no PI** (nem DNS/penalidades do PI). Participar é grátis para qualquer membro.
- **Baterias** (08/10, ideia do Vitor, a detalhar): cada etapa pode ter **2 lobbies** (bateria 1 e bateria 2), 16 pilotos cada, para o campeonato ter até **32 inscritos**. O líder informa só **quantos pilotos tem o campeonato** (até 32). Cada lobby leva até 16: até 16 pilotos, **1 lobby** por etapa; acima de 16, **2 lobbies** por etapa (08/10). Com 2 lobbies, ele escolhe como separar (tela 4b):
  - **Automático por PI:** quando as inscrições fecham, a metade de maior PI vai para o lobby **Ouro** e o resto para o **Prata**, fixo a temporada toda; cada lobby tem **classificação e campeão próprios**. Quem não tem PI vai para o Prata.
  - **Automático por ordem de inscrição:** os 16 primeiros inscritos no lobby 1, os demais no lobby 2, a temporada toda; **mesmos pontos** e **classificação única**.
  - **O piloto não escolhe lobby** (08/10): ele só **se inscreve no início** e **confirma presença no dia** de cada etapa; o sistema já o coloca no lobby dele. Quem não confirma marca 0 naquela etapa. Os lobbies rodam com quem confirmou, mesmo sem os 16.
  - **Sem troca de lobby** (08/10): cada piloto corre **sempre no lobby da divisão dele**; faltando gente numa etapa, os lobbies rodam com quem confirmou (a ideia de completar o Ouro com pilotos do Prata foi descartada). Cada divisão tem **classificação e campeão próprios**, e a divisão formada ao fechar as inscrições **vale para todas as etapas** seguintes.
  - **Horário por lobby** (08/10): com 2 lobbies, o líder define no calendário a hora de cada um na mesma data (ex.: Ouro 10:00, Prata 11:00).
  - Ideia para depois: subida e descida entre Ouro e Prata de uma temporada para outra.
- **Inscritos x grid** (08/10): o líder define o máximo de **inscritos no campeonato** (até 32, o limite de membros do paddock desde 09/10) e o **grid de cada etapa** (até 16). Com mais inscritos que vagas, proposta a confirmar: em cada etapa os inscritos entram no grid **por ordem de confirmação**; quem passar das vagas fica na fila da etapa e marca 0 ponto se não correr, sem punição. A tabela de pontos vai até o tamanho do grid.
- **Inscrição com vaga garantida:** o membro se inscreve no campeonato uma vez e tem vaga em **todas as etapas**, até o limite de vagas do campeonato; acima disso, fila de reservas. Faltar a uma etapa dá 0 naquela etapa, sem passar a vaga.
- **Incidentes valem nas etapas** (seção 26): mesmo prazo, vídeo e decisões; a penalidade de posição e o DSQ mudam os **pontos do campeonato**, e a advertência conta na **ficha de conduta**.

### 27.1a Fluxo de criação (esboço de 08/10, a confirmar)
- Uma pergunta por tela: 1 Nome · 2 Categoria · 3 Etapas (2–12) · 4 **Pilotos no campeonato** (6–32; cada lobby leva até 16; passando de 16, cada etapa ganha um 2º lobby) · 4b **Como separar os 2 lobbies** (só com mais de 16) · 5 Pontuação (**padrão** segue; **por posição** abre a tela 5b, tabela de pontos) · 6 **Regras específicas** (texto livre, opcional, até 10 regras de 200 caracteres, uma por linha; valem para todas as etapas; quebrar uma regra pode virar incidente; 08/10, no lugar de configurar voltas/pneus/combustível/dano) · 7 **Calendário** (data e hora de cada etapa; **lobby salvo opcional**) · 8 Inscrições (até quando; avisar membros) · Revisão ("Alterar" volta à pergunta) · Pronto.
- **Começar de um modelo** (08/10): os **modelos de lobby** (documento interno: Plus 1, Elite 5, Líder 10) continuam nos planos e servem também ao campeonato. Ao criar o campeonato, o líder pode partir de um **modelo salvo** ou de **um lobby que já existiu** (dele ou do paddock): a categoria e as regras do host vêm preenchidas (as regras do host viram as regras específicas), e ele ajusta nas perguntas seguintes.
- **Lobby salvo por etapa** (08/10): "Salvar lobby" guarda a estrutura do lobby (pista, categoria, configurações, regras do host) no perfil do usuário, como **molde**, dentro da cota de modelos do plano. No calendário do campeonato, cada etapa tem **data e hora** e acesso à lista de **lobbies salvos**, com a opção de **escolher ou não** (08/10). Ao criar o campeonato, o lobby de **toda** etapa é gerado e **agendado no paddock**, com as vagas dos inscritos: com molde, vem dele; **sem molde**, fica com a categoria e as regras do campeonato, pista "a definir" e a marca **"A completar"**, e o **líder (ou moderador) completa ou corrige depois**, até a confirmação de presença abrir (proposta a confirmar: lembrete ao líder 24 h antes; se ainda faltar a pista quando a confirmação abrir, a etapa não abre e o líder é avisado para adiar). Atalho "Usar o mesmo lobby salvo em todas".
  - **Pista:** vem do molde, mas a etapa pode **trocar só a pista** (o resto continua do molde), para não precisar de um molde por pista.
  - **Categoria:** vale a do **campeonato**; se o molde for de outra, a tela avisa e usa a do campeonato.
  - **Regras:** as regras do host do molde **somam** com as regras específicas do campeonato.
- Esboço interativo (criação e página do campeonato, com abas Ouro e Prata): https://claude.ai/artifact/TF6U9s2vCrqM9u6AAfHfLs

### 27.2 Etapas, pontos e campeão (fechado em 05/10)
- **Etapas:** cada etapa é um lobby do paddock criado a partir do campeonato (pista e data por etapa; o resto da configuração vem do campeonato, igual em todas).
- **Pontuação padrão** 25-18-15-12-10-8-6-4-2-1, tabela editável; opcionais: +1 pela volta mais rápida e descarte do pior resultado. DNF, DSQ e falta = 0.
- **Escolha do líder** (08/10): ao criar o campeonato, o líder escolhe entre **Pontuação padrão** (25-18-15-12-10-8-6-4-2-1) ou **Pontuação por posição**, em que ele digita os pontos de cada posição (1º, 2º, 3º…, até o número de vagas). Proposta a confirmar: números inteiros de 0 a 100, cada posição vale igual ou menos que a de cima, posição sem valor = 0; a tabela **trava quando a primeira etapa tiver resultado** (não muda no meio da temporada).
- **Resultado da etapa:** obrigatório (sem resultado não há pontos), com print, como a competitiva (seção 20).
- **Classificação** na página do campeonato, com os pontos de cada etapa; **selo de campeão** permanente no perfil do vencedor.

---

## 28. Exclusão de conta (LGPD; implementada em 05/10)

Pedido pelo e-mail do projeto (Política de Privacidade, item 7; prazo de resposta de 15 dias). Quem executa é o **administrador**, em Usuários → Gerenciar usuário → Zona de perigo → **Excluir conta**. Um botão só, para os dois casos:

- **Sem histórico** (sem lobby, inscrição, resultado, PI nem edição de resultado): a conta é **apagada inteira**, como antes.
- **Com histórico:** a conta é **anonimizada**:
  - ID da PSN vira `Removido-` + 6 caracteres; nome no GT7 vira "Piloto removido"; foto, banner e frase apagados (inclusive os arquivos do Storage); papel volta a piloto e sai o papel de Líder do paddock;
  - avisos e assinaturas de push apagados;
  - sai dos paddocks (nos lobbies futuros do paddock, o host passa ao líder) e os convites e pedidos pendentes são cancelados;
  - lobbies futuros em que é host são **cancelados** (aviso: "o host saiu do Racing Ignition"); nos lobbies futuros em que está no grid ou na fila, sai **sem DNS** e a fila sobe;
  - o login fica com e-mail `removido-<id>@removido.invalid`, senha aleatória e **bloqueado**. Ele não é apagado porque levaria o piloto junto;
  - **resultados, histórico do PI, contestações e registros de edição ficam**, para não mudar o PI nem o histórico dos outros;
  - sai do ranking (`piloto.removido_em`).
- **Não exclui:** administrador; líder de paddock não arquivado (arquivar antes); a própria conta.
- Não dá para desfazer. Na tela Usuários, a conta aparece com o selo "Excluída" e sem ações.
- Banco: função `excluir_conta_piloto` (só o servidor), chamada pela Edge Function `admin-usuarios` (ação `excluir`). Teste: `supabase/tests/excluir_conta.sql`.

### 28.1 Excluir minha conta, pelo próprio piloto (20/10, pedido do Vitor; v1.89.0)
- **Onde:** Configurações → Zona de perigo → **Excluir minha conta** ("Pode ser reativada em até 15 dias"). Não aparece para o administrador.
- **Tela:** explica o que acontece (conta parada por 15 dias; sai do grid e da fila dos lobbies que não começaram, sem DNS; depois, exclusão de vez do ID da PSN, nome no GT7, e-mail, foto, banner e frase; os resultados ficam como "Piloto removido"), pede a **senha** (conferida no site) e um segundo toque ("Excluir mesmo").
- **Recusa:** administrador; líder de paddock não arquivado ("fale com a organização para passar a liderança"); host de lobby que ainda não largou ("cancele o lobby ou passe o host").
- **Durante o prazo** (`exclusao_conta_dias` = 15, contados do pedido; `piloto.exclusao_pedida_em`): ao entrar, o site mostra só a tela "Sua conta vai ser excluída", com a data, **Reativar minha conta** e Sair. O banco barra entrar em grid ou fila (e, com isso, criar lobby). A conta continua aparecendo no ranking e no perfil até a exclusão de vez.
- **Reativar:** dentro do prazo, a conta volta como estava (paddocks, PI, histórico). Os lobbies de que ele saiu não voltam sozinhos.
- **Depois do prazo:** uma vez por dia (`vigiar_exclusoes`, pg_cron às 4h29 de Brasília), a Edge Function `excluir-contas` faz a exclusão da seção 28 (a mesma do administrador, `_contas/excluirConta.ts`): sem histórico, apaga tudo; com histórico, anonimiza. Se a exclusão for recusada (ex.: virou líder de paddock), a conta continua pedida e a função tenta de novo no dia seguinte.
- **"Todos os registros":** o pedido do Vitor foi remover todos os registros depois de 15 dias. Ficaram, como na seção 28 e na Política de Privacidade: os resultados e o histórico do PI (anonimizados, para não mudar o PI dos outros), os registros de pagamento (lei fiscal e defesa em contestação) e o aceite dos termos.
- **Banco:** migration `20261020030000_excluir_minha_conta.sql` (`pedir_exclusao_conta`, `reativar_conta`, gatilho `barrar_conta_em_exclusao` em `inscricao`, `contas_para_excluir`, `vigiar_exclusoes`). Teste `supabase/tests/excluir_minha_conta.sql` ("OK: excluir minha conta passou").
- **Site:** `src/paginas/Configuracoes.tsx` (`ExcluirConta`), `src/componentes/ContaEmExclusao.tsx`, `src/App.tsx`; pergunta na Ajuda.
- **Decisões tomadas pelo Claude (revisar):** senha obrigatória para pedir; durante os 15 dias a conta continua visível no ranking e no perfil (some na exclusão de vez); host de lobby aberto e líder de paddock precisam resolver antes; o administrador não se exclui por aqui; a Política de Privacidade (item 7, pedido por e-mail) não foi mudada: o botão é um caminho a mais.

---

## 28. Aceite obrigatório dos termos (decidido com o Vitor em 05/10; implementado em 05/10, v1.11.0)

Ninguém usa a plataforma sem aceitar os **Termos de uso** e a **Política de privacidade** (`docs/legal/`, páginas `/termos` e `/privacidade`).

### 28.1 Cadastro
- **Pop-up, sem caixa para marcar** (desde 13/10, v1.51.0; pedido do Vitor: os pilotos não conseguiam marcar a caixa): ao tocar em "Criar conta" (liberado pelos requisitos da seção 3) abre o pop-up **"Termos de uso"** com o botão **"Aceitar e criar conta"**; tocar nele é o aceite e cria a conta. "Voltar" fecha sem criar. **Ler é opcional:** o texto dos Termos e da Política só abre, em abas dentro do pop-up, se o piloto tocar em "Ler os termos (opcional)".
- Até a v1.50.1 era uma caixa "Li e aceito os Termos de uso e a Política de privacidade", que começava desmarcada.
- O banco recusa o cadastro sem o aceite (não depende só da tela).

### 28.2 Registro do aceite
- Para cada aceite: piloto, **versão** dos termos e da política (ex.: 1.0), **data e hora**. Fica guardado como prova; não é apagado nem quando a versão muda (histórico).
- Na anonimização/exclusão da conta, o registro fica ligado ao piloto anonimizado (prova de que o aceite existiu).

### 28.3 Contas que já existem e versões novas
- **Contas antigas** (de antes do aceite): logo depois do login aparece o **mesmo pop-up por cima de tudo** (sem o menu do topo e a barra de baixo; tela cheia com caixa para marcar da v1.20.1 à v1.50.1), com o selo "Ação necessária", o título **"Aceite os termos para continuar"** e o botão **"Aceitar e continuar"** (sem caixa; ler é opcional, como no cadastro). Ele volta a cada entrada, em qualquer página com login, até o aceite; quem já aceitou não vê nada; o resto do site só libera depois do aceite (como o "Complete seu cadastro" da seção 3). O banco também não deixa entrar em lobby, na fila nem criar lobby sem o aceite.
- **Versão nova com mudança relevante** (o administrador marca ao publicar): todos aceitam de novo no próximo login, com um resumo curto do que mudou. Correção de texto sem mudar regra não pede aceite.
- **Quem não aceitar** pode sair da conta ou pedir a exclusão (link para o e-mail do projeto); não usa a plataforma.

### 28.4 Planos pagos (quando a cobrança começar)
- Na contratação, antes de pagar, a tela mostra o resumo do plano (preço, renovação automática, arrependimento em 7 dias, cancelamento sem reembolso proporcional) e o link para o capítulo 9 dos Termos; pagar vale como aceite, registrado com a versão.

### 28.5 Parâmetros
| Parâmetro | Valor |
|---|---|
| `termos_versao` | 1.0 |
| `privacidade_versao` | 1.0 |

### 28.6 Implementação
- Tabela `aceite_termos` (nunca apagada; cascata só na exclusão total da conta sem histórico). Funções `aceitar_termos()` e `precisa_aceitar_termos()`; gatilho `exigir_aceite_termos` em `inscricao` (só quando o próprio piloto entra no grid ou na fila, o que inclui o host ao criar o lobby).
- O cadastro manda `aceite_termos: true` no metadata; a conta criada pelo administrador manda `criado_pelo_admin: true` e o piloto aceita no 1º login.
- O administrador não precisa aceitar; para conferir o pop-up ele abre `/admin/previa-termos` (o mesmo pop-up, sem gravar nada; os botões voltam ao início).
- Site: `src/componentes/AceitarTermos.tsx` (`PopupTermos`, usado no cadastro e nas contas sem aceite). O banco não mudou com o pop-up.
- O resumo do que mudou numa versão nova ainda não existe (tela com texto fixo).

---

## 29. Tipos de usuário por plano (decidido com o Vitor em 05/10; base implementada em 05/10, v1.12.0)

Planos e limites decididos em documento interno (fonte dos números e preços). Esta seção diz o que o sistema faz.

### 29.1 Planos
- **Piloto** (grátis, padrão de toda conta) · **Piloto Plus** · **Piloto Elite** · **Líder do Paddock** · **Líder do Paddock Plus** (desde 20/10, seção 29.8). Cada piloto tem um plano e, opcionalmente, um vencimento (`plano_ate`); vencido, vale como Piloto.
- **Por enquanto só o administrador muda o plano** (Usuários → Gerenciar usuário → Plano, ou Perfil → Permissões). Quando a cobrança começar, o pagamento muda o plano.
- **O plano Líder do Paddock é o papel de Líder** da seção 18: dar o plano dá o papel; sair do plano tira o papel e **suspende** o paddock ativo dele (voltar não reativa). Os líderes de 05/10 viraram plano Líder.
- O administrador fica de fora de todas as cotas.

### 29.2 Cotas (só com `modulo_planos` = 1; hoje 0, até a cobrança começar)
| | Piloto | Plus | Elite | Líder |
|---|---|---|---|---|
| Criar amistosa pública por dia | sem limite | sem limite | sem limite | sem limite |
| Criar competitiva (pública ou privada) | sem limite (desde 29/11) | sem limite (desde 29/11) | sem limite | sem limite |
| Criar corrida em dupla (seção 35) | — (desde 23/10) | ✔ | ✔ | ✔ |
| Contestar resultado por semana (seção 20.3) | — | 1 | 3 | 9 |

- **Revisto pelo Vitor em 12/10** (planilha `docs/tipos-de-usuario.xlsx`): o plano **Piloto** passa a criar **1 competitiva por dia** (antes não criava) e o **Plus** fica com **2 amistosas e 2 competitivas** (antes 3 e 1). Com isso cai a regra de 05/10 de que só quem paga cria competitiva (ela dificultava conta falsa para inflar PI); o que segura agora é o print obrigatório, o mínimo de 6 pilotos e o comissário. Outras mudanças da mesma planilha, ainda sem código: **teste grátis de 30 dias de Elite** (antes 7; **saiu em 15/10**: no lançamento oficial o Vitor dá 30 dias de plano a pilotos escolhidos, pelo administrador, com vencimento), **incidente do Líder 10 por mês** (antes sem limite; seção 26) e **histórico do Plus com as últimas 60 corridas** (antes tudo). Migration `20261012060000_cotas_planos_12_10.sql`.
- **Revisto pelo Vitor em 23/10** (planilha `docs/tipos-de-usuario.xlsx`, aba 2): o plano **Piloto** deixa de criar **competitiva pública** (`lobby_competitiva_dia_piloto` = 0; mensagem "Criar competitiva é do plano Piloto Plus em diante.") e **corrida em dupla** (parâmetros novos `corrida_time_<plano>`: Piloto 0, os outros 1; gatilho `lobby_time_conferir`, mensagem "A corrida em dupla é do plano Piloto Plus em diante."). Na tela, com as cotas ligadas, o Piloto não vê o formato em dupla, e a tela Planos mostra "Cria corrida em dupla" nos planos que criam. O Líder do Paddock Plus segue o Líder. Migration `20261023010000_piloto_sem_competitiva_e_dupla.sql`. Como as outras cotas, só vale com `modulo_planos` = 1.
- **Revisto pelo Vitor em 29/11:** **competitiva sem limite para todos os planos** (o Piloto volta a criar e o Plus perde o limite de 2 por semana). Os parâmetros `lobby_competitiva_dia_piloto` e `lobby_competitiva_semana_plus` saíram (sem parâmetro = sem limite); o resto continua por plano (lobby privado no paddock, corrida em dupla, multiclasse, estruturado, contestação, incidente, lobbies salvos, histórico). Para voltar a limitar, basta inserir o parâmetro de novo. Os testes `planos.sql`, `lobby_privado.sql` e `passar_host.sql` põem os limites antigos de volta só durante o teste. Migration `20261129010000_competitiva_sem_limite.sql`.
- Dia = meia-noite de Brasília; semana = segunda a domingo.
- **Formato não muda a conta (24/10, pedido do Vitor):** corrida em dupla (sempre amistosa) e lobby multiclasse (amistosa ou competitiva) entram no total de amistosas e competitivas do plano, como qualquer lobby (`exigir_cota_lobby` conta pelo tipo, de qualquer formato). A tela Planos diz isso nas linhas de cada um e no rodapé; `supabase/tests/planos.sql` confere a dupla nas amistosas do Plus e o multiclasse nas competitivas do Elite.
- **Tela Planos (lista montada por `beneficiosDoPlano`, `src/lib/planos.ts`):** além das cotas, mostra "Cria lobby multiclasse" (`multiclasse_<plano>`), e nos dois Líderes "Cria lobby exclusivo, só para os apoiadores" e "Campeonato do paddock com até N pilotos" (`campeonato_pilotos_max`, `_lider_plus`), desde 24/10 (v2.6.6).
- **Lobby do paddock não conta** (moderador de qualquer plano cria sem limite dentro do paddock).
- **Lobby cancelado conta** (criar e cancelar não devolve a vaga do dia).
- **Contestação "corrigida" não gasta** a cota.
- Mensagens: "Seu plano Piloto cria 1 amistosa por dia. Amanhã libera de novo.", "Seu plano Piloto cria 1 competitiva por dia. Amanhã libera de novo." (a mensagem "Criar competitiva é do plano Piloto Plus em diante." só aparece se a cota do plano voltar a 0), "Contestar resultado é do plano Piloto Plus em diante.", "Seu plano Piloto Plus contesta 1 resultado por semana. Na segunda-feira libera de novo."

### 29.2a Histórico de corridas por plano (12/10; item 1 da fila dos planos)
| | Piloto | Plus | Elite | Líder |
|---|---|---|---|---|
| Corridas do próprio histórico em Minhas corridas | últimas 30 | últimas 60 | todas | todas |

- Vale na lista **Resultados** de **Minhas corridas → Participei** (corridas publicadas e amistosas encerradas em que o piloto esteve no grid): o banco só entrega as mais recentes, até o limite do plano. Filtro e busca agem dentro desse limite.
- Como as outras cotas, **só com `modulo_planos` = 1** (hoje 0: todos veem tudo) e nunca para o administrador. Plano vencido conta como Piloto.
- **Não muda:** os números do resumo no topo da tela (contam tudo), o perfil (Últimas corridas, gráfico do PI e indicadores) e a aba Criados.
- No fim da lista, quando ela bate no limite: "Seu plano Piloto mostra as últimas 30 corridas. No Piloto Plus são 60; no Piloto Elite, todas.", com o link "Ver planos" para quem enxerga a tela de planos.
- Parâmetros `historico_corridas_piloto` = 30 e `historico_corridas_plus` = 60 (plano sem parâmetro vê tudo).
- **Banco:** migration `20261012070000_historico_por_plano.sql` (`minhas_corridas_lista` com o corte). **Site:** `useLimiteHistorico` em `src/lib/sessao.tsx` e `src/paginas/MinhasCorridas.tsx`. **Teste:** `supabase/tests/minhas_corridas.sql`.

### 29.2b Saldo da cota na tela (15/10; item 3 da fila dos planos)
- **Criar lobby** (só lobby novo e público; o do paddock não conta): uma linha embaixo do "Onde" com o saldo do tipo escolhido: "Hoje você ainda pode criar 1 de 2 competitivas públicas (plano Piloto Plus)." Sem saldo vira aviso: "Você já criou as 2 competitivas públicas de hoje do plano Piloto Plus. Amanhã libera de novo." Desde a v2.12.1 (25/10), com a cota esgotada ou fora do plano a barra do botão mostra o motivo no lugar do "Falta" e o botão fica travado (tocar rola até o aviso); o banco barra de novo, com a mensagem da seção 29.2. Quando o plano não inclui (cota 0: lobby privado ou competitiva pública no plano Piloto; `subirPlano` no aviso), a linha vira um cartão com a raposa do joinha (`RaposaJoinha`), "Passe para o Piloto Plus" e o botão "Ver o Piloto Plus" para `/planos` (só para quem vê a tela Planos). Desde a v2.12.2, o mesmo cartão no "Relatar um problema" quando a contestação ou o incidente está fora do plano; com as duas fora, o bloco aparece só com o cartão, em vez de sumir.
- **Contestação** (embaixo do resultado): ao lado do "Contestar resultado", "Você ainda tem 2 de 3 contestações nesta semana (plano Piloto Elite)." Sem saldo (ou no plano Piloto, que não contesta), o aviso aparece e o botão some.
- Plano sem limite não mostra nada.
- A contagem é a mesma dos gatilhos (dia de Brasília, lobby cancelado conta, por quem criou; semana de segunda a domingo, a "corrigida" não conta). Função `minhas_cotas()` (migration `20261015000000_minhas_cotas.sql`), textos em `src/lib/cotas.ts` (testes em `tests/cotas.test.ts`), componente `src/componentes/AvisoCota.tsx`.
- **Só com `modulo_planos` = 1.** Até a cobrança, só o administrador vê, numa caixa tracejada ("Visível só para você (cotas desligadas até a cobrança): …"), com a cota do plano dele e o que ele já usou, para conferir.

### 29.2c Prioridade na fila do comissário (15/10; item 4 da fila dos planos)
- No painel do comissário, as contestações abertas de **Piloto Elite** e **Líder do Paddock** vêm primeiro; dentro de cada grupo, a mais antiga primeiro. Plano vencido conta como Piloto. O selo do plano aparece ao lado do nome de quem contestou.
- **Só com `modulo_planos` = 1** (até lá, todas pela data); o administrador já vê a ordem e o selo. Só na tela (`ordenarFilaComissario` em `src/lib/planos.ts`, testes em `tests/filaComissario.test.ts`; `src/paginas/Supervisor.tsx`). A prioridade do incidente (seção 26) segue a mesma regra quando ele existir.

### 29.3 Selo
- Perfil: selo "Piloto Plus" ou "Piloto Elite"; o Líder segue com o selo "Líder do paddock". Com `modulo_planos` = 0 só o administrador vê os selos de Plus e Elite.
- **Grid e fila do lobby (12/10; item 2 da fila dos planos):** selo pequeno ao lado do nome: **PLUS** (contorno claro), **ELITE** (dourado, com um brilho que passa; parado para quem pediu menos animação no aparelho) e **👑 LÍDER** (contorno laranja). Plano Piloto, ou plano vencido, não tem selo. **Só depois que a cobrança começar** (`modulo_planos` = 1): até lá, só o administrador vê os três selos no grid. Decisão do Vitor em 12/10: "os planos ainda não sobem para os pilotos, somente após o início dos pagamentos" (ele chegou a escolher mostrar já e voltou atrás no mesmo dia). Nome comprido encurta com "…" e o selo continua inteiro. `SeloPlano` em `src/componentes/comuns.tsx`, `planoVigente` em `src/lib/planos.ts`, `src/paginas/LobbyDetalhe.tsx`.
- Usuários: selo do plano na lista e filtro "Com plano".

### 29.4 Parâmetros
| Parâmetro | Valor |
|---|---|
| `modulo_planos` | 0 |
| `lobby_amistosa_dia_piloto` / `_plus` | removidos em 19/10: amistosa sem limite em todos os planos (antes 1 / 2; 3 no Plus até 12/10) |
| `lobby_competitiva_dia_piloto` | 0 desde 23/10 (1 de 12/10 a 23/10; 0 até 12/10) |
| `lobby_competitiva_semana_plus` | 2 por semana, públicas e privadas somadas (desde 22/10, seção 60.6; antes `lobby_competitiva_dia_plus` = 2) |
| `corrida_time_<plano>` / `multiclasse_<plano>` | Piloto 0, Plus 1, Elite 1, Líderes 1 / Piloto 0, Plus 0, Elite 1, Líderes 1 |
| `contestacao_cota_semana_piloto` / `_plus` / `_elite` / `_lider` | 0 / 1 / 3 / 9 |

Cota sem parâmetro (ex.: `lobby_amistosa_dia_elite`) = sem limite.

### 29.5 Ainda não feito (próximas etapas)
- Cobrança (Mercado Pago) e vencimento automático com suspensão do paddock (seção 18.3).
- Cota de abertura de incidente (seção 26, ainda não implementada), "Você x ele". **Estatísticas por plano (básicas no Plus, completas no Elite) saíram em 19/10**, por decisão do Vitor: não serão feitas. Feitos: histórico limitado a 30 corridas no grátis e a 60 no Plus (12/10), selo no grid (12/10), prioridade na fila do comissário (15/10, 29.2c). O banner animado (Elite e Líder) e o alerta de lobby (Plus em diante) saíram da lista em 15/10, por decisão do Vitor.
- ~~Na tela, avisar a cota antes de tentar~~: feito em 15/10 (29.2b).
- Página de planos dentro do site.
- Modelos de lobby: feitos em 09/10 (seção 37).

### 29.6 Implementação
- Migration `20261005060000_planos.sql`: tipo `plano_piloto`, colunas `piloto.plano` e `piloto.plano_ate`; gatilho `sincronizar_plano_lider` (plano e `lider_paddock` andam juntos, nos dois sentidos); `definir_plano` (só administrador); `definir_lider_paddock` passou a dar ou tirar o plano; gatilhos `exigir_cota_lobby` (em `lobby`) e `exigir_cota_contestacao` (em `contestacao`); `cota_plano` lê o parâmetro `<item>_<plano>`.
- Teste: `supabase/tests/planos.sql` ("OK: planos passou").

### 29.7 Teste grátis de 30 dias do Piloto Plus para conta nova (decisão do Vitor em 19/10; v1.83.0)
- Substitui o teste do Elite (que tinha saído em 15/10). **Toda conta criada pelo site** com o módulo ligado começa no **Piloto Plus por 30 dias** (`teste_plus_dias`), **sem cartão, sem pedido e sem pagamento**: é o plano com vencimento de sempre (`plano = 'plus'`, `plano_ate` = fim do teste). Conta criada pelo administrador não ganha. Uma vez só por conta (`piloto.teste_plus_ate` fica gravado).
- **No primeiro acesso**, uma tela por cima de tudo (como a do aceite dos termos): "Presente de boas-vindas · 30 dias de Piloto Plus, grátis", até quando vale, o que o Plus traz (a mesma lista da tela Planos, montada pelos parâmetros das cotas) e que no fim a conta volta ao Piloto, grátis, sem cobrança, e o piloto decide se assina em Configurações → Planos. Botão "Começar a correr" (grava `teste_plus_visto_em`). Prévia para o administrador em `/admin/previa-teste-plus`.
- **Perto do fim** (`teste_plus_lembrete_dias` = 3 dias antes), um aviso: "Seu teste grátis do Piloto Plus acaba em DD/MM/AAAA…". **No fim**, o relógio dos planos (`vigiar_planos`) devolve ao Piloto e avisa: "Seu teste grátis do Piloto Plus acabou e você voltou ao plano Piloto, sem nenhuma cobrança. Quer continuar no Plus? Assine em Configurações → Planos." Se o piloto assinar no meio do teste, vale a assinatura e os avisos do teste não saem.
- A mudança de plano entra no registro permanente dos pagamentos (seção 33.7), pelo gatilho de sempre.
- **Parâmetro `modulo_teste_plus`**: 0 desligado (hoje), 1 ligado. Fica desligado até a cobrança abrir (`modulo_planos` e `modulo_pagamento`), porque até lá nada na tela fala de plano e o Plus não muda nada. Ligar junto com a cobrança. Vale só para contas novas a partir dali; quem já tem conta não ganha.
- **Banco:** migration `20261019040000_teste_plus.sql` (colunas `piloto.teste_plus_ate`, `teste_plus_visto_em`, `teste_plus_lembrete_em`; `criar_piloto`, `marcar_teste_plus_visto`, `vigiar_planos`). **Site:** `src/componentes/BoasVindasPlus.tsx`, `src/App.tsx`. **Teste:** `supabase/tests/teste_plus.sql` ("OK: teste plus passou").

---

### 29.8 Líder do Paddock Plus (pedido do Vitor em 20/10)
- **Um quinto plano, acima do Líder do Paddock:** tudo igual ao Líder (papel de Líder do paddock, cotas, lobbies salvos divididos com os moderadores, prioridade na fila do comissário, foto sem fundo, Comparar, multiclasse, carta preta e dourada), mas **o paddock dele cabe o dobro de membros: 64** (parâmetro `paddock_membros_max_lider_plus`; o Líder segue com `paddock_membros_max` = 32). Moderadores continuam 3. Selo "👑 Líder Plus".
- **Preço:** R$ 39,90 por mês e R$ 438,90 por ano (11 meses, como os outros planos), em `plano_preco`. Pagamento igual aos outros (seção 33); o plano do Mercado Pago é criado na primeira compra.
- **Ordem dos planos:** Piloto < Plus < Elite < Líder < Líder Plus (dois pagamentos em vigor: vale o maior).
- **Trocar entre Líder e Líder Plus não suspende o paddock**; sair dos dois, sim (como antes). Voltar do Plus para o Líder com mais de 32 membros: ninguém sai, mas não entra mais ninguém até o paddock ficar abaixo de 32. O teto vale pelo plano em vigor do líder, sem depender de `modulo_planos` (o plano de líder já vale hoje, dado pelo administrador). "Tornar Líder" num piloto que já é Líder Plus mantém o Plus.
- **Cotas:** parâmetros `<item>_lider_plus` com os mesmos números do Líder (`contestacao_cota_semana`, `incidente_cota_mes`, `lobby_salvo_max`, `comparar`, `multiclasse`). Só valem com `modulo_planos` = 1.
- **Carta:** material próprio **ouro e rubi** (escolha do Vitor em 20/10, v1.93.0): fundo vinho escuro (#3A0A14 → #070103), moldura dourada com reflexo rubi (#C2223F), selo "Líder Plus" em ouro e rubi; mesmo desenho do Líder (escudo grande, insígnias lado a lado; `materialDeLider` em `src/lib/carta.ts`). Na tela (`.carta.mat-lider_plus`, `.mcarta.mat-lider_plus`) e na imagem de compartilhar (`CORES_MATERIAL.lider_plus`). O administrador pode fixar esse material só em quem é Líder Plus.
- **Etapa 2 (feita em 20/10, v1.92.0):** campeonato do paddock com até 64 pilotos no Líder Plus, até 4 lobbies de 16 por etapa (seção 38.12).
- **Banco:** migrations `20261020060000_lider_plus_tipo.sql` (valor `lider_plus` do tipo `plano_piloto`, sozinho porque o Postgres não deixa usá-lo na mesma transação) e `20261020070000_lider_plus.sql` (parâmetros, preços, `eh_plano_lider`, `paddock_membros_teto`, `exigir_vaga_paddock`, `nivel_plano`, `nome_plano`, `sincronizar_plano_lider`, `definir_plano`, `definir_lider_paddock`, `plano_recalcular`, `pode_tirar_fundo`). **Site:** `src/lib/planos.ts` (`ehPlanoLider`, `ehEliteOuAcima`), tela Planos, selo, Usuários, Perfil. **Funções:** `pagamentos` e `_mercadopago/mercadopago.ts`. **Teste:** `supabase/tests/planos.sql` e `tests/beneficiosPlano.test.ts`.

### 29.9 Plano pelo apoio ao paddock (pedido do Vitor em 29/10)
- **Regra:** o paddock pode dar um plano de graça aos seus **pilotos apoiadores** (seção 60): `paddock.plano_apoiador` (Plus ou Elite; nulo = não dá), posto pelo banco, sem tela. Começou com o **Paddock Exemplo dando o Piloto Plus** (29/10). Vale enquanto o piloto for apoiador e o paddock estiver ativo; deixou de ser apoiador, saiu do paddock ou o paddock foi suspenso ou arquivado, a conta volta ao que tinha (plano pago valendo ou Piloto).
- **Desconto:** num plano acima do plano do apoio, o apoiador paga o preço cheio menos o preço do plano do apoio no mesmo período (Elite mensal: 19,99 − 9,90 = 10,09; vale também no anual). **Desde 03/11 (decisão do Vitor; v2.32.1), o desconto vale só no Piloto Elite**: Líder do Paddock e Líder do Paddock Plus saem com o preço cheio para o apoiador (ninguém tinha comprado um plano de líder com desconto). O plano do apoio e os de baixo não podem ser comprados por ele ("Grátis pelo apoio" na tela Planos). O preço é o da hora do pedido; no cartão, a renovação segue com o preço da assinatura.
- **Junto com outros planos:** o plano pago maior (Elite, Líder) vale por cima e, quando vence, o piloto volta ao plano do apoio (sem aviso de "voltou ao Piloto"); um plano igual com vencimento (pago ou de presente) dá lugar ao do apoio, sem vencimento; o plano dado pelo administrador sem vencimento não é mexido.
- **Implementação:** migration `20261029000000_plano_por_apoio.sql`: `piloto.plano_apoio_paddock` (de onde veio o plano), `plano_de_apoio` (interna, também da função `pagamentos`), `meu_plano_apoio` (tela Planos), `plano_recalcular` com o apoio e gatilhos em `paddock_membro` (marca de apoiador, entrar, sair) e `paddock` (`plano_apoiador`, `estado`). Função `pagamentos`: `precoPara` com o desconto; o pedido em aberto acompanha o preço novo; a volta do cartão pelo link do plano só liga a um pedido do mesmo valor. Tela `Planos.tsx`. Teste `supabase/tests/plano_apoio.sql` ("OK: plano apoio passou").
- **Decisões do Claude (revisar):** ex-apoiador que assinou no cartão com desconto continua renovando com o desconto até cancelar; quem já pagava o plano do apoio no cartão continua sendo cobrado até cancelar a renovação (avisar); plano de presente com vencimento é trocado pelo do apoio e não volta se o piloto deixar de ser apoiador.
- **Fim do Paddock Exemplo (29/11, decisão do Vitor, sem aviso):** com a competitiva sem limite para todos (29.2), o Paddock Exemplo deixa de dar o Piloto Plus (`plano_apoiador` nulo; pilotos recalculados, quem não paga volta ao Piloto, o desconto no Elite some junto). Nenhum paddock dá plano hoje; o mecanismo fica. A pergunta "Sou apoiador de um paddock. Ganho algum plano?" saiu da Ajuda. Migration `20261129020000_exemplo_sem_plano_apoio.sql`.

### 29.9a Tela da novidade do plano pelo apoio (29/10, pedido do Vitor; v2.21.0)
- Uma vez, por cima do app (depois da pesquisa e das novidades da F1), com a raposa do joinha: para o **apoiador**, "O Piloto Plus é seu, de graça!", que vale enquanto for apoiador, até quando vai o plano acima que ele tem (se tiver data) e o preço do Elite com o desconto, com "Ver meus planos" e "Entendi"; para o **líder** do paddock, "Seus apoiadores agora têm o Piloto Plus!", com "Ver o paddock" e "Entendi".
- `piloto.novidade_apoio_paddock` (paddock da tela; null = nada) e `novidade_apoio_vista_em`; `marcar_novidade_apoio_vista`. Em 29/10 foi para os apoiadores do Paddock Exemplo e o líder; quem vira apoiador depois de um paddock que dá plano recebe a tela pelo gatilho `paddock_membro_plano_apoio`. Paddock que deixou de dar plano: a tela não abre e fica marcada como vista. Prévia em `/admin/previa-novidade-apoio` (`?lider=1` mostra a do líder). Migration `20261029040000_novidade_apoio.sql`; componente `src/componentes/NovidadeApoio.tsx`.

## 30. PI: turnos, decis, reinício suave e ranking com 1 corrida (decidido com o Vitor em 05/10; implementado em 05/10, v1.13.0)

Substitui, a partir de 05/10/2026, as regras de PI inicial (seção 12), divisões e ranking (seção 13) e o último passo do fluxo (seção 10.6). O texto antigo continua nessas seções como **"Modelo de divisão por faixa (`modo_divisao` = 0)"**, que valeu até 05/10. Voltar a ele é só trocar o parâmetro (seção 30.8). Ponto de volta no git: marca `pi-faixa-v1`.

### 30.1 O que não muda
Elo em pares com snapshot (seções 10.1 a 10.5), K 64 nas 8 primeiras competitivas (provisório) e 32 depois (estabelecido), peso 0,5 do estabelecido contra provisório, penalidades DNF −3 / DSQ −10 / DNS −2, mínimo de 6 pilotos, fila única e reprocessamento (10.7). Os exemplos da seção 11 continuam valendo.

### 30.2 PI inicial 1300 e PI de entrada 1200

> **Desde 12/10 (cálculo do PI 4.4, pedido do Vitor): quem entra começa com 1200.** O 1300 fazia dois papéis; agora são dois parâmetros:
> - **`pi_entrada` = 1200:** o PI de quem **cria a conta** e de quem **nunca correu uma competitiva**. Motivo: a conta nova nascia em 1300, à frente de quem já estava disputando e tinha caído abaixo disso; com 1200, quem está chegando começa atrás e sobe na pista.
> - **`pi_inicial` = 1300:** continua sendo só o **centro do reinício suave** (30.6). Quem já correu não mudou.
> - **Transição (12/10):** os pilotos que nunca tinham corrido foram de 1300 para 1200, com aviso ("O PI de quem entra no ranking agora é 1200…"), pelo mesmo tipo de evento de PI da mudança de 05/10; a correção de um resultado antigo refaz a mesma conta.
> - **Efeito conhecido** (decidido com o Vitor): o reinício suave só mexe em quem já correu, então quem nunca correu fica em 1200; quem entrou em 1200 e correu é puxado para 1300 no reinício como todos abaixo de 1300 (1210 → 1255).
> - Migration `20261012030000_pi_entrada_1200.sql` (`criar_piloto` usa `pi_entrada`); teste `supabase/tests/pi_entrada.sql` ("OK: entrada passou").

- Parâmetro `pi_inicial` = **1300** (antes 1500), para quem se cadastra daqui para frente (até 12/10; depois vale o `pi_entrada` acima).
- **Quem nunca correu uma competitiva** (0 corridas; DNS não conta) passou para 1300 na implantação, com aviso. Quem já correu ao menos 1 ficou com o PI que tinha.
- Fundadores (seção 12) que nunca correram continuam estabelecidos (K 32), agora com 1300.

### 30.2a Divisão de hoje no perfil (12/10; v1.46.0)
- No bloco **Desempenho** do perfil, logo abaixo do PI, aparece em destaque a **divisão de hoje** com o Top X% ("Combustão · Hoje · Top 26%"): é a divisão que acompanha o PI, refeita uma vez por dia (30.13).
- Os **selos dos turnos** (retrato de cada fechamento) continuam à vista, sem destaque, sob o rótulo "Como fechou os turnos". Antes o selo do último fechamento vinha em destaque e se lia como se fosse a divisão atual (ex.: "Ignição · Classificação inicial · Top 7%" num piloto que já estava na Combustão).
- A divisão e o Top X% só mudam na atualização diária (4 h de Brasília); o PI e a posição no ranking mudam na hora.

### 30.3 Ranking
- Entra quem tem **pelo menos 1 competitiva** (`ranking_minimo_corridas` = 1) e correu uma competitiva nos **últimos 30 dias** (`janela_ranking_dias` = 30). DNS não conta como atividade.
- Quem está nas 8 primeiras competitivas aparece com o selo **"Provisório"** (o K 64 continua). *(06/10: com os pontos de 25 a 0 o selo não aparece; seção 31.1.)*
- Embaixo da lista, separados e sem posição numerada (recolhidos): **"Inativos"** (correram, mas não nos últimos 30 dias) e **"Ainda sem corrida"** (nunca correram; ficam com o PI inicial).
- No topo: **"Turno N · fecha em DD/MM (faltam X dias)"**.
- Cada linha mostra a divisão e o **"Top X%"** do último fechamento.
- Fora do ranking, a barra "Sua posição" diz "Corra uma competitiva para entrar no ranking" (nunca correu) ou "Corra uma competitiva para voltar ao ranking" (inativo).

### 30.4 Turnos de 30 dias
- Parâmetro `turno_dias` = 30. Tabela `turno` (número, início, fim, fechado_em). O **turno 1 começa na implantação** em produção.
- **Durante o turno a divisão de cada piloto não muda**: as corridas mexem só no PI (nem quem vira estabelecido ganha divisão na hora). *(11/10: a divisão passou a ser atualizada todo dia; seção 30.13.)*
- O relógio (`tick`, a cada minuto) fecha o turno quando passa do fim, numa transação só: fecha o turno → classifica por decil → grava `turno_classificacao` → reinício suave → abre o turno novo → avisa.
- O fechamento **espera a fila do PI esvaziar** (corrida publicada ainda sem PI): tenta de novo no minuto seguinte.
- O turno novo começa no fim do anterior (sem atraso acumulado); se o relógio ficou parado mais de um turno, recomeça na hora.
- **Transição:** até o primeiro fechamento todos mantêm a divisão que tinham em 05/10 (quase todos na Chama). Não há reinício na abertura do turno 1.
- **Classificação inicial (06/10, pedido do Vitor; substitui o item acima):** o ranking de 06/10 já foi dividido por decil com o PI daquele dia (pontos de 25 a 0), gravado como **turno 0** (de 02/10 ao início do turno 1), **sem reinício do PI**. Quem estava fora do ranking ficou sem divisão. Os 29 classificados receberam o aviso "Divisões por decil: você subiu para a Ignição (Top 4%). Ela vale até o fechamento do turno 1, em 04/11." No perfil, o selo aparece como "Classificação inicial".

### 30.5 Fechamento: divisões por decil
- Entra quem está no ranking no momento do fechamento (30.3), ordenado por PI. Desempate, nesta ordem:
  1. mais competitivas no turno;
  2. melhor resultado médio no turno: média de posição dividida pelos participantes (menor é melhor; DNF e DSQ contam como último; DNS não entra);
  3. quem chegou primeiro àquele PI (hora da última mudança de PI).
- Fatias (parâmetros, em %): **top 10% Ignição** · **próximos 20% Combustão** · **próximos 30% Chama** · **últimos 40% Faísca**.
- Cortes arredondados para o mais próximo (metade para cima). Com **4 ou mais** no ranking, cada divisão tem ao menos 1 piloto. Exemplos: 10 → 1/2/3/4; 29 → 3/6/8/12; 4 → 1/1/1/1. Com 1 a 3 vale o arredondamento: 1 → Chama; 2 → Combustão e Faísca; 3 → Combustão, Chama e Faísca.
- **Quem está fora do ranking no fechamento fica sem divisão** até entrar no ranking e passar por um fechamento (inclusive quem nunca correu e tinha a Chama dos fundadores).
- Provisório no ranking também recebe divisão.
- "Top X%" = posição dividida pelo total, em %, arredondado para cima (o 1º de 29 é "Top 4%"). Decil = o mesmo em 10 faixas.
- Histórico em `turno_classificacao`: turno, piloto, posição, total, PI no fechamento, PI depois do reinício, decil, percentual, divisão anterior, divisão nova, corridas no turno e resultado médio.

### 30.6 Reinício suave do PI
- Logo depois do fechamento, o PI de todo piloto **com pelo menos 1 competitiva** (inclusive inativos) se aproxima do PI inicial, mantendo a ordem:
  ```
  PI_novo = pi_inicial + turno_compressao × (PI_atual − pi_inicial)
  ```
  Com 1300 e `turno_compressao` = 0,5: 1700 → 1500; 1500 → 1400; 1350 → 1325; 1300 → 1300; 1250 → 1275 (abaixo de 1300 também se aproxima).
- `turno_compressao` = 1 desliga o reinício; 0 leva todos ao PI inicial.
- **Não zera**: corridas competitivas (provisório/estabelecido continua), faltas e histórico. A divisão não muda no reinício (fica a do fechamento por decil, o turno inteiro).
- Cada ajuste vai para o `historico_pi` como **"Reinício do turno N"** e aparece no histórico e no gráfico do perfil (linha tracejada).

### 30.7 Avisos
- Para cada piloto classificado, um aviso (e push), por exemplo: "Turno 3 fechado: você subiu para a Ignição (Top 10%). Turno 4 começou: seu PI foi de 1700 para 1500 (todos se aproximam do meio, a ordem se mantém)." Variações: "entrou na", "subiu para a", "ficou na", "desceu para a".
- Quem ficou fora do ranking e perdeu a divisão ou teve o PI ajustado também recebe aviso ("ficou fora do ranking (sem competitiva nos últimos 30 dias) e saiu da Chama").
- No sininho, os avisos de turno levam à página do ranking.

### 30.8 Modelo antigo guardado (`modo_divisao`)
- `modo_divisao` = **1** (hoje): divisão por decil no fechamento do turno.
- `modo_divisao` = **0**: divisão por faixa de PI com margem, recalculada a cada corrida (seções 10.6, 12 e 13, como até 05/10); ranking só com estabelecidos; o turno não fecha. Os parâmetros `limite_chama`, `limite_combustao`, `limite_ignicao` e `margem_descida` ficam na tabela, sem efeito no modo 1. Para voltar de vez ao antigo, trocar também `pi_inicial` (1500) e `janela_ranking_dias` (60).
- O código antigo (`divisaoPorFaixa`, `divisaoComMargem`) continua em `pi.ts` e nos testes, rodando no modo 0.

### 30.9 Correção de resultado atravessando um reinício
- Ajustes de PI fora de corrida (reinício do turno e o PI inicial 1300 da implantação) ficam na fila do PI logo **depois da última corrida processada** antes deles (`pi_evento.apos_ordem`).
- Na correção (10.7), os ajustes depois da corrida corrigida são desfeitos junto e **reaplicados na mesma posição**, com os valores do dia (PI inicial e compressão guardados no ajuste). O aviso "Seu PI foi recalculado" sai para quem mudou.
- **A classificação de um turno já fechado não é refeita** (divisão e Top X% ficam como saíram).
- No modo 1, desfazer uma corrida não mexe na divisão.

### 30.10 Parâmetros
| Parâmetro | Valor |
|---|---|
| `pi_inicial` | 1300 (1500 até 05/10); desde 12/10 é só o centro do reinício suave |
| `pi_entrada` | 1200 (desde 12/10): conta nova e quem nunca correu |
| `janela_ranking_dias` | 30 (60 até 05/10) |
| `ranking_minimo_corridas` | 1 |
| `modo_divisao` | 1 |
| `turno_dias` | 30 |
| `turno_compressao` | 0,5 |
| `turno_fatia_ignicao` / `_combustao` / `_chama` / `_faisca` | 10 / 20 / 30 / 40 (%) |
| `divisao_diaria` | 1 (desde 11/10; 0 = divisão só no fechamento) |
| `divisao_diaria_hora` | 4 (Brasília) |

### 30.11 Implementação
- Migration `20261005070000_pi_turnos_decis.sql`: parâmetros; sai a regra "provisório = sem divisão" de `piloto`; tabelas `turno`, `turno_classificacao` e `pi_evento`; `historico_pi` ganha `id` e `evento_id` (`corrida_id` e `status` ficam nulos nas linhas de ajuste); funções `piloto_no_ranking`, `divisao_por_decil`, `pi_aplicar_evento`, `pi_aplicar_eventos_pendentes`, `turno_fechar` e `turno_tick` (chamada pelo `tick`); `pi_desfazer_desde`, `pi_finalizar_reprocessamento`, `pi_proxima_corrida` e `pi_aplicar` passam a tratar os ajustes e o modo; visão `ranking` com `status_pi`, `corridas_competitivas`, `percentual` e `turno_numero`; turno 1 e PI inicial 1300 na transição.
- `supabase/functions/_shared/pi.ts`: `modoDivisao` nos parâmetros (sem o parâmetro no banco, vale o modelo antigo), `reinicioSuave`, `cortesDecil`, `divisaoPorPosicao`, `divisoesPorDecil`. O fechamento e o reinício rodam no banco (SQL), com a mesma conta, testados com os mesmos casos (`tests/pi.test.ts` e `supabase/tests/turno_decil.sql`, "OK: turno passou"). A Edge Function `processar-pi` precisa ser publicada de novo para usar o `pi.ts` novo; até lá, o banco ignora a divisão que ela mandar no modo 1.
- Site: Ranking (turno, Provisório, Top X%, Inativos, Ainda sem corrida), Perfil (selos dos turnos, reinício no gráfico e nas últimas corridas); no sininho, os avisos de turno abrem o ranking.

### 30.12 Decisões tomadas na implementação (revisar)
- **Fora do ranking no fechamento perde a divisão**, inclusive os fundadores que nunca correram (perdem a Chama no primeiro fechamento).
- **"Top X%" é a posição individual** (1º de 29 = Top 4%), não a fatia da divisão.
- **Avisos também para quem ficou fora do ranking** (perdeu divisão ou teve PI ajustado) e um aviso único na implantação para quem foi para 1300.
- Desempate c pela hora da última mudança de PI (`pi_atualizado_em`); empate total, pela ordem do id.
- "Corridas no turno" = competitivas com PI completo publicadas desde o fechamento anterior (pela ordem da fila do PI).
- Piloto com conta excluída (anonimizado) entra no reinício, sem aviso, e fica fora da classificação.
- Listas "Inativos" e "Ainda sem corrida" recolhidas e só sem filtro.
- **Aviso para quem está sem divisão (06/10, pedido do Vitor):** os pilotos fora do ranking receberam "Você ainda está sem divisão. As divisões (…) são para quem está no ranking: pelo menos 1 competitiva nos últimos 30 dias. Corra uma competitiva e ganhe a sua no fechamento do turno 1, em 04/11." (mesma migration da 32.3).
- Classificação inicial (06/10): sem aviso para quem ficou fora do ranking e perdeu a Chama (já tinham recebido o aviso do PI inicial 1300).

### 30.13 Divisões atualizadas todo dia (pedido do Vitor em 11/10; cálculo do PI 4.2)
O PI andava a cada corrida e a divisão ficava parada até o fechamento do turno. Desde 11/10 a divisão **acompanha o PI**:
- **Uma vez por dia**, na hora do parâmetro `divisao_diaria_hora` (4 h, Brasília), o relógio (`tick`) refaz a classificação de quem está no ranking, com o PI do momento e **a mesma conta do fechamento** (fatias 10/20/30/40%, desempates e "Top X%" da seção 30.5; "corridas no turno" = as do turno aberto).
- **Espera a fila do PI esvaziar** (corrida publicada sem PI ou ajuste pendente): tenta de novo no minuto seguinte. Roda uma vez por dia; o fechamento do turno vale como a atualização daquele dia.
- **Aviso só para quem mudou de divisão**: "Divisões atualizadas: você subiu para a Combustão (Top 12%)." (ou "desceu para a", "entrou na"). Quem saiu do ranking fica sem divisão e recebe "Divisões atualizadas: você ficou fora do ranking (sem competitiva nos últimos 30 dias) e saiu da Chama. Corra uma competitiva para voltar ao ranking e ganhar divisão.". Os avisos abrem o ranking.
- **Quem entra no ranking** (primeira competitiva, ou voltou a correr) ganha divisão na atualização seguinte, sem esperar o fechamento.
- O "Top X%" do ranking e da tela Início passa a ser o da última atualização (coluna `piloto.divisao_percentual`), não o do último fechamento.
- **O turno não muda:** no fechamento continua a classificação gravada em `turno_classificacao` (o selo do perfil, "Ignição · Turno 3 · Top 10%") e o reinício suave do PI. O PI não é tocado pela atualização diária.
- Parâmetros: `divisao_diaria` = 1 (0 volta à divisão só no fechamento) e `divisao_diaria_hora` = 4. Só vale com `modo_divisao` = 1.
- Implementação: migration `20261011000000_divisao_diaria.sql` (`ranking_ordem`, `divisao_atualizar` chamada por `turno_tick`, `turno.divisoes_em`, `piloto.divisao_percentual`, visão `ranking`); teste em `supabase/tests/turno_decil.sql`. A Edge Function e o `pi.ts` não mudam.
- **Decisões tomadas na implementação (revisar):** hora 4 h da manhã; aviso (com push) a cada mudança de divisão, mesmo para quem oscila na fronteira entre duas; a primeira atualização rodou em 11/10 às 12:08 (39 no ranking → 4 / 8 / 11 / 16; 24 avisos).

### 30.14 Compressão extra no começo do Turno 2 (pedido do Vitor em 05/11; cálculo do PI 5.1)
Depois do reinício suave do Turno 2 (0,5), a distância entre o topo e a base do ranking ainda era de ~597 PI (1724 → 1128). O Vitor pediu para diminuir a distância sem mudar ninguém de classificação.
- **Uma vez só**, em 05/11, antes da primeira competitiva publicada no Turno 2: `PI = 1300 + 0,7 × (PI − 1300)` (`pi_inicial` como centro), para **quem já correu uma competitiva**. Linear: a ordem entre quem já correu não muda e, como as divisões saem por decil, ninguém muda de divisão (continuaram 9 / 17 / 26 / 34).
- Resultado: topo 1724 → 1597, base do ranking 1128 → 1180; distância de 597 para 418. Pilotos ajustados.
- **Quem nunca correu não muda** (fica no PI de entrada) e entra pela fase de avaliação (seção 68). Três pilotos da Faísca passaram alguns que nunca fizeram competitiva (1150 e 1175, só com DNS), que estão fora do ranking: nenhum efeito no ranking nem nas divisões.
- **Não muda** a conta das corridas, o reinício dos próximos turnos (`turno_compressao` continua 0,5) nem a Maior progressão (conta posições). Sem aviso aos pilotos (só quando o Vitor liberar).
- Implementação: evento do PI tipo `compressao` (`pi_evento.compressao` = 0,7, depois da última corrida da fila), aplicado por `pi_aplicar_evento` como o reinício e **reaplicado se uma correção reprocessar a fila**; no perfil, "Ajuste do PI" no histórico. Migrations `20261105110000_compressao_pi.sql` e `20261105120000_calculo_pi_5_1.sql` (`versao_calculo_pi` = 5.1). Backup antes; ensaio com `turno_decil.sql` passou.

---

## 31. PI: pontos de 25 a 0 por posição (decidido com o Vitor em 05/10; implementado em 05/10, v1.14.0)

Substitui, a partir de 05/10/2026, o cálculo das seções 10.2 a 10.5 (Elo em pares) e as penalidades de DNF e DSQ (seção 9). O texto antigo continua lá como **"Modelo Elo (`modo_pontos` = 0)"**, que valeu até 05/10; os exemplos da seção 11 seguem como casos de teste desse modelo. Turnos, decis, reinício suave e ranking continuam como na seção 30.

### 31.1 Pontos da corrida
- Entre os **N pilotos que correram** (FIN, DNF e DSQ), o 1º leva **25** e o último **0**, proporcionalmente à posição:
  ```
  pontos = 25 × (N − posição) ÷ (N − 1)
  ```
- Ordem: quem terminou (pela posição) → DNF → DSQ. **DNFs empatam entre si** e dividem a média das posições que ocupam; o mesmo para os DSQs.
- **Ninguém que correu perde pontos**: DNF e DSQ não têm desconto.
- O PI de cada um não entra na conta (não há confrontos nem K). O status provisório continua no banco (conta as 8 primeiras competitivas), mas **não aparece no site** com `modo_pontos` = 1 (pedido do Vitor em 06/10): sem selo "Provisório" no ranking, perfil, lobby e início, sem a barra de 8 corridas. Volta sozinho se o Elo voltar (`modo_pontos` = 0).
- PI com 2 casas decimais; exibido arredondado.

### 31.2 Quem não correu e quem correu fora da lista
- **DNS** (estava na lista do lobby e não correu, pelas regras da seção 9): **−25** e uma falta. Vale também na competitiva que virou amistosa por ter menos de 6 pilotos (menos a que já largou com menos de 6 no grid, seção 5.10).
- **Correu sem estar na lista do lobby**: fica com **0**, como já era: não ganha nem perde. Isso inclui o DNS cujo nome aparece no print (lido fora da lista do lobby, `corrida.fora_do_lobby`): ele fica com 0 e sem falta.

### 31.3 Exemplos (casos de teste)

**31.1 Nove terminaram, todos com 1300:** 1º +25 · 2º +21,88 · 3º +18,75 · 4º +15,63 · 5º +12,5 · 6º +9,38 · 7º +6,25 · 8º +3,13 · 9º 0.

**31.2 Com DNF, DSQ e DNS (7 correram):**
| Chegada | Piloto | Posição na conta | Pontos |
|---|---|---|---|
| 1º FIN | A | 1 | +25 |
| 2º FIN | B | 2 | +20,83 |
| 3º FIN | C | 3 | +16,67 |
| 4º FIN | D | 4 | +12,5 |
| DNF | E | 5 e 6 (média 5,5) | +6,25 |
| DNF | F | 5 e 6 (média 5,5) | +6,25 |
| DSQ | G | 7 | 0 |
| DNS | H | — | −25 |

### 31.4 Transição: as competitivas já feitas recalculadas
- As 4 competitivas publicadas até 05/10 (SPA Super Formula 2023, FORMULA S23, Lobby Exemplo - Suzuka 12 Voltas, Endurance Nurburgring 24H) são **recalculadas do zero, todos partindo do PI inicial 1300**.
- Cada piloto que teve o PI mudado recebe um aviso: "O cálculo do PI mudou: cada competitiva vale de 25 pontos (1º) a 0 (último)… seu PI foi de X para Y."

### 31.5 Parâmetros
| Parâmetro | Valor |
|---|---|
| `modo_pontos` | 1 (0 = Elo da seção 10) |
| `pontos_maximo` | 25 |
| `pontos_dns` | −25 |

`k_provisorio`, `k_estabelecido`, `peso_estabelecido_vs_provisorio`, `penalidade_dnf`, `penalidade_dsq` e `penalidade_dns` ficam na tabela, sem efeito no modo 1.

### 31.6 Implementação
- `supabase/functions/_shared/pi.ts`: `modoPontos`, `pontosMaximo` e `pontosDns` nos parâmetros (sem eles no banco, vale o Elo); `pontosPorPosicao`; `calcularCorrida` usa os pontos no modo 1; `correuForaDaLista` no participante. Testes em `tests/pi.test.ts`.
- Migration `20261005080000_pi_pontos_25_a_0.sql`: parâmetros; `pi_proxima_corrida` manda `correu_fora_da_lista` (DNS cujo PSN ou nome no GT7 aparece em `fora_do_lobby`, sem diferenciar maiúsculas); `pi_reprocessamento.motivo` e o texto do aviso; transição (desfaz o PI de todas as corridas, move o PI inicial 1300 para antes da primeira e deixa a fila para a Edge Function refazer).
- **A Edge Function `processar-pi` precisa ser publicada antes do `db push`**: é ela que refaz as corridas com o `pi.ts` novo (o vigia a chama em até 1 minuto).
- A tela de enviar resultado mostra a prévia com os pontos (inclusive o 0 de quem aparece no print fora da lista).
- Simulação com os dados reais: `scripts/simular-pontos.ts`.

### 31.7 Decisões tomadas na implementação (revisar)
- **Recálculo partindo de 1300 para todos** (e não do PI de 1500 que os pilotos tinham antes das corridas).
- **DNFs e DSQs empatados dividem a média das posições** (como o empate do modelo antigo); o DSQ, por ficar atrás de todos, tende a 0.
- **Os pontos não dependem do PI** de quem correu junto (a regra pedida é só pela posição).
- **DNS vale −25 também na competitiva que virou amistosa** (menos de 6 pilotos), como o DNS já valia antes. Desde 15/10 (cálculo 4.6, seção 5.10), a que já larga com menos de 6 no grid vira amistosa na largada e não tem DNS.
- O DNS que aparece no print fica com 0 **e sem falta**.

---

## 32. PI: DNF e DSQ −15 (decidido com o Vitor em 06/10; cálculo 4.0, v1.16.0)

Ajusta a seção 31 a partir de 06/10/2026. O texto da 31 continua valendo como **cálculo 3.x (`modo_pontos` = 1)**.

### 32.1 Regra
- Os pontos de **25 (1º) a 0 (último)** são divididos **só entre quem terminou (FIN)**: `pontos = 25 × (N − posição) ÷ (N − 1)`, com N = quantos terminaram.
- **DNF** (largou e não terminou) e **DSQ** (desclassificado): **−15** cada, fora da tabela de pontos. Contam como corrida (largaram) para o ranking, o mínimo de 6 e o desempate do turno.
- **DNS**: −25 (igual). **Correu fora da lista do lobby**: 0 (igual).
- Quem termina nunca perde pontos.

### 32.2 Exemplo (caso de teste)
5 terminaram, 2 DNF, 1 DSQ, 1 DNS: 1º +25 · 2º +18,75 · 3º +12,5 · 4º +6,25 · 5º 0 · DNF −15 · DNF −15 · DSQ −15 · DNS −25.

### 32.3 Transição
- Vale para as corridas processadas a partir de 06/10 (migration `20261006030000_dnf_dsq_menos_15.sql`). As competitivas já publicadas ficaram de início com a regra 3.x; a única com DNF é a FORMULA S23 (Gato4c4l_sp e ZETA-KORAL levaram +1,56 cada pela regra 3.x).
- **FORMULA S23 recalculada com a 4.0 (06/10, pedido do Vitor;** migration `20261006050000_recalcular_s23_calculo_4.sql`): a corrida e as seguintes voltaram para a fila e foram refeitas. Os DNF Gato4c4l_sp e ZETA-KORAL foram de +1,56 para −15; do 2º ao 7º, cada um ganhou um pouco menos, porque os 25 a 0 passaram a ser divididos entre 7 e não entre 9. Os 8 pilotos com PI alterado receberam aviso com o antes e o depois.
- **Classificação inicial refeita** com o PI novo (turno 0, mesmas regras da 30.4; a `divisao_anterior` de antes do turno 0 é mantida). Mudaram: CarlosBraga Combustão → Ignição; QKLM42 e tiagomoura7 Chama → Combustão; ZETA-KORAL Ignição → Chama; bianco1983 Combustão → Chama. Quem mudou recebeu aviso.
- Uma correção de resultado de uma corrida antiga refaz o cálculo com a regra em vigor (4.0).

### 32.4 Parâmetros
| Parâmetro | Valor |
|---|---|
| `modo_pontos` | 2 (1 = cálculo 3.x; 0 = Elo) |
| `pontos_dnf` / `pontos_dsq` | −15 / −15 |
| `versao_calculo_pi` | 4.0 |

### 32.5 Implementação
- `pi.ts`: `modoPontos` 2, `pontosDnf`, `pontosDsq`; no modo 2, `calcularPontos` põe na tabela só os FIN. Testes em `tests/pi.test.ts` (exemplo 32.2).
- A Edge Function `processar-pi` foi publicada antes do `db push` (sem o parâmetro novo, ela segue a regra anterior).
- Guia do PI (HTML e PDF no Storage) atualizado; capa com "Cálculo do PI v4.0".
- O selo "Provisório" continua escondido (só aparece com `modo_pontos` = 0).

---

## 33. Pagamento dos planos (decidido com o Vitor em 06/10; v1.18.0)

Planos, preços e regras de assinatura em documento interno; o que o plano dá, na seção 29. Esta seção diz como o pagamento funciona.

### 33.1 Formas de pagamento
- **Mensal:** **cartão de crédito**, com renovação automática (Assinaturas do Mercado Pago), ou **Pix** (pagamento único, vale 1 mês, não renova sozinho; desde 06/10, v1.19.0).
- **Anual:** **cartão** (assinatura que renova a cada 12 meses) ou **Pix** (pagamento único, vale 12 meses, não renova sozinho).
- Sem Pix Automático.
- Conta do Mercado Pago com CPF (sem CNPJ).

### 33.2 Regras
- O plano vale até a **próxima cobrança** (cartão) ou por **12 meses** (Pix), com uma tolerância de `pagamento_tolerancia_horas` (6 h) para o aviso do Mercado Pago chegar. Não é carência: venceu sem pagar, volta a Piloto.
- **Cancelar a renovação** (cartão, pela tela Planos): o plano continua até o fim do período pago, sem reembolso proporcional (termos de uso, capítulo 9).
- **Pix de novo** no mesmo plano soma o período pago (1 ou 12 meses) ao que ainda falta.
- **Estorno** de um Pix pago: o plano deixa de valer na hora.
- **Dois pagamentos em vigor:** vale o maior plano. Quando o maior vence, cai para o que ainda vale.
- **Plano dado pelo administrador sem vencimento** (ex.: líderes de antes da cobrança): o pagamento só o troca por um plano maior; o relógio não mexe nele.
- **Líder do Paddock pago que vence:** sai o papel de líder e o paddock fica **suspenso** (seção 18.3), com os lobbies futuros cancelados. Pagar de novo não reativa sozinho (o administrador reativa).
- **Lembrete de vencimento** (sininho e push) para todo plano que não renova sozinho (Pix pago, ou cartão com a renovação cancelada ou pausada), uma vez: mensal `pagamento_lembrete_dias_mensal` (3) dias antes, anual `pagamento_lembrete_dias` (7). Não avisa se outro pagamento já continua depois dele.
- **Faixa na tela** (v1.19.0): "Seu plano X vence em N dias (DD/MM). Renovar" no topo de todas as telas (menos a de Planos), a `pagamento_faixa_dias` (7) dias do fim, para plano que não renova sozinho; o ✕ esconde até o dia seguinte.
- Avisos (sininho e push, abrem a tela Planos): plano ativado, renovação cancelada, plano terminou/venceu, lembrete do Pix.

### 33.3 Tela Planos (`/planos`, em Configurações → Planos)
- "Seu plano" (com "Renova em DD/MM no cartão", "Vale até DD/MM" ou "Concedido pela administração") e "Cancelar renovação" (segundo toque).
- Abas Mensal (cartão ou Pix) · Anual (1 mês grátis); cartões Plus, Elite e Líder com preço, destaques e botões "Assinar no cartão" e "Pagar 1 mês com Pix" / "Pagar 12 meses com Pix".
- Cartão: antes, a janela "Renovação automática no cartão" mostra o valor, o período (todo mês / a cada 12 meses), como cancelar e que o pagamento é no Mercado Pago ("Voltar" ou "Continuar para o pagamento"; v1.19.1); depois abre a página do Mercado Pago; na volta (`/planos?preapproval_id=…`), o site confirma a assinatura.
- Pix: QR e copia e cola na própria tela (vale 24 h); a tela confere a cada 5 s e mostra "Pix recebido" quando cair.
- Histórico das assinaturas e pagamentos.
- Liberada pelo parâmetro `modulo_pagamento` (0 = só administrador, para testar; 1 = todos). As cotas da seção 29 seguem no `modulo_planos`.

### 33.4 Implementação
- Migration `20261007000000_pagamentos.sql`: parâmetros; tabelas `plano_preco` (preços, o site lê), `mp_plano` (planos criados no Mercado Pago, por ambiente) e `assinatura` (uma linha por assinatura no cartão ou Pix; o piloto vê as suas); `plano_recalcular`, `assinatura_atualizar` (só a chave de serviço), `paddock_suspender_por_plano`, `pode_pagar` e o relógio `vigiar_planos()` a cada 10 min (pg_cron).
- Edge Function `pagamentos` (o site chama, com login): `assinar`, `pix`, `confirmar`, `atualizar`, `cancelar`. Edge Function `mp-webhook` (o Mercado Pago chama, sem login; `verify_jwt = false` em `supabase/config.toml`): tópicos de assinatura, cobrança de assinatura e pagamento. As duas usam `supabase/functions/_mercadopago/mercadopago.ts` e **sempre buscam o estado na API** do Mercado Pago (o aviso só diz o que mudou).
- Ligação da assinatura ao piloto: o site grava um pedido "pendente" antes de abrir o Mercado Pago; a volta com `preapproval_id` liga ao piloto logado; se a volta não acontecer, o webhook liga quando há um único pedido pendente daquele plano nas últimas 24 h. Pedido pendente com mais de 2 dias expira.
- Migration `20261007010000_pix_mensal_lembrete.sql` (v1.19.0): parâmetros `pagamento_lembrete_dias_mensal` e `pagamento_faixa_dias`; `vigiar_planos` com o lembrete novo. Faixa em `src/componentes/AvisoVencimento.tsx`.
- Teste: `supabase/tests/pagamentos.sql` ("OK: pagamentos passou").

### 33.5 Decisões tomadas na implementação (revisar)
- Tolerância de 6 h depois da data da cobrança antes de o plano vencer (para o aviso chegar).
- O cartão anual é uma assinatura que renova a cada 12 meses (não pagamento único).
- O plano criado no Mercado Pago aceita só cartão de crédito.
- Os destaques de cada plano na tela são um resumo da documento interno.

---

### 33.6 Testes reais e correções (15/10; v1.69.0)
- **Conta de produção:** a do Mercado Pago do titular do projeto. Aplicação com Assinaturas e a **API de Pagamentos** (não a de Ordens); webhook com **Pagamentos (legacy)** e **Planos e assinaturas**. Na fatura do cartão aparece **"MP *RACINGIGNITIO"** (nome configurado na conta; a API de assinaturas ignora `statement_descriptor`). No Pix aparece o nome do titular (só muda com CNPJ).
- **Um pedido em aberto por piloto** (pedido do Vitor, 15/10: "não podemos ter vários pedidos em aberto"): pedir de novo o mesmo plano, período e meio **retoma** o pedido (o mesmo link do cartão ou o mesmo QR do Pix); outro plano ou meio só depois de **concluir ou cancelar**. Na tela Planos, o bloco **"Pedido em aberto"** traz "Ver o Pix" / "Continuar no Mercado Pago" e **"Cancelar pedido"** (o Pix é cancelado também no Mercado Pago); os botões dos planos ficam travados enquanto houver pedido. Pedido com mais de 24 h vence sozinho. O banco garante com o índice `assinatura_um_pedido`.
- **Pagou depois de cancelar:** se o piloto concluir no Mercado Pago um cartão cujo pedido cancelou na tela (em até 24 h), o aviso ainda liga a assinatura a esse pedido.
- **Estorno e contestação da cobrança do cartão:** a cobrança da assinatura não traz o id da assinatura; ela é achada pela busca das cobranças (`/authorized_payments/search?payment_id=…`). Estorno (`refunded`) ou contestação (`charged_back`) **cancela a renovação** no Mercado Pago e **encerra o plano na hora** (assinatura "expirada"), como no Pix.
- **Implementação:** Edge Functions `pagamentos` (ações `cancelar_pedido`, retomada em `assinar` e `pix`) e `_mercadopago/mercadopago.ts` (`assinaturaDaCobranca`, `encerrarPorEstorno`, ligação ao pedido); migration `20261015080000_um_pedido_por_piloto.sql` (limpa os pedidos duplicados e cria o índice); `src/paginas/Planos.tsx`. Teste `supabase/tests/pagamentos.sql` com o caso do segundo pedido barrado.
- **Tela Planos revista (15/10, v1.70.0):** quadro do plano **Piloto (grátis)** antes dos pagos; a lista de cada plano completa (cotas, incidentes, lobbies salvos, histórico, Comparar, carta, foto sem fundo, prioridade; a linha do incidente só aparece com o incidente liberado); e o caminho do **arrependimento** (7 dias, pelo e-mail ignitionracing769@gmail.com com o ID da PSN; reembolso integral e o plano termina na hora) na janela do cartão e no rodapé. Termos de uso **1.1**: capítulo 9 corrigido (no Pix não renova sozinho; como pedir o arrependimento). O parâmetro `termos_versao` continua 1.0 até abrir a cobrança.
- **Lista de cada plano pelos parâmetros** (pedido do Vitor, 15/10; v1.71.0): a tela Planos monta o que cada plano traz a partir dos parâmetros das cotas (`lobby_*_dia_*`, `contestacao_cota_semana_*`, `incidente_cota_mes_*`, `lobby_salvo_max_*` com o teto, `historico_corridas_*`, `comparar_*`, `paddock_membros_max`, `paddock_moderadores_max`); mudar um parâmetro muda a tela. Parâmetro ausente = sem limite; cota 0 some da lista. Prioridade, foto sem fundo e material da carta seguem a regra do código. `beneficiosDoPlano` em `src/lib/planos.ts` (testes em `tests/beneficiosPlano.test.ts`).
- **Plano Piloto não abre incidente** (decisão do Vitor, 15/10): `incidente_cota_mes_piloto` = 0, mensagem "Abrir incidente é do plano Piloto Plus em diante." (migration `20261015090000_incidente_piloto_sem_cota.sql`); só com `modulo_planos` = 1.
- **Decisões tomadas pelo Claude (revisar):** retomar o cartão não mostra de novo a janela da renovação automática; cancelar o pedido deixa o status "expirada"; o pedido vence em 24 h (igual ao QR do Pix).

### 33.7 Registro permanente dos pagamentos e dossiê (18/10, pedido do Vitor; v1.78.0)
- **Por quê:** a conferência das vendas (18/10) mostrou que o banco guardava só o último estado de cada assinatura, que as cobranças mensais do cartão não ficavam gravadas, que a compra podia sumir com a exclusão da conta e que nada do momento da compra ficava guardado. O Mercado Pago tinha a prova; nós não. Numa contestação no cartão (chargeback), é o vendedor que precisa provar a compra.
- **`pagamento_registro`:** só recebe linhas; um gatilho recusa alterar ou apagar (nem `truncate`). Não depende da conta (sem chave estrangeira; guarda o ID da PSN e o e-mail da hora). Fora da limpeza diária. Só o administrador lê. Eventos:
  - `pedido`: o piloto abriu um pagamento, com **IP, aparelho**, a última versão dos termos e da política aceitas e, no cartão, o **aceite da renovação automática** (o toque em "Continuar para o pagamento");
  - `acao_piloto`: voltou do Mercado Pago, cancelou o pedido ou a renovação (com IP e aparelho);
  - `aviso_mp`: cada aviso do Mercado Pago (webhook);
  - `estado_mp`: o que a API respondeu (pagamento, assinatura ou **cada cobrança do cartão**): status e motivo, valor, estornos, data de aprovação, final do cartão, e-mail e documento do pagador **mascarados** e se o e-mail do pagador é o da conta. Só grava quando muda;
  - `assinatura` (gatilho): cada mudança de status, validade ou id no Mercado Pago, com o antes;
  - `plano` (gatilho): cada mudança do plano do piloto, a prova de que o plano foi entregue.
- **Conta com pagamento não é apagada de vez:** quem tem pedido de pagamento é anonimizado na exclusão (`motivo_para_nao_excluir`), e o banco recusa apagar a assinatura com o piloto (`on delete restrict`). Política de privacidade 1.1, itens 2 e 7.
- **Ligação da assinatura do cartão ao piloto:** pela volta do Mercado Pago, só liga a um pedido do próprio piloto feito antes da assinatura; sem pedido, recusa (ninguém puxa a assinatura de outro pelo `preapproval_id`). Com o parâmetro **`pagamento_cartao_por_pedido`** = 1, cada pedido cria a própria assinatura no Mercado Pago com o id do pedido (`external_reference`) e o **e-mail da conta do Mercado Pago de quem paga**, e é ligada por ele; **hoje 0** (link do plano, como antes): no teste real de 18/10 funcionou, mas o piloto precisa pagar logado no Mercado Pago com o e-mail informado, e o Vitor preferiu o link do plano, que aceita qualquer conta. O Mercado Pago só deixa pagar essa assinatura logado na conta com o mesmo e-mail (teste de 18/10: com o e-mail do site, recusou), por isso a janela da renovação automática pede o e-mail do Mercado Pago, já preenchido com o da conta; o pedido grava esse e-mail mascarado e se é igual ao da conta. Retomar o pedido abre a janela de novo: com o mesmo e-mail, o mesmo link; com outro, a assinatura antiga é cancelada no Mercado Pago e nasce outra. A função `pagamentos` lê os parâmetros com a chave de serviço (`grant select` desde 18/10).
- **Dossiê:** `npm run comprovante -- <ID da PSN ou e-mail>` (`scripts/comprovante.mjs`) grava em `registros/comprovantes/` (fora do git) a conta, os aceites, os pedidos, a **conferência na hora com o Mercado Pago**, a linha do tempo do registro e o uso do plano depois de pago. É o anexo da resposta a uma contestação no painel do Mercado Pago.
- **Implementação:** migration `20261018020000_pagamento_registro.sql` (tabela, `pagamento_registrar`, gatilhos `assinatura_registrar` e `plano_registrar`, `motivo_para_nao_excluir`; as linhas que já existiam entraram como ponto de partida). Edge Functions `pagamentos`, `mp-webhook` e `_mercadopago/mercadopago.ts` (`registrar`, resumos; máscaras em `_mercadopago/mascara.ts`, testadas em `tests/mascara.test.ts`). Site: `Planos.tsx` manda `aceite_renovacao`. Teste `supabase/tests/pagamento_registro.sql` ("OK: registro de pagamentos passou").
- **Limpeza (18/10):** dos 11 pedidos gravados nos testes, ficaram os 2 que deram certo (Pix `184292055372` e cartão `8f54f2e0…`, pagos e estornados em 15/10).
- **Decisões tomadas pelo Claude (revisar):** e-mail e documento do pagador mascarados (o completo fica no Mercado Pago); o IP vem do cabeçalho da hospedagem; o estado lido só é gravado quando muda; o registro de falha nunca derruba o pagamento (vai para o log da função).

### 33.8 Tela Assinaturas (29/10, pedido do Vitor; v2.19.0)
- `/admin/assinaturas` (só o administrador; item "Assinaturas" na Administração do Início e das Configurações): lê a tabela `assinatura` (só `ambiente` = `producao`), sem mudar o banco.
- No topo, quantos pagantes e quanto entra por mês (o anual conta ÷ 12). Abas: **Pagas** (status `ativa`, `paga`, `pausada` ou `cancelada` com `valido_ate` no futuro: plano, mensal ou anual, cartão ou Pix, valor, quando assinou, **até quando vale** e se renova sozinho, avisa antes de vencer ou não renova), **Pendentes** (`pendente`: começou e não pagou; some quem já tem outra paga valendo), **Encerradas** (recusadas, expiradas ou vencidas) e **Todas**. Código em `src/paginas/AdminAssinaturas.tsx`.


### 33.9 Carrossel "Compare os planos" (03/11, pedido do Vitor; v2.32.0)
- Na tela Planos, depois da escolha Mensal/Anual e antes dos cartões: um carrossel em que **cada página compara um assunto entre os cinco planos**, lado a lado (Piloto, Plus, Elite, Líder, Líder+), com o preço do período escolhido no topo de cada coluna (com o desconto do apoio ao paddock, ou "Grátis").
- Páginas: **Criar lobbies** (amistosa pública, competitiva, corrida em dupla, multiclasse, lobby estruturado, lobbies salvos), **Resultado e conduta** (contestar, abrir incidente, só com o incidente liberado, prioridade com o comissário), **Paddock** (lobby privado no paddock, o seu próprio paddock, apoiadores, lobby exclusivo, campeonato) e **Perfil e carta** (material da carta, foto sem fundo, Comparar, histórico).
- Os números saem dos mesmos parâmetros das cotas da lista de cada cartão (ausente = "∞"); ✓ incluído, — não tem. A coluna do plano de quem vê fica em destaque; tocar no nome de um plano desce até o cartão dele.
- Desliza com o dedo (scroll-snap); pontos e setas embaixo também trocam a página. Regras em `comparacaoDosPlanos` (`src/lib/planos.ts`, testes em `tests/compararPlanos.test.ts`); tela em `src/componentes/CarrosselPlanos.tsx`.

## 34. Redesenho da tela Criar lobby / Editar lobby (desenhado com o Vitor em 06/10; v1.20.0)

> Esboço: `docs/prototipo/criar-lobby-tela.html` (mesmo conteúdo do artefato https://claude.ai/artifact/RyEPPoSusoAc6QPDs7ja2Y), com dados de exemplo e fundos desenhados no lugar das fotos. **Só a tela muda:** as regras (seções 5, 5.7, 18 e 29) e o que vai para `criar_lobby` / `editar_lobby` são os mesmos de antes (mesmos campos e o mesmo formato de `configuracoes`). Mesmos conceitos do ranking (21), do enviar resultado (22), de Minhas corridas (23), de Lobbies (25) e do Personalizar paddock (18.14).

### 34.1 Topo
- "Criar lobby" (ou "Editar lobby", com a frase de antes sobre o aviso a grid e fila).
- **Tipo** em abas estilo placar: "Competitiva" (embaixo: "Vale PI · Gr. + BoP · mín. 6") | "Amistosa" ("Não mexe no PI · livre"). Quem vê a escolha não mudou (sem o módulo PI, só o administrador, com o aviso da competitiva de teste). Na edição, as abas aparecem **travadas**, mostrando o tipo do lobby.
- **Onde** em chips, logo abaixo: "Público" | "🔒 SIGLA · Nome" (um por paddock em que posso criar), com a explicação "Todos veem e entram." / "Todos veem, só membros entram." Só aparece com paddocks disponíveis; o link com `?paddock=` continua escolhendo o paddock. Na edição, travado.

### 34.2 Prévia ao vivo
- Rótulo "Prévia na lista de lobbies" + **o mesmo cartão da tela Lobbies** (seção 25), atualizado enquanto preenche: imagem e traçado da pista, horário e dia, nome, selos (Vale PI, paddock), categoria ou carro, "⚠ Regras extras", região, host e "0/N no grid".
- Sem pista: fundo neutro listrado e "Escolha a pista". Sem nome: "Nome do lobby" apagado.

### 34.3 Etapas em lista
- Um cartão com linhas, **uma aberta por vez**; ao entrar, abre "O básico". Cada linha: marca à esquerda (✓ verde pronta / ! laranja falta algo obrigatório / · opcional), título, subtítulo, resumo à direita e seta.
1. **O básico** (Nome e pista): nome (3 a 60); pista com a lista do app, ainda aceitando digitar (desde a seção 66, escolhida na folha de pistas e traçados, com "Outra pista" para digitar); embaixo, atalhos em chips para as **4 pistas mais usadas nos últimos 30 dias** (sem dados, as primeiras da lista).
2. **Carros:** competitiva, categoria + "BoP: sempre ligado"; amistosa, carro ou marca única (com as marcas), BoP ligado e só carros de rua.
3. **Horário e vagas:** data, início do lobby e início da corrida, com as regras e mensagens de antes (mudar o lobby leva a corrida junto; até 4 h depois; no passado é erro); vagas com botões − / + (2 a 16; na edição, só aumenta, com o aviso de antes). Na edição, o início do lobby aparece só como texto, com "use Adiar".
4. **Corrida** (Duração, paradas e pneus): duração (número + Voltas | Minutos); parada obrigatória em chips (Sem parada, 1 parada… até `paradas_max`; obrigatória na competitiva; tocar de novo desmarca); **pneus numa grade única**, uma linha por grupo (Conforto, Esportivo, Corrida, Terra e neve; na competitiva só Corrida). Cada ficha alterna a cada toque: **fora → pode usar → obrigatório → fora** (neutro / laranja / amarelo, com a legenda). Substitui as duas listas antigas ("permitidos" e "obrigatórios"): obrigatório também conta como permitido. Grava igual: `pneus_permitidos` (todos os marcados, na ordem da lista) e `pneus_obrigatorios` (os amarelos). Mensagens: "Na competitiva, só pneus de Corrida e pelo menos um." e "Intermediário e chuva forte estão sempre liberados."
5. **Especificações da pista** (Opcional · desgaste, combustível, clima e dano): desgaste, combustível, reabastecimento, ultrapassagem, clima e dano, em duas colunas. Rótulos curtos "Reabastecimento" e "Ultrapassagem", com a frase explicando cada um embaixo.
6. **Regras, região e código** (Opcional): regras do host (limites e mensagens de antes), região e código da sala (só na criação, com a explicação de antes).
- Erro de validação **abre a etapa certa e foca o campo**, no lugar da rolagem de antes.

### 34.4 Barra fixa embaixo (acima da navegação)
- "Criar lobby" / "Salvar alterações" em largura total. Travado enquanto faltar algo obrigatório, com "Falta: nome, pista, pneus, paradas" embaixo.
- Pronto: o resumo, por exemplo "Competitiva · 08/10 às 21:00 · 16 vagas".
- Na edição, "Voltar sem salvar" como link discreto acima da barra.

### 34.5 Implementação
- `src/paginas/CriarLobby.tsx` (`FormLobby` refeito; `CriarLobby` e `EditarLobby` como antes). O conteúdo do cartão da tela Lobbies virou `ConteudoCartaoLobby` em `src/paginas/Lobbies.tsx`, usado pela lista (sem mudança visual) e pela prévia. Estilos `.cl-*` em `src/estilo.css`; reaproveita `.rk-abas`, `.lb-*`, `.img-pista`, `.segmentos` e `.barra-acao`.
- Sem mudança no banco nem nas Edge Functions.

### 34.6 Decisões tomadas na implementação (revisar)
- **Botão travado:** fica apagado (`aria-disabled`), mas tocar nele abre a etapa do primeiro item que falta e foca o campo, em vez de não fazer nada.
- "Falta" também lista **horário** e **início da corrida** quando o campo foi apagado.
- A etapa Horário mostra "!" quando o início está no passado ou a corrida passa de 4 h; a etapa Regras mostra "!" quando as regras passam do limite. A etapa Corrida da amistosa fica com "·" enquanto nada for informado.
- **Pistas mais usadas:** contam os lobbies com início nos últimos 30 dias que o piloto consegue ler (inclusive cancelados), reconhecidos pela chave da pista (`chaveDaPista`); faltando, completam com as primeiras da lista.
- Na edição, **Onde** só aparece em lobby de paddock (chip travado com o paddock); lobby público não mostra a linha.
- Na edição, as abas de tipo aparecem sempre (travadas), mesmo com o módulo PI desligado.
- A ficha de pneu obrigatório mostra **"obrig."** (a palavra inteira não cabe a 375 px); a legenda e o leitor de tela dizem "obrigatório usar".
- Prévia: o host é o próprio piloto; editando o lobby de outro (moderador do paddock), o host do lobby. Na edição, a prévia mostra o grid e a fila reais. A prévia é decorativa (escondida do leitor de tela).
- A explicação do paddock no Onde segue a regra de 06/10 (seção 18.7): "Todos veem, só membros entram." (antes: "Só os membros do paddock veem e entram. Eles recebem um aviso do lobby novo.").
- O texto "Competitiva: o tipo não muda" da edição saiu: as abas travadas mostram o tipo.
- Conferido numa prévia local com dados de exemplo no Chrome sem janela, num quadro de 375 px (iPhone SE): criar (competitiva e amistosa), etapas Corrida e Especificações abertas, pneus nos três estados e a edição de um lobby de paddock. As 3 fichas de pneu e as 2 colunas cabem. **Falta conferir no iPhone.**

---

## 35. Corrida em time (decidido com o Vitor em 07 e 08/10; etapa 1 em 08/10)

Lobby **amistoso** ou, desde 24/10, **competitivo** (seção 35.9) em que os pilotos correm em **duplas** (às vezes um trio), formadas pelo Racing Ignition. No GT7 a sala não tem times: a dupla existe só no app (o host pode combinar regras como mesma marca ou mesmo carro). **Na amistosa não vale PI; na competitiva, o PI é individual** (35.9).

Liberação pelo parâmetro `modulo_corrida_time` (0 só o administrador cria, 1 todos). Começou em 0, para o Vitor testar; **liberada para todos (1) em 08/10**.

**Etapas:** a 1 tem os modos **Escolha** e **Aleatório**, o resultado do time e a tela. A 2 traz o modo **Por tempo**, com o print da classificação.

### 35.1 Criação
- Na amistosa e, desde 24/10, na competitiva (35.9), ao criar: **Formato** em chips: "Individual" | "Dupla: escolha" | "Dupla: sorteio" (e, na etapa 2, "Dupla: por tempo").
- **Pelo plano** (desde 23/10, só com `modulo_planos` = 1): do Piloto Plus em diante; o Piloto grátis não cria (`corrida_time_<plano>`, seção 29.2). Não junta com o multiclasse (seção 55).
- O formato **não muda depois de criado**: na edição aparece travado, como o tipo.
- Cartão do lobby, página do lobby e prévia mostram o selo **"Em dupla"**.

### 35.2 Modos de formação
1. **Escolha:** o piloto convida o parceiro pelo nome, entre quem está no grid e ainda não tem par.
   - **Só o grid combina dupla** (08/10, pedido do Vitor; antes a fila também podia): quem está na fila (suplente) não convida, não é convidado e não aceita; vê "Na fila você ainda não combina dupla". Ao subir para o grid, passa a poder. Vale daqui para frente: as duplas já combinadas com alguém da fila continuaram (decisão do Vitor) (migration `20261008040000_dupla_so_grid.sql`). O convidado aceita ou recusa (aviso no sininho/push). Se os dois se convidaram, a dupla se forma na hora.
   - Cada piloto tem **um convite enviado por vez**; mandar outro substitui o anterior.
   - **Cada piloto recebe um convite por vez** (08/10, pedido do Vitor): quem já foi convidado sai da lista de escolha dos outros, e o banco recusa um segundo convite até ele responder ou quem convidou cancelar. Por isso os convites pendentes são vistos por todos que veem o lobby (migration `20261008020000_convite_dupla_unico.sql`).
   - Aceitar desfaz os outros convites dos dois.
   - **Vaga individual** (decidido em 08/10): cada piloto ocupa a própria vaga e a fila continua individual; a dupla é só um vínculo. Se um sai do grid ou da fila (ou perde a vaga, ou é removido), a dupla se desfaz e o outro é avisado.
   - Qualquer um dos dois pode **desfazer a dupla** até o início do lobby.
   - **Host sorteia quem está sem dupla** (08/10, pedido do Vitor): botão "Sortear quem está sem dupla" na página do lobby, para o host (em lobby de paddock, também quem tem "gerenciar_lobby"; administrador sempre), até o início do lobby. Forma duplas aleatórias entre os pilotos **do grid** sem par; com a confirmação de presença aberta, só os que confirmaram (o host conta sempre). As duplas já combinadas ficam; convites pendentes dos sorteados somem; cada um recebe "O host sorteou sua dupla". No ímpar, quem sobra fica sem par e vai para o sorteio do início do lobby. As duplas sorteadas são duplas comuns (podem ser desfeitas e só valem com os dois confirmados). Pode ser usado de novo. Função `sortear_duplas` (migration `20261008050000_host_sorteia_duplas.sql`).
   - Na formação, a dupla só vale se **os dois confirmaram presença**. Quem fica sem par é **sorteado entre os sem par** (decidido em 08/10).
2. **Aleatório:** o sistema sorteia as duplas entre os que confirmaram presença.
3. **Por tempo de prova (etapa 2):** o host envia o print da classificação; a IA lê; o host confere. O mais rápido faz dupla com o mais lento, o 2º com o penúltimo e assim por diante. Sem tempo vai para o fim, entre esses pela ordem de chegada no grid. No ímpar, quem sobra é o do meio da lista e entra na dupla com a pior média de tempo.

### 35.3 Quando as duplas se formam
- **No início do lobby** (relógio `tick`, junto com o fecho da sala), só com quem está no grid **com presença confirmada** (o host conta sempre como confirmado).
- Quem não confirmou e continuou no grid corre **sem time**: aparece no resultado individual, mas fora da tabela dos times.
- Com menos de 2 confirmados, não há times.
- Cada piloto recebe o aviso "Sua dupla em "lobby": X" (ou "Seu trio: X e Y").

### 35.4 Número ímpar
- Forma-se **um trio**.
- Nos modos Escolha e Aleatório: o piloto que sobra é **sorteado** (no Escolha, entre os sem par) e entra na dupla com a **menor média de PI** (decidido em 08/10). Empate: sorteio.

### 35.5 Resultado
- O resultado é a ordem de chegada normal (seção 22). Na corrida em time, **print e leitura pela IA ficam liberados**, mesmo com `print_amistosa` = 0. O print conta no limite de leituras por corrida e por dia. O resultado continua opcional, como em toda amistosa (seção 5.8).
- **Pontos de cada piloto**, na mesma escala do PI (seção 32): `25 × (N − posição) ÷ (N − 1)` entre os N que terminaram (com N = 1, 25).
  - DNF, DSQ, ausência do resultado ("fora do resultado") e piloto que caiu valem **0**.
  - Pilotos sem conta e sem time contam em N, se terminaram.
- **Pontos do time:**
  - Dupla: a soma dos pontos dos dois.
  - Trio: a média dos três × 2 (mesma escala da dupla); quem caiu vale 0 na média.
- **Desempate:** o time com o melhor piloto (melhor posição individual entre os que terminaram). Persistindo (ninguém terminou), o número do time.
- **Exemplo (caso de teste):** 7 terminaram.
  - Dupla 1º e 6º: 25 + 4,17 = **29,17**.
  - Trio 2º, 4º e 7º: (20,83 + 12,5 + 0) ÷ 3 × 2 = **22,22**.
- Na tela do lobby: a **tabela dos times** em destaque e, embaixo, a ordem de chegada individual com o time de cada piloto.

### 35.6 Parâmetros
| Parâmetro | Valor | O que é |
|---|---|---|
| `modulo_corrida_time` | 1 | Criar corrida em time: 0 só o administrador, 1 todos |
| `modulo_competitiva_dupla` | 1 | Competitiva em dupla (35.9): 0 só o administrador, 1 todos |

### 35.7 Implementação (etapa 1)
- **Banco:** migration `20261008000000_corrida_em_time.sql`.
  - Colunas `lobby.formato_time` (`escolha` | `aleatorio`; null = individual) e `lobby.times_formados_em`; `inscricao.parceiro_id` e `inscricao.time_numero`.
  - Tabela `dupla_convite`.
  - Funções `convidar_parceiro`, `responder_convite_dupla`, `desfazer_dupla` e `formar_times` (chamada pelo `tick` no início do lobby).
  - Gatilho que desfaz a dupla quando a inscrição sai do grid ou da fila.
  - `criar_lobby` com `p_formato_time`; `print_permitido` aceita a corrida em time.
- **Cálculo:** `src/lib/times.ts` (puro), testes em `tests/times.test.ts` com o exemplo de 35.5.
- **Teste de ponta a ponta:** `supabase/tests/corrida_time.sql` ("OK: time passou").

### 35.8 Em aberto
- Ranking de times à parte (a composição muda a cada corrida).
- ~~Corrida em time competitiva (valendo PI)~~: feita em 24/10 (35.9), com o PI individual.

### 35.9 Competitiva em dupla (pedido do Vitor em 24/10; v2.7.0)
- **A competitiva aceita os mesmos formatos da amistosa** (Dupla: escolha e Dupla: sorteio), com as mesmas regras de formação (35.2 a 35.4). Multiclasse continua sem dupla (seção 55).
- **PI individual** (decisão do Vitor): cada piloto ganha ou perde pela própria posição, como em qualquer competitiva (cálculo do PI 4.7, sem mudança: 25 a 0 entre os que terminaram, DNF e DSQ −15, DNS −25, bônus da classificação). O parceiro não muda o PI de ninguém. Os pontos do time (35.5) são só o placar do lobby.
- Vale tudo da competitiva: categoria Gr. com BoP, mínimo de 6 com conta, print obrigatório, contestação, incidente, DNS. Larga com menos de 6: vira amistosa (seção 5.10) e as duplas continuam formadas. Quem não confirmou presença corre sem time e segue com o PI individual.
- **Cota do plano:** precisa da corrida em dupla do plano (`corrida_time_<plano>`) e conta como competitiva (semana do Plus; seção 29.2), como qualquer lobby.
- Parâmetro `modulo_competitiva_dupla` (0 só o administrador, 1 todos; **nasceu em 1**, liberada para todos em 24/10, decisão do Vitor).
- Na tela: o chip de formato aparece também na competitiva, com "O PI é individual, cada um pela própria posição; a dupla soma os pontos no placar do lobby."; Ajuda (tópico Corrida em time) e Lobby salvo ("Competitiva em dupla") atualizados.
- **Banco:** migration `20261024000000_competitiva_em_dupla.sql` (parâmetro; saem as travas `lobby_time_so_amistosa` e `lobby_salvo_check1`; `criar_lobby` e `lobby_salvo_gravar` trocam o "só amistosa" pelo parâmetro). **Site:** `usePodeCompetitivaDupla` (`src/lib/sessao.tsx`), `src/paginas/CriarLobby.tsx`. **Teste:** `supabase/tests/competitiva_dupla.sql` ("OK: competitiva em dupla passou").

---

## 36. Carros permitidos e carro da dupla (decidido com o Vitor em 08/10; v1.25.0)

### 36.1 Lista de carros do app
- O app tem a lista dos **52 carros Gr.3** do GT7 (`src/lib/carros.ts`), tirada da Gran Turismo Wiki (página atualizada em 27/08/2026). Conferir no jogo a cada atualização e acrescentar os novos.
- Outras categorias ainda não têm lista: nelas o host pode digitar os modelos permitidos (seção 41); sem isso, o carro continua livre.

### 36.2 Amistosa com categoria
- A amistosa ganha **Categoria** opcional no Criar/Editar lobby: "Livre (sem categoria)" ou Gr.1 a Gr.B.
- Com categoria, somem "Carro ou marca única" e "Só carros de rua"; o BoP continua opcional.
- O cartão mostra "Amistosa · Gr.3" e o cartão da pista "Gr.3 · BoP ligado".

### 36.3 Carros permitidos (decidido em 08/10)
- Quando a categoria tem lista (Gr.3), competitiva ou amistosa, aparece **"Carros permitidos"** na etapa Carros: chips por marca, **todos marcados por padrão**, com "Marcar todos" e "Desmarcar todos". Pelo menos um tem de ficar marcado.
- Todos marcados = vale a categoria inteira (sem lista gravada; carros novos entram sozinhos). Se o host desmarca algum, grava `configuracoes.carros_permitidos` (lista de nomes).
- A página do lobby mostra "Só N carros permitidos", que abre a lista. Mudar a lista avisa grid e fila ("carros permitidos").

### 36.4 Carro da dupla (corrida em time; decidido em 08/10)
- A dupla escolhe **um carro, o mesmo para os dois** (no trio, para os três). Qualquer um escolhe ou troca, e os outros recebem um aviso.
- Escolha entre os carros permitidos do lobby (ou a categoria inteira). Sem lista (lobby sem categoria ou de outra categoria), o carro é digitado.
- **Duas duplas podem escolher o mesmo carro.**
- **Quando:**
  - no modo Escolha, assim que a dupla se forma (antes do início do lobby);
  - no Sorteio, depois do sorteio;
  - em qualquer modo, até o **início da corrida** (horário informativo; sem ele, o início do lobby).
- **Opcional:** sem escolha, cada um corre com qualquer carro permitido.
- Desfazer a dupla, ou um dos dois sair, apaga o carro.
- Na formação dos times, a dupla combinada que valeu mantém o carro. As duplas sorteadas começam sem carro. Quem sobra e entra no trio leva o carro da dupla.
- O carro aparece na lista dos times e na tabela do resultado.

### 36.5 Implementação
- **Banco:** migration `20261008030000_carros_permitidos_dupla.sql`.
  - Coluna `inscricao.carro_dupla`.
  - `validar_configuracoes` aceita `carros_permitidos` (lista de 1 a 100 nomes de até 80 caracteres); `editar_lobby` cita "carros permitidos".
  - `formar_dupla`, `desfazer_dupla` e o gatilho de saída apagam o carro; `formar_times` aplica a regra de 36.4.
  - Função `escolher_carro_dupla` (recusa carro fora da lista e depois do início da corrida).
- **Site:** `src/lib/carros.ts`, `CarrosPermitidos` em `CriarLobby.tsx`, `PainelCarroDupla` em `CorridaTime.tsx`, `CartaoPista.tsx`.
- **Testes:** `supabase/tests/carro_dupla.sql` ("OK: carro passou") e `tests/carros.test.ts`.

---

## 37. Lobby salvo (modelo de lobby; decidido com o Vitor em 05, 08 e 09/10; v1.27.0)

Primeira etapa do campeonato do paddock (seção 27.1a): cada etapa pode nascer de um lobby salvo. Serve também sozinho, para o host não montar o mesmo lobby toda semana.

### 37.1 O que é
- Um **molde por usuário** com a estrutura do lobby: tipo, nome do lobby, pista, região, categoria ou carro, BoP, vagas, formato (dupla), onde (público ou paddock) e todas as configurações (duração, pneus, paradas, especificações da pista, regras do host, carros permitidos, início da corrida em minutos depois do lobby).
- **Não guarda** data, horário do lobby nem código da sala.
- Cada molde tem um **nome do modelo** (3 a 40 caracteres), diferente do nome do lobby; o mesmo piloto não repete nome (sem diferenciar maiúsculas).
- Na tela: **"Salvar como modelo"**, **"Usar modelo"** e a lista **"lobbies salvos"**.

### 37.2 Salvar
- **Criar lobby → "Salvar como modelo"** (acima do botão Criar lobby): pede só o nome do modelo. Fica travado enquanto faltar algo obrigatório do lobby, menos o horário ("Para salvar, falta: nome, pista…").
- **Página do lobby → Gerenciar lobby → "Salvar este lobby"**: copia o lobby como está. No Gerenciar, só o **host** e, em lobby do paddock, quem tem a permissão de gerenciar o lobby; o administrador, em qualquer lobby.
- **Corrida já feita** (10/10, v1.29.0): depois que o lobby começa (na pista, aguardando resultado, publicado, encerrado ou cancelado), a mesma opção aparece no fim da página do lobby, como **"Salvar a configuração deste lobby"**, para as mesmas pessoas. Guarda a estrutura; grid, resultado, data e código da sala ficam de fora. Chega-se a ela pelo histórico de Minhas corridas.
- **Qualquer lobby em que o piloto correu** (31/10, v2.23.0): quem está ou esteve no **grid** (inscrição `grid`) também salva o lobby como modelo, mesmo sem ser o host. Antes da largada, o bloco "Salvar a configuração deste lobby" aparece no fim da página para quem está no grid (o host continua com o "Salvar este lobby" no Gerenciar lobby); depois, para quem correu. Quem só ficou na fila, saiu ou foi removido antes da largada não salva ("Só quem correu neste lobby pode salvá-lo como modelo."). O molde é de quem salva e conta no limite do plano dele (37.4). Lobby de outro paddock ou exclusivo vira Público ou privado ao usar, como já valia (37.3). Migration `20261031040000_salvar_lobby_participou.sql`.
- **Qualquer lobby, mesmo sem correr** (06/11, v2.49.0): a trava de ter corrido saiu; qualquer piloto que vê o lobby salva a configuração dele pelo bloco "Salvar a configuração deste lobby" no fim da página (antes da largada, o host e o administrador continuam com o "Salvar este lobby" no Gerenciar lobby). Os limites não mudam: cota do plano e teto (37.4), só GT7. Migration `20261106020000_salvar_lobby_qualquer.sql`.
- Ao salvar, valem as **mesmas regras do Criar lobby** (competitiva com categoria, BoP, pneus de Corrida e parada; limites das regras do host etc.), menos o horário. Assim o molde sempre gera um lobby válido.
- Salvar não cria lobby nem conta na cota diária de criação.

### 37.3 Usar
- **Criar lobby → "Usar modelo"** (lista recolhida no topo, só aparece para quem tem lobby salvo): cada linha tem Usar, Renomear e Excluir.
- **Usar** preenche o formulário inteiro e abre a etapa "Horário e vagas". A data e o início do lobby ficam como estavam; o início da corrida acompanha a diferença guardada; o código da sala não muda.
- Molde de competitiva usado sem o módulo PI vira amistosa (menos para o administrador). Molde em dupla usado por quem não pode criar corrida em time vira individual. Molde de um paddock em que o piloto não cria mais lobby vira Público.
- No **Editar lobby** não há "Usar modelo" (tipo e lugar não mudam na edição).

### 37.4 Limites
| | Piloto | Plus | Elite | Líder |
|---|---|---|---|---|
| Lobbies salvos (com `modulo_planos` = 1) | — | 1 | 5 | 10 |

- **Teto** de 10 por piloto (`lobby_salvo_teto`), que vale sempre: com as cotas desligadas (hoje), todos guardam até 10. O administrador não tem limite.
- **Plano mais baixo com moldes a mais:** ficam guardados, mas só os **mais antigos**, até o limite do plano, podem ser usados; os outros aparecem como "Guardado, mas fora do limite do seu plano". Excluir um antigo libera o seguinte.
- Mensagens: "Salvar lobby é do plano Piloto Plus em diante.", "Seu plano Piloto Plus guarda 1 lobby salvo. Exclua um para salvar outro.", "Você já tem 10 lobbies salvos, o máximo. Exclua um para salvar outro.", "Você já tem um lobby salvo com esse nome."

### 37.5 Liberação e parâmetros
| Parâmetro | Valor |
|---|---|
| `modulo_lobby_salvo` | 1 = todos (liberado em 10/10); 0 = só o administrador |
| `lobby_salvo_teto` | 10 |
| `lobby_salvo_max_piloto` / `_plus` / `_elite` / `_lider` | 0 / 1 / 5 / 10 |

Com o módulo fechado de novo, os moldes ficam guardados, mas ninguém (fora o administrador) salva nem usa.

### 37.6 Fica para a etapa do campeonato
- ~~Moldes do Líder **compartilhados com os moderadores** do paddock~~: feito em 15/10 (37.9).
- ~~"Salvar este lobby" a partir de um lobby que já começou~~: feito em 10/10 (37.2).
- Lobby recorrente ("toda sexta 21h").

### 37.7 Decisões tomadas na implementação (revisar)
- A lista "Usar modelo" é um bloco recolhido no topo do formulário, e não uma folha por cima da tela.
- "Salvar como modelo" só aparece na criação; no Editar lobby, usa-se "Salvar este lobby" na página do lobby.
- O paddock do molde é guardado, mas não é conferido ao salvar: quem confere é o Criar lobby, na hora de criar.
- O molde não é apagado na anonimização da conta (não tem dado pessoal); some quando a conta é excluída de vez.
- Quem lê `lobby_salvo` direto: só o dono e o administrador. Toda escrita passa pelas funções.

### 37.8 Implementação
- **Banco:** migration `20261009000000_lobby_salvo.sql`: tabela `lobby_salvo`; funções `salvar_lobby`, `salvar_lobby_de`, `renomear_lobby_salvo`, `excluir_lobby_salvo`, `meus_lobbies_salvos` (com `pode_usar`) e `meu_limite_lobby_salvo`; internas `lobby_salvo_gravar` e `limite_lobby_salvo` (usa o `cota_plano` da seção 29).
- **Site:** `src/lib/lobbiesSalvos.ts`, `src/componentes/LobbiesSalvos.tsx` (`ListaLobbiesSalvos`, `SalvarModelo`), `CriarLobby.tsx`, `LobbyDetalhe.tsx`; `usePodeSalvarLobby` em `src/lib/sessao.tsx`; estilos `.cl-modelo*` e `.cl-salvar-modelo`.
- **Teste:** `supabase/tests/lobby_salvo.sql` ("OK: lobby salvo passou").

### 37.9 Moldes do líder divididos com os moderadores (15/10; item 6 da fila dos planos; v1.62.0)
- **O que é dividido:** os moldes que o **líder** salvou com "Onde" = o paddock dele. Molde público do líder e molde salvo para outro paddock não são divididos.
- **Com quem:** os **moderadores** desse paddock que têm a permissão **"Criar lobbies no paddock"** (`criar_lobby`). Membro comum e moderador sem a permissão não veem. Paddock suspenso ou arquivado não divide nada.
- **Na tela:** no "Usar modelo" do Criar lobby do moderador, embaixo dos moldes dele, um grupo por paddock ("🔒 SIGLA · do líder Fulano"), cada molde só com **Usar** (renomear e excluir são só do líder). O resumo do bloco soma os dois ("2 lobbies salvos · 3 do paddock"); quem só tem moldes do paddock vê o bloco também. Usar preenche o formulário com o "Onde" no paddock, como qualquer molde.
- **Limite:** o molde continua sendo do líder e conta no limite dele (seção 37.4): os mais antigos, até o limite do plano do líder, podem ser usados; os outros aparecem como "Guardado, mas fora do limite do plano do líder". Não conta no limite do moderador.
- O líder vê no rodapé da lista: "Os modelos salvos para o seu paddock também ficam com os moderadores que criam lobby."
- **Plano:** a tabela da seção 29 dá a divisão ao Líder; como o plano Líder é o papel de líder (sem o plano, o paddock fica suspenso), não há outra conferência.
- **Implementação:** migration `20261015010000_lobby_salvo_paddock.sql` (`lobbies_salvos_do_paddock()`); site em `src/lib/lobbiesSalvos.ts` (`carregarLobbiesSalvosDoPaddock`), `src/componentes/LobbiesSalvos.tsx` e `CriarLobby.tsx`. Teste `supabase/tests/lobby_salvo_paddock.sql` ("OK: salvo do paddock passou").
- **Decisões tomadas pelo Claude (revisar):** divide todos os moldes do paddock, sem o líder escolher um por um; precisa da permissão de criar lobby; o moderador não renomeia nem exclui.

---

## 38. Campeonato do paddock: como ficou (etapa 3, 10/10; v1.28.0)

Implementação das regras da seção 27. O que diverge ou foi decidido na implementação está em 38.9.

### 38.1 Quem faz o quê
- **Cria:** só o **líder** do paddock (e o administrador, em qualquer paddock). **Um campeonato por vez** em cada paddock.
- **Gerencia** (fechar inscrições; editar, adiar e cancelar os lobbies das etapas): líder, moderadores com a permissão "Cancelar e adiar lobbies do paddock" e o administrador.
- **Encerra antes do fim:** só o líder (e o administrador).
- **Vê a página do campeonato:** membros do paddock e o administrador. Os lobbies das etapas aparecem para todos, como qualquer lobby de paddock.
- **Liberação:** parâmetro `modulo_campeonato` (0 só o administrador, 1 todos; hoje 1, liberado para todos em 10/10).

### 38.2 Criar (uma pergunta por tela)
1 Nome (3 a 40) · 2 Categoria (Gr.1 a Gr.B, BoP ligado) · 3 Etapas (2 a 12) · 4 Pilotos (6 a 32) · 4b Como separar os 2 lobbies (só acima de 16) · 5 Pontuação (padrão ou por posição) · 5b Tabela de pontos · 6 Regras específicas (até 10 de 200 caracteres) · 7 Calendário · 8 Inscrições · Revisão ("Alterar" volta à pergunta e depois à revisão) · Campeonato criado.

- **Tabela por posição:** uma linha por vaga do lobby (até 16), inteiros de 0 a 100, cada posição igual ou menor que a de cima. **Não muda depois de criado.**
- **Calendário:** data e hora de cada etapa (com 2 lobbies, uma hora para cada um no mesmo dia), no futuro e em ordem. Lobby salvo opcional por etapa, com "Usar o mesmo em todas"; a etapa pode trocar só a pista do molde. Do molde vêm a região e as configurações (inclusive as regras do host); a categoria é sempre a do campeonato (a lista de carros do molde só vale se for da mesma categoria).
- **Inscrições:** fecham na data escolhida ou, em branco, **60 min antes da 1ª etapa** (`campeonato_inscricao_min_antes`); por isso a 1ª etapa precisa começar daqui a mais de 60 min.
- Ao criar, **o lobby de toda etapa já fica agendado** no paddock (amistosa, com a categoria e o BoP, host = quem criou), com o nome "Campeonato · Etapa N" (mais "· Ouro"/"· Prata" ou "· Lobby 1"/"· Lobby 2"). Os membros são avisados, se a caixa estiver marcada.

### 38.3 Inscrição e divisão
- O membro se inscreve (e pode sair) enquanto as inscrições estiverem abertas. Depois de fechadas, não dá mais para sair: quem não for correr só não confirma presença.
- **Ao fechar** (no prazo, pelo relógio, ou em "Fechar inscrições agora"):
  - os primeiros a se inscrever, até o número de pilotos, são **titulares**; o resto é **reserva**;
  - **por PI:** a metade de maior PI vai para o Ouro e o resto para o Prata; quem nunca correu competitiva vai para o Prata (enquanto couber em 16);
  - **por inscrição:** os 16 primeiros no lobby 1, os demais no lobby 2;
  - cada titular entra no **grid de todas as etapas** do lobby dele; todos recebem um aviso dizendo onde correm (ou que ficaram na reserva);
  - lobby que ficou sem nenhum piloto (ex.: 2 lobbies e só 12 inscritos) é cancelado.
- **Só os titulares daquele lobby entram no grid** de uma etapa (a reserva e os outros membros veem "Ver o campeonato"). O administrador entra em qualquer um.

### 38.4 Etapa
- É um lobby do paddock normal: confirmação de presença, código da sala, Editar lobby, Adiar e Cancelar funcionam igual. A categoria e o BoP ficam travados na edição.
- **Resultado obrigatório**, com os prazos da competitiva (24 h vai para os comissários, 7 dias é cancelada). Print e leitura por IA liberados, mas o print **não é obrigatório**. Quem publica é o host do lobby.
- **Não mexe no PI** (é amistosa): sem DNS, sem penalidade.
- **Etapa "A completar"** (criada sem pista): o host recebe um lembrete **24 h antes** (`campeonato_lembrete_horas`) e outro quando a confirmação abre; enquanto a pista não for definida em Editar lobby, **ninguém confirma presença**. Definir a pista tira a marca.

### 38.5 Pontos e classificação
- Pontos pela posição entre quem terminou, conforme a tabela; DNF, DSQ e falta valem 0. Posição fora da tabela vale 0.
- A etapa só pontua se o resultado do lobby tiver pelo menos **2 pilotos** (`campeonato_minimo_pilotos`).
- **Desempate:** mais vitórias, melhor resultado, quem se inscreveu antes.
- Separação por PI: **uma classificação por divisão** (Ouro e Prata, um campeão em cada). Por inscrição: classificação única, com os mesmos pontos nos dois lobbies.
- A classificação é calculada na leitura, a partir dos resultados publicados: corrigir um resultado muda a tabela na hora.

### 38.6 Fim
- Termina sozinho quando não sobra etapa agendada e pelo menos uma foi publicada, ou quando o líder encerra antes (as etapas que não começaram são canceladas). Os membros são avisados.
- A classificação final fica na aba Campeonato do paddock, em "Terminados". Terminado, o paddock pode criar o seguinte.

### 38.7 Telas
- **Paddock → aba Campeonato:** cartão do campeonato atual, lista dos terminados e "Criar campeonato" (líder).
- **Página do campeonato** (`/campeonato/:id`): inscrição, onde o piloto corre, próxima etapa (com a hora de cada lobby e "Abrir o meu lobby"), abas Classificação (Ouro/Prata), Etapas, Inscritos e Regras, e "Gerenciar campeonato".
- **Página do lobby da etapa:** selo "🏆 Etapa N", aviso de etapa a completar e "Ver o campeonato" para quem não é daquele lobby.
- Aviso de campeonato abre a aba Campeonato do paddock.

### 38.8 Parâmetros
| Parâmetro | Valor |
|---|---|
| `modulo_campeonato` | 0 (só o administrador); 1 = todos |
| `campeonato_etapas_max` / `campeonato_pilotos_max` | 12 / 32 |
| `campeonato_pilotos_max_lider_plus` | 64 (líder no Líder do Paddock Plus, seção 38.12) |
| `campeonato_regras_max` / `campeonato_regras_max_caracteres` | 10 / 200 |
| `campeonato_minimo_pilotos` | 2 |
| `campeonato_lembrete_horas` | 24 |
| `campeonato_inscricao_min_antes` | 60 |

### 38.9 Decisões tomadas na implementação (revisar)
- Etapa "A completar": lembrete 24 h antes e confirmação travada (a etapa não é adiada sozinha).
- Mínimo de 2 pilotos no resultado para a etapa pontuar.
- Inscrições fecham no máximo 60 min antes da 1ª etapa (a seção 27 dizia "até a largada").
- Print liberado, mas não obrigatório, na etapa (a seção 27.2 dizia "com print, como a competitiva").
- A tabela de pontos trava na criação (a seção 27.2 dizia "quando a 1ª etapa tiver resultado"): não há tela de editar o campeonato.
- Quem publica o resultado é o host do lobby (o líder, que criou); moderador não publica.
- Reserva não sobe quando um titular desiste: fica só registrada.
- A presença se confirma na página do lobby (o esboço tinha o botão na página do campeonato).

### 38.10 Fica para depois
- **Selo de campeão** no perfil do vencedor.
- **+1 pela volta mais rápida** e **descarte do pior resultado**.
- **Incidentes** nas etapas (seção 26, ainda não implementada).
- Começar o campeonato de um modelo ou de um lobby que já existiu (hoje o molde entra por etapa, no calendário).
- Moldes do líder compartilhados com os moderadores; editar nome e regras depois de criado; subida e descida entre Ouro e Prata.
- Criar campeonato só no plano Líder com `modulo_planos` = 1 (hoje vale o papel de líder do paddock).

### 38.12 Até 64 pilotos e até 4 lobbies por etapa (etapa 2 do Líder do Paddock Plus; pedido do Vitor em 20/10; v1.92.0)
- **Teto de pilotos:** 64 quando o líder do paddock tem o plano **Líder do Paddock Plus** em vigor (`campeonato_pilotos_max_lider_plus`); os outros seguem com 32 (`campeonato_pilotos_max`). O administrador cria com até 64 em qualquer paddock. O Criar campeonato mostra o teto do paddock (`campeonato_pilotos_teto`).
- **Um lobby a cada 16 pilotos:** 17 a 32 = 2 lobbies, 33 a 48 = 3, 49 a 64 = 4 por etapa, cada um com o seu horário no calendário (no mesmo dia; chaves `inicio`, `inicio2`, `inicio3`, `inicio4`). Cada lobby com 16 vagas.
- **Por PI, as divisões são Ouro, Prata, Bronze e Cobre** (uma classificação e um campeão em cada; abas na classificação; o título no perfil diz a divisão). Por inscrição: Lobby 1 a 4, classificação única.
- **Divisão por igual ao fechar as inscrições** (decisão do Vitor, 20/10; vale também para os campeonatos de 2 lobbies, no lugar das regras de antes): os titulares são divididos entre os lobbies com diferença de no máximo 1, os maiores primeiro (ex.: 40 em 3 lobbies = 14, 13 e 13). Por PI, na ordem do maior PI para o menor (quem nunca correu competitiva fica no fim) e usando todas as divisões criadas; por inscrição, na ordem de inscrição e só com os lobbies necessários (um a cada 16 inscritos), os que sobram são cancelados.
- Campeonatos já criados ficam com os lobbies que têm.
- **Banco:** migration `20261020080000_campeonato_64.sql` (parâmetro, checks de `pilotos` até 64 e `numero` de 1 a 4, `campeonato_pilotos_teto`, `campeonato_chave_inicio`, `campeonato_nome_lobby`, `criar_campeonato`, `campeonato_fechar_inscricoes`). **Site:** `src/lib/campeonato.ts` (`lobbiesPorEtapa`, `DIVISOES`, `listaDivisoes`, `chaveInicio`, `tetoDePilotos`), `CampeonatoCriar.tsx`, `CampeonatoPagina.tsx`, `src/lib/selos.ts`, estilos `.cp-*` de Bronze e Cobre. **Teste:** `supabase/tests/campeonato.sql` (bloco 11) e `tests/campeonato.test.ts`.

### 38.13 Rascunho, quem pode participar e filtro por divisão (pedido do Vitor em 09/11; v2.50.0)
- **Rascunho (prévia antes de divulgar):** no fim do Criar campeonato, "Salvar rascunho e ver a prévia" ou "Publicar agora". O rascunho guarda tudo, inclusive o calendário (`campeonato.calendario`), e **não cria os lobbies das etapas** nem avisa ninguém. Só a organização (líder, moderadores com "gerenciar lobby" e administrador) vê a página do campeonato, com a **prévia das etapas** (pista, data e hora de cada lobby, molde, região, voltas e regras do host; `campeonato_previa`). Só o líder (e o administrador) **altera** o rascunho (o Criar abre na revisão, `?rascunho=<id>`), **publica** (`publicar_campeonato`: confere de novo as datas e o prazo, agenda os lobbies e avisa os membros, se marcado) ou **exclui** (`excluir_rascunho_campeonato`). Rascunho não aceita inscrição, não fecha inscrições e não se encerra. Conta como o campeonato do paddock (um por vez). Prazo das inscrições em branco: calculado na publicação.
- **Quem pode participar** (`campeonato.acesso`, pergunta 9 do Criar, não muda depois de publicado): **Aberto a todos** (qualquer piloto se inscreve, mesmo de fora do paddock; a página fica visível para todos, aparece em "Campeonatos abertos" no topo da tela Lobbies enquanto as inscrições estão abertas, e o titular entra no grid das etapas sem ser membro: exceção em `exigir_membro_paddock`), **Membros do paddock** (como era) ou **Só apoiadores** (apoiadores, moderadores e líder, `pode_correr_exclusivo`).
- **Filtro do ranking** (`campeonato.divisoes`): o líder marca as divisões que se inscrevem (Ignição, Combustão, Chama, Faísca e "Sem divisão", quem está fora do ranking). Nenhuma ou todas marcadas = sem filtro (null). **Vale a divisão do piloto na hora da inscrição**; quem muda de divisão depois continua inscrito.
- **Filtro por plano** (`campeonato.planos`, pedido do Vitor em 09/11, na mesma pergunta 9): o líder marca os planos que se inscrevem (Piloto, Piloto Plus, Piloto Elite e Líder do Paddock, que inclui o Líder do Paddock Plus). Nenhum ou todos marcados = sem filtro (null). **Vale o plano do piloto na hora da inscrição** (o vigente: vencido conta como Piloto); quem muda de plano depois continua inscrito. Migration `20261109040000_campeonato_filtro_plano.sql` (`criar_campeonato` com `p_planos`, `inscrever_campeonato`, `campeonato_plano_do_piloto`, `campeonato_texto_planos`); site: `PLANOS_FILTRO`, `textoPlanos`, `planoParaFiltro` em `src/lib/campeonato.ts`; teste `supabase/tests/campeonato_plano.sql` ("OK: campeonato plano passou").
- Conta do Xbox não se inscreve (o campeonato é do GT7). O administrador passa por todas as travas.
- **Banco:** migration `20261109000000_campeonato_rascunho_acesso.sql` (colunas `publicado_em`, `calendario`, `avisar`, `acesso`, `divisoes`; `criar_campeonato` com `p_rascunho`, `p_acesso`, `p_divisoes` e `p_campeonato`; `campeonato_publicar`, `publicar_campeonato`, `excluir_rascunho_campeonato`, `campeonato_previa`; `inscrever_campeonato`, `fechar_inscricoes_campeonato`, `encerrar_campeonato` e `exigir_membro_paddock` refeitas; políticas de leitura de `campeonato` e `campeonato_inscricao`). **Site:** `src/lib/campeonato.ts` (`ACESSOS`, `DIVISOES_FILTRO`, `textoDivisoes`, `bloqueioDaInscricao`, `campeonatosAbertos`), `CampeonatoCriar.tsx`, `CampeonatoPagina.tsx` (`Rascunho`), `PaddockPagina.tsx`, `Lobbies.tsx`. **Teste:** `supabase/tests/campeonato_rascunho.sql` ("OK: campeonato rascunho passou") e `tests/campeonato.test.ts`.

### 38.14 Grid já na inscrição (pedido do Vitor em 09/11; v2.57.0)

- No campeonato de **um lobby por etapa** (sem separação, até 16 pilotos), quem se inscreve **já entra no grid de todas as etapas** que ainda não começaram; não espera o fechamento das inscrições.
- Passou das vagas: fica na **reserva** na hora (com aviso), fora dos grids. Titular que cancela a inscrição (até o fechamento) sai dos grids das etapas que não começaram, e o **primeiro da reserva sobe** (pela ordem de inscrição) e entra nos grids, com aviso.
- Com **mais de um lobby por etapa** (separação por PI ou por inscrição), nada muda: a divisão só sai no fechamento, e é aí que os pilotos entram nos grids.
- O fechamento continua igual (refaz titulares e reservas pela ordem de inscrição, a mesma, e põe no grid quem faltar). Quem já estava inscrito nos campeonatos abertos entrou nos grids na migration.
- Banco: gatilho `campeonato_inscricao_grid` em `campeonato_inscricao` (insert e delete), com `campeonato_grid_entrar` e `campeonato_grid_sair` (o host da etapa não sai). Teste `supabase/tests/campeonato_grid_inscricao.sql`.
- **Saiu do paddock (09/11):** quem sai do paddock ou é removido, com as inscrições ainda abertas, perde a inscrição nos campeonatos do paddock que **não são abertos a todos** ("membros" e "apoiadores"), com aviso; sai dos grids e o primeiro da reserva sobe. No campeonato aberto a todos a inscrição fica. Depois do fechamento nada muda. Gatilho `paddock_membro_sair_campeonato` (delete em `paddock_membro`), migration `20261109070000_campeonato_sair_paddock.sql`; antes dela, a inscrição ficava e a vaga contava como ocupada sem ninguém no grid (o caso de um inscrito da Copa GOJIRA, limpo na migration).
- **Deixou de ser apoiador (09/11):** no campeonato **só de apoiadores**, quem deixa de poder correr (tirado de apoiador, ou moderador sem apoio que volta a membro comum; a mesma regra do lobby exclusivo, `pode_correr_exclusivo`) perde a inscrição do mesmo jeito, com aviso, enquanto as inscrições estão abertas. Gatilho `paddock_membro_apoio_campeonato` (update de `apoiador_em` e `papel`), migration `20261109080000_campeonato_deixou_apoiador.sql`.

### 38.15 Etapa só para o inscrito e visual do campeonato (pedido do Vitor em 09/11; v2.58.0)

- Quem não é titular do campeonato (fora, ou na reserva) e abre uma etapa, na prévia da lista ou na página do lobby, não vê "Entrar no grid": vê o aviso ("Este lobby é uma etapa da Copa GOJIRA: só os inscritos correm. Inscreva-se pelo paddock...") e o botão **Ir para o paddock** (`/paddock/<id>?aba=campeonato`). Na página do lobby, esse aviso vem antes do de entrar no paddock. O banco já barrava a entrada (`campeonato_conferir_inscricao`); o administrador continua entrando.
- **Visual do campeonato**: o campeonato pode ter um visual próprio nas etapas (`src/lib/campeonatoVisual.ts`, por id, com o nome fixo, porque quem não é do paddock não lê o campeonato). O da **Copa GOJIRA**: contorno em neon verde, dourado e laranja, girando devagar, e a faixa "🏆 Copa GOJIRA" no cartão da lista; borda em degradê com brilho na capa da página do lobby. Com "reduzir movimento", o contorno fica parado.

### 38.16 Abrir novo horário (pedido do Vitor em 09/11; v2.59.0)

- Com as inscrições abertas, o líder do paddock (e o administrador) abre **mais um horário** no campeonato, em Gerenciar campeonato: um lobby a mais em **cada etapa**, igual ao lobby 1 (pista, carro, configurações, região e regras), em **outra hora do mesmo dia** (uma hora por etapa; etapa cancelada fica de fora). O campeonato ganha **16 vagas** (até 4 horários, dentro do teto de pilotos do paddock, seção 38.12).
- Se o campeonato era de um lobby só, o líder escolhe como dividir: **por PI** (Ouro e Prata, uma classificação e um campeão em cada; o padrão) ou **por inscrição** (classificação única). Os lobbies passam a ter o nome da divisão ("Copa · Etapa 1 · Ouro") e 16 vagas cada.
- **A divisão sai no fechamento das inscrições**, como em todo campeonato de mais de um lobby (seção 38.12): até lá, quem já estava no grid do lobby 1 fica lá, a inscrição nova não entra em grid nenhum e quem cancela sai dos grids. No fechamento, cada piloto **sai do lobby que não é o dele** e entra nos do seu, com o aviso dizendo o lobby e o horário da 1ª etapa. Dividir por PI pode mudar o horário de quem já estava no grid.
- **Host:** o dono do campeonato é o host de todos os lobbies das etapas, também dos novos. Como no GT7 quem cria a sala precisa estar nela (e ocupa uma das 16 vagas), no fechamento o host inscrito entra no grid de **todos** os lobbies: no dele corre e pontua; nos outros fica como **"não pontua, só host"** (`inscricao.nao_pontua`, seção 5.9). Por isso, **com mais de um lobby, cada um tem 15 vagas** (a 16ª é do host, inscrito ou não), na página e no fechamento: 2 horários = 30 titulares, o resto vai para a reserva (`campeonato_vagas`, `vagasDoCampeonato`, migration `20261109120000_campeonato_vagas_15.sql`). A classificação só conta o resultado do lobby de cada piloto, e o host do lobby sempre entra no grid de uma etapa. Migrations `20261109100000_campeonato_host_sem_grid.sql` e `20261109110000_campeonato_host_nos_dois.sql`.
- A reserva que cabe nas vagas novas vira titular na hora (com aviso; o lobby sai no fechamento). "Avisar os membros" (marcado por padrão) manda: "pela procura, abriu um novo horário, com mais 16 vagas".
- Parâmetro `modulo_campeonato_novo_horario` (0 só o administrador, 1 o líder do paddock; **hoje 1, liberado para os líderes em 10/11**).
- **Banco:** migration `20261109090000_campeonato_novo_horario.sql` (`abrir_horario_campeonato`; `campeonato_grid_entrar` pelo número do piloto; `campeonato_inscricao_grid` tirando dos grids também com mais de um lobby; `campeonato_fechar_inscricoes` tirando do lobby errado). **Site:** `NovoHorario` em `CampeonatoPagina.tsx`, `abrirHorarioCampeonato` em `src/lib/campeonato.ts`. **Teste:** `supabase/tests/campeonato_novo_horario.sql` ("OK: campeonato novo horário passou").

### 38.17 Campeonato em dupla (pedido do Vitor em 10/11; v2.61.0)

- **Formato** no Criar campeonato: "Individual" (como é hoje) ou **"Em dupla"**. Não muda depois de publicado. Três modos de formar as duplas:
  1. **Escolha do líder:** quando as inscrições fecham, o líder (e o administrador) monta as duplas na página do campeonato, até a 1ª etapa.
  2. **Pela classificação do app (PI), equilibrada:** no fechamento, o sistema junta o maior PI com o menor, o 2º com o penúltimo e assim por diante (quem nunca correu competitiva conta como o menor PI).
  3. **Escolha dos inscritos:** os inscritos se convidam entre si (um convite enviado e um recebido por vez, como a seção 35.2); a dupla se forma quando o outro aceita.
- **A dupla vale para o campeonato inteiro** (a mesma em todas as etapas) e **corre sempre no mesmo lobby**: com separação por PI, a divisão (Ouro, Prata...) vai pela média de PI da dupla.
- **Número ímpar de titulares no fechamento:** o último titular pela ordem de inscrição vai para a reserva (decisão do Vitor). Sem trio.
- **Pontos:** cada piloto pontua na etapa pela tabela do campeonato, como no individual; **a dupla soma os pontos dos dois** (se um faltar, fica só com os do outro).
- **Duas classificações** (decisão do Vitor): **Duplas** (o campeão é a dupla) e **Pilotos** (individual), com os mesmos pontos.
- No modo "escolha dos inscritos" (confirmado pelo Vitor em 10/11), quem fica sem par no fechamento continua convidando entre os sem par até a 1ª etapa; quem ainda estiver sem par quando abre a confirmação de presença da 1ª etapa vai para a reserva (mesma regra do ímpar).
- **Vagas:** em dupla com mais de um lobby, **14 por lobby** (7 duplas; a dupla não se separa e o host ocupa uma das 16 vagas, 38.16); com um lobby, o número de pilotos arredondado para par (`campeonato_vagas_do`).
- **Divisão entre os lobbies:** no modo pelo app, primeiro os lobbies (por PI ou por inscrição, de duas em duas vagas), depois as duplas equilibradas dentro de cada lobby (o Ouro tem as duplas dos mais fortes). Nos outros modos, a dupla já formada vai junta (por PI, pela média da dupla; por inscrição, pela inscrição mais antiga dela) e quem está sem par vai sozinho; por isso a diferença entre os lobbies pode chegar a 2.
- **Etapas:** 1 banco (no ar em 10/11): migration `20261110040000_campeonato_dupla.sql` (colunas `campeonato.dupla` e `campeonato_inscricao.dupla`, `definir_dupla_campeonato` só no rascunho, `campeonato_vagas_do`, `campeonato_duplas_formar` chamada por `campeonato_fechar_inscricoes`, `campeonato_classificacao_duplas`, `abrir_horario_campeonato` com as vagas em dupla); teste `supabase/tests/campeonato_dupla.sql` ("OK: campeonato dupla passou"). 2 banco dos convites e do líder (no ar em 10/11): migration `20261110050000_campeonato_dupla_convites.sql` (tabela `campeonato_dupla_convite`, um enviado e um recebido por vez, vistos por quem vê o campeonato; `convidar_dupla_campeonato`, que forma na hora se os dois se convidaram, `responder_convite_dupla_campeonato`, `cancelar_convite_dupla_campeonato`; `montar_dupla_campeonato`, só o líder e o administrador, depois do fechamento; `desfazer_dupla_campeonato`, o líder em qualquer dupla e, no modo dos inscritos, um dos dois; cancelar a inscrição desfaz a dupla, com aviso ao parceiro; depois do fechamento, com mais de um lobby, os lobbies são divididos de novo a cada dupla formada ou desfeita e quem muda de lobby é avisado, `campeonato_duplas_redividir`; **as duplas fecham quando abre a confirmação de presença da 1ª etapa** (30 min antes, para o grid já estar certo na largada; `campeonato.duplas_fechadas_em`, `campeonato_duplas_vigiar` no `campeonato_tick`): quem está sem par vai para a reserva e sai dos grids); teste `supabase/tests/campeonato_dupla_convites.sql` ("OK: campeonato dupla convites passou"). 3 telas (no ar como v2.61.0, 10/11): no Criar campeonato, a tela extra "Individual ou em dupla?" na pergunta 4 e a linha "Formato" na revisão (o site cria o rascunho, chama `definir_dupla_campeonato` e publica, `criarCampeonato` em `src/lib/campeonato.ts`); na página do campeonato, a aba **Duplas** (a minha dupla, convidar, aceitar, recusar, cancelar e desfazer; o líder monta e desfaz; a lista das duplas com o lobby e quem está sem par) e, na Classificação, a escolha Duplas | Pilotos; nos Inscritos, "dupla com X"; "em dupla" no cabeçalho e nos Campeonatos abertos; pergunta "Como funciona o campeonato em dupla?" na Ajuda. Site: `MODOS_DUPLA`, `NOME_MODO_DUPLA`, `vagasDoCampeonato` com as vagas em dupla, `agruparDuplas`, `duplasAbertas` e as chamadas em `src/lib/campeonato.ts`; `Duplas` em `CampeonatoPagina.tsx`; testes em `tests/campeonato.test.ts`.

### 38.18 Corrida de Liga (pedido do Vitor em 15/11)

- A etapa de campeonato é a **corrida de Liga**: na tela, "Liga" no lugar de "Amistosa" (cartão em Lobbies, chip e resultado na página do lobby). No banco continua `tipo` = `amistosa`, sem PI e sem DNS (o resto da seção 38 vale igual); `lobby_eh_liga(lobby)` = está em `campeonato_lobby`.
- **Resultado da Liga:** o host lança o **grid de largada** (classificação, seção 46: print da classificação, leitura pela IA, pole e tempo) e o **resultado final**, como na competitiva. Sem bônus de PI: a pole e as posições ficam só no resultado.
- **Contestação na Liga:** quem está no resultado contesta no mesmo prazo da competitiva (seção 20.3); o comissário corrige o resultado e a tabela do campeonato (calculada na leitura) muda junto.
- **Incidente na Liga:** já valia (seção 26); a punição é **por posições na prova** (tabela da seção 26.14 para corrida sem PI: nível 2 e 3 perdem 2 posições, nível 4 perde 4, nível 5 DSQ, nível 1 advertência), e a tabela do campeonato muda junto.
- Migration `20261115000000_liga_campeonato.sql` (`anexar_print`, `publicar_resultado`, `contestar_resultado`); teste em `supabase/tests/campeonato.sql`.

### 38.11 Implementação
- **Banco:** migration `20261009020000_campeonato.sql`: tabelas `campeonato`, `campeonato_lobby` e `campeonato_inscricao`; funções `criar_campeonato`, `inscrever_campeonato`, `cancelar_inscricao_campeonato`, `fechar_inscricoes_campeonato`, `encerrar_campeonato`, `campeonato_classificacao` e `pode_gerir_campeonato`; relógio `campeonato_tick` (a cada minuto); gatilhos em `inscricao` e `lobby`; `tick`, `lobby_sem_resultado_obrigatorio` e `print_permitido` passam a conhecer a etapa.
- **Site:** `src/lib/campeonato.ts`, `src/paginas/CampeonatoCriar.tsx`, `src/paginas/CampeonatoPagina.tsx`, aba em `PaddockPagina.tsx`, ajustes em `LobbyDetalhe.tsx`, `Resultado.tsx`, `MinhasCorridas.tsx` e `CriarLobby.tsx`; `usePodeCriarCampeonato` em `src/lib/sessao.tsx`; estilos `.cp-*`.
- **Teste:** `supabase/tests/campeonato.sql` ("OK: campeonato passou").

---

## 39. Redesenho da tela Início (10/10; v1.30.0)

Só a tela mudou: nenhuma regra. Cada item aparece para quem já podia usar a função (os mesmos ganchos e parâmetros de antes). Esboço: `docs/prototipo/inicio-tela.html` (o "Ver como" é só da ferramenta de desenho).

### 39.1 De cima para baixo
1. **Cabeçalho:** foto (abre o perfil), "Olá, ID da PSN", PI grande e a divisão. À direita, o selo da **posição no ranking** ("3º · no ranking"), que abre o Ranking; fora do ranking, não aparece. Embaixo, a **linha do turno** com a barra de andamento: "Turno N · fecha em DD/MM (faltam X dias) · Top X%" (o "Top X%" é o do último fechamento; sem ele, some). Com o PI escondido: sem PI, selo nem turno; aparece a frase do piloto.
2. **Cartão "agora"** (no máximo um, o mesmo de Minhas corridas): primeiro o lobby meu esperando o host ("Aguardando você", com "Enviar resultado" ou "Abrir lobby"); senão, a próxima corrida em que estou no grid, se começar nas próximas 3 horas ("Começa em 1 h 12 min", com "Abrir lobby").
3. **Organizar uma corrida** (botões grandes, 2 por linha; um sozinho na última linha ocupa a largura toda):
   - **Criar lobby** (laranja) → `/lobbies/novo`.
   - **Lobbies salvos** (quem pode salvar lobby) → `/lobbies/novo?modelos=1`: o Criar lobby abre com a lista "Usar modelo" aberta; sem nenhum modelo, um aviso explica como salvar o primeiro.
   - **Corrida em time** (quem pode criar corrida em time) → `/lobbies/novo?time=1`: o Criar lobby abre em Amistosa com "Dupla: escolha".
   - **Campeonato** (com o Paddock visível): inscrito ou líder de um campeonato em andamento → a página dele (com mais de um, o de etapa mais próxima), e a linha de baixo mostra o nome; líder que pode criar, sem campeonato → o criar do paddock dele ("Crie o do seu paddock"); nos outros casos → `/paddocks` ("Inscrições e classificação").
   - Etiqueta verde **NOVO** em Corrida em time e Campeonato: some sozinha 30 dias depois da liberação (08/10 e 10/10; datas fixas em `src/lib/inicio.ts`).
4. **Correr:** Lobbies ("N marcados": abertos ou lotados) · Minhas corridas (contador laranja dos lobbies meus esperando o host, o mesmo da bolinha da aba Criados) · Ranking, com o PI visível ("Quem pontuou nos últimos N dias", pelo parâmetro `janela_ranking_dias`; à direita, a minha posição).
5. **Paddock** (com o Paddock visível): Meus paddocks (a sigla, ou "N paddocks") · Explorar paddocks → `/paddocks?aba=explorar` · Convites (contador laranja) → `/paddocks?aba=convites`.
6. **Você:** Meu perfil · Avisos (contador de não lidos) · Planos, para quem vê a tela de planos (à direita, o plano do piloto) · Como funciona o PI, com o PI visível (baixa o mesmo guia do Ranking) · Configurações · Ajuda (desde 20/10; o "Apoie o criador" saiu na v1.86.2).
7. **Administração:** Painel do comissário, para quem o vê (contador: corridas com os comissários mais contestações abertas) · Usuários e Paddocks, só o administrador.
8. **Sair da conta** (v1.31.0): botão vermelho no fim da tela, logo antes do rodapé (o mesmo das Configurações: sai e volta para a tela de entrar, sem pedir confirmação).
9. **Rodapé:** versão, @racingignition, Termos de uso e Privacidade (o "Apoie o criador" saiu de todas as telas em 20/10).

### 39.2 Regras de exibição
- Grupo sem nenhum item visível não aparece, nem o título.
- Item que só o administrador vê porque o parâmetro está desligado leva a etiqueta roxa **SÓ ADMIN** (hoje: Planos, com `modulo_pagamento` = 0; Lobbies salvos e Corrida em time, se os parâmetros voltarem a 0).
- **Nada espera os números:** a tela abre na hora com o que a sessão já tem (piloto e parâmetros), e os contadores entram quando chegam. Avisos não lidos e a posição no ranking vêm do Layout, que já os consulta para a barra de baixo. O resto vem em três blocos independentes: corridas (cartão "agora" e pendências), números gerais (lobbies marcados, turno e comissário) e paddock (paddocks, convites e campeonato). Consulta que falha só deixa o número de fora.
- No computador, os grupos de lista ficam em duas colunas e os botões grandes numa linha só.
- **Banners num carrossel só** (29/11, pedido do Vitor; esboço `docs/prototipo/inicio-banners-tela.html`, modelo A): o cartão "agora" fica logo depois do cabeçalho, sempre acima dos banners; os banners vêm num espaço só, um de cada vez, que se passa com o dedo, com pontinhos embaixo (com um só, sem pontinhos; sem nenhum, o espaço some). O próximo aparece na beira. A ordem no código é a prioridade: ao vivo ou de hoje (Copa GOJIRA no dia da etapa, sem ✕), depois com prazo (exposição das pinturas, com ✕). O ✕ fecha aquele banner no aparelho (`inicio_banners_fechados` no armazenamento local) e ele não volta. Todo banner novo entra no carrossel com data de fim. O Discord saiu dos banners e virou a linha "Discord do Racing Ignition" no grupo **Comunidade**; o banner da VICE CITY (vencido em 19/11) saiu do código. Componente `src/componentes/CarrosselInicio.tsx`, estilo `.in-carrossel*`, `.in-fechavel`, `.in-fechar`.

### 39.3 Implementação
- `src/paginas/Painel.tsx` (a tela), `src/lib/inicio.ts` (números e destino do Campeonato), estilos `.in-*` em `src/estilo.css`, ícones novos em `src/componentes/comuns.tsx`.
- Reaproveitado: `carregarMinhasCorridas`, `agoraDasCorridas`, `CartaoAgoraCorrida` e `CartaoAgoraHost` (de `MinhasCorridas.tsx`); `textoTurno` e `baixarGuia` (de `Ranking.tsx`); `useLayout()` (de `Layout.tsx`: não lidos, posição e "Top X%").
- Sem migration.

---

## 40. Selos e indicadores do perfil (decidido com o Vitor em 10/10; implementado em 11/10, em 4 etapas, v1.33.0 a v1.36.0; ver 40.9)

Os selos aparecem no **perfil** e são **indicadores**: todo selo tem um **número por trás**, para servir depois à comparação entre pilotos. Esboço: https://claude.ai/artifact/GtYkvf2NzWFajAd17yEFw8 (perfil do dono, perfil visto por outro piloto e tela Comparar).

> **Nome na tela: "Insígnias"** (12/10, pedido do Vitor: "selos" era um nome fraco). Tudo o que o piloto lê diz insígnia: "Insígnias em destaque" no perfil, "Folha de insígnias" na tela do administrador (Configurações → Administração → Insígnias), a insígnia do evento (seção 42.4) e os avisos dos líderes do turno. **Os nomes internos não mudaram**: `modulo_selos`, `selo_<selo>_<nivel>`, `evento_selo`, `src/lib/selos.ts`, `SeloRaposa`, `/admin/selos`. Nesta especificação, "selo" nas seções 40 e 42 quer dizer insígnia. Os outros selos do app continuam selos: o do plano (seção 29.3), o do turno no perfil (seção 30) e as etiquetas do lobby. Migration `20261012020000_insignias.sql` (só textos de avisos).

### 40.1 Regras gerais
- Quatro níveis por selo: **Bronze, Prata, Ouro e Lenda**.
- **Só competitivas** contam para corrida, vitória, pódio, sequência, volta e pista (já exigem 6 pilotos com conta e print). **Etapas de campeonato não contam** (não exigem 6 pilotos); o campeonato tem o selo próprio de Campeão.
- Marco ganho é **permanente**; só cai se uma correção de resultado desfizer a conta.
- Todos os números são parâmetros.

### 40.2 Marcos
| Selo | O que conta | Bronze | Prata | Ouro | Lenda |
|---|---|---|---|---|---|
| **Largada** | Competitivas disputadas (FIN, DNF ou DSQ) | 5 | 25 | 75 | 200 |
| **Vencedor** | Vitórias | 1 | 5 | 15 | 40 |
| **Pódio** | Chegadas entre os 3 primeiros | 3 | 15 | 40 | 100 |
| **Sequência limpa** | Maior sequência de competitivas sem DNF, DSQ nem DNS | 5 | 15 | 30 | 60 |
| **Volta roxa** | Melhor volta da corrida | 1 | 5 | 15 | 40 |
| **Viajante** | Pistas diferentes em competitiva | 5 | 10 | 15 | 20 |
| **Anfitrião** | Competitivas criadas como host, com resultado publicado | 3 | 15 | 40 | 100 |
| **Presença** | Lobbies de qualquer tipo em que confirmou e largou | 10 | 50 | 150 | 400 |
| **Dupla** | Vitórias em corrida em time | 1 | 5 | 15 | 40 |

Calibrado com os dados de 10/10 (primeiros dias do módulo): o Bronze sai em 1 a 2 semanas; o Lenda leva mais de um ano.

### 40.3 Títulos (contagem, sem níveis)
- **Campeão** (vence um campeonato do paddock; mostra o campeonato e a divisão), **Ignição** (fecha um turno no top 10%), **Top 1 da divisão** (fecha um turno como líder da sua divisão; um contador por divisão; seção 40.8; substitui o "Líder do turno" de 10/10), **Maior progressão** (seção 40.8) e **Zebra** (vence uma competitiva sendo o menor PI do pódio).

### 40.4 "Piloto limpo" x "Sequência limpa"
- **Sequência limpa** é marco permanente e usa só DNF, DSQ e DNS, que já existem. Quando a abertura de incidente (seção 26) existir, advertência também quebra a sequência.
- **Piloto limpo** (seção 26) é selo de **situação**: sem incidente com culpa nos últimos 60 dias; some com advertência. Só entra com a seção 26.

### 40.5 Perfil reestruturado (vale por cima da seção 19.1)
1. **Cabeçalho** como hoje, mais **"desde"** e a linha **Selos em destaque** (os 3 de maior nível).
2. **Indicadores** (no lugar de "Disputados, Criados, Desde"): grade de cartões, um por selo, com ícone, **número grande**, nível e, **só para o dono**, barra e "faltam N para o próximo". Quem visita vê o número e o nível.
3. **PI** como hoje.
4. **Títulos**.
5. **Últimas corridas** como hoje.
6. No perfil de outro piloto, botão **"Comparar comigo"**.

### 40.6 Comparar (plano Elite; implementado em 11/10, v1.36.0)
- **Ver os indicadores de qualquer piloto é grátis.** A tela **lado a lado** é do **Piloto Elite** (o "Você x ele" da documento interno).
- Mostra os mesmos indicadores dos dois pilotos, quem está na frente em cada um, o placar de indicadores, PI e títulos.

### 40.6a Visual dos selos: a raposa (11/10)
- **Identidade:** os selos usam a **raposa do logo** (`docs/logo/racing-ignition-simbolo*.svg`). O selo tem a **forma da cabeça da raposa**, com o símbolo do marco no rosto.
- **Nível pelo metal e pelas caudas:** Bronze sem cauda, Prata com 1, Ouro com 2 e Lenda com 3, em brasa (as três caudas do logo).
- **Títulos** (Campeão, Ignição, Líder do turno, Zebra): raposa nas cores da marca, com as três caudas.
- **Feitos em SVG** (desenhados pelo Claude, sem IA de imagem): nítidos em qualquer tamanho, leves e com a cor do nível trocada por código. IA de imagem só para peças grandes e raras, se um dia fizer falta.
- Folha de selos no esboço https://claude.ai/artifact/GtYkvf2NzWFajAd17yEFw8 (tela "Folha de selos da raposa"). Cópia no repositório: `docs/prototipo/selos-raposa.html` (abre no navegador; os SVG podem ser copiados dali).

### 40.7 Conferido na implementação (11/10)
- **Melhor volta:** não é obrigatória no resultado. Das 9 competitivas até 11/10, 8 têm a volta de todos que terminaram; a de 09/10 tem 12 de 14. **Regra da Volta roxa (aprovada pelo Vitor em 11/10):** vale a menor volta gravada na corrida, entre quem terminou ou abandonou (FIN ou DNF; DSQ não vale); corrida sem nenhuma volta gravada não dá Volta roxa a ninguém; empate vale para os dois.

---

## 41. Modelos digitados e PP máximo (decidido com o Vitor em 10/10; v1.31.0)

### 41.1 Modelos permitidos nas categorias sem lista
- Nas categorias que o app ainda não lista (Gr.1, Gr.2, Gr.4 e Gr.B), competitiva ou amistosa, a etapa Carros ganha o campo **"Modelos permitidos"**: o host digita os modelos, **um por linha**. A Gr.3 continua com os chips (seção 36.3).
- Opcional: em branco, vale qualquer carro da categoria.
- Grava na mesma chave `configuracoes.carros_permitidos` (até 100 nomes de até 80 caracteres; o banco tira espaços sobrando e nomes repetidos). Por isso o resto funciona igual à Gr.3: a página do lobby mostra "Só N carros permitidos", a dupla escolhe o carro entre eles e mudar a lista avisa grid e fila ("carros permitidos").
- **Categoria "Fórmula"** (19/10, v1.82.0, pedido do Vitor): os carros de fórmula do GT7 entram como uma categoria a mais na lista (Gr.1, Gr.2, Gr.3, Gr.4, Gr.B, Fórmula), na competitiva e na amistosa. Como não tem lista no app, o host digita os modelos permitidos (este campo). Na competitiva, as regras são as de sempre (BoP ligado, pneus de Corrida, parada informada); o banco aceita a categoria como as outras, sem migration.
- **Lobby sem categoria** (amistosa livre ou a competitiva livre do administrador, seção 43) também tem o campo, desde a v1.31.2: em branco, vale qualquer carro. Na amistosa livre ele aparece junto de "Carro ou marca única".

### 41.2 PP máximo
- Campo **"PP máximo"** na etapa Carros, **só na amistosa** (com ou sem categoria): número inteiro de 100 a 2000, em `configuracoes.pp_maximo`; opcional (em branco = sem limite).
- **A competitiva não tem PP máximo** (desde 13/10, v1.52.0; pedido do Vitor: o campo confundia os pilotos, e o BoP já iguala os carros). De 10/10 a 13/10 ele era obrigatório na competitiva. O campo não aparece ao criar nem ao editar; se a chave vier (site antigo em cache, lobby salvo antigo), o banco ignora. As competitivas agendadas que ainda não tinham começado em 13/10 perderam o PP que tinham; as que já tinham corrido ficaram como estavam.
- A página do lobby mostra "PP máximo 600 (acima dá DSQ)" na linha das regras principais. Mudar o valor avisa grid e fila ("PP máximo").
- **Quem correr com o carro acima do limite é desclassificado:** o host marca DSQ no resultado. O site não sabe o PP do carro de cada piloto: nada é automático.

### 41.3 Implementação
- **Banco:** migration `20261010000000_modelos_pp_maximo.sql`: `validar_configuracoes` aceita `pp_maximo` e limpa `carros_permitidos`; `editar_lobby` cita "PP máximo". `20261013000000_competitiva_sem_pp.sql`: `criar_lobby` e `editar_lobby` deixam de exigir o PP na competitiva e tiram a chave se ela vier; limpa as competitivas agendadas.
- **Site:** `modelosDigitados` e os limites em `src/lib/carros.ts`; campos em `CriarLobby.tsx` (valem também para o lobby salvo); `CartaoPista.tsx`.
- **Testes:** `supabase/tests/carro_dupla.sql` e `tests/carros.test.ts`.

---

## 42. Evento (decidido com o Vitor em 10/10; cálculo do PI 4.1; v1.31.0)

Série de corridas competitivas, montada pelo administrador, em que os pontos valem mais no ranking geral. Quem soma mais pontos no evento ganha um selo definitivo no perfil, com o nome do evento.

### 42.1 Criar e alterar (só o administrador)
- Tela **Eventos** (`/admin/eventos`; item no grupo Administração do Início e nas Configurações): **nome** (3 a 60 caracteres), **multiplicador** e **quais lobbies** fazem parte.
- **Multiplicador por evento:** a tela oferece 1,5×, 2×, 2,5× e 3×; o banco aceita acima de 1 até o parâmetro `evento_multiplicador_max` (3).
- **Lobbies:** o administrador marca competitivas **já agendadas**, de qualquer host, que **ainda não começaram** e que não estão em outro evento (um lobby fica em um evento só). O lobby não muda: continua do host dele.
- Ao entrar ou sair de um evento, quem está no grid e na fila do lobby é avisado.
- **Depois que o lobby começa**, ele não entra nem sai mais do evento, e o multiplicador do evento não muda (os pilotos largaram sabendo quanto valia, e uma correção de resultado refaz a conta com o mesmo valor). O nome pode mudar sempre.
- **Excluir** só enquanto nenhuma corrida do evento começou.

### 42.2 O que muda no PI
- Só os **pontos da posição** são multiplicados: com 2×, o 1º leva 50 e o último que terminou leva 0 (`pontos = 25 × multiplicador × (N − posição) ÷ (N − 1)`).
- **DNF e DSQ (−15) e DNS (−25) continuam iguais.** Quem correu fora da lista continua com 0.
- Competitiva que virou amistosa (menos de 6 pilotos, ou tipo mudado pelo comissário) não dá pontos, como sempre.
- Vale só nos modos de pontos (`modo_pontos` 1 e 2); no Elo guardado (modo 0) o evento não tem efeito.
- É o **cálculo 4.1** (`docs/versoes-pi.md`): as corridas fora de evento não mudam.

### 42.3 O que o piloto vê
- **Lista de lobbies:** o selo "Vale PI" vira "Evento · PI 2×".
- **Página do lobby:** selo "Evento · pontos 2×" (abre a página do evento) e uma linha explicando.
- **Conferência do resultado:** a prévia do PI já sai multiplicada, com o aviso do evento.
- **Página do evento** (`/evento/:id`, todos os logados): nome, multiplicador, as corridas (sem as canceladas) e **Pontos no evento**: a soma do que cada piloto ganhou ou perdeu de PI nas corridas do evento (punições entram na soma).

### 42.4 Selo do vencedor
- Na página do evento, o administrador clica em **"Encerrar evento"** depois da última corrida (e do prazo de contestação). Só encerra com todas as corridas não canceladas com resultado publicado e PI processado.
- Quem tem **a maior soma de pontos** ganha o selo. **Empate: todos os empatados ganham.** Se ninguém tem soma positiva, não encerra.
- O selo aparece no **perfil** ("🏆 nome do evento", abre a página do evento) e é **definitivo**. O vencedor recebe um aviso.
- Evento encerrado não ganha nem perde lobbies; só o nome pode mudar (o selo acompanha o nome).
- Se um resultado for corrigido depois, o administrador usa **"Refazer a conta do selo"**: o selo vai para quem ficou em primeiro (único caso em que alguém o perde).
- É um dos **títulos** da seção 40.3 (junto de Campeão, Ignição, Líder do turno e Zebra).

### 42.5 Implementação
- **Banco:** migration `20261010010000_evento.sql`.
  - Tabelas `evento`, `evento_lobby` (um lobby, um evento) e `evento_selo`; leitura para todos os logados.
  - `salvar_evento` (cria ou altera, com a lista completa dos lobbies), `excluir_evento`, `encerrar_evento` (só o administrador) e `evento_classificacao`.
  - `pi_proxima_corrida` entrega `pontos_maximo` já multiplicado para a corrida de evento; a Edge Function `processar-pi` e `_shared/pi.ts` não mudam.
  - Parâmetros `evento_multiplicador_max` = 3 e `versao_calculo_pi` = 4.1.
- **Site:** `src/lib/eventos.ts`, `src/paginas/Eventos.tsx` (telas Eventos e página do evento), `LobbyDetalhe.tsx`, `Lobbies.tsx`, `Resultado.tsx` (prévia), `Perfil.tsx` (selo), `Avisos.tsx`.
- **Testes:** `supabase/tests/evento.sql` ("OK: evento passou") e o caso de evento em `tests/pi.test.ts`.
- **Pendente:** incluir o evento no guia do PI (`docs/guia-pi/guia-pi.html` e o PDF no Storage).

---

### 42.6 Evento com inclusão automática (pedido do Vitor em 28/10; v2.18.0)
Pedido: "todos os lobbies de Fórmula 1 até dia 04 ganham o dobro de pontos".
- O evento pode ter uma regra de inclusão: `evento.inclui_jogo` (`gt7` ou `f1`) e `evento.inclui_ate`. Toda **competitiva** daquele jogo com a largada até `inclui_ate` entra sozinha no evento (gatilho `evento_incluir_automatico`: ao criar, ao virar competitiva ou ao mudar o horário); adiada para depois do prazo (ou que deixa de ser competitiva) antes de largar, sai. Lobby que começou não entra nem sai, como no resto da seção 42. A amistosa nunca entra.
- **Semana da F1** (migration `20261028020000_evento_f1_dobro.sql`): 2×, competitivas de F1 com largada até **04/11/2026, 23:59 de Brasília**. Como em todo evento, só os pontos da posição dobram; DNF, DSQ, DNS e os bônus da classificação não. O selo vai para quem somar mais, no encerramento pelo administrador (`/admin/eventos`, depois de 04/11 e com os resultados publicados).
- Ainda sem tela: a regra é posta pelo banco. Editar o evento em `/admin/eventos` mantém a regra (o `salvar_evento` não mexe nela).
- Teste `supabase/tests/evento_automatico.sql` ("OK: evento automático passou").

### 42.7 Evento fixo com rodada por turno (pedido do Vitor em 04/11; v2.33.0)
Pedido: "criar um evento e manter ele lá [Coruja, Endurance, F1] e poder incluir corridas desse evento ao longo do round que estiver ativo", em vez de criar um evento novo a cada vez. Decisões do Vitor: a rodada é o **turno de 30 dias**; só o **campeão da rodada** ganha a insígnia; os eventos que já existem ficam como estão; a faixa do campeão fica na carta **até o fim do turno seguinte**.
- **Evento fixo** (`evento_serie`: nome de 3 a 48 caracteres e multiplicador), criado e alterado pelo administrador em `/admin/eventos` (bloco "Eventos fixos", acima dos "Eventos avulsos", que são os de antes).
- **Rodada:** uma linha de `evento` por turno (`evento.serie_id`, `evento.turno_numero`), criada quando entra a primeira corrida daquele turno, com o nome "Coruja · Turno 2". Tudo da seção 42 vale nela: multiplicador, página do evento, classificação e insígnia (o nome da insígnia é o da rodada).
- **Corridas:** o administrador marca as competitivas no evento fixo (`salvar_evento_serie`, com a lista completa, como no `salvar_evento`); cada uma vai para a rodada do **turno da largada**: o turno aberto ou o seguinte. Mais longe que o próximo turno, não entra ("inclua mais perto da data"). Adiada para outro turno antes de largar, muda de rodada sozinha; para depois do próximo turno, sai do evento com aviso (gatilho `evento_serie_reposicionar`).
- **Nome e multiplicador** mudam nas rodadas abertas; a rodada que já teve corrida fica com o multiplicador de antes (a mudança vale para as próximas).
- **Fecha sozinha:** depois do fechamento do turno, quando todas as corridas da rodada têm o PI processado, a insígnia vai para quem somou mais (empate: todos), com aviso (`evento_serie_encerrar_pendentes`, chamada pelo `turno_tick`). Sem ninguém com pontos, encerra sem insígnia. Antes do fechamento do turno, o "Encerrar evento" recusa ("fecha sozinha"); depois, o "Refazer a conta da insígnia" continua com o administrador.
- **Faixa da carta** (seção 48.5): o campeão da rodada do Turno N fica com a faixa até o Turno N+1 fechar.
- **Excluir** o evento fixo só enquanto nenhuma corrida dele começou e nenhuma rodada encerrou (`excluir_evento_serie`).
- **Semana da F1:** vira a rodada do Turno 1 do evento fixo **Fórmula 1** (2×) na revisão do fechamento do Turno 1, com o Vitor (depois da meia-noite de 05/11; SQL em documento interno); só então fecha e o campeão fica com a faixa até o Turno 2 fechar. Coruja e Endurance o administrador cria na tela.
- **Banco:** migration `20261104000000_evento_fixo.sql` (`evento_serie`, `evento_serie_turno_de`, `evento_serie_rodada`, `salvar_evento_serie`, `excluir_evento_serie`, `evento_entregar_selo`, `evento_tem_pendente`, `encerrar_evento`, `evento_serie_encerrar_pendentes`, `turno_tick`, `carta_faixa`). **Site:** `src/lib/eventos.ts` (`carregarSeries`, `lobbiesDaSerie`, `rodadaAtual`), `src/paginas/Eventos.tsx` (`FormSerie`, texto da rodada na página do evento).
- Teste `supabase/tests/evento_fixo.sql` ("OK: evento fixo passou").

### 42.8 Evento automático por pista: VICE CITY BABY (pedido do Vitor em 10/11)
Pedido: "todos os lobbies criados em corridas dos EUA; os 10 melhores nos pontos totais ganham a carta Vice City", até 19/11 (lançamento do GTA 6).
- A regra automática da 42.6 ganha a **lista de pistas** (`evento.inclui_pistas`, padrões comparados com `lobby.pista` sem diferença de maiúsculas). Com ela, `inclui_jogo` pode ficar vazio (vale GT7 e F1). Entra a **competitiva** com a pista da lista e a largada até `inclui_ate`; trocar a pista antes de largar tira ou põe no evento (o gatilho `evento_incluir_automatico` olha também a pista; a conta fica em `evento_regra_casa`). Lobby que começou não entra nem sai, e um lobby fica em um evento só.
- **VICE CITY BABY:** 3×, largada até **19/11/2026, 23:59 de Brasília**. Pistas: Daytona, Road Atlanta, Watkins Glen, Laguna Seca, Willow Springs e Blue Moon Bay (GT7); Miami, Circuit of the Americas e Las Vegas (F1). Tinha sido criado como evento fixo; virou avulso para acabar no dia 19.
- **Prêmio (seção 42.9, entrega automática):** no encerramento, os **5 com mais pontos** no evento (empate no 5º: todos; o Vitor trocou de 10 para 5 em 10/11) ganham a **carta Vice City** (layout da Loja, para sempre, efeito de tazo antigo holográfico); o 1º leva também a insígnia do evento, como sempre. **Só concorre quem é do Piloto Plus para cima** no encerramento (o plano vigente, venha de onde vier: pago, teste grátis, dado pelo administrador ou pelo apoio ao paddock; decisão do Vitor em 10/11): o Top 5 sai só deles. Quem é do plano Piloto corre normalmente e ganha os pontos 3× no PI, só fica fora da disputa da carta. A insígnia do evento continua indo para o 1º geral, como em todo evento. A arte vem do Vitor; a entrega entra numa migration à parte.
- **Chamada no app (v2.63.0):** tela de novidade (seção 6.2, chave `vice_city_baby`) uma vez por piloto, do GT7 e do Xbox, até o fim do evento: a carta do próprio piloto no Escudo Vice City girando em 3D, o que vale, as pistas, o prêmio e "Ver lobbies" / "Conhecer os planos" (só no plano Piloto) / "Agora não"; depois da Copa GOJIRA na fila das telas. `src/componentes/NovidadeViceCity.tsx`, `NOVIDADE_VICE_CITY` e `VICE_CITY_ATE` em `src/lib/novidades.ts`; prévia em `/admin/previa-vice-city`. Aviso com push a todos em 10/11 (`enviar_novidade`). Imagens para o Instagram em `docs/prototipo/VICE CITY BABY/`: `instagram-vice-city-baby.png` (feed, 1080 × 1350) e `stories-vice-city-baby.png` (stories, 1080 × 1920).
- Migration `20261110060000_evento_vice_city.sql`; casos novos em `supabase/tests/evento_automatico.sql`. Os testes que criam competitiva em pista dos EUA fecham os eventos automáticos no começo (desfeito no fim).

### 42.9 Prêmio de carta no evento (pedido do Vitor em 10/11)
- O evento pode ter um **prêmio da Garagem** (seção 73): `evento.premio_item` (um item da loja), `premio_top` (quantos ganham) e `premio_so_plus` (só concorre quem é do Piloto Plus para cima, pelo plano vigente no encerramento: `plano_vigente` diferente de Piloto, o que inclui teste grátis, plano dado pelo administrador e plano pelo apoio ao paddock). Sem tela: posto pelo banco.
- **Ao encerrar**, os `premio_top` com mais pontos (positivos) entre quem concorre ganham o item para sempre (empate no último lugar do corte: todos entram), com aviso que leva ao Editar perfil (`/piloto/<id>/editar`, "Minhas cartas", seção 73.12). **Uma vez só** (`premio_entregue_em`): "Refazer a conta da insígnia" mexe só na insígnia. A insígnia segue a regra de sempre (o 1º geral, de qualquer plano).
- **Encerra sozinho** o evento avulso com prêmio e prazo (`inclui_ate`): pelo `turno_tick`, depois do prazo, com todas as corridas com o PI processado, o prazo de contestação de todas acabado (`contestacao_prazo_horas` após a publicação) e nenhuma contestação aberta (`evento_premio_encerrar_pendentes`). Ninguém com pontos: encerra sem insígnia nem prêmio. Evento sem prêmio continua encerrado pelo administrador.
- **VICE CITY BABY:** Escudo Vice City (seção 73.11) para o Top 5 do Plus para cima.
- Migration `20261110090000_evento_premio_carta.sql` (`evento_premiados`, `evento_entregar_premio`, `evento_entregar_selo`, `evento_premio_encerrar_pendentes`, `turno_tick`); casos novos em `supabase/tests/evento.sql`.

## 43. Competitiva com carro livre e sem BoP, só para o administrador (pedido do Vitor em 10/10; v1.31.1)

- **Só o administrador** pode criar e editar uma competitiva **sem categoria** ("Livre (sem categoria)", carro livre) e com o **BoP desligado**. As duas opções aparecem na etapa Carros do Criar lobby só para ele.
- Para os outros pilotos nada muda: a competitiva exige uma categoria Gr. e o BoP fica sempre ligado.
- O resto da competitiva vale igual: PP máximo obrigatório, pneus de Corrida, parada informada, mínimo de 6 pilotos, print e PI. Serve, por exemplo, para as corridas de um evento (seção 42) com carros de rua ou de categorias misturadas.
- O cartão da pista mostra "Carro livre · BoP desligado".
- **Lobby salvo** (v1.31.3): o administrador salva esse lobby como modelo e o usa de novo, com carro livre e sem BoP (migration `20261010030000_lobby_salvo_livre_admin.sql`). Para os outros, o molde de competitiva continua exigindo categoria e BoP.
- **Implementação:** migration `20261010020000_competitiva_livre_admin.sql` (tira o `check` da tabela `lobby`; `criar_lobby` e `editar_lobby` fazem a exceção com `eh_administrador()`); `CriarLobby.tsx`, `CartaoPista.tsx`; caso novo em `supabase/tests/evento.sql`.

### 40.8 Líderes do turno (decidido com o Vitor em 11/10; implementado em 11/10, v1.35.0; ver 40.9)
A cada **fechamento de turno** (seção 30.4), o sistema parabeniza os destaques e guarda a contagem ao longo dos turnos.

- **Top 1 de cada divisão:** o piloto de **maior PI dentro de cada divisão** no fechamento (Ignição, Combustão, Chama e Faísca; até 4 por turno), pelos dados de `turno_classificacao` (menor `posicao` entre os de mesma `divisao_nova`; o desempate é o do fechamento). O piloto recebe o selo **"Top 1 da [divisão]"**, com **contador** por divisão ("Top 1 da Chama ×3") e os turnos em que foi.
- **Maior progressão** (decidido em 11/10): o piloto que **mais ganhou posições no ranking** entre o início e o fim do turno ("subiu 14 posições"); não depende de quantas corridas fez. Um por turno, em qualquer divisão; também com contador. Só concorre quem estava no ranking no início **e** no fim do turno (no Turno 1, o início é a classificação de 06/10); no empate vale a melhor posição final (confirmado em 11/10).
- **Mínimo de pilotos por divisão:** não tem por enquanto (a pensar depois; as divisões estão funcionando bem).
- O termo no app continua **"divisão"** (não "elo").
- **Como parabeniza** (peças desenhadas em 11/10 no esboço https://claude.ai/artifact/GtYkvf2NzWFajAd17yEFw8): aviso ao premiado (sininho e push); aviso a todos de que o turno fechou; cartão dos líderes no Início e no Ranking por 7 dias; página **Hall dos líderes** com todos os turnos e quem mais liderou; imagem pronta para compartilhar, com a raposa.
- Vale desde o **Turno 1** (o primeiro turno de 30 dias, em andamento em 11/10). O turno 0 (classificação inicial de 06/10) não gera líderes.
- **Peças no esboço** (segunda linha de telas): "Fechamento do turno: aviso e cartão no Início", "Hall dos líderes" e "Imagem para compartilhar" (1080 × 1350). O selo do Top 1 é a raposa na **cor da divisão** (Ignição creme, Combustão vermelho, Chama laranja, Faísca âmbar), com as três caudas e o número 1 no rosto.

### 40.9 Implementação em etapas (plano aprovado pelo Vitor em 11/10)
Tudo atrás do parâmetro **`modulo_selos`** (0 = só o administrador vê; 1 = todos; **hoje 1: liberado para todos em 12/10**, migration `20261012080000_insignias_todos.sql`). Etapas: **1.** indicadores e componente do selo (feita, v1.33.0); **2.** perfil novo (feita, v1.34.0); **3.** líderes do turno, Hall e imagem (feita, v1.35.0); **4.** Comparar (feita, v1.36.0).

**Etapa 1 (11/10, v1.33.0)**
- **Banco:** migration `20261011020000_selos_indicadores.sql`.
  - Parâmetros: `modulo_selos` e os 36 marcos (`selo_<selo>_<nivel>`: largada, vencedor, podio, sequencia, volta, viajante, anfitriao, presenca, dupla × bronze, prata, ouro, lenda).
  - `perfil_indicadores(piloto)`: devolve os 9 números e os títulos (Campeão, Ignição, Zebra). **Calculado na leitura**, a partir dos resultados publicados: nada é guardado, e uma correção de resultado já refaz a conta (é assim que o marco "cai" na seção 40.1).
  - `ve_selos()`: o administrador sempre; os outros com `modulo_selos` = 1.
  - `corrida_time_vencedor(lobby)`: a mesma conta de `src/lib/times.ts` (seção 35.5), no banco, para o selo Dupla.
  - `campeonato_classificacao_interna`: a classificação sem a conferência de membro, para o título de Campeão aparecer no perfil de qualquer um; `campeonato_classificacao` continua só para os membros do paddock.
  - O cálculo do PI, das divisões e do ranking não muda (a versão do cálculo continua 4.2).
- **Site:** `src/lib/selos.ts` (níveis, progresso, "faltam N", os 3 em destaque; puro), `src/lib/indicadores.ts` (leitura), `src/componentes/SeloRaposa.tsx` (um componente só: marco com nível, título e Top 1 da divisão; SVG, sem bitmap) e a tela **Selos** do administrador (`/admin/selos`, em Configurações → Administração): a folha de selos com os marcos em vigor e a conferência dos indicadores de qualquer piloto.
- **Testes:** `supabase/tests/selos.sql` ("OK: selos passou") e `tests/selos.test.ts`.

**Como cada número é contado (decisões tomadas pelo Claude na implementação; revisar)**
- **Competitiva** = corrida que valeu PI (tipo final competitiva, cálculo completo). A competitiva que virou amistosa por ter menos de 6 pilotos não conta, nem a etapa de campeonato, nem a competitiva de teste do administrador com o módulo PI desligado.
- **Sequência limpa:** a maior sequência de competitivas terminadas (FIN). DNF, DSQ e DNS quebram; a falta (DNS) na competitiva que virou amistosa também quebra.
- **Viajante:** pistas diferentes pelo nome da pista no lobby, sem diferenciar maiúsculas e espaços nas pontas.
- **Anfitrião:** conta para quem é o host do lobby quando o resultado é publicado.
- **Presença** (confirmado pelo Vitor em 11/10): lobby de qualquer tipo, não cancelado, que já começou, com o piloto no grid e presença confirmada; quem leva DNS naquele lobby não conta.
- **Dupla:** o time de maior pontuação; se ninguém do time terminou, não vence.
- **Campeão:** 1º do seu grupo num campeonato terminado, com pontos e com **pelo menos 2 etapas com resultado** (evita o título num campeonato encerrado na primeira etapa).
- **Ignição** (confirmado em 11/10): conta a partir do Turno 1; a classificação inicial de 06/10 (turno 0) não conta.
- **Zebra** (confirmado em 11/10): venceu com PI **menor** que o dos outros dois do pódio, pelo PI de antes da corrida; PI igual não é zebra.
- **Comparar** (confirmado em 11/10): com `modulo_planos` = 0 fica aberto a todos; vira exclusivo do Piloto Elite quando for 1. O administrador sempre vê.
- **Selos em destaque:** só os já conquistados; no empate de nível, o mais perto do próximo nível.

**Etapa 2: perfil novo (11/10, v1.34.0)**
- Só o site muda (nada no banco): `src/paginas/Perfil.tsx`, `src/componentes/IndicadoresPerfil.tsx` (Selos em destaque, bloco Indicadores e bloco Títulos) e `src/componentes/CapaPiloto.tsx` ("desde").
- **Quem ainda não enxerga o módulo (`modulo_selos` = 0) vê o perfil de antes, sem nenhuma mudança.** Quem enxerga vê, de cima para baixo: cabeçalho com "GT7: nome · desde mês/ano" e a linha Selos em destaque; Indicadores; Desempenho (PI); Títulos; Últimas corridas.
- **Decisões tomadas pelo Claude (revisar):**
  - A barra e o "faltam N" aparecem para o dono **e para o administrador** (regra "o administrador vê tudo").
  - Selos em destaque: a linha some enquanto o piloto não tem nenhum selo.
  - No bloco Desempenho, "Corridas, Vitórias, Pódios" saem (já estão nos indicadores); a linha "DNF · DSQ · faltas", o selo do turno e o gráfico ficam.
  - O selo de evento (seção 42.4) sai da linha do cabeçalho e vira o título **Evento**, com o nome de cada evento vencido (abre a página do evento); só aparece para quem tem. Campeão, Ignição e Zebra aparecem sempre, apagados enquanto o piloto não tem.
  - "Disputados" e "Criados" (lobbies de qualquer tipo) deixam de aparecer: Presença e Anfitrião ficam no lugar, com outra conta (Presença exige confirmação; Anfitrião só competitiva com resultado).
  - **O botão "Comparar comigo" ficou para a etapa 4**, junto com a tela (não faz sentido um botão que não abre nada).
  - No celular os indicadores ficam em 2 colunas e os títulos em 2; em tela larga, 3 e 4.

**Etapa 3: líderes do turno (11/10, v1.35.0)**
- **Banco:** migration `20261011030000_lideres_turno.sql`.
  - Tabela `turno_lider` (um Top 1 por divisão e uma progressão por turno; leitura só para quem enxerga os selos), a marca `turno.lideres_em` e o parâmetro `lideres_cartao_dias` (7).
  - `turno_premiar(turno)`: grava os líderes de um turno fechado a partir de `turno_classificacao`. O Top 1 é a menor `posicao` entre os de mesma `divisao_nova`. A progressão compara a posição com a do fechamento anterior (no Turno 1, a classificação de 06/10): só quem está nos dois, só quem ganhou posição; no empate, a melhor posição final. Pode ser chamada de novo (refaz a lista e não repete o aviso).
  - `turno_premiar_pendentes()`: chamada pelo relógio (`turno_tick`) logo depois de `turno_fechar`. **O fechamento não muda**: a premiação roda depois dele, e um erro nela só gera um aviso no log, sem impedir o fechamento nem o reinício do PI.
  - `perfil_indicadores` passa a devolver também os títulos `top1` (por divisão, com os turnos) e `progressao`.
- **Site:** `src/lib/lideres.ts` (agrupamento por turno, "quem mais liderou", regra do cartão; puro), `src/componentes/Lideres.tsx` (cartão do Início e do Ranking, turno no Hall, botão Compartilhar), `src/paginas/Lideres.tsx` (Hall dos líderes, `/lideres`), `src/lib/imagemLider.tsx` (imagem 1080 × 1350 desenhada no navegador, sem servidor) e os títulos novos no perfil.
- **Testes:** `supabase/tests/lideres_turno.sql` ("OK: líderes passou") e `tests/lideres.test.ts`.
- **Decisões tomadas pelo Claude (revisar):**
  - **Aviso a todos:** não foi criado um aviso novo. O fechamento já avisa cada piloto ("Turno N fechado: você..."), e esse aviso abre o Ranking, onde está o cartão dos líderes. Um segundo aviso seriam dois pushes seguidos para todo mundo.
  - **Aviso ao premiado** (sininho e push; abre o Hall): só é enviado com `modulo_selos` = 1. Com o módulo fechado os líderes são gravados do mesmo jeito, sem aviso (o piloto não veria o selo).
  - **Compartilhar:** a imagem é do próprio premiado (botão no cartão e no Hall). O administrador pode gerar a de qualquer líder, no Hall. Onde o aparelho não tem "compartilhar com imagem", o site baixa o arquivo.
  - **Progressão sem ninguém subindo** (ou sem fechamento anterior): o turno fica sem Maior progressão.
  - **Quem mais liderou:** soma os Top 1 de qualquer divisão; no empate, mais vezes na divisão mais alta.
  - **Datas do turno** no horário de Brasília (o Turno 1 aparece como "05/10 a 04/11", porque começou às 23:58 de 05/10).
  - Resultado corrigido depois do fechamento não muda os líderes (a classificação do fechamento é uma foto, seção 30.9).

**Etapa 4: Comparar (11/10, v1.36.0)**
- **Banco:** migration `20261011040000_comparar.sql`.
  - Parâmetros `comparar_piloto` = 0, `comparar_plus` = 0, `comparar_elite` = 1 e `comparar_lider` = 1, no padrão de `cota_plano` (só valem com `modulo_planos` = 1; o administrador nunca entra).
  - `pode_comparar()`: enxerga os selos e tem a comparação no plano. `comparar_pilotos(outro)`: os dois lados (PI, posição, eventos vencidos, indicadores e títulos); recusa quem não pode, o próprio piloto e piloto que não existe.
- **Site:** botão **"Comparar comigo"** no cabeçalho do perfil de outro piloto; tela `/comparar/:id` (`src/paginas/Comparar.tsx`, contas em `src/lib/comparar.ts`): os dois pilotos, o placar de indicadores na frente (com os empates), os 9 indicadores lado a lado com o nível de cada um, o PI com a posição no ranking e os títulos.
- **Testes:** `supabase/tests/comparar.sql` ("OK: comparar passou") e `tests/comparar.test.ts`.
- **Decisões tomadas pelo Claude (revisar):**
  - **Líder do Paddock também compara** (a tabela de planos do documento interno, marca o "Você x ele" para Elite e Líder).
  - Quem não tem a comparação no plano **vê o botão** e, ao tocar, uma tela explicando que é do Piloto Elite, com o link para os planos (se a tela de planos estiver aberta para ele). Ver os indicadores no perfil continua grátis.
  - Na frente = número maior; iguais = empate. O PI e os títulos aparecem embaixo e **não entram no placar**.
  - O total de títulos soma Campeão, Ignição, Top 1 (todas as divisões), Maior progressão, Zebra e eventos vencidos.
  - Com o módulo PI escondido, o quadro do PI some da comparação.

---

## 44. Passar o host do lobby (pedido do Vitor em 11/10; v1.37.0)

O host que não vai poder cuidar do lobby passa a função para um piloto do grid, em vez de cancelar. Antes disso a única saída do host era desfazer o lobby (seção 5.5).

### 44.1 Regras
- **Quem passa:** só o **host**. O **administrador** passa o host de qualquer lobby. Líder e moderadores de paddock não passam o host de um lobby que não é deles (eles já agem como host pelas permissões da seção 18).
- **Para quem:** um piloto que está no **grid** daquele lobby (quem está no grid já tem o nome no GT7 e, em lobby de paddock, já é membro).
- **Com aceite:** o host **convida**; o convidado **aceita ou recusa** no próprio lobby (recebe um aviso). Enquanto ele não responde, nada muda. Um convite por vez; o host pode cancelar o convite e convidar outro.
- **Até a largada**, como editar, adiar e cancelar. Convite sem resposta vence na largada.
- **Uma vez só por lobby** (parâmetro `passar_host_max` = 1; pedido do Vitor em 11/10, depois de a primeira versão sair com 2): quem recebeu o host não passa adiante. O administrador também respeita. Convite recusado ou cancelado não conta: só a troca feita.
- **Etapa de campeonato fica de fora:** o host é a organização do paddock (seção 38).
- **Código da sala:** no GT7 a sala é de quem a abre, então o código antigo é **apagado** na troca. Se o lobby já tinha código, ou se a confirmação de presença já abriu (30 min antes), o convidado **precisa informar o código da sala dele para aceitar**; antes disso o código é opcional no aceite e segue a regra normal (obrigatório até a confirmação abrir).
- **Depois da troca:** o novo host fica com tudo que é do host (código da sala, confirmar presença de piloto, editar, adiar, cancelar, remover piloto, resultado e print) e passa a ter a presença confirmada. O **antigo host continua no grid como piloto**, com as regras de qualquer piloto (pode sair; a saída perto da largada gera falta como para os outros).
- **Avisos:** o convidado ("quer passar o host para você"); o host, se o convite for recusado; **grid e fila** quando a troca acontece ("o host agora é X", com o aviso de sala nova quando havia código).
- **Histórico:** cada convite fica guardado (quem convidou, quem era o host, para quem, quando e o que foi respondido); o host do lobby e os comissários enxergam.

### 44.2 O que acompanha
- **Cota de lobbies por dia (seção 29.2):** passa a contar por **quem criou** o lobby (`lobby.criado_por`, preenchida na primeira troca). Sem isso, criar e passar adiante liberaria a cota.
- **Selo Anfitrião (seção 40.2):** conta para quem é o host quando o resultado é publicado, ou seja, para quem recebeu o lobby.
- Minhas corridas → Criados mostra o lobby para o host atual.

### 44.3 Liberação e parâmetros
- `modulo_passar_host`: 0 = só o administrador; 1 = todos. **Hoje 1, liberado para todos em 11/10** (decisão do Vitor; migration `20261011060000_passar_host_todos.sql`).
- `passar_host_max` = 1 (migration `20261011070000_passar_host_uma_vez.sql`).

### 44.4 Fica de fora (a decidir se um dia fizer falta)
- Passar o host **depois da largada** (para outro piloto publicar o resultado): hoje o comissário já assume a corrida sem resultado depois de 24 h.
- Trocar o host sem aceite.

### 44.5 Implementação
- **Banco:** migration `20261011050000_passar_host.sql`: coluna `lobby.criado_por`; `exigir_cota_lobby` contando por quem criou; tabela `lobby_host_convite`; `pode_passar_host`, `passar_host`, `responder_passar_host` e `cancelar_passar_host`. As outras funções não mudam: todas leem o host de `lobby.host_id` na hora.
- **Site:** `src/componentes/PassarHost.tsx` (o convite no topo do lobby, para o convidado; "Passar o host" em Gerenciar lobby, para o host) e `LobbyDetalhe.tsx`.
- **Teste:** `supabase/tests/passar_host.sql` ("OK: passar host passou").
- **Decisões tomadas pelo Claude (o Vitor disse "faça isso" sobre as regras recomendadas; revisar):** aceite obrigatório; só até a largada; Anfitrião para quem recebeu; código da sala obrigatório no aceite quando já havia código ou a confirmação já abriu (para ninguém perder a vaga por não conseguir confirmar); convite vencido na largada fica guardado como pendente (o site deixa de mostrar).

## 45. Registro dos lobbies (pedido do Vitor em 11/10; v1.39.0)

Documento para as contestações: o que aconteceu em cada lobby, com o horário. Antes, a inscrição só guardava o estado atual de cada piloto no lobby: quem saía e voltava sobrescrevia a própria linha, e não dava para provar a ordem dos fatos.

### 45.1 O que é anotado
- **Lobby:** criado (host, tipo, pista, largada, vagas), adiado (de quando para quando), cancelado (pelo host ou pelo sistema) e host trocado.
- **Piloto:** entrou no grid, entrou na fila, subiu da fila para o grid (com "isento de DNS" quando for o caso), saiu (do grid ou da fila; se a presença estava confirmada; se gera DNS), removido pelo host ou pela organização, perdeu a vaga por não confirmar, ficou na fila até a largada e confirmou a presença (pelo piloto ou pelo host). Desde 12/10, também o DNS retirado ou devolvido pelo comissário (seção 20.4a).
- Cada linha tem o **horário** (com segundos), o piloto e **quem fez** (o próprio piloto, o host, o administrador; em branco quando foi o sistema, pelo relógio).
- Vale para todo lobby (competitiva, amistosa, paddock, etapa de campeonato), **a partir de 11/10**. Dos lobbies anteriores só existe o estado final; os que ainda não tinham largado em 11/10 entraram com a criação e com quem estava no grid e na fila naquele momento.
- Resultado, correção e mudança de tipo continuam no histórico que já existia (`log_edicao_resultado`).

### 45.2 Onde fica
- **Em arquivos de texto na máquina do Vitor**, para não ocupar o banco: `registros/lobbies/` (fora do git), **um arquivo por lobby**, com o nome `AAAA-MM-DD_nome-do-lobby_<início do id>.txt` e os horários de Brasília.
- O banco não grava arquivo na máquina de ninguém, então ele **segura as linhas até serem baixadas** (tabela `lobby_registro`). O comando **`npm run registro`** baixa o que há de novo e acrescenta nos arquivos; desde 31/10 marca o que baixou e só apaga do banco o baixado há mais de 15 dias (45.4). `npm run registro -- --manter` baixa sem apagar.
- Enquanto o comando não roda, nada se perde: as linhas ficam no banco (cada uma ocupa perto de 200 bytes). Rodar quando precisar do documento ou de tempos em tempos.
- No banco, só os comissários e o administrador leem a tabela. Desde 31/10 o site mostra o registro aos comissários (45.4).

### 45.3 Implementação
- **Banco:** migration `20261011080000_registro_lobby.sql`: tabela `lobby_registro` (sem chave estrangeira, com os nomes copiados como estavam na hora: a linha sobrevive ao lobby e à conta) e os gatilhos `registrar_lobby_mudou` (em `lobby`) e `registrar_inscricao_mudou` (em `inscricao`). Nenhuma função do lobby mudou.
- **Máquina:** `scripts/registro-lobbies.mjs` (usa o Supabase CLI linkado, como o backup).
- **Teste:** `supabase/tests/registro_lobby.sql` ("OK: registro passou").

### 45.4 Registro do lobby no site, para os comissários (pedido do Vitor em 31/10; v2.24.0)
- **Onde:** no **Painel do comissário**, dentro de cada cartão aberto (contestação, incidente e sem resultado), e no fim da **página do lobby**, só para os comissários e o administrador: bloco recolhido **"Registro do lobby"**. Ao abrir, a lista com o horário de Brasília (com segundos) e o mesmo texto do arquivo ("X entrou no grid", "X saiu (do grid; presença confirmada)", "LOBBY ADIADO — por Y"…); os eventos do lobby em destaque.
- **Quanto tempo:** o `npm run registro` não apaga mais na hora o que baixa: marca a linha (`lobby_registro.baixado_em`) e só apaga as baixadas há mais de **`registro_banco_dias` (15)**, prazo que cobre a contestação, o incidente e os 7 dias do sem resultado. Linha que ainda não foi baixada fica no banco, como antes. Os lobbies baixados antes de 31/10 só estão no arquivo; a tela diz isso quando não acha nada.
- **Site:** `src/componentes/RegistroLobby.tsx`, `src/lib/registroLobby.ts` (o texto de cada evento, igual ao de `scripts/registro-lobbies.mjs`: manter os dois iguais), `Supervisor.tsx` e `LobbyDetalhe.tsx`. **Banco:** migration `20261031050000_comissario_aviso_registro.sql` (coluna, índice por lobby e parâmetro; a leitura pelos comissários já existia).
- **Decisões tomadas pelo Claude (revisar):** 15 dias no banco depois de baixado; o comissário vê o registro de qualquer lobby, não só dos que estão no painel.
- **Decisões tomadas pelo Claude na 45.3 (revisar):** as linhas passam pelo banco antes de ir para o arquivo (não há outro jeito de pegar o evento na hora em que acontece); um arquivo por lobby; anotar também presença confirmada, adiamento, cancelamento e troca de host, além do que foi pedido (criação, entradas e saídas); o arquivo fica só na máquina do Vitor (a pasta do projeto está no OneDrive, que guarda uma cópia).

---

## 46. Classificação na competitiva: pole e posições ganhas (decidido com o Vitor em 12/10; cálculo do PI 4.3; etapa 1 publicada em 12/10, v1.41.0)

Pedido do Vitor (12/10): no fim da corrida competitiva, poder incluir a classificação, para o PI considerar o melhor tempo da classificação (a pole) e as posições ganhas no grid.

### 46.1 O que o host informa
- **Opcional**, só na **competitiva**, na tela de enviar (ou corrigir) o resultado.
- **Dois trechos** (pedido do Vitor em 12/10, depois da etapa 1): o envio passa a ter **"1 · Grid de largada"** e **"2 · Resultado"**, com as duas abas no alto da tela. O envio novo abre no trecho 1; a **correção abre no trecho 2**. Quem não tem a classificação liberada (seção 46.5) e a amistosa continuam com a tela única de sempre.
- **Trecho 1, Grid de largada:** a tela diz que é **opcional** e que, sem ele, a corrida vale como sempre. **"Informar o grid de largada"** abre a lista com todos os pilotos do lobby, na ordem em que entraram; o host arrasta até ficar igual ao grid da corrida. **O 1º é a pole.** O botão de baixo é **"Continuar sem o grid de largada"** ou **"Continuar: resultado da corrida"**.
- **Tempo da pole:** campo opcional (ex.: `1:35.123`), guardado só para constar. Tempo inválido trava a passagem para o trecho 2.
- **Trecho 2, Resultado da corrida:** print, leitura pela IA e ordem de chegada, como antes. No alto, a linha **"Grid de largada: informado, pole de X · alterar"** ou **"não informado (é opcional) · informar"** volta ao trecho 1 sem perder o que já foi montado.
- **Quem não largou** é marcado no trecho 2 (DNS): sai do grid sozinho e os de trás sobem uma posição. Voltando ao trecho 1, ele aparece sem número, com "não largou: fica fora do grid".
- **Ou todos, ou ninguém:** com o grid, todo piloto que largou precisa da posição de largada, sem repetir, e alguém precisa ter largado em 1º. **"Tirar o grid de largada"** volta ao envio de sempre.
- No trecho 2, cada linha da ordem de chegada mostra **"Pole"** ou **"Largou em Nº"** e as posições ganhas (▲) ou perdidas (▼); a prévia do PI da linha já vem com os bônus.
- **Etapa 2:** print da tela de classificação lido pela IA: seção 46.1a.

### 46.1a Print da classificação lido pela IA (pedido do Vitor em 12/10; etapa 2)
- No trecho **"1 · Grid de largada"**, acima da lista, fica a faixa **"Envie o print da classificação"**, igual à do print do resultado (miniatura, "+ Enviar print", "+ Outro", "Dica"). É **opcional**, como o grid.
- **"Ler o print"** manda o print para a IA (a mesma Edge Function `ler-print`, com outro texto de instrução), que devolve a ordem do grid. O site liga cada nome a um piloto do lobby pela mesma regra do print do resultado (nome no GT7 ou ID da PSN, tolerância de letras) e **monta o grid como rascunho**: os reconhecidos na ordem lida; quem é do lobby e não apareceu no print vai para o **fim da lista**. Se o print traz o tempo do 1º, o campo "Tempo da pole" vem preenchido.
- Depois da leitura, um aviso diz quantos pilotos foram lidos, quem não foi achado no print e os **nomes do print que não são do lobby** (ficam de fora). O host confere e arrasta o que faltar; nada é publicado pela leitura.
- **"Informar o grid na mão"** continua valendo, com ou sem print.
- **Guarda:** o print da classificação fica no mesmo espaço (`prints-resultado`), com `print_resultado.tipo` = `classificacao`, pelo mesmo prazo (30 dias após a publicação) e visto por quem vê o print do resultado (página do lobby e Painel do comissário, no bloco "Print da classificação"). Depois da publicação não pode ser removido pelo host.
- **Não vale como print do resultado:** a competitiva publicada pelo host continua exigindo o print da tela de resultado.
- **Limites:** até `prints_max` prints e `leitura_print_por_lobby` leituras **por tipo** (as leituras do grid não gastam as do resultado); o total do dia (`leitura_print_por_dia`) é um só. Precisa da leitura liberada (`modulo_leitura_print`) e da classificação liberada (`modulo_classificacao`); o administrador sempre pode.
- **Testado pelo Vitor em 12/10** com um print real da tela de classificação: a leitura funcionou.

### 46.2 O que muda no PI (só com a classificação informada)
- **Pole:** quem largou em 1º ganha **+2** (`pontos_pole`). Vale para quem terminou (FIN) e para quem não terminou (DNF: −15 + 2 = −13). **DSQ não leva.**
- **Posições ganhas:** só para quem **terminou** e **subiu**: `ganho = posição de largada − posição de chegada` (a chegada entre os que terminaram, como nos pontos da posição); cada posição vale **+0,5** (`pontos_posicao_ganha`), com teto de **+3** (`pontos_posicoes_teto`). **Perder posição não tira ponto** (quem termina continua nunca perdendo).
- Os bônus **somam** aos pontos da posição (seção 31) e entram no `delta_total`; ficam guardados à parte em `historico_pi.bonus_pole` e `historico_pi.bonus_posicoes`.
- **Corrida de evento** (seção 42): o multiplicador vale só para os pontos da posição; os bônus não são multiplicados.
- Só na competitiva que valeu PI (cálculo completo). **Sem a classificação, a corrida vale como na 4.2.** Nada é recalculado para trás.
- **Risco conhecido** (avisado ao Vitor em 12/10, que escolheu assim): pontuar posição ganha dá motivo para classificar mal de propósito. O teto de +3 e a pole valendo +2 limitam isso; se virar problema, `pontos_posicao_ganha` = 0 desliga só esse bônus.

### 46.3 Exemplo (caso de teste)
Seis pilotos, todos com 1300. Largada: A, B, C, D, E, F. Chegada: D, A, F, B; C não terminou (DNF); E desclassificado (DSQ). Quatro terminaram: pontos da posição 25 / 16,67 / 8,33 / 0.

| Piloto | Largou | Chegou | Pontos | Pole | Posições ganhas | Total |
|---|---|---|---|---|---|---|
| D | 4º | 1º | 25 | — | 3 × 0,5 = +1,5 | **+26,5** |
| A | 1º | 2º | 16,67 | +2 | — | **+18,67** |
| F | 6º | 3º | 8,33 | — | 3 × 0,5 = +1,5 | **+9,83** |
| B | 2º | 4º | 0 | — | — (perdeu 2) | **0** |
| C | 3º | DNF | — | — | — | **−15** |
| E | 5º | DSQ | — | — | — | **−15** |

Teto: quem larga em 10º e vence ganharia 9 × 0,5 = 4,5, mas leva +3.

### 46.4 O que o piloto vê
- Página do lobby, no resultado: **"Pole"** ou **"Largou em Nº"** e **"▲ N"** para quem ganhou posições. O PI da linha já vem com os bônus.
- **Fica para depois:** indicadores e selos de pole e de posições ganhas no perfil (seção 40) e o detalhe dos bônus no histórico do PI.

### 46.5 Liberação e parâmetros
| Parâmetro | Valor |
|---|---|
| `modulo_classificacao` | 0 = só o administrador (inicial); 1 = todos (**hoje 1**, aberto para todos em 12/10 por decisão do Vitor, depois de ele validar os dois trechos e a leitura do print; migration `20261012100000_classificacao_todos.sql`, v1.49.0) |
| `pontos_pole` | 2 |
| `pontos_posicao_ganha` | 0,5 |
| `pontos_posicoes_teto` | 3 |
| `versao_calculo_pi` | 4.3 |

### 46.6 Decisões tomadas na implementação (revisar)
- A pole que **não terminou** (DNF) leva o +2; a **desclassificada** (DSQ) não.
- Posições ganhas contam só para quem **terminou**.
- Os bônus **não** são multiplicados no evento, mas entram na soma de pontos do evento (que usa o total da corrida).
- Só o **tempo da pole** é pedido; os tempos dos outros ficam para o print (etapa 2).
- Corrigir o resultado **sem** a classificação (por quem não tem o módulo liberado) tira a classificação daquela corrida.
- Competitiva que virou amistosa por falta de pilotos guarda a classificação, mas ela não vale PI.

### 46.7 Implementação
- **Banco:** migration `20261012010000_classificacao.sql`: `resultado_corrida.posicao_largada` e `tempo_classificacao_ms`; `historico_pi.bonus_pole` e `bonus_posicoes`; parâmetros; `pode_classificacao()`; `publicar_resultado` (aceita e confere), `pi_proxima_corrida` (entrega a largada) e `pi_aplicar` (grava os bônus).
- **Cálculo:** `supabase/functions/_shared/pi.ts` (`bonusDasPosicoes`, `posicaoLargada`, `bonusPole`, `bonusPosicoes`); Edge Function `processar-pi` (precisa ser publicada de novo).
- **Site:** `src/paginas/Resultado.tsx` (trechos "Grid de largada" e "Resultado", prévia do PI), `src/paginas/LobbyDetalhe.tsx`, `usePodeClassificacao` em `src/lib/sessao.tsx`.
- **Testes:** `tests/pi.test.ts` (exemplo 46.3) e `supabase/tests/classificacao.sql` ("OK: classificação passou").
- **Print da classificação (46.1a):** migration `20261012090000_print_classificacao.sql` (`print_resultado.tipo`, `leitura_print.tipo`, `anexar_print` e `reservar_leitura_print` com `p_tipo`, `publicar_resultado` exigindo o print do tipo `resultado`); `PROMPT_CLASSIFICACAO` e `largadaDoPrint` em `supabase/functions/_shared/leitura.ts`; Edge Function `ler-print` (corpo com `tipo`; precisa ser publicada de novo); site em `Resultado.tsx`, `FaixaPrint.tsx`, `PrintsResultado.tsx`, `src/lib/prints.ts`, `LobbyDetalhe.tsx` e `Supervisor.tsx`. Testes: `tests/leitura.test.ts` e `supabase/tests/classificacao.sql`.

---

## 47. Limpeza diária do que é descartável (pedido do Vitor em 12/10; no ar desde 12/10)

Pedido do Vitor (12/10): tudo o que for descartável ganha rotina de remoção, para liberar espaço no banco.

### 47.1 Medição de 12/10
- Banco: **29 MB** (o plano grátis do Supabase vai até 500 MB). Storage: 15 MB, dos quais 12 MB são prints (que já têm rotina, seção 20.1).
- O que mais cresce é o **registro de execução das tarefas agendadas** (`cron.job_run_details`): o relógio roda todo minuto e cada execução deixa uma linha. Em 16 dias: 51 mil linhas, **8 MB** (mais de um quarto do banco); no ritmo, cerca de 180 MB por ano.
- Depois vêm os **avisos** (`notificacao`): 1.795 em 16 dias, 0,8 MB.
- O resto é pequeno.

### 47.2 O que a rotina apaga, uma vez por dia (3h43 de Brasília)
| Item | Apaga | Prazo (parâmetro) |
|---|---|---|
| Registro das tarefas agendadas | Execuções terminadas | 3 dias (`limpeza_cron_dias`) |
| Avisos lidos | Aviso que o piloto já leu | 30 dias (`limpeza_avisos_lidos_dias`) |
| Avisos em geral | Qualquer aviso, lido ou não | 90 dias (`limpeza_avisos_dias`) |
| Convites e pedidos de paddock | Só os já respondidos ou vencidos; pendente fica | 30 dias (`limpeza_convites_dias`) |
| Convites de passar o host e de dupla | Só de lobby que já largou há mais que o prazo | 30 dias (`limpeza_convites_dias`) |
| Registro das leituras de print | A anotação de cada leitura pela IA | 60 dias (`limpeza_leituras_dias`) |

| Conta que nunca confirmou o e-mail | A conta inteira (usuário do login, piloto e aceite), liberando o ID | 3 dias (`limpeza_contas_nao_confirmadas_dias`) |

- **Prazo 0 desliga** aquele item.

#### 47.2a Conta que nunca confirmou o e-mail (27/10, pedido do Vitor; v2.16.0)
- Problema: o ID da PSN (ou a Gamertag) ficava preso na conta criada com o e-mail errado; a pessoa não conseguia abrir a conta nem criar outra ("Esse ID da PSN já tem conta").
- **O ID só é de quem confirmou o e-mail:** `psn_disponivel` ignora as contas sem e-mail confirmado, e o cadastro novo com o mesmo ID apaga na hora a conta velha não confirmada (`criar_piloto`, `apagar_conta_nao_confirmada`). Vale também para o "Incluir conta" do administrador.
- A limpeza diária apaga as contas que não confirmaram o e-mail em 3 dias (o link de confirmação já venceu).
- Conta sem e-mail confirmado não entra no site, então não tem histórico; se algo a prender, ela não é apagada.
- Efeito aceito: alguém pode criar conta com o ID de um cadastro pendente de outra pessoa, apagando o pendente. É o mesmo risco de antes, já que o ID não é verificado.
- Migration `20261027010000_conta_nao_confirmada.sql`; teste `supabase/tests/conta_nao_confirmada.sql` ("OK: conta não confirmada passou").
- A função `limpeza_diaria()` devolve quantas linhas saíram de cada lugar.

### 47.3 O que nunca é apagado
Resultado, PI e histórico do PI, lobby (inclusive cancelado), inscrição, contestação, registro de edição de resultado, pagamento, aceite dos termos, paddock, campeonato, evento, insígnias e contas (menos a conta que nunca confirmou o e-mail, 47.2a). Também ficam de fora as tabelas de login do Supabase (`auth`), que o próprio Supabase administra.

### 47.4 O que já tinha rotina
- **Prints do resultado:** apagados depois de 30 dias (seção 20.1, `limpar-prints`).
- **Registro dos lobbies:** sai do banco quando o Vitor roda `npm run registro` (seção 45).
- **Aparelhos de push que cancelaram:** removidos no envio.
- **Respostas das chamadas às Edge Functions (`pg_net`):** o próprio `pg_net` descarta.

### 47.5 Decisões tomadas na implementação (revisar)
- **Lobby cancelado não é apagado:** é história (aparece em Minhas corridas e conta na cota do dia).
- O aviso não lido dura 90 dias; o lido, 30.
- O `npm run backup` continua guardando tudo o que existe no dia do backup, inclusive os avisos.

### 47.6 Implementação
- **Banco:** migration `20261012050000_limpeza_diaria.sql`: os 5 parâmetros, `limpeza_diaria()` e a tarefa agendada `racing-ignition-limpeza` (`43 6 * * *`, horário UTC).
- **Teste:** `supabase/tests/limpeza.sql` ("OK: limpeza passou").

## 48. Carta do Piloto (decidido com o Vitor em 14/10; implementada em 4 etapas em 14/10, v1.54.0 a v1.57.0; ver 48.8)

Ideia do Vitor (14/10): cada piloto tem uma **carta**, no estilo das cartas de jogador, que fica mais bonita conforme o plano sobe. **Substitui a "moldura na foto e cor no nome"** que estava prevista nos planos (decisão de 14/10).

### 48.1 Onde fica
- **No topo do perfil, no lugar da foto** (vale por cima das seções 19.1 e 40.5). O banner continua no topo e a carta fica por cima dele, como a foto hoje. *Desde 19/10 (v1.78.3, pedido do Vitor): o banner aparece inteiro e a carta vem logo abaixo, sem sobrepor.*
- **A imagem da carta é a foto do perfil** que o piloto já sobe (espaço `avatares`): nada novo para enviar. O recorte do envio passa a ser **em pé (3 × 4)**, do tamanho da carta. Nos outros lugares (grid, ranking, membros do paddock) continua o círculo, tirado do centro da mesma foto.
- Foto já enviada não precisa ser refeita: o app centraliza na carta.
- **Sem foto:** o piloto escolhe entre a **raposa** e o **capacete**, os dois na cor do material da carta (padrão: raposa; 14/10).
- Regras da foto (tamanho e conteúdo) iguais às de hoje.

### 48.1a Tirar o fundo da foto (Elite e Líder; decidido com o Vitor em 14/10)
- Opção **"Tirar o fundo"** ao enviar ou ajustar a foto: o app recorta a pessoa e a carta mostra só ela sobre o material da carta, sem o fundo da foto (como nas cartas de jogador).
- **Só Piloto Elite e Líder do Paddock.** Piloto e Plus veem a foto inteira, com as bordas esfumadas.
- O app guarda **a foto original e a recortada**. Se o plano cair abaixo do Elite, a carta volta sozinha para a original; se voltar ao Elite, a recortada volta. O piloto pode desligar a opção a qualquer hora.
- O círculo da foto nos outros lugares (grid, ranking, membros) continua com a foto original.
- Enquanto `modulo_planos` = 0, segue a regra de 12/10: o recurso fica aberto para todos, sem falar de plano na tela.
- **Como ficou (14/10, etapa 4):** o recorte roda no próprio aparelho do piloto (MediaPipe, modelo de selfie; custo zero) e a recortada vai para o Storage com fundo transparente (WebP; PNG onde o navegador não gera WebP). Ver 48.8.

### 48.2 O que vai na carta
- Foto, nome na PSN e escudo do paddock (se tiver).
- **No lugar de um número, a divisão do ranking** (Ignição, Combustão, Chama, Faísca), em destaque; fora do ranking, "Sem divisão". Não aparece o PI nem nota.
- **Seis números:** corridas, vitórias, pódios, poles, % de corridas terminadas e posições ganhas (só competitivas que valeram PI, como as insígnias da seção 40). **Com `modulo_nota_carta` (v1.75.0, 16/10), dão lugar à nota da carta e aos 4 pilares (seção 51.2);** quem ainda não enxerga a nota continua vendo os seis números.
- As **3 insígnias em destaque** do perfil.

### 48.3 Material por plano
O plano muda só a aparência; os números vêm só das corridas (regra "nunca vender vantagem na pista").

| Plano | Carta |
|---|---|
| Piloto | Grafite fosco, borda simples, raposa só no contorno |
| Piloto Plus | Borda laranja metálica, fundo com as três caudas |
| Piloto Elite | Holográfica, com brilho que passa pela carta (as chamas do fundo saíram em 14/10, pedido do Vitor) |
| Líder do Paddock | Preta e dourada, escudo do paddock grande (a coroa e as chamas animadas saíram em 14/10, pedido do Vitor depois de ver com foto: a coroa caía no rosto e o fogo ficou "cafona") |

- **Sempre a carta do plano atual** do piloto: ele não escolhe. Se o plano cair, a carta cai junto.
- Enquanto `modulo_planos` = 0, todos veem a carta do Piloto (nada na tela fala de plano, decisão de 12/10); o administrador vê todas.

### 48.3a Material fixado pelo administrador (pedido do Vitor em 14/10)
- O administrador pode **fixar o material da carta** de um piloto (Piloto, Plus, Elite ou Líder) **sem mudar o plano** dele. O material fixado vale para **todos** que veem a carta (inclusive com `modulo_planos` = 0) e na imagem de compartilhar. Sem material fixado, vale a regra acima (o do plano atual).
- **Só até o nível do plano** (regra do Vitor, 14/10): "a escolha da carta só é válida para os usuários que tenham o perfil que libera ela; um piloto com o plano Piloto não pode usar o material do Elite". Ordem: Piloto < Plus < Elite < Líder (o Líder pode usar o Elite). O banco recusa material acima do plano, inclusive do administrador; se o plano cair depois, a carta volta sozinha à regra do plano, e o material fixado fica guardado e volta se o plano subir. Na tela, as opções acima do plano aparecem desabilitadas, com "(acima do plano)". Migration `20261014060000_carta_material_plano.sql` (`nivel_plano`, `carta_material_permitido`).
- Não muda nada além da aparência: o "Tirar o fundo" e as cotas continuam pelo plano.
- Banco: migration `20261014050000_carta_material_admin.sql` (`piloto.carta_material`, null = o do plano; `definir_carta_material(p_piloto, p_material)`, só o administrador; `null` volta ao do plano). **Tela (v1.60.0):** bloco "Carta" no perfil, só para o administrador, em qualquer perfil (inclusive o próprio), com o aviso "Visível só para você" e o campo "Material da carta": "Do plano (nome do plano)", Piloto, Piloto Plus, Piloto Elite ou Líder do Paddock. Fica antes do bloco Permissões. Teste em `supabase/tests/carta.sql`.
- Primeiro uso (14/10): a carta do Vitor (vitorsoodre) no estilo **Elite**, com o plano Piloto.

### 48.3b O Piloto Elite escolhe o material (pedido do Vitor em 24/10; v2.9.0)
- "Coloca para todos os pilotos que são Elite a opção de alterar o material da carta, mas como padrão todos eles vão para o material Elite."
- **Padrão:** o piloto com o plano Elite vigente fica com a carta **Elite** para todos que a veem, **mesmo com `modulo_planos` = 0** (exceção à regra "todos veem a carta do Piloto" da 48.3). **O Líder e o Líder Plus também ficam com a Elite** enquanto `modulo_planos` = 0, para quem sobe do Elite não perder a carta (com as cotas ligadas, cada um vê a do próprio plano); a escolha do material é só do Elite. Piloto e Plus continuam como antes. A troca de plano muda a carta sozinha: o material é calculado na leitura, pelo plano vigente.
- **Escolha:** o próprio Elite troca o material em Editar perfil → Foto, abaixo da prévia da carta: **Holográfica** (Elite, padrão), **Laranja metálica** (Plus) ou **Grafite** (Piloto). Os nomes são pela aparência, sem falar de plano. Grava em `piloto.carta_material` (o mesmo campo da 48.3a; Holográfica grava null = padrão). Vale para todos que veem a carta, na micro carta e na imagem de compartilhar.
- O administrador continua podendo fixar o material de qualquer piloto (48.3a), até o nível do plano. Se o plano Elite vencer ou cair, a escolha deixa de valer pela regra da 48.3a e o piloto não escolhe mais.
- Banco: migration `20261024025000_carta_material_elite.sql`: `material_da_carta(p_piloto)` (a regra do material num lugar só, usada por `carta_piloto` e `cartas_mini`) e `definir_carta_material` aceitando o próprio piloto Elite. Teste em `supabase/tests/carta.sql`.

### 48.4 Onde mais aparece (proposta)
- Imagem para compartilhar (base: `src/lib/imagemLider.tsx`).
- No Comparar (seção 40.6), as duas cartas lado a lado.
- Versão mini no grid do lobby.

### 48.5 Faixa de conquista (confirmada pelo Vitor em 14/10)
- Como a carta é sempre a do plano, as conquistas entram como uma **faixa dourada** sobre a carta, entre a foto e o nome (ex.: "Top 1 · Chama · Turno 2", "Maior progressão · Turno 2").
- Vale para qualquer plano, inclusive o grátis: é ganha correndo, não comprada.
- Conquistas: Top 1 da divisão, Maior progressão, campeão de evento e campeão de campeonato.
- A faixa fica enquanto o cartão dos líderes estiver no ar (`lideres_cartao_dias`) ou até a próxima conquista.
- **Campeão da rodada de um evento fixo** (seção 42.7, 04/11, pedido do Vitor): a faixa não vence pelos dias; o campeão da rodada do Turno N fica com ela **até o Turno N+1 fechar**. Vale a mais recente das conquistas no prazo: uma conquista nova passa na frente e, quando ela vence, a faixa do evento fixo volta, se ainda valer. Os eventos avulsos continuam com `lideres_cartao_dias`.

- **Top 2 e Top 3** (05/11, v2.42.0, pedido do Vitor): o 2º e o 3º de cada divisão no fechamento também ganham a faixa, pelos troféus de divisão (`trofeu`, posições 2 e 3), no mesmo prazo; **prateada** no Top 2 e **bronze** no Top 3 (a dourada continua nas outras conquistas), na carta e na imagem de compartilhar (`metalDaFaixa`, `DEGRADE_FAIXA` em `src/lib/carta.ts`). Migration `20261105100000_carta_faixa_top2_top3.sql`; o site vai antes do banco (o de antes não conhece os tipos novos).

### 48.6 Esboço
Artefato "Carta do Piloto" (14/10): https://claude.ai/artifact/6SDb7id8DReAWSp4Jtg2aS (as quatro cartas, a faixa, a carta sem foto e sem divisão, a versão mini e o topo do perfil).

### 48.7 A decidir
- Itens da 48.4.

### 48.8 Implementação (14/10)
Em 4 etapas: **1** carta base no perfil; **2** materiais por plano; **3** faixa de conquista; **4** tirar o fundo.

**Liberação:** parâmetro `modulo_carta` (0 = só o administrador; 1 = todos; **hoje 1**, liberada para todos em 14/10 por decisão do Vitor, migration `20261014040000_carta_todos.sql`, v1.59.0). Quem não enxerga vê o perfil de antes (foto redonda).

**Etapa 1 (v1.54.0):**
- **Banco:** migration `20261014000000_carta_piloto.sql`: `modulo_carta`, `pode_carta()`, `piloto.carta_sem_foto` (`raposa`/`capacete`, padrão `raposa`), `definir_carta_sem_foto` (o próprio piloto e o administrador) e `carta_piloto(p_piloto)`, que devolve a divisão, o "sem foto", o material, os seis números e o paddock do escudo (null para quem não enxerga a carta).
- **Os seis números** (só competitivas que valeram PI: tipo final competitiva e cálculo completo; DNS não conta):
  - **Corridas:** FIN, DNF ou DSQ (o mesmo número da insígnia Largada).
  - **Vitórias** e **Pódios:** como nas insígnias.
  - **Poles:** largou em 1º na classificação (seção 46); como no bônus, a pole desclassificada (DSQ) não conta.
  - **Terminou:** % de FIN entre as corridas, arredondada; sem corrida, "—".
  - **Posições:** soma de (largada − chegada) de quem terminou e subiu. **Perder posição não desconta** (decisão do Vitor em 14/10, igual ao bônus do PI).
  - Poles e posições só existem nas corridas com classificação (desde 12/10).
- **Escudo:** o paddock em que o piloto é líder; senão, o primeiro em que entrou (decisão do Vitor em 14/10). Sem paddock, sem escudo.
- **Foto:** com a carta, o recorte do envio é **em pé, 3 × 4**, gravado em **600 × 800** (WebP, ou JPEG se o navegador não gerar WebP). O círculo dos outros lugares tira o centro da mesma foto (`object-fit: cover`); foto antiga (quadrada) fica centralizada na carta. Quem não enxerga a carta continua com o recorte quadrado.
- **Site:** `src/componentes/CartaPiloto.tsx` (carta, raposa e capacete em SVG), `src/lib/carta.ts` (números e divisão; puro), `CapaPiloto.tsx` (prop `carta`: banner inteiro no topo, carta logo abaixo, nome no GT7, "desde" e Editar perfil embaixo), `Perfil.tsx` (com a carta, as insígnias em destaque saem do cabeçalho, porque já estão nela), `PerfilEditar.tsx` (recorte 3 × 4, prévia da carta no item Foto e a escolha raposa ou capacete quando não há foto), `useVerCarta` em `src/lib/sessao.tsx`.
- **Testes:** `supabase/tests/carta.sql` ("OK: carta passou") e `tests/carta.test.ts`.
- **Decisões tomadas pelo Claude (revisar), etapa 1:** o nome da PSN com mais de 12 letras fica menor na carta; o capacete foi desenhado pelo Claude (SVG simples, de lado); a borda da foto é mais esfumada que no esboço (com foto clara, a do esboço deixava um corte reto); a carta fica no lugar também do nome (o nome é o título da página dentro da carta).

**Etapa 2 (v1.55.0):**
- **Banco:** migration `20261014010000_carta_materiais.sql`: `carta_piloto` devolve em `material` o plano atual (`plano_vigente`: plano vencido volta para Piloto) quando `modulo_planos` = 1 ou para o administrador; senão, sempre `piloto`.
- **Site:** classes `mat-piloto`, `mat-plus`, `mat-elite` e `mat-lider` em `src/estilo.css` (cores em variáveis CSS) e as peças em `CartaPiloto.tsx`: caudas (Plus), brilho que passa (Elite) e escudo grande (Líder); chamas e coroa saíram em 14/10 (v1.57.2 e v1.57.3). Animações: a borda holográfica e o brilho do Elite; paradas para quem pede menos movimento no aparelho.
- **Decisões tomadas pelo Claude (revisar):** a carta mostra o nome do plano num selo no canto (Plus, Elite, Líder), como no esboço; com `modulo_planos` = 0 isso só aparece para o administrador.

**Etapa 3 (v1.56.0):**
- **Banco:** migration `20261014020000_carta_faixa.sql`: `carta_faixa(p_piloto)` (interna) e `carta_piloto` com `faixa`. Junta Top 1 e Maior progressão (`turno_lider.criado_em`), campeão de evento (`evento_selo.ganho_em`) e campeão de campeonato (a mesma regra do título Campeão: 1º do grupo, com pontos e 2 etapas com resultado; data `campeonato.encerrado_em`). Vale **a mais recente** cuja data esteja dentro de `lideres_cartao_dias` (7); com 0, não há faixa.
- **Textos:** "Top 1 · Chama · Turno 2", "Maior progressão · Turno 2", "Campeão · nome do evento" e "Campeão · nome do campeonato" (`textoFaixa` em `src/lib/carta.ts`). Nome longo corta com reticências; o texto inteiro aparece ao segurar o dedo (title).
- **Decisões tomadas pelo Claude (revisar), etapa 3:** o campeão de evento e o de campeonato usam o mesmo texto ("Campeão · nome"); o prazo conta da data da conquista (para os líderes do turno, é o mesmo instante em que o cartão entra no ar); no Líder, com o escudo grande, as insígnias ficam lado a lado para não encostar na faixa.

**Etapa 4 (v1.57.0), tirar o fundo (48.1a):**
- **Banco:** migration `20261014030000_carta_sem_fundo.sql`: `piloto.avatar_sem_fundo_caminho` (a recortada, no espaço `avatares`, na pasta do piloto) e `piloto.carta_sem_fundo` (a opção ligada); `pode_tirar_fundo(p_piloto)` (com `modulo_planos` = 0, todos; senão Elite, Líder e o administrador); `definir_foto_sem_fundo` e `definir_carta_sem_fundo` (ligar segue o plano; desligar sempre pode); `carta_piloto` devolve `foto_sem_fundo` (só com a opção ligada, com foto e no plano) e `pode_tirar_fundo`.
- **Recorte:** `src/lib/tirarFundo.ts`, com `@mediapipe/tasks-vision` 1.0.1 (Apache 2.0, escolhida pelo Vitor em 14/10) e o modelo `selfie_segmenter`. A transparência sai da confiança do modelo, com uma borda suave (`alfaDoRecorte` em `src/lib/carta.ts`: some abaixo de 0,35, inteira acima de 0,65). Sem pessoa em pelo menos 3% da foto, avisa "Não encontramos uma pessoa na foto". Arquivo em WebP (PNG onde não houver WebP), até 1 MB (o limite do espaço). Na foto do Vitor: 0,5 s e 15 KB.
- **Tela:** no Editar perfil, item Foto, botão **"Tirar o fundo"** (vira "✓ Sem fundo"), embaixo da prévia da carta; aparece com a carta, com foto e com o plano que permite. Foto nova com a opção ligada é recortada de novo; foto nova sem a opção, ou foto removida, apaga a recortada antiga. Desligar a opção guarda a recortada (religar é na hora).
- **Na carta:** a recortada fica sobre o material, sem esfumar as bordas (só a base se funde com o nome), com uma sombra leve.
- **Decisões tomadas pelo Claude (revisar):** o motor do MediaPipe (WASM) e o modelo vêm da internet (jsDelivr e Google) na hora do recorte, e não do nosso site, para não pôr 12 MB no repositório; a biblioteca fica fora do cache do app (`globIgnores` no `vite.config.ts`); o texto da opção não fala de plano (regra de 12/10); o administrador pode ligar a opção para qualquer piloto.

---

## 49. Redesenho do perfil e compartilhar a carta (pedido do Vitor em 14/10; v1.58.0)

Perfil do piloto (`/piloto/:id`) mais compacto e direto, com o botão de **compartilhar a carta** em evidência. Vale por cima das seções 19.1 e 40.5 só no **desenho**: **nenhuma regra muda**, nem o que cada um pode ver (módulos `modulo_carta`, `modulo_selos`, PI visível, permissões do administrador, Comparar da seção 40.6, selo do plano só para o administrador).

Esboço: `docs/prototipo/perfil-tela.html` (o mesmo do artefato https://claude.ai/artifact/VGLQDrt7hWQz5qLcUBXSBJ). O "Ver como" do esboço é só da ferramenta de desenho.

### 49.1 A tela, de cima para baixo
1. **Topo:** o banner inteiro e, logo abaixo dele, a Carta do Piloto (seção 48; até 18/10 ela subia por cima da base do banner). Logo embaixo da carta, uma linha de botões:
   - **No próprio perfil:** "⤴ Compartilhar carta" (principal: laranja, maior, com brilho) e "Editar" (pequeno).
   - **No perfil de outro:** "⇅ Comparar comigo" (como antes). **Sem compartilhar:** só o dono compartilha a própria carta.
   - **Administrador vendo outro piloto:** "Comparar comigo" e "Editar"; continua com Permissões mais abaixo. Também sem compartilhar.
   - **Sem a carta** (quem ainda não enxerga `modulo_carta`): o cabeçalho de antes, com a foto redonda, o nome e o "Editar perfil"; embaixo, o "Comparar comigo" no perfil de outro. Sem o botão de compartilhar.
2. **Identidade**, numa faixa centralizada: "GT7: apelido · desde mês/ano" (com a carta; sem ela, a linha continua ao lado do nome), a frase, os chips do paddock (escudo, nome e papel), do papel no app (Administrador, Comissário, Líder do paddock) e o selo do plano para quem já via. **O chip da divisão sai quando há carta** (a carta já mostra); sem a carta, continua. Os selos de evento (sem o módulo de insígnias) continuam aqui.
3. **Cartão do PI** (só com o PI visível; com o módulo PI desligado, o administrador vê com o aviso, como antes): o PI grande e, ao lado, um **mini gráfico** da evolução (o mesmo cálculo do gráfico de antes, menor e sem a linha de base); embaixo, numa linha, "Nº no ranking · Top X% · N DNF · N DSQ · N faltas" (só o que tiver valor); a barra do provisório quando valer (Elo); "Ainda sem corridas competitivas." quando for o caso; e **"Turnos anteriores (N)"** recolhido, com o retrato de cada fechamento (divisão, turno, Top %, PI no fechamento → no reinício).
4. **Abas estilo placar** (as do Ranking e de Minhas corridas), uma aberta por vez:
   - **Insígnias** (embaixo, o resumo dos níveis, ex.: "9 bronze"): grade compacta de 3 colunas (insígnia de 38 px, número, nome e nível). A barrinha do próximo nível só no próprio perfil e para o administrador; tocar mostra o "Faltam N para Prata". Rodapé: "Contam só competitivas."
   - **Títulos** (embaixo, "N conquistados"): lista com a insígnia, o nome, a descrição e "N×". Os que ainda não tem ficam apagados, com o jeito de conseguir.
   - **Corridas** (embaixo, "N competitivas"): as 5 últimas no estilo de Minhas corridas (selo de posição ouro/prata/bronze, DNF/DSQ, pista · dia, variação do PI colorida; o reinício do turno numa linha própria) e "Ver todas as corridas": no próprio perfil leva a Minhas corridas; no de outro, abre a lista inteira ali mesmo. Sem o PI visível (ou sem resultado), os lobbies disputados, como antes.
   - **Sem o módulo de insígnias:** as abas viram **"Números"** (Disputados, Criados, Desde e, com o PI visível, Corridas, Vitórias e Pódios) e **"Corridas"**.
   - A aba escolhida fica **lembrada enquanto o app estiver aberto**; ao abrir o app, o perfil começa em Insígnias.
5. **Administrador vendo outro piloto:** o bloco "Permissões", sem mudança, abaixo das abas.
6. **"⚙ Configurações"** no fim, só no próprio perfil.

### 49.1a Perfil reorganizado (pedido do Vitor em 04/11; v2.37.0)
- De cima para baixo: a carta e os botões (Compartilhar, **Rivais** no próprio perfil, Comparar, Editar); a identidade (GT7, desde, frase) com só **três selos** (o arquétipo de piloto, que mostra o porquê ao tocar; o paddock principal, onde é líder ou o primeiro; o Piloto limpo) e um **"Sobre"** recolhido com o resto (equipamento, Xbox, EA ID, os paddocks com o papel, administrador ou comissário, líder, plano, eventos); o cartão do PI; as abas **Troféus** (a Sala de Troféus, primeira aba), **Insígnias**, **Corridas** e **Conduta** (só para o dono e os comissários). A aba Títulos saiu (redundante).
- O administrador tem o material da carta e as permissões num bloco recolhido "Administração", antes das Configurações.

### 49.2 Compartilhar a carta (decide a seção 48.4 só na parte de compartilhar)
- O botão abre uma **folha de baixo** (como a prévia dos lobbies; no computador, uma janela no meio da tela) com: o título "Compartilhar carta"; a escolha do formato, **"Stories"** (vertical, 1080 × 1920) ou **"Feed e WhatsApp"** (4:5, 1080 × 1350), padrão Stories e a última escolha lembrada no aparelho; a **prévia** da imagem; os botões **"⤴ Compartilhar"** (principal) e **"Baixar"**; e a frase "No celular abre a tela de compartilhar do aparelho. No computador, baixa a imagem."
- **A imagem**, gerada no próprio aparelho (canvas, sem servidor): fundo escuro da marca com um brilho laranja atrás da carta; "RACING IGNITION" no topo; a **carta inteira** no centro, igual à do perfil (material do plano, foto ou raposa/capacete, a recortada sem fundo quando vale, divisão, escudo do paddock, insígnias em destaque, faixa de conquista, nome e os seis números); "racingignition.com.br" embaixo.
- **Compartilhar** usa o compartilhar do aparelho com o arquivo (`navigator.share`); sem suporte, baixa. Texto junto: "Minha carta no Racing Ignition https://racingignition.com.br". Arquivo: `carta-<psn_id>-stories.png` ou `carta-<psn_id>-feed.png`.
- **Só o dono** vê o botão. Não há função nova no banco: a imagem usa os dados da carta que o perfil já carregou.
- Se a foto não carregar, a imagem sai com a raposa e a folha avisa, discretamente.
- **Continuam em aberto (48.4):** a carta no Comparar e a versão mini no grid.

### 49.3 Implementação
- **Site:** `src/paginas/Perfil.tsx` (a tela nova), `src/componentes/CapaPiloto.tsx` (com a carta, só os botões ficam logo embaixo dela), `src/componentes/IndicadoresPerfil.tsx` (`GradeInsignias`, `ListaTitulos`, `contarTitulos`; saíram os blocos de antes), `src/componentes/CompartilharCarta.tsx` (a folha), `src/lib/imagemCarta.tsx` (`gerarImagemCarta`: a carta redesenhada em canvas, peça por peça, nas medidas do perfil e em escala), `src/lib/imagemCartaLayout.ts` (parte pura: tamanhos por formato, posição da carta, nome do arquivo, cores dos materiais), `baixarImagem` em `src/lib/imagemLider.tsx` (o `compartilharImagem` passou a usá-lo), estilo `.pf-*` e `.fc-*` em `src/estilo.css`.
- **Testes:** `tests/imagemCarta.test.ts` (tamanhos, posição da carta, nome do arquivo, cores e degradês). Sem mudança no banco; `perfil.sql`, `selos.sql` e `carta.sql` passaram.
- **Conferido** (14/10) numa prévia que roda a própria página com dados de exemplo, no Chrome com tela de 375 px: meu perfil, perfil de outro, sem a carta, as três abas, a folha no celular e no computador, e a imagem nos dois formatos e nos quatro materiais, sem foto (capacete) e com a foto que não carrega. **Não foi testado** num iPhone nem num Android de verdade: o compartilhar com arquivo precisa ser conferido nos dois.

### 49.4 Decisões tomadas pelo Claude (revisar)
- **A carta da imagem é redesenhada em canvas**, peça por peça, e não copiada do HTML (o canvas não desenha HTML, e a foto dentro de um SVG some no Safari). Se a carta do perfil mudar, a imagem precisa ser ajustada junto (`imagemCarta.tsx` e as cores em `imagemCartaLayout.ts`).
- Na imagem, o brilho do Elite fica parado no meio da carta (a imagem não anima) e o nome da divisão usa a fonte estreita quando o navegador permite.
- No Stories, a carta fica no meio da altura, com a marca e o site longe do topo e da base, que o Instagram cobre.
- A imagem é feita ao abrir a folha e ao trocar o formato, para o toque em Compartilhar abrir o compartilhar na hora (o iPhone exige que seja no toque).
- A foto e o escudo são baixados de novo, sem o cache, para o canvas poder usá-los (a mesma foto, guardada do `<img>` do perfil, pode vir sem a permissão de leitura).
- **Sem a carta**, o bloco "Insígnias em destaque" saiu do cabeçalho: a aba Insígnias, logo abaixo, já mostra todas.
- "N conquistados" conta uma linha da lista por título conquistado (o Top 1 conta por divisão).
- O "Comparar comigo" do administrador vendo outro piloto fica na linha dos botões, ao lado do "Editar".
- A aba lembrada é guardada só na memória do app (some ao fechar), não no aparelho.

---

## 50. Redesenho do Painel do comissário (pedido do Vitor em 15/10; v1.73.0)

Só a tela mudou: as regras, as funções do banco (`decidir_contestacao`, `decidir_incidente`, `mudar_para_amistosa`, `suspender_piloto`, `cancelar_suspensao`) e as permissões são as das seções 20.4, 20.4a, 26.2, 26.9, 26.11 e 29.2c. Esboço: `docs/prototipo/comissario-tela.html` (artefato https://claude.ai/artifact/2RA85p7Wc7p52oYVz9dHn9).

### 50.1 Topo
- "Painel do comissário" e, embaixo, "N itens para decidir · atualizado agora" ("atualizado há N min" depois de um minuto; a tela se atualiza sozinha a cada minuto).
- **Resumo** numa faixa com até 4 números: **Contestações** (laranja), **Incidentes** (vermelho), **Sem resultado** (amarelo) e **Suspensos** (roxo). O número só fica colorido quando é maior que zero. Tocar num dos três primeiros abre "A decidir" já filtrado nele; tocar em Suspensos abre a aba Conduta.
- **Abas estilo placar** (as mesmas do Ranking e de Minhas corridas): **A decidir** (N itens) · **Publicadas** (últimas 30) · **Conduta** (N suspensos).
- Incidentes e Conduta (número, filtro e aba) seguem a regra de hoje: aparecem com o incidente liberado para quem vê (`modulo_incidente`; hoje só o administrador) ou quando já há algo aberto (incidente aberto ou suspensão em vigor).

### 50.2 Aba "A decidir": fila única
- Junta as **contestações abertas**, os **incidentes abertos** e as **corridas sem resultado há mais de 24 h** (`com_supervisor`).
- **Filtros** em chips: Tudo · Contestações · Incidentes · Sem resultado, cada um com a contagem e a bolinha da cor do tipo.
- **Ordem: a que vence antes primeiro.** Contestação vence pelo prazo dela (publicação + `contestacao_prazo_horas`, 48 h); sem resultado, pela largada (largada + `cancelamento_auto_dias`, 7 dias, quando a corrida cai sozinha); incidente, pela abertura, com a mesma janela de 48 h da contestação (ele não tem prazo próprio para o comissário). Empate: o que espera há mais tempo.
- **Elite e Líder primeiro dentro de cada tipo** (seção 29.2c, só com `modulo_planos` = 1; o administrador já vê assim): cada tipo continua nos mesmos lugares da fila, só que com os prioritários na frente. A prioridade de uma contestação não passa à frente de um incidente ou de uma corrida sem resultado.
- **Cartão** com a faixa à esquerda na cor do tipo:
  1. "TIPO · assunto" ("Contestação · Ordem errada", "Incidente · Empurrão para fora", "Sem resultado · 12 pilotos no grid") e, à direita, o prazo: contestação "fecha em 6 h" (depois do prazo, "há N h" desde a abertura); incidente "há 3 h" desde a abertura; sem resultado "há N h" desde a largada. Em **vermelho** quando faltam menos de 12 h para vencer; o sem resultado fica sempre em vermelho (já passou do prazo do host).
  2. Nome do lobby · pista.
  3. Quem abriu, com o selo do plano como hoje; no incidente, "autor → apontado"; no sem resultado, "Host: X".
  4. O motivo (ou a descrição do incidente, com a volta) em itálico, no máximo 2 linhas; no sem resultado, "O host não publicou o resultado no prazo de 24 h."
- **Tocar abre a decisão no próprio cartão**, um aberto por vez, com o conteúdo e as regras de hoje:
  - **Contestação:** print(s) e "Resultado publicado" lado a lado (no celular, um embaixo do outro; o piloto que contestou destacado), print da classificação quando houver, resposta ao piloto, "Manter o resultado" e "Corrigir o resultado" (abre a correção com `?contestacao=`).
  - **Incidente:** vídeo ou print, ficha de conduta do apontado, "Ver o lobby e o resultado", "A reclamação procede?" com **"Não: incidente de corrida"** e **"Sim"** (antes "Improcedente" e "Procedente"; só o texto dos botões mudou), a punição quando procede (só advertência, pontos de PI, posições ou DSQ, com o valor), resposta para os dois pilotos e "Decidir".
  - **Sem resultado:** o aviso dos 7 dias (com o dia e a hora em que a corrida cai sozinha), "Publicar o resultado" e "Ver o lobby".
- Fila vazia: "**Tudo em dia**" (verde) e "Nada para decidir aqui."
- Rodapé: "Mais urgente primeiro." e, só quando a prioridade vale (cotas ligadas ou administrador), "Com as cotas ligadas, Elite e Líder passam na frente."
- **Carga:** os números e a fila numa carga só; prints, resultado, vídeo e ficha de conduta só ao abrir o cartão.

### 50.3 Aba "Publicadas"
- Busca por lobby, pista ou host (contém, sem diferenciar maiúsculas nem acentos) e a lista enxuta das últimas 30: nome (abre o lobby) e "pista · quando · etiqueta" (Competitiva, Amistosa, Só DNS ou Anulada pelo comissário).
- Cada linha tem um botão "⋯" que abre embaixo dela: **Corrigir** e, quando cabe (a regra de hoje: corrida não anulada que mexe no PI), **Mudar para amistosa** em vermelho, com a confirmação de hoje ("Anular o efeito no PI"). Um menu aberto por vez.

### 50.3a Publicadas em planilha, com quem alterou (pedido do Vitor em 02/11; v2.30.0)
- Motivo: mais de um comissário ajusta contestações; o painel mostra quem mexeu em cada resultado.
- A lista vira uma **planilha** (rola na horizontal dentro da caixa no celular): Lobby (com a pista embaixo), Host, Largada, **Término**, Publicada, Tipo, **Alterações** e o "⋯" de antes.
- **Término:** a hora em que o lobby encerrou (`lobby.encerrado_em`) ou, sem ela, o fim estimado da Agenda (`lobbies_fim_estimado`, seção 59), marcado com "≈".
- **Alterações:** lidas do registro que o banco já guardava desde o início (`log_edicao_resultado`, só comissários leem), então valem também para as corridas antigas. Entram toda correção ("Corrigida por X"), a mudança para amistosa ("Mudada para amistosa por X") e a publicação feita por quem não é o host ("Publicada por X"); a publicação do próprio host não entra. Correção do host aparece com "(host)". Cada uma com data e hora, a mais recente primeiro; a linha alterada ganha um filete laranja.
- A penalidade do incidente que mexe no resultado também aparece como correção; na votação, em nome de quem deu o último voto (como o banco já gravava).
- Filtro **Todas · Alteradas** e a busca passa a achar também pelo nome de quem alterou.
- Sem mudança no banco. Regras em `alteracoesDaCorrida` e `textoAlteracao` (`src/lib/painelComissario.ts`, testes em `tests/painelComissario.test.ts`).

### 50.3b Aba "Histórico": contestações e incidentes decididos (pedido do Vitor em 05/11; v2.46.0)
- Motivo: houve incidentes que o administrador não viu; os casos decididos sumiam do painel.
- Nova aba **Histórico** entre Publicadas e Conduta, para comissários e o administrador: contestações e incidentes já decididos, o mais recente primeiro (pela hora da decisão), 30 por vez com "Carregar mais".
- Filtro **Tudo · Contestações · Incidentes** e busca por piloto, lobby, pista, comissário ou texto do motivo (só nos casos já carregados).
- Cartão: tipo e assunto, data da decisão, lobby (pista e largada), quem abriu (→ apontado, no incidente), o motivo e a decisão ("Resultado mantido/corrigido"; no incidente, o texto da decisão com a punição) com quem decidiu (o comissário, o administrador ou "votação dos comissários").
- Ao tocar: a resposta ao piloto; na contestação, os prints e o resultado de hoje (já com a correção; print apagado depois de 30 dias avisa); no incidente, o vídeo (ou o aviso de apagado) e, se saiu pela votação, os votos com as justificativas; "Abrir o lobby" e o Registro do lobby.
- Só leitura, sem mudança no banco (a RLS de `contestacao` e `incidente` já deixa comissários e administrador lerem tudo). Tela em `src/componentes/HistoricoComissario.tsx`.

### 50.4 Aba "Conduta"
- **Suspensões ativas:** piloto (toque abre o perfil), origem (**Automática** ou **Comissário**), motivo e "até DD/MM às HH:MM". O administrador vê "Cancelar suspensão", com a confirmação de hoje.
- **Suspender um piloto** (só com o incidente liberado para quem vê, como a função do banco exige): busca pelo ID da PSN (contém, sem diferenciar maiúsculas; a partir de 2 letras, até 8 pilotos). Você mesmo e o administrador aparecem desligados ("você", "administrador"); quem já está suspenso aparece com "suspenso" e, escolhido, mostra o aviso da suspensão. Escolhido o piloto, aparece o mesmo formulário do perfil (dias e motivo, `SuspensaoPerfil`, que ganhou `abrirJa` e `onVoltar`).
- Frase: "A suspensão impede competitivas pelo prazo escolhido. Só o administrador cancela."
- A suspensão pelo perfil do piloto continua existindo.

### 50.5 Visual
- Mobile-first (conferido a 375 px); no computador (a partir de 960 px) o painel fica mais largo (56rem) para o print e o resultado ficarem lado a lado com folga. Cor nova `--amarelo` (#F2C230) para o sem resultado.

### 50.6 Implementação
- `src/paginas/Supervisor.tsx` (tela), `src/lib/painelComissario.ts` (quando vence, ordem da fila, texto do prazo e busca; testes em `tests/painelComissario.test.ts`), `src/componentes/IncidentesComissario.tsx` (agora `carregarIncidentesAbertos` e `DecisaoIncidente`, sem a lista antiga), `src/componentes/SuspensaoPerfil.tsx` (`abrirJa`, `onVoltar`), `temPrioridadeNaFila` em `src/lib/planos.ts` (a regra que `ordenarFilaComissario` já usava), parâmetro `cancelamento_auto_dias` lido pelo site (`cancelamentoAutoDias`). Sem mudança no banco.

### 50.7 Decisões tomadas pelo Claude (revisar)
- O incidente vence 48 h depois da abertura (a mesma janela da contestação), para poder entrar na mesma fila; o sem resultado, 7 dias depois da largada.
- Vermelho com menos de 12 h para vencer; sem resultado sempre vermelho.
- Na contestação vencida, o prazo vira "há N h" desde a abertura.
- Os botões do incidente passaram a "Não: incidente de corrida" / "Sim", como no esboço.
- Incidentes e Conduta aparecem também quando já há incidente aberto ou suspensão em vigor (a mesma regra da lista antiga de incidentes).
- Na busca, você mesmo e o administrador ficam desligados na lista (o banco recusa os dois).
- Painel mais largo no computador (56rem a partir de 960 px).

## 51. PI com fator do grid e nota da carta (decidido com o Vitor em 16/10; cálculo do PI 5.0; implementar depois do fechamento do Turno 1)

Pedido do Vitor (16/10): o ranking estava "bobinho", porque vencer um grid fraco valia o mesmo que vencer um forte. A ideia veio do xadrez (vencer quem é mais forte vale mais), **sem pontos negativos para quem termina**. Junto, a carta ganha uma nota com 4 pilares.

### 51.0 Quando (decidido com o Vitor em 16/10)
- **Implementar depois que o Turno 1 fechar** (05/11), para valer **a partir do Turno 2**.
- Proposta: **sem reprocessar o Turno 1**. O fechamento dele (divisões, Top 1, Maior progressão) fica como foi, e o fator do grid começa a contar nas competitivas do Turno 2, depois do reinício suave.

### 51.1 Fator do grid (PI)
> **Revisto em 04/11 (seção 68):** valem 5% e piso 0,85, junto com o bônus de superação e a fase de avaliação, só depois do fim do Turno 1.

- Só para quem **terminou (FIN)**: os pontos da posição (25 a 0, seção 31) são multiplicados pelo fator do grid.
- **Fator = 1 − 0,15 × (PI do piloto − média de quem ficou atrás) ÷ 100**, limitado entre **0,6** e **1,0**. Só reduz: quem ficou atrás é do nível do piloto ou mais forte = 1,0 (sem bônus).
- **Quem ficou atrás** (forma D, decidida em 16/10): os que terminaram atrás do piloto e os DNF e DSQ da corrida. Quem chegou na frente não entra (perder para os fortes não conta contra ninguém); DNS também não. O último colocado faz 0 ponto, então não há corte.
- **PI usado na média:** o PI antes da corrida. O **novato** (até 5 competitivas, parâmetro próprio `fator_grid_corridas_novato` = 5) conta como **o maior entre o PI real dele e 1.300**: quem começou abaixo conta como piloto médio; quem já subiu conta pelo que mostrou. O `corridas_ate_estabelecido` (8) continua como está no resto do app.
- Em uma frase: "o que vale é a força de quem você deixou para trás, e novato conta como piloto médio".
- **DNF, DSQ e DNS continuam com a punição inteira** (−15, −15, −25): o fator não se aplica a eles.
- Quem termina continua nunca perdendo PI.
- Parâmetros: `fator_grid_por_100` = 15 (% por 100 de PI acima da média), `fator_grid_piso` = 0,6, `fator_grid_corridas_novato` = 5 e `fator_grid_pi_novato` = 1.300.
- **Ranking e divisões continuam pelo PI** (decisão de 16/10): o PI diz quem está ganhando; a nota da carta (51.2) diz quem é o piloto mais completo.
- A conferir na implementação (proposta): o fator vale também nas corridas do evento (pontos × multiplicador do evento × fator); os bônus de pole e posições ganhas (seção 46) não são multiplicados pelo fator.

### 51.2 Nota da carta (40 a 99)
Quatro pilares, cada um de **40 a 99**; a nota é a média ponderada, também de 40 a 99 (escala das cartas de jogador: o pior fica em 40). Só competitivas que valeram PI.

| Pilar | Como calcula | Peso |
|---|---|---|
| **Posição** | Posição do PI (já com o fator do grid) entre os pilotos: 40 + 59 × percentil | 40% |
| **Velocidade** | Em cada corrida com 3+ melhores voltas registradas, a distância da melhor volta do piloto até a melhor volta da corrida, em % (teto de 15%); média das corridas; 40 + 59 × percentil (menor distância, melhor). Com menos de 3 corridas com volta: **70** (neutro) | 30% |
| **Segurança** | **Escala fixa** (não compara com os outros): começa em 99 e perde por DNF e DSQ a cada 10 corridas largadas e, mais, por incidente procedente **contra** o piloto (seção 26). Mínimo 40. DNS não conta. Incidente que o piloto **abriu** nunca conta | 20% |
| **Experiência** | 40 + 59 × (0,4 × corridas/50 + 0,3 × categorias/5 + 0,3 × pistas/15), cada parte com teto 1 | 10% |

- Segurança: −15 por DNF ou DSQ a cada 10 corridas; −25 por incidente procedente a cada 10 corridas.
- Pesos, tetos e valores neutros em parâmetros.
- **Na carta:** a nota aparece em destaque, junto com os 4 pilares, **no lugar dos seis números** da seção 48.2. A divisão continua na carta.

#### 51.2a Como ficou (16/10; v1.75.0; implementada antes do fator do grid)
A nota entrou antes do fator do grid (51.1, que fica para depois do Turno 1). Até lá, a **Posição usa o PI de hoje**, sem o fator; nada mudou no cálculo do PI.

**Decisões do Vitor (16/10):**
- **Com quem o percentil compara:** os **pilotos do ranking** (`piloto_no_ranking`: competitiva nos últimos 30 dias). Quem está fora do ranking também tem nota, contra o mesmo grupo. Na Velocidade, o grupo é só quem tem 3+ corridas com volta. Percentil = (outros abaixo + metade dos empatados) ÷ outros; sem ninguém para comparar, 0,5.
- **Piso de 10 corridas na Segurança:** o "a cada 10 corridas" divide por **pelo menos 10** (`nota_seguranca_corridas_min`). Um DNF tira 15 mesmo de quem correu 3 (sem o piso, cairia para 49).
- **Sem nenhuma competitiva que valeu PI** (DNS não conta): sem nota; a carta mostra "—" na nota e nos pilares.

**Regras de cada pilar (como estão no banco):**
- Corridas: FIN, DNF ou DSQ em competitiva que valeu PI (tipo final competitiva e cálculo completo).
- **Velocidade:** conta a corrida com 3+ melhores voltas registradas (de qualquer status, menos DNS); distância = (volta do piloto − melhor volta da corrida) ÷ melhor volta × 100, com teto de 15. Menos de 3 corridas com volta: 70, e a carta diz "poucas voltas registradas" ao segurar o dedo no VEL.
- **Segurança:** incidente procedente = decidido como advertência, penalidade ou DSQ (como na ficha de conduta, seção 26.10), **contra** o piloto, numa competitiva que valeu PI. O que ele abriu nunca conta.
- **Experiência:** categorias e pistas diferentes dos lobbies dessas corridas.
- Cada pilar e a nota são arredondados para inteiro; a nota sai dos pilares sem arredondar.

**Parâmetros:** `modulo_nota_carta` (0 = só o administrador; 1 = todos; **hoje 1, liberada para todos em 16/10** por decisão do Vitor, migration `20261016010000_nota_carta_todos.sql`), `nota_peso_posicao` 40, `nota_peso_velocidade` 30, `nota_peso_seguranca` 20, `nota_peso_experiencia` 10, `nota_minima` 40, `nota_maxima` 99, `nota_velocidade_voltas_min` 3, `nota_velocidade_corridas_min` 3, `nota_velocidade_teto_pct` 15, `nota_velocidade_neutra` 70, `nota_seguranca_dnf` 15, `nota_seguranca_incidente` 25, `nota_seguranca_corridas_min` 10, `nota_exp_corridas` 50, `nota_exp_categorias` 5, `nota_exp_pistas` 15, `nota_exp_peso_corridas` 40, `nota_exp_peso_categorias` 30, `nota_exp_peso_pistas` 30.

**Banco:** migration `20261016000000_nota_carta.sql`: `pode_nota_carta()`, `nota_carta(p_piloto)` (interna, fechada para o site; calcula na leitura, nada guardado) e `carta_piloto` com `ve_nota` e `nota` (`nota`, `posicao`, `velocidade`, `seguranca`, `experiencia`, `velocidade_neutra`).

**Site:** `CartaPiloto.tsx` (com `ve_nota`: a nota grande à esquerda, um traço e os pilares em 2 × 2 com as siglas POS, VEL, SEG e EXP; o nome inteiro ao segurar o dedo), `src/lib/imagemCarta.tsx` (a mesma troca na imagem de compartilhar), `src/lib/carta.ts` (`pilaresDaCarta`, `textoNota`), `src/lib/notaCarta.ts` (as regras puras, nas mesmas contas do banco), estilo `.carta-nota` e `.carta-pilares`.

**Testes:** `supabase/tests/nota_carta.sql` ("OK: nota da carta passou") e `tests/notaCarta.test.ts`, com os mesmos pilotos.

**Com os dados reais (16/10, pela função):** as notas se espalharam de 50 a 99. Os primeiros: bianco1983 96, Tio_Barnabe 94, Ren_Live 93, QKLM42 89, bia_nogueira 89, FW_Speedkid 87.

**Decisões tomadas pelo Claude (revisar):** as siglas POS, VEL, SEG e EXP na carta (os nomes inteiros não cabem); o percentil com metade dos empatados; a volta de quem teve DNF ou DSQ conta na Velocidade (e na melhor volta da corrida); categoria e pista vêm do lobby.

### 51.3 Simulação com os dados reais (16/10)
amostra de competitivas de 04/10 a 16/10, lida do banco só para leitura.
- **Fator pela razão dos PIs** (primeira ideia): fator médio 0,98, só 2 pilotos mudariam de posição. Os PIs estão próximos (1.300 a 1.560), por isso a fórmula passou a usar a **diferença**.
- **Com −15% por 100 de PI:** o topo perde de 16 a 30 pontos (bianco1983 1.558 → 1.528; FW_Speedkid 1.509 → 1.491; Ren_Live 1.486 → 1.467), sem mudar a ordem dos primeiros: eles vencem de verdade, só param de disparar. Com −10% o efeito quase some; com −20% o líder perde 40.
- **Melhor volta:** a maioria dos que terminaram tem a volta registrada. O pilar Velocidade já se sustenta.
- **Segurança:** 5 DNF, nenhum DSQ, nenhum incidente procedente. Por percentil, quase todos empatavam e um único DNF derrubava a nota para 4 a 7; por isso a escala fixa.
- **Nota:** por percentil de 0 a 99 a mediana deu 43; por isso a escala de 40 a 99. O 2º do ranking pelo PI teve nota 67 e o 10º teve 74: as duas medidas contam coisas diferentes.
- **Segunda rodada (16/10), comparando 4 formas** (corte de −15% por 100): A, média de todos: 102 corridas com corte, 123 pontos cortados, 4 pilotos mudam de posição; B, provisório como 1.300: 98 / 116 / 4; C, só quem ficou atrás: 128 / 144 / 7; **D, B + C (a escolhida): 118 / 132 / 7**. Nos 12 primeiros, a ordem é a mesma nas quatro. A correção B pesa mais quando entram pilotos novos.
- **Corridas por piloto:** mediana de 4 competitivas em 12 dias. Por isso o novato do fator do grid vai até 5 corridas, e não 8.
- Scripts da simulação ficaram fora do projeto (pasta temporária da sessão de negócio de 16/10).

---

## 52. Redesenho da página do lobby e micro carta (pedido do Vitor em 17/10; v1.76.0)

Só a tela mudou: **nenhuma regra muda** (ciclo da seção 5, código da sala, confirmação, saída com o aviso de DNS, fila, remover e confirmar pelo host, corrida em time das seções 35 e 36, passar o host da 44, host não pontua da 5.9, classificação da 46, print e contestação da 20, "Relatar um problema" da 26.8, evento, etapa, virou amistosa, administrador). Esboço: `docs/prototipo/lobby-tela.html` (o mesmo do artefato https://claude.ai/artifact/KnAx2wzZvpX39wWmDCfsCH); o "Ver como" do esboço é só da ferramenta de desenho.

### 52.1 A página, de cima para baixo
1. **Capa** com a foto da pista (a mesma da tela Lobbies, `ImagemPista`), com degradê escuro embaixo; 10:6,2 no celular, de ponta a ponta da tela, e 10:4 com cantos arredondados no computador (a partir de 760 px). A capa cresce se o conteúdo não couber.
   - Em cima, à esquerda, as etiquetas: status, "Vale PI" (ou "Competitiva de teste" sem o módulo PI, ou "Amistosa"), paddock (🔒 sigla, abre o paddock), Adiado, formato de time, "🏆 Etapa N" (abre o campeonato), "Evento · N×" (abre o evento) e "⚠ N regras" (só com regras do host; o toque abre a aba Configuração já nas regras).
   - Em cima, à direita, o botão redondo de compartilhar o lobby (o de antes: compartilhar do aparelho ou copiar o link).
   - Embaixo: o nome do lobby, o horário grande, o dia, "começa em X" (só antes da largada) e "corrida às HH:MM", e "Host nome" (com "antes DD/MM HH:MM" riscado quando adiado).
2. **Faixa de 3 blocos:** **Pista** (traçado pequeno, nome curto e, embaixo, o nome inteiro quando é diferente), **Carros** (categoria, carro, "Só carros de rua" ou "Carro livre"; embaixo, o BoP) e **Corrida** (voltas ou minutos; embaixo, as paradas). O que não foi informado mostra "—".
3. **Avisos** curtos (evento, etapa do campeonato, etapa a completar, virou amistosa), os mesmos de antes.
4. **Código da sala** num cartão laranja, com o código grande, "Copiar" e, para quem gerencia a sala, "Trocar"; o formulário do código, o prazo e quem vê são os de antes. Quem não está no grid (nem gerencia a sala) vê "O código da sala aparece aqui para quem estiver no grid."
5. **Abas estilo placar** (as do Perfil): **Grid** (N de M) ou, com resultado, **Resultado** (N pilotos) · **Configuração** (N regras do host, ou "pneus, clima…"). A página abre sempre no Grid/Resultado.
   - **Grid:** "N de M no grid · X confirmados" (os confirmados só com a confirmação aberta, como antes) e as vagas como luzes. Cada linha: posição, **micro carta**, nome (abre o perfil) com o selo do plano e "não pontua", "GT7: apelido", situação ("Host ✓", "✓ Confirmado", "Aguardando") e o selo da dupla; à direita, o PI. Para quem gerencia, Confirmar e Remover numa linha própria embaixo do nome, com as confirmações de antes. Depois, a minha situação e "Sair do grid" (com o aviso de DNS), os painéis da dupla, do sorteio e do carro da dupla, a **"Fila de espera · N"** no mesmo visual, "Sair da fila" e o aviso de removido. Os times formados ficam acima do grid.
   - **Resultado:** cada linha com o selo da posição (1º ouro, 2º prata, 3º bronze; DNF, DSQ, DNS), a micro carta, o nome, a melhor volta (roxa com ⚡ na mais rápida; sem volta, "Não terminou", "Desclassificado" ou "Não largou"), "Pole" ou "Largou em Nº · ▲ N" com a classificação, o time, e a variação do PI colorida à direita. A tabela dos times fica acima, como antes. Depois: os que estavam no print fora do lobby, "PI em cálculo", "Corrigir resultado", os prints (resultado e classificação) e a contestação, como antes.
   - "Relatar um problema" (seção 26.8) fica no fim da aba Grid/Resultado, depois da largada.
   - **Configuração:** as **regras do host** num cartão amarelo (a lista inteira) com "Quebrar uma regra do host pode dar DSQ."; depois, a configuração em **blocos de 2 colunas** (rótulo pequeno e valor): Duração, Paradas, Pneus (bloco largo, em fichas; o obrigatório em amarelo, "· obrigatório"), PP máximo, Carros permitidos (bloco largo; mais de 6, recolhido), Desgaste, Combustível, Reabastecimento, Ultrapassagem, Clima, Dano, Fantasma e Região. **O que não foi informado não aparece.** Rodapé: "Intermediário e chuva forte sempre liberados." e o crédito da foto da pista.
6. **Gerenciar lobby** (quem gerencia; some quando o lobby começa, como antes): recolhido, com "N opções"; aberto, uma **lista de linhas** (título, uma linha de explicação e a seta), uma aberta por vez, com o formulário de antes ali mesmo: Editar lobby (abre a tela de editar), Adiar, Só vou organizar / Vou correr e pontuar (host não pontua), Passar o host, Salvar como modelo e **Cancelar lobby** em vermelho, por último. Cada linha aparece pelas mesmas regras de antes.
7. **Barra fixa embaixo** com a ação principal de antes (Entrar no grid, Entrar na fila, Informar código, Confirmar presença, Copiar código, Encerrar lobby, Enviar resultado…) e a nota curta.

### 52.1a Aba Configuração mais visual no GT7 (28/11)
- Só a tela muda; nenhuma regra muda. Vale para o lobby do GT7 (F1 e ACC seguem nos blocos de 2 colunas).
- **Corrida numa linha:** trecho da qualificação (listrado), a corrida em laranja com o número de voltas ou minutos, uma marca "P" para cada parada obrigatória (espalhadas por igual) e a bandeira quadriculada no fim; embaixo, "N min de quali", as paradas e a duração.
- **Pneus desenhados** (SVG, sem imagem): cor do composto na lateral (macio vermelho, médio amarelo, duro branco, terra marrom, neve gelo). Cada grupo marcado mostra todos os tipos dele; o que não vale fica apagado e riscado, o obrigatório com brilho e o selo "Obrig.". Competitiva só com Corrida: uma linha, sem o nome do grupo; amistosa: uma linha por grupo. No cabeçalho, "Trocar de composto" ou "Sem troca de composto"; embaixo, "Sempre liberados: Intermediário, Chuva forte" (substitui o rodapé). Lobby antigo com pneus em texto livre continua no bloco de texto.
- **Desgaste e combustível** em medidor de 10 partes (1× a 10×; "Desligado" = "Off", vazio); desgaste verde → amarelo → vermelho; o reabastecimento vai junto do combustível (sem combustível, vira um bloco com ícone).
- **Clima, dano, ultrapassagem, fantasma, grid e região** em blocos com ícone, 3 por linha (dano "Nenhum" e fantasma "Não" com o ícone apagado).
- PP máximo, carros, multiclasse e fast lobby continuam nos blocos de 2 colunas. O que não foi informado não aparece.
- Esboço: `docs/prototipo/configuracao-lobby-tela.html`. Site: `src/componentes/ConfiguracaoVisual.tsx` (peças), regras puras em `src/lib/configuracaoVisual.ts` (`linhasDePneus`, `nivelMultiplicador`, `posicoesDasParadas`), teste `tests/configuracaoVisual.test.ts`, estilo `.ld-cartao`, `.ld-trilha*`, `.ld-pneuvis*`, `.ld-med*`, `.ld-ic` em `src/estilo.css`.

### 52.2 Micro carta (decide a "versão mini no grid" da 48.4)
- **Retrato pequeno (38 × 50 px) da Carta do Piloto:** moldura na **cor da divisão** (as cores de hoje; sem divisão, a moldura neutra); dentro, a foto da carta (a recortada sem fundo quando vale, seção 48.1a) ou a raposa/capacete escolhido, sobre o fundo do **material** da carta; embaixo, um selo com a **nota da carta** (40 a 99, seção 51.2) na cor da divisão ("—" sem competitiva que valeu PI).
- Quem não enxerga a nota (`modulo_nota_carta`) vê a micro carta **sem o número**; quem não enxerga a carta (`modulo_carta`) vê o **Avatar redondo** de antes, com o chip da divisão ao lado do nome.
- O toque na micro carta ou no nome abre o perfil. Ao segurar o dedo: "nome · divisão · nota N".
- Aparece no grid, na fila e no resultado da página do lobby. Componente reutilizável (`src/componentes/MicroCarta.tsx`) para outras listas depois (Ranking, paddock).
- **Continua em aberto (48.4):** a carta no Comparar.

### 52.3 Banco
- Migration `20261017000000_cartas_mini.sql`: **`cartas_mini(p_pilotos uuid[])`**, leitura em lote da lista inteira numa chamada só (até 100 pilotos): divisão, "sem foto", material, foto, recortada (quando vale), `ve_nota` e a nota. Mesmas regras de quem vê de `carta_piloto` (sem `pode_carta()`, nada; sem `pode_nota_carta()`, sem a nota). A nota sai das mesmas contas de `nota_carta`, mas com o grupo do ranking e as voltas calculados uma vez para todos (em `nota_carta` o grupo é refeito a cada piloto). Só para quem tem login. `carta_piloto` e `nota_carta` não mudaram.
- **Teste** `supabase/tests/micro_carta.sql` ("OK: micro carta passou"): com os dados reais (só leitura), a nota em lote é igual à de `carta_piloto` para os 100 pilotos de maior PI, e 24 pilotos levam menos de 1 s; com pilotos de teste, módulos fechados e abertos, recortada, material, repetidos, lista vazia e permissões.

### 52.4 Implementação
- Site: `src/paginas/LobbyDetalhe.tsx` (a página), `src/componentes/ConfiguracaoLobby.tsx` (aba Configuração), `src/componentes/MicroCarta.tsx`, `src/lib/cartasMini.ts` (`carregarCartasMini`; se a função falhar, a tela fica com o Avatar), `CartaMini`, `tituloMicroCarta` e `idsParaCartas` em `src/lib/carta.ts`, `fichasDePneus` em `src/lib/formato.ts`, a raposa e o capacete exportados de `CartaPiloto.tsx`, estilo `.ld-*` e `.mcarta*` em `src/estilo.css`. O `CartaoPista` continua na prévia da tela Lobbies.
- Testes: `tests/microCarta.test.ts`.
- **Conferido** (17/10) numa prévia que roda a própria página com dados de exemplo (banco simulado), no Chrome sem janela, num quadro de 375 px (sem rolagem para o lado) e a 1280 px: piloto no grid, host com o Gerenciar aberto (e o Adiar aberto), de fora na aba Configuração com regras, adiado e 8 carros, resultado com DNF e DNS, sem a carta e sem a nota. **Não foi visto com dados reais nem num iPhone.**

### 52.5 Decisões tomadas pelo Claude (revisar)
- O texto do DNS ao sair do grid dizia "(−2 PI)", do Elo antigo; agora mostra o valor do parâmetro em vigor (hoje −25, `pontos_dns`). É só o texto: a regra é a de sempre.
- A micro carta usa o fundo do material do plano (com `modulo_planos` = 0, o do Piloto para todos, menos o material fixado pelo administrador), e a moldura é a da divisão.
- Com a micro carta, o chip da divisão ao lado do nome sai (a moldura já mostra); sem a carta, continua.
- Confirmar e Remover ficam numa linha própria embaixo do nome (lado a lado com o PI, o nome era cortado no celular).
- No resultado, sem a volta registrada, a linha diz "Não terminou", "Desclassificado" ou "Não largou", como no esboço.
- A aba escolhida não é lembrada: a página abre sempre no Grid/Resultado.
- "Relatar um problema" fica dentro da aba Grid/Resultado (some na aba Configuração).
- No bloco Pista da faixa, embaixo vai o nome inteiro digitado quando é diferente do nome curto (não há campo próprio para o traçado/variante); se for igual, a linha fica vazia.
- A etiqueta do evento na capa ficou "Evento · N×" (antes "Evento · pontos N×"), para caber.

## 53. Lobby secundário pela fila de espera (pedido do Vitor em 19/10; v1.80.0)

### 53.1 Regras
- Quando a **fila de espera** de um lobby chega a `lobby_secundario_fila_min` pilotos (6), quem está **na fila** vê o botão **"Criar lobby secundário"** (com confirmação). Só quem está na fila cria; nem o host, nem o grid, nem quem está de fora.
- **Uma vez só por lobby:** depois que alguém da fila cria, a opção some para todos, mesmo que o secundário seja cancelado depois. Um secundário não gera outro. Etapa de campeonato não tem secundário.
- O secundário é uma **cópia de tudo**: tipo, pista, região, categoria, carro, BoP, vagas, configurações (com as regras do host), corrida em time e o **mesmo horário**. O nome ganha " · 2". O **código da sala não** é copiado: o novo host informa o dele. Lobby de paddock gera um secundário do mesmo paddock, e aí só cria quem tem a permissão de criar lobby do paddock.
- Quem cria **sai da fila do original** (sem DNS) e vira o **host** do secundário. **Todas as regras de host valem** (cota de lobbies por dia, suspensão, host sem código da sala etc.), porque passam pelos mesmos gatilhos do banco.
- Os **outros da fila** recebem um aviso (com push): "A fila de X ganhou um lobby igual… Quer ir? Toque para ser movido". O aviso abre o secundário, que mostra **"Sim, me mover"** a quem está na fila do original; o mesmo botão aparece na página do original, embaixo da posição na fila. Quem aceita **sai da fila do original** e entra no secundário (no grid ou, se já lotou, na fila dele). Quem não aceita **continua na fila do original**.
- **Quem foi, fica:** vaga que abre no original puxa a fila do original, nunca quem foi para o secundário.
- O secundário mostra "Lobby secundário de X" com o link do original.
- Registro do lobby (seção 45), no original: "criou o LOBBY SECUNDÁRIO a partir da fila" e "saiu da fila para o lobby secundário".

### 53.2 Parâmetros
| Parâmetro | Valor |
|---|---|
| `modulo_lobby_secundario` | 0 = só o administrador; 1 = todos (hoje 1, liberado para todos em 19/10, com aviso de novidade a todos) |
| `lobby_secundario_fila_min` | 6 |

### 53.3 Onde está
- **Banco:** migration `20261019010000_lobby_secundario.sql`: coluna `lobby.secundario_de` (única: um secundário por lobby), `pode_lobby_secundario()`, `criar_lobby_secundario(lobby)` e `ir_para_secundario(lobby)`. **Teste:** `supabase/tests/lobby_secundario.sql` ("OK: lobby secundário passou").
- **Site:** `src/paginas/LobbyDetalhe.tsx`, `usePodeLobbySecundario` em `src/lib/sessao.tsx`; textos do registro em `scripts/registro-lobbies.mjs`.

## 54. Grid invertido na configuração do lobby (pedido do Vitor em 19/10; v1.81.0)
- Opção do GT7 em que o **mais rápido da classificação larga em último**. No Criar lobby (e no Editar lobby e no lobby salvo), etapa "Especificações da pista", ao lado do Fantasma: **Não informar**, **Grid invertido** ou **Grid normal**. Vale nos dois tipos (amistosa e competitiva).
- Fica em `lobby.configuracoes` (`grid_invertido`: true ou false; sem a chave = não informado) e aparece na configuração do lobby como "Grid · Invertido" ou "Grid · Normal". Mudar no Editar lobby avisa o grid e a fila ("grid invertido").
- **Só informativo; o PI não muda** (decisão do Vitor): os bônus da classificação na competitiva (seção 46: pole +2, posições ganhas +0,5 até +3) continuam valendo pela ordem de largada que o host informa, com ou sem grid invertido.
- **Banco:** migration `20261019030000_grid_invertido.sql` (`validar_configuracoes` e o rótulo em `editar_lobby`). **Site:** `src/paginas/CriarLobby.tsx`, `src/componentes/ConfiguracaoLobby.tsx`, `src/componentes/CartaoPista.tsx`.

## 55. Lobby multiclasse Gr.3 + Gr.1 (pedido do Vitor em 19/10; v1.84.0)

### 55.1 Regras
- No Criar lobby, etapa Carros: **"Multiclasse: Gr.3 + Gr.1 na mesma sala"**. Amistosa ou competitiva. As vagas ficam **pares, de 4 a 16, metade para cada classe** (8 + 8 com 16). A categoria fica "Gr.1 + Gr.3", o **BoP sempre ligado**, sem lista de carros permitidos e sem corrida em time. O host escolhe a classe dele ao criar (o banco começa na Gr.3 e troca se ele escolheu a Gr.1). O multiclasse não liga nem desliga depois de criado.
- **Regra fixa:** todo lobby multiclasse tem, em primeiro nas regras do host, **"Proibido usar carros Gr.1 VGT"**. O banco põe a regra sempre (na criação, na edição e no lobby salvo); na tela ela aparece travada, acima do campo das outras regras.
- **Entrar:** o botão vira "Entrar e escolher a classe" e abre uma janela com a Gr.3 e a Gr.1, quantos estão no grid de cada uma e se tem vaga. **Cada classe tem a sua fila**: classe cheia, o piloto entra na fila dela; vaga que abre numa classe puxa a fila dessa classe, nunca a da outra. Na remoção dos 5 min antes, cada classe dá lugar só à sua fila.
- **Trocar de classe:** quem está no grid troca se a outra classe tiver vaga; quem está na fila pode ir para a fila da outra. Fica no registro do lobby (seção 45), junto com a classe escolhida ao entrar.
- **Dois vencedores e duas poles** (decisão do Vitor): o host lança a ordem geral, como no print do GT7 (e a largada geral, na classificação); o banco separa por classe e guarda a **posição dentro da classe** (`resultado_corrida.posicao` e `posicao_largada`), com a ordem geral em `posicao_geral` e `posicao_largada_geral`. A página do lobby mostra o resultado de cada classe, com o seu 1º, a sua pole e a sua volta mais rápida. Como a posição guardada é a da classe, a nota da carta e os indicadores do perfil já contam a posição na classe.
- **PI na competitiva:** cada classe é uma corrida à parte: 25 a 0 entre os que terminaram **na classe**, DNF/DSQ/DNS como sempre, bônus de pole e de posições ganhas dentro da classe, evento multiplicado igual. **Mínimo de pilotos por classe** (`minimo_pilotos_competitiva`, 6): a classe que não chega fica só com os DNS (como a competitiva que virou amistosa), e a outra vale normal; se nenhuma chega, a corrida toda fica só com os DNS. Na largada, a competitiva só vira amistosa (seção 5.10) se nenhuma classe tiver o mínimo no grid.
- **Quem cria:** vantagem do **Piloto Elite** (e do **Líder do Paddock**) quando as cotas valem (`multiclasse_<plano>`: piloto 0, plus 0, elite 1, lider 1; só com `modulo_planos` = 1). Com as cotas desligadas (hoje), vale o módulo: `modulo_multiclasse` (0 só o administrador, hoje; 1 liberado). O lobby secundário de um multiclasse também é multiclasse, e quem o cria precisa poder criar multiclasse; quem vai para ele entra na mesma classe em que estava na fila.

### 55.2 Parâmetros
| Parâmetro | Valor |
|---|---|
| `modulo_multiclasse` | 0 = só o administrador; 1 = liberado (pelo plano, com as cotas ligadas). **Hoje 1, liberado em 19/10**, com aviso de novidade a todos |
| `multiclasse_piloto` / `multiclasse_plus` / `multiclasse_elite` / `multiclasse_lider` | 0 / 0 / 1 / 1 (só com `modulo_planos` = 1) |

### 55.3 Onde está
- **Banco:** migration `20261019050000_multiclasse.sql`: colunas `inscricao.classe`, `resultado_corrida.classe`, `posicao_geral` e `posicao_largada_geral`; `lobby_eh_multiclasse`, `multiclasse_regra_vgt`, `pode_multiclasse`, `multiclasse_classe_vale`; gatilhos `lobby_multiclasse_conferir` e `inscricao_classe_conferir`; `entrar_lobby_classe`, `trocar_classe`; com a classe: `entrar_lobby`, `validar_configuracoes`, `promover_fila`, `tick`, `competitiva_curta_vira_amistosa`, `criar_lobby_secundario`, `ir_para_secundario`, `publicar_resultado`, `pi_proxima_corrida` e `pi_aplicar`. **Teste:** `supabase/tests/multiclasse.sql` ("OK: multiclasse passou").
- **PI:** `calcularPorClasse` em `supabase/functions/_shared/pi.ts` (Edge Function `processar-pi` e a prévia da tela de resultado); testes em `tests/multiclasse.test.ts`. O cálculo do PI não mudou de versão: sem multiclasse, é igual.
- **Site:** `src/paginas/CriarLobby.tsx`, `src/paginas/LobbyDetalhe.tsx`, `src/paginas/Resultado.tsx`, `src/componentes/Multiclasse.tsx` (janela da classe), `usePodeMulticlasse` em `src/lib/sessao.tsx`.

### 26.12 Liberado para todos (20/10, pedido do Vitor)
- O Vitor testou como administrador e pediu para liberar: `modulo_incidente` = 1. O guia do PI ganhou a página **09 · Conduta na pista** (como apontar, as decisões do comissário, a ficha, a suspensão e o recurso); o PDF foi trocado no Storage.
- **Temporário quanto às cotas** (Vitor, 20/10): com `modulo_planos` = 0, todo piloto abre incidente sem limite por mês. Quando a cobrança abrir, os critérios de cada tipo de usuário voltam a valer como estão hoje (Piloto 0, Plus 3, Elite 5, Líder 10 por mês; `incidente_cota_mes_<plano>`), sem mudar código.

### 26.13 Votação dos comissários (pedido do Vitor em 31/10; v2.26.0)
- Pedido do Vitor (31/10): "quando chegar qualquer incidente, eu e os comissários vamos analisar, e cada um coloca o seu porquê considera ou não procedente", para a opinião dele não ser a única. São **5 votantes** (o Vitor e 4 comissários).
- **Quem vota:** os comissários e os administradores ativos, com o mesmo peso. Fica de fora **só quem está no lance**: quem abriu o incidente ou foi apontado (inclusive o administrador). Desde 31/10 (pedido do Vitor; migration `20261031070000_votacao_so_envolvidos.sql`), o comissário que foi o host ou estava no grid daquela corrida **vota**, se não estiver no lance; antes ficava de fora. Quem não vota vê "Você está neste lance (abriu ou foi apontado): não vota neste." A decisão sem a votação (`modulo_votacao_incidente` = 0) continua como antes: o comissário que correu não decide.
- **O voto:** a mesma escolha da decisão livre (26.9): improcedente (incidente de corrida) ou procedente com a punição sugerida (só advertência, N pontos de PI, N posições ou DSQ), com a **justificativa obrigatória** (até `incidente_texto_max`). O voto não muda.
- **Escondido até votar:** o comissário vê o placar ("2 de 5 votos · decide com 3 iguais"), mas os votos dos outros (com o nome e a justificativa) só depois de dar o seu. O administrador vê tudo.
- **Quando decide:** a maioria dos aptos (aptos ÷ 2 + 1; com 5, **3 votos para um lado**) decide na hora, no voto que a forma. Procedente: vale a **punição mais votada** entre os votos procedentes; no empate, a **mais leve** (advertência < pontos de PI < posições < DSQ; no mesmo tipo, o menor valor).
- **Prazo:** `incidente_votacao_horas` (48) desde a abertura. Sem maioria até lá, decide a **maioria de quem votou**. Empate (ou nenhum voto), e também todos votarem sem maioria, fica para o administrador, que recebe o aviso "Votação do incidente empatada (2 a 2): decida como administrador no painel." (uma vez).
- **Administrador:** além do voto, o botão **"Decidir como administrador"** (com confirmação) encerra a votação na hora, com o texto como resposta aos pilotos (`decisao_origem` = `administrador`).
- **Maioria que não dá para aplicar** (ex.: penalidade antes do resultado publicado, posições para quem não terminou): o incidente fica aberto com o motivo no cartão ("A maioria já votou, mas não deu para aplicar: …"), e a tarefa tenta de novo a cada 10 min (ex.: assim que o resultado for publicado). O administrador pode decidir direto.
- **Para os pilotos:** a resposta da decisão é "Decisão por votação dos comissários: procedente por 3 a 1. Os motivos de cada voto estão na página do lobby."; no bloco do incidente da página do lobby, quem abriu e o apontado tocam em **"Ver os votos dos comissários"**: o placar e cada voto com a justificativa, **sem o nome** de quem votou ("Comissário 1", "Comissário 2"…). Recurso, ficha de conduta, suspensão e PI continuam como antes.
- **Liberação:** parâmetro `modulo_votacao_incidente` (1 = votação, ligado em 31/10; 0 = um comissário decide sozinho, como antes, e `votar_incidente` recusa).
- **Banco:** migration `20261031060000_votacao_incidente.sql`: tabela `incidente_voto` (cada um lê só o próprio; o administrador, todos), colunas `incidente.decisao_origem`, `votacao_erro` e `votacao_impasse_em`; funções `votar_incidente`, `incidente_votacao` (placar e votos conforme quem pede), `decidir_incidente` (com a votação, só o administrador) e as internas `incidente_aptos`, `incidente_apurar`, `incidente_aplicar` (o corpo antigo da decisão; na votação, a correção do resultado fica registrada com quem deu o último voto) e `incidente_votacao_tick` (tarefa `racing-ignition-votacao-incidente`, a cada 10 min). **Site:** `src/componentes/IncidentesComissario.tsx` (`DecisaoIncidente`, `ListaVotos`, `VotosDoIncidente`), `ProblemasCorrida.tsx`, `src/lib/incidentesRegras.ts` (`textoDoVoto`, `textoDoPlacar`). **Teste:** `supabase/tests/votacao_incidente.sql` ("OK: votação passou"; os comissários reais viram pilotos durante o teste); `incidente.sql` e `incidente_penalidade.sql` rodam com a votação desligada.
- **Decisões tomadas pelo Claude (revisar):** a ordem do "mais leve" entre pontos e posições (pontos primeiro); quem abriu ou foi apontado não vota, nem o administrador; o voto não muda; a contestação do resultado continua decidida por um comissário só.

### 26.14 Tabela padrão de punições (pedido do Vitor em 11/11)
- Pedido do Vitor: "criar uma padrão, assim fica mais fácil para punir e não fica tanto a critério da pessoa". Substitui a decisão livre da 26.9: o comissário (e cada voto, na 26.13) diz **qual infração** e o **nível**; a punição sai da tabela.

| Nível | Infração | Punição |
|---|---|---|
| 0 · Sem culpa | Toque leve numa disputa justa, cada um na sua faixa | Improcedente |
| 1 · Leve | Contato ou erro que atrapalhou sem tirar o outro da pista; zigue-zague ou mudança de linha na frenagem sem contato | Advertência |
| 2 · Ganho indevido | Ganhou posição no contato ou cortando a pista e não devolveu até a bandeirada | Perde 2 posições |
| 3 · Médio | Fez o outro rodar ou sair da pista (mergulho tardio, traseira, fechar a porta, espremer, perder aderência por dentro, voltar atravessando) | −5 PI |
| 4 · Grave | Como o 3, e o outro abandonou (DNF) ou perdeu 3 posições ou mais | −10 PI |
| 5 · Intencional | Batida intencional, freada de propósito | DSQ |
| Conduta | Ofensa no chat ou na sala | Advertência; grave (preconceito, ameaça): suspensão direta de 7 dias |

- **Devolver a posição** (decisão do Vitor em 11/11): vale **em qualquer volta**, mas tem de devolver (até a bandeirada). Antes era "na mesma volta". Quem devolveu desce um nível.
- **Reincidência na mesma corrida:** o 2º procedente do mesmo piloto sobe um nível; o 3º é DSQ.
- **Ajuste:** o comissário pode subir ou descer **um nível**, com o motivo obrigatório na decisão (recomendação do Claude, aceita).
- Ficha de conduta, suspensão por acúmulo (3 em 60 dias = 2 dias), votação e recurso continuam iguais. Os números viram parâmetros.
- **Decisão tomada pelo Claude (revisar):** na etapa de campeonato (sem PI), o nível 3 vira perda de 2 posições e o nível 4, de 4 posições. Na competitiva que não valeu PI (abaixo do mínimo), o mesmo.
- **Etapa 1 (11/11):** documento "Regras de ultrapassagem", versão de 11/11/2026 (seção 06 e item 7 do resumo com o "qualquer volta", seção 09 apontando para a tabela, seção 10 nova com a tabela, resumo vira a 11; PDF de 12 páginas) e o resumo de bolso da tela (`RegrasDaPista.tsx`). **Etapa 2 (11/11, v2.66.0):** no painel, o comissário (e cada voto) escolhe o **nível** (0 a 5, Conduta, Conduta grave), marca se o piloto **devolveu** a posição e, no caso fora da curva, **sobe ou desce um nível** com o motivo obrigatório (vai junto da justificativa); a **prévia** mostra a punição e o caminho ("Nível 4 (grave) · devolveu a posição: −1 → nível 3: perde 5 PI"). O banco calcula tudo (`punicao_da_tabela`, também a reincidência: outros procedentes contra o mesmo piloto no mesmo lobby), guarda o nível no voto e no incidente (`nivel`, `devolveu`, `ajuste`, `nivel_final`, `explicacao`) e põe "Tabela padrão: …" na resposta aos pilotos. Conduta grave: advertência e suspensão direta de `punicao_conduta_grave_dias` (7). Perder posições sem ter terminado, ou sendo o último dos que terminaram, e DSQ de quem já é DSQ: fica a advertência (decisão do Claude, revisar). Na votação, a conduta grave conta à parte da advertência na contagem da mais votada. O administrador ainda pode **decidir fora da tabela** (botão no painel; `decidir_incidente` sem o nível). Valores nos parâmetros `punicao_n2_posicoes` (2), `punicao_n3_pi` (5), `punicao_n4_pi` (10), `punicao_n3_posicoes_sem_pi` (2), `punicao_n4_posicoes_sem_pi` (4); liga e desliga por `modulo_tabela_punicoes` (1; 0 = decisão livre da 26.9). Etapa de campeonato: "segue a mesma régua" (Vitor, 11/11), com os níveis 3 e 4 em posições. Migration `20261111010000_tabela_punicoes.sql` (`votar_incidente` e `decidir_incidente` com `p_nivel`, `p_devolveu`, `p_ajuste`, `p_motivo_ajuste`; `previa_punicao` para a tela; `incidente_apurar` e `incidente_votacao` refeitos); teste `supabase/tests/tabela_punicoes.sql` ("OK: tabela de punições passou"; `incidente.sql`, `incidente_penalidade.sql` e `votacao_incidente.sql` desligam o módulo no começo). Site: `src/lib/punicoes.ts` (`NIVEIS_TABELA`), `IncidentesComissario.tsx`, Ajuda. Guia do PI (11/11): a página "Conduta na pista" com a tabela padrão no lugar da decisão livre, e "Ficha, suspensão e recurso" numa página própria (o PDF passou de 11 para 12 páginas; trocado no Storage, o anterior em `RacingIgnition-dados/backups/guia-pi/`).

### 26.15 Página /regras (pedido do Vitor em 11/11; v2.65.0)
- O documento "Regras de ultrapassagem" inteiro, com os desenhos e a tabela padrão de punições, fica no site em **`/regras/`** (página estática fora do app, sem login). A fonte saiu de `docs/regras-ultrapassagem/` e foi para **`public/regras/index.html`**: o mesmo arquivo serve a página e o PDF (na tela, as folhas A4 viram uma página corrida que cabe no celular, sem os rodapés; na impressão, igual ao PDF). Barra de cima com "← Racing Ignition" e "Salvar em PDF"; na capa, atalhos para as seções (a tabela em `/regras/#punicoes`).
- Links: rodapé do app ("Regras da pista"), tela de regras antes do incidente ("Regras completas e a tabela de punições", em outra aba para não perder o relato), Ajuda (Incidente e conduta) e, no painel do comissário, a **tabela padrão de punições** recolhida dentro de cada incidente (`src/lib/punicoes.ts`, a mesma tabela da página; a etapa 2 da 26.14 vai usar esses dados).
- O service worker não abre o app no lugar da página (`navigateFallbackDenylist` no `vite.config.ts`); se o roteador do app pegar `/regras`, ele recarrega fora (`IrParaRegras` no `App.tsx`). Links para a página são `<a href>` comuns, não do roteador.


### 55.4 Carros de cada classe (pedido do Vitor em 21/10; v1.96.0)
- No Criar/Editar lobby multiclasse, etapa Carros, dois campos de texto iguais ao "Modelos permitidos" (seção 41): **"Modelos Gr.3"** e **"Modelos Gr.1"**, um modelo por linha, opcionais. Em branco, vale qualquer carro da classe (na Gr.1, menos os VGT, que são proibidos no multiclasse). Sem lista pronta no app (decisão do Vitor: só digitar).
- Fica em `configuracoes.carros_por_classe` = `{"Gr.3": [...], "Gr.1": [...]}`; só vai a classe com modelos digitados. O gatilho `validar_carros_por_classe` (em `lobby` e `lobby_salvo`) confere: só no multiclasse (fora dele, a chave sai), só Gr.3 e Gr.1, de 1 a 100 nomes de até 80 caracteres, sem espaços sobrando nem repetição. Migration `20261021030000_multiclasse_carros.sql`; casos no `supabase/tests/multiclasse.sql`.
- A aba Configuração da página do lobby mostra "Carros Gr.3" e "Carros Gr.1" (a lista, ou "Qualquer um").
- Vale como regra do host: quem correr com carro fora da lista da classe dele leva DSQ pelo host, como nos modelos permitidos.

## 56. Página Ajuda (pedido do Vitor em 20/10; v1.86.0)
- **Onde:** `/ajuda`, com login. Ícone "?" no topo, ao lado do sininho (celular e computador), e itens "Ajuda" no Início (grupo Você) e nas Configurações.
- **Tela:** campo "Procurar uma dúvida" e, embaixo, a lista dos tópicos. Tocar num tópico abre as perguntas dele; cada pergunta abre a resposta (um parágrafo ou uma lista). Com 2 letras ou mais na busca, a lista dos tópicos dá lugar às perguntas encontradas, com o nome do tópico em cima. O tópico aberto e a busca ficam no endereço (`?t=` e `?q=`), para o Voltar do celular funcionar. No fim, "Não achou? Fale com a organização pelo Instagram @racingignition".
- **Busca:** sem acento e sem diferença de maiúscula; cada palavra digitada precisa aparecer na pergunta, na resposta ou no título do tópico; as que batem na pergunta vêm primeiro.
- **Tópicos (10):** Conta e primeiros passos · Entrar num lobby · Criar e organizar · Resultado da corrida · PI, ranking e divisões · Contestar o resultado · Incidente e conduta · Paddock e campeonato · Perfil, carta e insígnias · Corrida em time. O de PI só aparece para quem vê o PI, o de paddock com `modulo_paddock` e o de conduta com `modulo_incidente`.
- ~~**Sem plano:** nenhum texto fala de plano ou cota~~ (valeu até a cobrança abrir). **Desde 24/10 (v2.11.0):** tópico **Planos** (`exige: 'planos'`, para quem vê a tela Planos): pagar para correr, quais planos, o que muda de um para outro, cotas da dupla, do multiclasse e do lobby estruturado, assinar (cartão e Pix), cancelar e arrependimento, teste grátis e plano vencido; sem preços (ficam na tela Planos). As respostas que dependem do plano ganharam uma linha: competitiva e lobby privado (Plus em diante), dupla (Plus), multiclasse (Elite), contestação e incidente (Plus em diante, quantidade pelo plano), lobby salvo (Plus em diante) e Comparar (Elite).
- **Conteúdo** fica no código (`src/lib/ajuda.ts`), não no banco: mudar uma resposta é uma publicação. Tela em `src/paginas/Ajuda.tsx`; testes em `tests/ajuda.test.ts`. Se uma regra mudar, atualizar a resposta junto.
- **Decisões tomadas pelo Claude (revisar):** o ícone fica no topo porque a barra de baixo já tem 5 itens; o contato é o Instagram (o e-mail aparece só no recurso da punição); a Ajuda exige login, como o resto do app.

## 57. Link do Discord no lobby (pedido do Vitor em 20/10; v1.87.0)
- **Campo opcional "Link do Discord"** no Criar e no Editar lobby, na etapa "Regras, região, código e Discord". Vai junto no lobby salvo (molde) e no lobby secundário (que copia tudo).
- **Só convite do Discord:** `discord.gg/<código>` ou `discord.com/invite/<código>` (também `discordapp.com/invite`), com ou sem `https://` e `www.`; parâmetros (`?…`) e barra no fim saem. Guardado completo em `configuracoes.discord` (ex.: `https://discord.gg/abc`). Qualquer outro endereço é recusado ("Use um convite do Discord…"), para o botão nunca levar a outro site. Vazio sai das configurações.
- **Na página do lobby:** botão "Discord do lobby" (com o convite embaixo), logo antes das abas Grid/Configuração, para **todos que veem o lobby**, em qualquer situação. Abre em outra aba.
- **Banco:** migration `20261020010000_link_discord.sql`, gatilho `validar_link_discord` em `lobby` e `lobby_salvo` (antes de gravar as configurações: normaliza e recusa). Teste `supabase/tests/link_discord.sql` ("OK: discord passou").
- **Site:** `src/lib/discord.ts` (mesmas regras do gatilho; testes em `tests/discord.test.ts`), `CriarLobby.tsx`, `LobbyDetalhe.tsx`; pergunta na Ajuda.
- **Decisões tomadas pelo Claude (mantidas pelo Vitor em 20/10):** o link aparece para todos que veem o lobby (não só o grid, como o código da sala); só convites do Discord; trocar o link no Editar avisa grid e fila como as outras mudanças.

### 57.1 Convite do Discord no perfil (pedido do Vitor em 17/11)
- **Editar perfil → "Discord":** o piloto guarda o convite do Discord dele (`piloto.discord_convite`), com as mesmas regras do link do lobby (só `discord.gg/…` ou `discord.com/invite/…`, normalizado; vazio apaga). Gravado por `definir_discord_convite(p_valor, p_piloto)` (o próprio piloto ou o administrador).
- **No Criar lobby** (GT7, F1 e ACC): o campo "Link do Discord" já abre com o convite do perfil; o host troca ou apaga naquele lobby. "Usar modelo" fica com o link do molde e, se o molde não tiver, o do perfil. Editar lobby não mexe (fica o link do lobby).
- **Privado:** só o dono lê; não aparece no perfil para os outros. Na tela, só no Editar perfil do próprio piloto.
- **Banco:** migration `20261117010000_discord_do_piloto.sql`. Teste `supabase/tests/discord_piloto.sql` ("OK: discord do piloto passou").
- **Decisões tomadas pelo Claude (revisar):** fica no Editar perfil, não no formulário de cadastro (cadastro curto); privado; preenche só lobby novo.

### 57.2 Discord do Racing Ignition (pedido do Vitor em 28/11; v2.81.0)
- **Início:** banner do Discord da comunidade (https://discord.gg/xfrpkpt8c) para todos, abaixo dos cartões de campeonato e evento.
- **Página do lobby:** todos os lobbies mostram o botão "Discord do Racing Ignition"; se o host pôs o Discord dele, aparecem os dois (o do lobby primeiro).
- **Código:** link fixo em `src/componentes/DiscordComunidade.tsx` (`DISCORD_COMUNIDADE`); só site, sem banco.

## 58. Pesquisa: controle ou volante (pedido do Vitor em 20/10; v1.90.0)
- **O quê:** saber se o piloto corre no controle ou no volante. A resposta fica no perfil (`piloto.equipamento`: `controle` ou `volante`; `equipamento_em`, quando respondeu).
- **Quando:** ao abrir o app, para quem ainda não respondeu, a tela abre por cima de tudo (depois dos termos, do "Complete seu cadastro" e da boas-vindas do Plus). Uma raposa alegre fazendo joinha (`src/componentes/RaposaJoinha.tsx`, a cabeça do símbolo do app com olhos fechados, bochechas e sorriso; a mão balança, menos com "reduzir movimento"), o selo "Pesquisa rápida", a pergunta "Você corre no controle ou no volante?" e dois botões grandes (Controle, Volante). Um toque grava. **"Agora não"** fecha até o app ser aberto de novo (guardado na sessão do navegador).
- **No perfil:** chip "🎮 Controle" ou "🛞 Volante", para todos. Em **Editar perfil**, item "Controle ou volante" para mudar (o administrador também muda por outro piloto).
- **Liberação:** parâmetro `modulo_pesquisa_equipamento` (0 só o administrador, para conferir; 1 todos; **liberada para todos em 20/10**, migration `20261020050000_pesquisa_equipamento_todos.sql`, sem aviso de novidade: a tela abre sozinha). Prévia em `/admin/previa-pesquisa` (não grava).
- **Banco:** migration `20261020040000_pesquisa_equipamento.sql` (colunas, parâmetro, `definir_equipamento(p_valor, p_piloto)`). Teste `supabase/tests/pesquisa_equipamento.sql` ("OK: pesquisa passou").
- **Decisões tomadas pelo Claude (revisar):** "Agora não" existe (a pergunta volta na próxima abertura do app); a resposta aparece para todos no perfil; sem tela de resultado ainda (o Claude conta pelo banco quando o Vitor pedir).

## 59. Agenda e trava de horário (pedido do Vitor em 21/10; v1.94.0)
- **Por quê:** pilotos entravam no grid de lobbies muito próximos e faltavam a um deles (DNS, vaga presa). O site passa a **não deixar** entrar no grid de um lobby cujo horário cruza com o de outro em que o piloto já está no grid.
- **Duração estimada** (`lobby_duracao_min`, `lobby_fim_estimado`): cada lobby vai do início (`horario_largada`) até o fim estimado = **qualificação** + **corrida** + **margem**.
  - Qualificação: `configuracoes.qualificacao_min` (campo "Tempo de qualificação" do Criar lobby, em minutos, de 1 a `qualificacao_max_min` = 180; desde a v1.95.0); sem ele, o `corrida_apos_min` (o "Início da corrida"); sem os dois, `agenda_qualificacao_padrao_min` (15).
  - Corrida em **minutos**: os minutos + 1 volta. Em **voltas**: voltas × volta de referência. Sem duração: `agenda_corrida_padrao_min` (45).
  - **Volta de referência** da pista (tabela `pista_volta_ref`, chave pela `pista_chave`, igual a `chaveDaPista` de `src/lib/pistas.ts`): a mediana das melhores voltas registradas nos resultados daquela pista, quando há `agenda_amostras_min` (10) ou mais; senão, o tempo típico de Gr.3 da tabela fixa (ajustável no banco); pista não reconhecida: `agenda_volta_padrao_s` (120 s). Sempre com + `agenda_ritmo_corrida_pct` (8%), porque o ritmo de corrida é mais lento que a melhor volta. A mediana é refeita uma vez por dia (`pista_ref_atualizar`, tarefa `racing-ignition-pista-ref`, 4h20 de Brasília).
  - Margem: `agenda_margem_min` (10).
  - Exemplo: Spa, 15 min de qualificação, 20 voltas de ~2:00 → 15 + 20 × 2,16 + 10 ≈ 68 min: o lobby das 21:00 vai até ~22:08.
- **Cruzar:** dois lobbies cruzam quando um começa antes do fim estimado do outro (encostar não conta). Só contam lobbies agendados e não encerrados.
- **Trava (gatilho `inscricao_agenda_barrar` em `inscricao`):** vale para todo caminho que põe o piloto no grid (entrar, link, criar lobby, lobby secundário, ir para o secundário). Mensagem: "Horário perto demais: você já está no grid de "X", das 21:00 às ~22:08. Saia de lá para entrar neste."
  - **Etapa de campeonato** fica de fora (o sistema põe o inscrito no grid ao fechar as inscrições), mas conta como compromisso para os outros lobbies.
  - O **host** também: não cria lobby que cruza com uma prova em que está no grid.
  - O **administrador** fica de fora.
- **Fila:** pode entrar na fila de um lobby que cruza. Na subida (`promover_fila`), quem está no grid de um lobby que cruza é **pulado** e continua na fila. Ao entrar no grid de um lobby, o piloto **sai sozinho das filas** dos lobbies que cruzam com ele (aviso `agenda_saiu_fila`).
- **Avisos da fila com conflito (24/10, pedido do Vitor, v2.8.1):** depois do "Exemplo Blue Moon 40" (FW_Speedkid e Ro-Pires1 na fila e no grid de outro lobby às 11:00, pulados sem aviso), o piloto passa a receber, com push:
  - **ao entrar na fila** de um lobby que cruza com outro em que está no grid (`agenda_fila_conflito`): "Você entrou na fila de "A", mas já está no grid de "B", das HH:MM às ~HH:MM. Enquanto estiver lá, você não sobe para este grid. Saia de lá se quiser a vaga daqui.";
  - **quando abre vaga e ele é pulado** (`agenda_vaga_pulada`, uma vez por entrada na fila): "Abriu vaga em "A", mas você está no grid de "B"…, no mesmo horário. Saia de lá para subir; enquanto isso, você continua na fila."
- **Remoção dos 5 min com a fila travada (24/10, correção):** só conta quem da fila **pode subir** (`fila_pode_subir`: sem conflito de horário; administrador e etapa de campeonato de fora). Antes, quem não confirmou perdia a vaga "para a fila" mesmo quando ninguém da fila podia subir (no Blue Moon, JonasRB e Torcedor-3 saíram com DNS e ninguém entrou). Agora vale o que a seção 5 já dizia: o não confirmado sem substituto continua no grid.
- Migration `20261024020000_fila_conflito_aviso.sql` (`fila_pode_subir`; `promover_fila`, `agenda_sair_filas` e `tick` a partir das definições do banco de 24/10). Teste `supabase/tests/fila_conflito.sql` ("OK: fila conflito passou").
- **Adiar ou editar** não tira ninguém: quem passa a ter dois lobbies que cruzam recebe o aviso `agenda_conflito` e escolhe de qual sair.
- **Competitiva exige o tempo de qualificação** (`qualificacao_min`): no Criar/Editar lobby e no banco (`competitiva_exigir_duracao`, com o módulo ligado; o administrador e o lobby secundário, que copia o original, ficam de fora). A duração da corrida (voltas ou minutos) é opcional (sem ela, 45 min). Na v1.94.0 o Claude tinha tornado obrigatória a duração da corrida por engano (o pedido era a qualificação); corrigido na v1.95.0 (migration `20261021020000_qualificacao_obrigatoria.sql`), e o aviso de novidade com o texto errado foi apagado de todos os pilotos (o push já tinha chegado).
- **Na tela:** na prévia e na página do lobby, no lugar do "Entrar no grid", aparece o aviso e "Ver minhas corridas" (se o lobby estiver lotado, o botão "Entrar na fila" fica, com o aviso de que só sobe se sair do outro). Ícone de calendário no topo da tela Lobbies: atalho para **Minhas corridas**. A tela Agenda (`/agenda`, 7 dias) saiu na v1.94.1, a pedido do Vitor. Regras puras em `src/lib/agendaRegras.ts` (testes em `tests/agenda.test.ts`); leitura do banco em `src/lib/agenda.ts` (`meus_compromissos`, `lobbies_fim_estimado`).
- **Liberação:** parâmetro `modulo_agenda` (0 só o administrador vê o atalho e a duração obrigatória, sem trava para ninguém; 1 todos, com a trava; **liberada para todos em 21/10**, migration `20261021010000_agenda_todos.sql`, com aviso de novidade). Ajuda: tópico "Provas em horários perto" (só com o módulo, ou para o administrador).
- **Banco:** migration `20261021000000_agenda.sql`. Teste `supabase/tests/agenda.sql` ("OK: agenda passou"). Os testes antigos que criam lobbies colados desligam o `modulo_agenda` no começo.
- **Decisões tomadas pelo Claude (revisar):** tabela fixa das voltas de Gr.3 (estimativas, sem separar a categoria; a mediana dos resultados entra quando há dados); margem de 10 min; ~~quem fica na fila de um lobby que cruza não recebe aviso enquanto está só na fila~~ (desde 24/10 recebe, ao entrar e ao ser pulado).

## 60. Piloto apoiador e lobby exclusivo no paddock (decidido com o Vitor em 21/10; ainda não implementado)

Pedido do Vitor (21/10): com gente de fora do grupo chegando à plataforma, o líder quer lobbies só para quem o apoia (a ideia nasceu dos membros do canal do YouTube). Vale por cima das seções 18.2, 18.6 e 18.7.

### 60.1 Categorias no paddock
| Categoria | O que vê e o que pode |
|---|---|
| **Piloto** (o membro de hoje) | Lobbies do paddock; vê os exclusivos **com cadeado** |
| **Piloto apoiador** (nova; "Apoiador" na forma curta) | Lobbies do paddock e os exclusivos |
| **Moderador** (já existe; o nome certo é moderador, "comissário" é o papel da plataforma) | Tudo, inclusive os exclusivos (vê e entra), com as permissões que o líder dá |

### 60.2 Lobby exclusivo (no código na v1.100.0; a visibilidade vale pela 60.6, item 7)
- No Criar lobby do paddock, o líder (e o moderador com a permissão de criar) escolhe **"Paddock"** (todos os membros) ou **"Exclusivo"** (só pilotos apoiadores e moderadores).
- **Qualquer modo de lobby**, inclusive competitiva (decisão do Vitor). Risco anotado: lobby que poucos veem facilita combinar resultado; seguram as regras da competitiva (mínimo de 6, print, contestação, incidente), o resultado público depois da corrida e o fator do grid (seção 51.1).
- **Visibilidade:** o membro que não é apoiador vê o lobby **com cadeado** ("Exclusivo para pilotos apoiadores"), sem poder entrar, e sem o código da sala; **quem é de fora do paddock não vê** o lobby exclusivo (diferente do lobby do paddock comum, que todos veem, seção 18.7). Depois da corrida, o resultado aparece como qualquer outro (perfil, PI).
- O administrador e os comissários veem tudo, como sempre.

### 60.3 Marcação do apoiador
- **Manual**: o líder ou o moderador marca quem é apoiador (a plataforma não tem como saber quem é membro do canal).
- **Data de validade** preenchida pelo líder (opcional). No vencimento, o piloto volta a ser Piloto sozinho e o líder recebe um aviso para renovar ou não.
- Proposta: quem deixa de ser apoiador sai dos lobbies exclusivos que ainda não começaram; a vaga vai para a fila e ele é avisado. Lobby que já começou não muda.
- Proposta: o apoiador conta dentro do limite de membros do paddock (32, ou 64 no Líder do Paddock Plus).

### 60.4 Planos e termos (termos no texto 1.1 em 22/10, v2.0.0; o novo aceite vem com a abertura da cobrança)
- A categoria é ferramenta do líder: vale para o **Líder do Paddock** e o **Líder do Paddock Plus**. Para o piloto apoiador, nada muda no plano dele.
- **Termos de uso** (a acrescentar): a plataforma não intermedia nem responde por pagamentos feitos fora dela (assinatura de canal, Pix ao líder etc.).

### 60.5 Integração com o YouTube (ideia futura)
- A API de dados do YouTube tem `members.list` (escopo `youtube.channel-memberships.creator`), mas só para o próprio canal com assinaturas ativas e **com acesso pedido ao Google**; ela devolve o canal do membro no YouTube, então cada piloto teria de ligar a conta Google no perfil. Fica para depois; a marcação manual serve para qualquer forma de apoio.


### 60.7 Convite de apoiador (pedido do Vitor em 22/10; v2.5.0)
- O convite do paddock, pelo ID da PSN ou pelo link, passa a ser **o convite para piloto apoiador**: quem aceita entra no paddock já marcado como apoiador; o membro comum também pode ser convidado e vira apoiador ao aceitar (ou ao abrir o link). Líder e moderador já participam de tudo: não são convidados, e abrir o link não muda nada.
- Vale o limite de apoiadores pelo plano do líder (32/64; o administrador fica de fora). Com o limite cheio, o convite não é aceito ("Fale com o líder") e continua pendente; o link também não marca.
- `paddock_marcar_apoiador_convite` (interna), `convidar_paddock`, `responder_convite_paddock` e `entrar_por_link_paddock` (migration `20261022050000_convite_apoiador.sql`, teste `supabase/tests/convite_apoiador.sql`). O aviso diz "convidou você para ser piloto apoiador do paddock X". A permissão do moderador continua "convidar" (na tela, "Convidar pilotos apoiadores"); **decisão do Claude (revisar):** quem tem "convidar" também cria apoiadores pelo convite, sem precisar da permissão "apoiador".
- Telas: na Gestão, "★ Convidar piloto apoiador · X de N"; o membro comum convidado vê o aviso no topo da página do paddock (Aceitar / Recusar); em Paddock → Convites, "Aceitar como apoiador"; o link abre "Entrar como piloto apoiador" (ou "Ficar como piloto apoiador", para quem já é membro).
- **Gestão enxugada** (mesmo pedido): sem título nem explicações longas; pedidos pendentes só quando há algum (linha curta com Aprovar / Recusar), o convite de apoiador (ID da PSN, convites aguardando e o link numa linha com "Copiar link" e "Novo") e uma linha "Entrada: Aberto · Personalizar ›".

### 60.6 Lobby público e lobby privado; quem cria no paddock (decidido com o Vitor em 22/10; parte 1 no código na v1.97.0)
Vale por cima das seções 18.2, 18.7, 18.14 (permissão do moderador de criar lobby) e 29.2 no que for diferente.

**Conceito (usar sempre estes nomes):**
- **Lobby público:** criado sem paddock. Toda a plataforma vê, qualquer piloto participa.
- **Lobby privado:** todo lobby criado dentro de um paddock. **Toda a plataforma vê**; **só quem é membro daquele paddock participa** (é o que está no ar desde 06/10, agora com nome).
- **Lobby exclusivo:** lobby privado que **só o líder cria** e de que só os apoiadores (e os moderadores, 60.1) participam. Visibilidade para quem é de fora do paddock: **em aberto** (a 60.2 dizia que não vê; confirmar com o Vitor se agora vê com cadeado).

**Participar não tem limite para nenhum plano.** Só a criação tem.

**Criar lobby privado (dentro do paddock), pelo plano de quem cria:**
| Quem | Amistosa no paddock | Competitiva no paddock |
|---|---|---|
| Piloto (grátis) | não cria | não cria |
| Piloto Plus | sem limite | 2 por semana |
| Piloto Elite | sem limite | sem limite |
| Líder do paddock | sem limite | sem limite |

- Qualquer membro cria lobby privado pela linha do seu plano, **sem aprovação do líder**.
- **Moderador:** ajuda o líder; **cancela e adia** lobbies do paddock com a permissão que o líder dá (a de hoje, 18.14). **Cria pelo próprio plano**, como qualquer membro; ser moderador não dá cota. A permissão "Criar lobbies do paddock" do moderador sai.
- **Líder:** cria sem limite e é o único que cria o lobby exclusivo; cancela qualquer lobby do paddock e pode remover o membro (reaproveita o que já existe).
- Quando o líder ou o moderador cancela o lobby de um membro, o host é avisado de quem cancelou (decidido em 22/10; v1.97.0).

**Decidido com o Vitor em 22/10 (respostas):**
1. **Plus: 2 competitivas por semana valem para tudo**, públicas e privadas somadas (substitui as 2 por dia do Plus na 29.2). Amistosa sem limite nos dois. Elite e Líder sem limite. A cota do Piloto grátis nos lobbies públicos (29.2) será revista depois.
2. **Até a cobrança começar (`modulo_planos` = 0), tudo aberto para todos**, como a decisão de 12/10: a ideia é as pessoas entenderem o conceito primeiro; as cotas valem quando a cobrança começar.
3. **Paddock aberto** (no código na v1.98.0): terceiro modo de entrada que o líder escolhe (Só convite / Aceita pedidos / **Aberto**). No aberto, ninguém autoriza: o piloto toca em "Entrar" e já é membro. O Vitor espera que a maioria use este modo.
4. **Membros sem limite** (no código na v1.99.0): o paddock passa a aceitar quantos membros quiser (o limite de 32/64 deixa de ser de membros). O **limite passa a ser de apoiadores**, pela assinatura do líder: **32 no Líder do Paddock, 64 no Líder do Paddock Plus** (os parâmetros `paddock_membros_max` e `paddock_membros_max_lider_plus` mudam de sentido ou ganham parâmetros novos de apoiadores). Os moderadores continuam 3. O campeonato continua com o próprio teto de inscritos (32, ou 64 no Líder Plus, seção 38.12), que não depende mais do número de membros.
5. **Apoiador marcado à mão, sem período por enquanto** (no código na v1.99.0): o líder põe e tira quem é apoiador quando quiser; **não há data de validade nem vencimento automático** nesta primeira versão (substitui a validade da 60.3 até "engrenar"). Depois, a ideia é o líder poder escolher entre ligar o período ao plano de assinatura ou continuar manual.

6. **Tirar de apoiador = sai de tudo que é exclusivo** (no código na v1.100.0): o piloto sai na hora de todos os lobbies exclusivos que ainda não começaram (grid ou fila); a vaga vai para a fila e ele é avisado. **Remover do paddock = sai de tudo do paddock:** sai de todos os lobbies privados e exclusivos que ainda não começaram e não pode mais participar de nada do paddock. Lobby que já começou não muda (o resultado fica).
7. (No código na v1.100.0.) **Todos da plataforma sempre veem todos os lobbies**, inclusive os exclusivos (substitui a 60.2, em que quem era de fora não via). O que muda é o botão ao abrir:
   - **Lobby privado, para quem não é membro:** "Entrar no paddock". Paddock **aberto**: entra na hora e já pode entrar no grid. "Aceita pedidos": manda o pedido. "Só convite": avisa que precisa de convite do líder.
   - **Lobby exclusivo, para quem não é apoiador:** "Para correr, torne-se apoiador do canal", com o botão que abre o **link de apoio** do paddock. Sem link cadastrado: "Fale com o líder para virar apoiador". Quem é de fora do paddock vê primeiro o "Entrar no paddock".
   - O código da sala continua só para quem está no grid.
**Implementação, parte 1 (v1.97.0, 22/10; migration `20261022000000_lobby_privado.sql`, teste `supabase/tests/lobby_privado.sql`):**
- `pode_no_paddock(p, 'criar_lobby')` vale para qualquer membro; `permissoes_no_paddock` devolve `criar_lobby` a todo membro; a permissão saiu da lista do moderador e dos moderadores que a tinham.
- Cotas no gatilho `exigir_cota_lobby` (só com `modulo_planos` = 1): `lobby_paddock_piloto` = 0 (Piloto não cria lobby privado; sem parâmetro = cria), `lobby_competitiva_semana_plus` = 2 (semana de segunda a domingo, públicas e privadas somadas, conta quem criou); saiu `lobby_competitiva_dia_plus`; a cota do dia do Piloto no público continua. `minhas_cotas` traz `competitiva_semana` e `paddock`; o Criar lobby mostra o saldo também no lobby privado.
- Os moldes que o líder salva para o paddock aparecem no "Usar modelo" de **todos os moderadores** (a permissão de criar saiu); membro comum não vê (decisão do Vitor em 22/10).
- Na prévia e na página do lobby privado, quem não é membro vê "Entrar no paddock" (leva à página do paddock, onde pede para entrar ou vê que é só convite; o modo Aberto entra na parte 2).
- Quando o líder, um moderador ou o administrador cancela o lobby de outro, o host recebe um aviso próprio: "Seu lobby "X" foi cancelado por PSN, moderador do paddock" (ou líder do paddock, ou da administração); o grid e a fila recebem o aviso de sempre ("cancelado pela organização do paddock"). A mensagem do banco para quem não é membro e tenta criar continua "Só o líder e os moderadores com permissão criam lobbies do paddock" (a tela não oferece o paddock a quem não é membro).

**Implementação, parte 2 (v1.98.0, 22/10; migrations `20261022010000_paddock_aberto_modo.sql` e `20261022010001_paddock_aberto.sql`, teste `supabase/tests/paddock_aberto.sql`):**
- `modo_entrada` ganha o valor `aberto` ("Aberto" na tela, no Criar paddock e no Personalizar, com a explicação de cada modo).
- `entrar_paddock_aberto(p_paddock)`: entra na hora, sem aprovação; quem foi removido só volta por convite; a espera depois de um pedido recusado não vale; pedido pendente de antes é aprovado ao entrar; o limite de membros continua até a parte 3. O líder recebe o aviso "X entrou no paddock Y" (tipo `paddock_entrou`; **decisão do Claude, revisar**: só o líder, não os moderadores).
- Na página do paddock, quem não é membro vê "Entrar no paddock"; na prévia e na página do lobby privado de um paddock aberto, o mesmo botão entra no paddock ali mesmo e já libera o "Entrar no grid".
- `pedir_entrada_paddock` no paddock aberto responde "Este paddock é aberto: toque em Entrar no paddock".

**Implementação, parte 3 (v1.99.0, 22/10; migration `20261022020000_piloto_apoiador.sql`, teste `supabase/tests/piloto_apoiador.sql`):**
- Membros sem limite: `exigir_vaga_paddock` não barra mais; saem `paddock_membros_max`, `paddock_membros_max_lider_plus` e `paddock_membros_teto`. Limite de apoiadores pelo plano em vigor do líder (`paddock_apoiadores_teto`): `paddock_apoiadores_max` = 32, `paddock_apoiadores_max_lider_plus` = 64; o administrador fica fora do limite; voltar do Líder Plus ao Líder não tira ninguém, só trava marcar novos.
- Marca em `paddock_membro.apoiador_em` (e `apoiador_por`), por `definir_apoiador(paddock, piloto, sim/não)`: o líder e o moderador com a permissão nova **"apoiador"** ("Marcar e tirar pilotos apoiadores"; a 60.3 dizia "o líder ou o moderador"). Só membro comum vira apoiador (o líder e os moderadores já participam de tudo). O piloto recebe aviso ao virar e ao deixar de ser (tipo `paddock_apoiador`). Quem sai ou é removido perde a marca; voltando, entra sem ela.
- Tela: na aba Membros, "Apoiador" ao lado do papel (todos os membros veem) e, para quem marca, o botão "Marcar apoiador" / "Tirar de apoiador" e a contagem "Pilotos apoiadores: X de N" (`apoiadores_do_paddock`).
- Sair dos lobbies exclusivos ao deixar de ser apoiador (item 6) entra na parte 4, junto com o lobby exclusivo. Remover do paddock já tirava de todos os lobbies do paddock que não começaram (`paddock_tirar_dos_lobbies`).

**Implementação, parte 4 (v1.100.0, 22/10; migrations `20261022030000_apoiadores_iniciais.sql` e `20261022040000_lobby_exclusivo.sql`, teste `supabase/tests/lobby_exclusivo.sql`):**
- Marca em `configuracoes.exclusivo` = true (aceita no Criar lobby e nos lobbies salvos); gatilho `validar_lobby_exclusivo`: só dentro de um paddock, só o líder do paddock (ou o administrador) cria, e não muda depois de criado (editar mantém o valor). O lobby secundário de um exclusivo também é exclusivo (quem cria é um apoiador da fila).
- `exigir_membro_paddock` barra, no exclusivo, quem não é apoiador, moderador ou líder ("Lobby exclusivo para os pilotos apoiadores do paddock X"); o administrador entra sempre (`pode_correr_exclusivo`).
- `definir_apoiador(…, false)` chama `paddock_tirar_dos_exclusivos`: sai do grid ou da fila dos exclusivos que não começaram (situação "removido", sem DNS), a fila sobe e ele recebe "Você saiu de X: o lobby é exclusivo para os pilotos apoiadores do paddock"; se era o host, o host passa ao líder. Quem deixa de ser moderador sem ser apoiador não sai sozinho (fica para depois).
- `paddock.link_apoio` e `definir_link_apoio` (só o líder; https://, até 300); no Personalizar, item "Pilotos apoiadores".
- Tela: "Quem participa: Todos os membros / ⭐ Exclusivo" no Criar lobby (só para o líder do paddock escolhido), selo "⭐ Exclusivo" na lista, na prévia, na página do lobby e nos lobbies do paddock; quem não pode correr vê o botão da regra do item 7 (`bloqueioDoLobby`, `src/lib/exclusivo.ts`).
- **Apoiadores iniciais** (pedido do Vitor em 22/10): os membros comuns dos paddocks em 22/10 (39: 33 do MAND e 6 do VITU) foram guardados em `paddock_apoiador_inicial` (cópia em `registros/apoiadores/apoiadores-iniciais-2026-10-22.csv`, fora do git) e viram apoiadores nesta migration, sem aviso individual.

8. **Link de apoio:** campo novo no Personalizar do paddock ("Link para virar apoiador", ex.: a página de membros do canal no YouTube), preenchido pelo líder; aparece no botão do item 7. Só endereço `https://`, como os links do paddock. A marcação de apoiador continua manual (item 5): o piloto paga fora e o líder marca.

**Nota de tela (23/10, v2.6.5; pedido do Vitor pelo print do iPhone e pelo esboço `docs/prototipo/publico-privado-tela.html`). Só tela, nenhuma regra mudou:**
- No Criar lobby, "Onde" é a **primeira decisão**, logo abaixo do título: "1 · Onde vai ser o lobby?" com dois cartões grandes lado a lado, **🌐 Público** ("Todos da plataforma veem e participam", verde) e **🔒 Privado** ("Dentro de um paddock: todos veem, só membros participam", roxo). Depois vêm "Usar modelo" e "2 · Tipo".
- **Quem não está em nenhum paddock** vê o cartão Privado desabilitado, com "Você não está em nenhum paddock" (decisão do Claude, revisar: fica à vista, para o piloto conhecer o lobby privado, em vez de sumir).
- Privado abre **"Em qual paddock?"**, uma linha por paddock (escudo ou sigla, nome e ✓ no escolhido); com um paddock só, ele já vem escolhido; `?paddock=` do endereço continua escolhendo. Privado sem paddock escolhido entra em "Falta: paddock" e não cria.
- Sendo o **líder** do paddock escolhido (ou o administrador): **"Quem pode correr? (só o líder escolhe)"** com "🔒 Todos os membros" (roxo, padrão) e "★ Só apoiadores" (dourado; grava `configuracoes.exclusivo`). Para os outros, não aparece.
- **Faixa de confirmação** na cor da escolha: "LOBBY PÚBLICO — Qualquer piloto da plataforma pode entrar no grid.", "LOBBY PRIVADO · SIGLA — Só os membros do <nome> entram no grid. Os outros veem e podem entrar no paddock." ou "LOBBY EXCLUSIVO · SIGLA — Só os apoiadores do <nome>, os moderadores e você correm. Os outros veem o lobby com cadeado e o botão "Torne-se apoiador do canal"."; todas terminam em "Não muda depois de criado.".
- A cor segue na **fita no topo da prévia** ("🌐 PÚBLICO", "🔒 PRIVADO · SIGLA", "★ EXCLUSIVO · SIGLA") e na **barra fixa**: chip "🌐 PÚBLICO · COMPETITIVA" (etc.) acima do botão, que diz "Criar lobby público / privado / exclusivo".
- **Editar lobby:** os cartões, o paddock e o "Quem pode correr?" aparecem travados com o que foi escolhido.
- **Etiquetas com as mesmas cores** (tokens `--onde-publico`, `--onde-privado`, `--onde-exclusivo` em `src/estilo.css`): na lista de Lobbies, "🔒 SIGLA" roxo e "★ Exclusivo · SIGLA" dourado (o público fica sem etiqueta no cartão, para não encher a foto; decisão do Claude, revisar); na prévia (folha) e na página do lobby, também "🌐 Público" verde. O "⭐ Exclusivo" separado saiu: virou uma etiqueta só com a sigla.
- Textos e rótulos em `src/lib/ondeLobby.ts` (testes em `tests/ondeLobby.test.ts`); Ajuda atualizada (Criar lobby, quem cria no paddock, lobby exclusivo).

## 61. Lobby estruturado: 2 corridas em sequência (decidido com o Vitor em 24/10; etapa 1, banco, feita em 24/10)

Pedido do Vitor (24/10): "uma opção de criação de lobby […] lobby estruturado, logo o cara pode ter duas corridas em sequência; quando a pessoa se inscreve em uma corrida, ele está garantido para a segunda", com todas as pontas amarradas, principalmente a trava de horário (seção 59). Decisão do Vitor em 24/10: seguir as recomendações do Claude (abaixo).

### 61.1 O que é
- Um **bloco de 2 lobbies ligados** (Corrida 1 e Corrida 2), não um lobby com duas corridas dentro. Cada corrida é um lobby de verdade, com resultado, PI, print, leitura da IA, contestação, incidente e DNS próprios; o bloco só amarra **inscrição, fila, confirmação, código da sala e horário**. É o mesmo caminho do campeonato do paddock (seção 38), em que o sistema põe o inscrito no grid das etapas.
- **Inscrição única:** quem entra no grid da Corrida 1 está, ao mesmo tempo, no grid da Corrida 2. Não dá para entrar só em uma.
- **2 corridas** na primeira versão; o banco já guarda a ordem (`estrutura_ordem` 1, 2…) para permitir mais depois.
- Liberação pelo parâmetro **`modulo_lobby_estruturado`** (0 só o administrador, 1 todos). Começou em 0; **liberado para todos em 24/10** (migration `20261024050000_lobby_estruturado_todos.sql`), a pedido do Vitor, antes do teste dele como administrador, com aviso de novidade a todos (link `/ajuda?t=estruturado`).

### 61.2 Criação (o que o host preenche)
- No Criar lobby, a opção **"Lobby estruturado · 2 corridas"**.
- **Comum às duas** (preenchido uma vez): nome do bloco, onde (público, privado ou exclusivo, seção 60.6), tipo (competitiva ou amistosa), categoria e BoP, vagas, região, regras do host, link do Discord (seção 57) e código da sala.
- **De cada corrida:** pista, tempo de qualificação (obrigatório na competitiva, seção 59), duração (voltas ou minutos) e paradas. Botão "Copiar da Corrida 1" para preencher a 2. **Na tela (v2.10.0), pneus, combustível, desgaste, reabastecimento, ultrapassagem, clima, dano e fantasma da Corrida 2 são os da Corrida 1** (decisão do Claude, para a primeira versão; o banco já aceita configuração própria em cada corrida, e a Corrida 2 pode ser editada depois em Editar lobby).
- **Horário:** o host escolhe o início da Corrida 1 e o **intervalo entre as corridas** (padrão `estruturado_intervalo_min` = 10 min, de 0 a 60). O início da Corrida 2 = **fim estimado da Corrida 1** (`lobby_fim_estimado`, seção 59) + intervalo, calculado pelo sistema e mostrado na prévia.
- **Opcional:** "Corrida 2 com o grid invertido da Corrida 1" (só informativo, como `configuracoes.grid_invertido`, seção 54).
- Nome de cada lobby: "<nome> · Corrida 1" e "<nome> · Corrida 2".
- **Lobby salvo** (seção 37) do bloco: fica para depois.

### 61.3 Inscrição e fila (o piloto não preenche nada novo)
- Um botão só: **"Entrar nas 2 corridas"** (ou "Entrar na fila das 2 corridas", com o bloco lotado).
- **Fila única do bloco:** quem sobe da fila entra no grid das duas, já confirmado (como hoje, `promover_fila`). A fila vale **até a largada da Corrida 1**; nela, a fila é encerrada e **o grid da Corrida 2 trava igual ao da Corrida 1**. A Corrida 2 não tem fila nem vaga nova depois disso.
- **Sair antes da largada da Corrida 1:** sai das duas, com as regras de DNS de sempre (seção 5).
- **Sair entre as corridas** (depois da largada da 1): sai só da Corrida 2 e **leva DNS (−25) nela** se não largar, como em qualquer competitiva: a vaga é garantida, o compromisso também.
- O host pode remover piloto (seção 5) das duas, até a largada da Corrida 1.

### 61.4 Antes da largada
- Tudo **uma vez, no bloco, guiado pela Corrida 1**: confirmação de presença 30 min antes (vale para as duas corridas), lembrete da confirmação (5.1a), remoção dos não confirmados 5 min antes (com a correção de 24/10: só se alguém da fila puder subir), avisos do código da sala.
- **Código da sala:** um só para as duas (a sala do GT7 continua aberta). A regra do host sem código (5.11, cálculo 4.8) vale na largada da Corrida 1: sem código, **o bloco inteiro é cancelado**, com **uma punição só** (na competitiva com o mínimo). O host pode trocar o código entre as corridas (troca depois da largada, que já existe).

### 61.5 Largadas
- **Corrida 1:** fecha a sala e a fila do bloco; trava o grid da Corrida 2.
- **Corrida 2:** no horário calculado. Se a Corrida 1 atrasar, **o host adia só a Corrida 2** (até a largada dela), com aviso ao grid.
- **Mínimo de 6 (seção 5.10) em cada largada:** se a Corrida 1 largar com menos de 6, **as duas viram amistosa** (o grid da 2 é o mesmo). Se a 1 largar com 6 ou mais, a Corrida 2 é conferida de novo na largada dela (quem saiu entre as corridas não conta).
- **Host que não pontua** (5.9): marcado por corrida.

### 61.6 Resultado e PI
- **Um resultado por corrida**, com print obrigatório na competitiva, leitura da IA (limites por lobby, como hoje), prazo de 48 h e cancelamento em 7 dias, cada um contado da largada da própria corrida.
- **Dois eventos de PI**, processados na fila de sempre. **A Corrida 2 só pode ser publicada depois da Corrida 1** (para a ordem do PI ser a das corridas). No cálculo 4.x (25 a 0, sem Elo) a ordem quase não muda os pontos, mas mantém o histórico na ordem real.
- Contestação, incidente e ficha de conduta: por corrida, sem mudança.
- Evento (seção 42): o administrador põe as corridas do bloco no evento uma a uma, como hoje.

### 61.7 Trava de horário (seção 59): como fica amarrada
- **As corridas do mesmo bloco não conflitam entre si:** `agenda_conflito` ignora os lobbies do mesmo bloco.
- **Para os outros lobbies, o bloco é uma janela só:** da largada da Corrida 1 até o fim estimado da Corrida 2. Entrar no bloco exige não estar no grid de nada que cruze essa janela; entrar em outro lobby que cruze a janela fica barrado para quem está no bloco.
- A fila do bloco segue a regra de 24/10: quem tem conflito com a janela é avisado ao entrar na fila e quando é pulado (`agenda_fila_conflito`, `agenda_vaga_pulada`), e não tira ninguém na remoção dos 5 min.
- Adiar a Corrida 1 empurra a Corrida 2 (mantendo o intervalo); quem passa a ter conflito recebe o aviso `agenda_conflito`, como hoje.
- O host também não cria um bloco que cruze com uma prova em que está no grid.

### 61.8 Adiar, editar, cancelar, passar o host
- **Até a largada da Corrida 1, sempre no bloco:** adiar (a 2 anda junto), editar (o que é comum muda nas duas; o de cada corrida, só nela), cancelar (cancela as duas) e passar o host (uma vez por bloco, `passar_host_max`, o mesmo host nas duas).
- **Depois da largada da Corrida 1:** só sobre a Corrida 2 (adiar até a largada dela; cancelar a Corrida 2 sem mexer na 1).

### 61.9 Cotas do plano (seção 29; só com `modulo_planos` = 1)
- **Só do Piloto Elite para cima** (pedido do Vitor em 24/10, como o multiclasse): parâmetros `lobby_estruturado_<plano>` (Piloto e Plus 0; Elite, Líder e Líder Plus 1), `pode_lobby_estruturado()`; mensagem "O lobby estruturado é dos planos Piloto Elite e Líder do Paddock."; na tela, a opção "2 corridas em sequência" e o tópico da Ajuda só aparecem para quem pode; na tela Planos, "Cria lobby estruturado, 2 corridas em sequência (conta como 2 lobbies)". Migration `20261024070000_lobby_estruturado_elite.sql`.
- O bloco **conta como 2 lobbies do tipo dele**: um bloco competitivo gasta 2 competitivas (no Plus, as 2 da semana). Se a cota não tiver as 2, o banco não cria o bloco ("O lobby estruturado conta como 2 competitivas…").

### 61.10 Fora da primeira versão
- **Lobby secundário** (seção 53), **corrida em dupla** (35) e **multiclasse** (55) no bloco: não combinam por enquanto (a dupla seria a mesma nas duas corridas? a classe também?). Entram numa etapa 2.
- **Etapa de campeonato** como bloco: não.
- Mais de 2 corridas e lobby salvo do bloco: depois.

### 61.11 Tela
- **Lista de Lobbies:** um cartão só, com a etiqueta "2 corridas" e os dois horários ("10:00 e ~11:20").
- **Página do lobby:** abas **Corrida 1 / Corrida 2** (grid comum, configuração e resultado de cada uma); o código da sala aparece uma vez.
- **Minhas corridas:** as duas corridas, cada uma com o seu resultado.
- **Prévia do Criar lobby:** mostra a janela inteira do bloco e o início calculado da Corrida 2.
- Ajuda: tópico novo "Lobby estruturado".

### 61.12 Implementação prevista (etapas)
1. **Banco:** tabela `lobby_estrutura` (id, criado_por, intervalo_min, grid_invertido_c2) e colunas `lobby.estrutura_id` e `lobby.estrutura_ordem`; `criar_lobby_estruturado` (cria as duas e o código); gatilho que espelha o grid da Corrida 1 na Corrida 2 (entrar, sair, fila, remover, confirmar) até a largada da 1; `agenda_conflito` com a janela do bloco; `tick` (largadas, mínimo, sem código por bloco); cota em dobro; publicação da 2 só depois da 1; parâmetros `modulo_lobby_estruturado` (0) e `estruturado_intervalo_min` (10). Teste `supabase/tests/lobby_estruturado.sql`.
2. **Tela:** Criar lobby com as duas corridas, cartão e abas, Minhas corridas, Ajuda.
3. **Teste real** pelo Vitor como administrador; depois, `modulo_lobby_estruturado` = 1 e aviso de novidade.
- **Etapa 2 feita em 24/10, v2.10.0** (migration `20261024040000_lobby_estruturado_tela.sql`: colunas do bloco na visão `lobby_status`, `lobbies_fim_estimado` com o fim do bloco e a trava da Corrida 2 também para host e vagas): no Criar lobby, "Corridas: 1 corrida / 2 corridas em sequência" (só na criação, fora de etapa de campeonato; esconde dupla e multiclasse) e a etapa **Corrida 2** (pista, qualificação, duração, paradas, intervalo e "grid invertido da Corrida 1"); o envio chama `criar_lobby_estruturado` e abre a Corrida 1. Na lista de Lobbies, a Corrida 2 some enquanto a 1 está na lista e o cartão da 1 ganha "2 corridas · 2ª às ~HH:MM" (depois, a 2 aparece com "Corrida 2"). Na página do lobby, chips **Corrida 1 · HH:MM** e **Corrida 2 · HH:MM** (a atual em laranja); na Corrida 2, até a largada da 1, a ação é "Ir para a Corrida 1", o "Sair" some e o Gerenciar lobby fica sem Adiar, Passar o host e Cancelar. Ajuda: tópico "Lobby estruturado" (só para quem pode criar). `meus_compromissos` continua por corrida (as duas aparecem em Minhas corridas). **Não vista no navegador pelo Claude.**
- **Etapa 1 feita em 24/10** (migration `20261024030000_lobby_estruturado.sql`, teste `supabase/tests/lobby_estruturado.sql`, "OK: lobby estruturado passou"): tabela `lobby_estrutura`, colunas `lobby.estrutura_id`/`estrutura_ordem`, `criar_lobby_estruturado` (devolve o id da Corrida 1), espelho da inscrição (`inscricao_estrutura_espelho`, com a marca de sessão `ri.espelho_estrutura`) e trava da Corrida 2 (`inscricao_estrutura_barrar`, `lobby_estrutura_barrar`), propagação da Corrida 1 (`lobby_estrutura_propagar`: adiar, cancelar, sem código, virar amistosa, host, vagas, região, regras e Discord), código espelhado (`lobby_codigo_estrutura`), ordem de publicação (`corrida_estrutura_ordem`), secundário/dupla/multiclasse barrados (`lobby_estrutura_conferir`), janela do bloco na trava de horário (`lobby_janela_inicio`/`lobby_janela_fim`; `agenda_conflito`, `agenda_conflito_janela`, `agenda_texto`, `agenda_sair_filas`, `agenda_avisar_mudanca`), DNS na Corrida 2 depois da largada da 1 (`saida_gera_dns`), confirmação, lembrete e remoção só na Corrida 1 (`tick`, `lembrete_confirmacao`). Detalhe: se o horário da Corrida 1 voltar (só pelo banco), o horário original da 2 volta junto. `meus_compromissos` e `lobbies_fim_estimado` (a tela) ainda olham cada corrida: entram na etapa 2.

### 61.13 Decisões tomadas pelo Claude (revisar)
- Fila só até a largada da Corrida 1 (nenhuma vaga nova na Corrida 2).
- Corrida 1 com menos de 6 leva as duas para amistosa.
- Intervalo padrão de 10 min; a Corrida 2 começa pelo fim **estimado** da 1 (o host adia se precisar).
- Corrida 2 só publicada depois da Corrida 1.

---

## 62. Lobby de F1 (decidido com o Vitor em 26/10; etapa 1, v2.13.0; liberado para todos em 26/10)

Pedido do Vitor: "uma bifurcação na criação de lobbies para o jogo Fórmula 1". O app deixa de ser só do GT7 na criação de lobbies; o resto (PI, ranking, divisões, campeonato) continua do GT7.

### 62.1 Decisões do Vitor (26/10)
- **PI:** a F1 começa **só amistosa** (sem PI, resultado opcional, encerra sozinha como a amistosa, seção 5.8). PI e ranking próprios da F1 ficam para depois, quando houver pilotos suficientes. **Mudou em 28/10 (62.11):** a competitiva de F1 vale o **mesmo PI** do GT7.
- **Plataforma:** **crossplay com o EA ID** (PS5, Xbox e PC). O piloto informa o EA ID no perfil; o cadastro continua pelo ID da PSN (ver 62.7).
- **Desde a etapa 1:** lobby do paddock (lobby privado), corrida em dupla e leitura do print pela IA. Campeonato do paddock fica só no GT7.

### 62.2 Criar lobby
- Com a F1 liberada, a primeira escolha do Criar lobby é o **jogo**: Gran Turismo 7 ou F1 25 (abas no topo; o endereço guarda `?jogo=f1`). Cada jogo tem o seu formulário (`CriarLobby.tsx` e `CriarLobbyF1.tsx`; peças comuns em `FormLobbyComum.tsx`).
- **Formulário da F1** (mesmo visual, seção 34): Onde (público ou privado no paddock; o exclusivo fica de fora na etapa 1), formato (individual ou dupla), prévia do cartão e as etapas:
  - **O básico:** nome e circuito (lista com o calendário de 2025 e os três traçados invertidos do F1 25, `PISTAS_F1`; todos com foto e traçado desde 27/10, v2.14.0: os que o GT7 também tem usam os de lá, os outros 15 têm foto e traçado próprios, livres do Wikimedia Commons, e o invertido usa a foto e o traçado da pista normal, com "invertida" no nome curto);
  - **Carros:** categoria (F1, F2 ou F1 World; coluna `categoria`) e **performance** Igual ou Realista (guardada na coluna `bop`: `true` = igual); na categoria F1, **equipes permitidas** (as 10 de 2025; todas marcadas = sem lista; em `carros_permitidos`);
  - **Horário e vagas:** como no GT7, até **20 vagas**;
  - **Corrida (opcional):** qualificação (Sem qualificação, One-shot, Curta, Completa; grava também `qualificacao_min` 10/18/60 para a Agenda), distância (3 voltas, 5 voltas, 25%, 35%, 50%, 100%), volta de formação e parc fermé;
  - **Configuração da sala (opcional):** clima (Dinâmico, Seco, Chuva), crossplay (começa ligado), danos (Desligado, Reduzido, Padrão, Simulação), safety car (Desligado, Reduzido, Padrão), colisões (Ligadas, Desligadas para quem atrapalha, Desligadas), fantasma, corte de curva (Normal, Rígido) e assistências (Liberadas, Limitadas, Proibidas);
  - **Regras, região e Discord:** como no GT7.
- Sem EA ID, o formulário avisa e leva para Editar perfil → EA ID (o host entra no grid ao criar).
- Editar lobby da F1: o mesmo formulário, com as regras da seção 5.7 (vagas só aumentam, até 20).

### 62.3 Banco
- `lobby.jogo` (`gt7` ou `f1`; os de antes ficam `gt7`), na visão `lobby_status`; **não muda** depois de criado; o lobby secundário herda o jogo do original (gatilho `lobby_jogo_conferir`).
- Vagas: `lobby_vagas_check` = de 2 a 16 no GT7 e de 2 a 20 na F1.
- `criar_lobby(..., p_jogo)` (último parâmetro, `gt7` por padrão). Na F1: amistosa (ou competitiva, desde 28/10, 62.11), carro nulo, sem código da sala, configuração por `validar_configuracoes_f1` (tira as chaves só do GT7 — pneus, paradas, duração em voltas/minutos, desgaste, combustível, reabastecimento, ultrapassagem, PP, só de rua, multiclasse, grid invertido, trocar de composto —, passa pela validação comum e confere as listas da 62.2). No GT7 as chaves da F1 saem.
- `editar_lobby`: vagas até 20 na F1, a validação da F1 e os rótulos do aviso ("distância", "qualificação", "safety car", "crossplay"…; "performance dos carros" no lugar de "BoP").
- Gatilho `lobby_jogo_conferir`: F1 só com `pode_lobby_f1()` (parâmetro `modulo_f1`; o secundário passa), só amistosa até 28/10 (depois, a competitiva com as regras da 62.11, também quando o comissário muda o tipo), sem lobby estruturado e sem multiclasse. `campeonato_lobby_so_gt7`: etapa de campeonato só no GT7.
- **EA ID:** `piloto.ea_id` (opcional, 2 a 30 caracteres, sem vírgula nem ponto e vírgula, pode repetir), gravado por `definir_ea_id(p_valor, p_piloto)` (o próprio piloto ou o administrador; vazio apaga). O gatilho `exigir_nome_gt7` passou a pedir o **EA ID** para entrar no grid ou na fila de lobby de F1 (e o nome no GT7 só nos do GT7).
- **Sem código da sala na F1:** `lobby_tem_codigo` conta a F1 como informada, então o `tick()` não avisa nem cancela por falta de código (seção 5.11) e a visão mostra `codigo_informado`. `responder_passar_host` não pede código na F1 (o aviso ao grid diz para esperar o convite pelo EA ID).
- **Print:** `print_permitido` libera na F1; `reservar_leitura_print` devolve o jogo e a Edge Function `ler-print` usa o `PROMPT_LEITURA_F1` (mesmo JSON de volta).
- **Agenda (seção 59):** `lobby_duracao_min` estima a corrida pela distância: porcentagem × `agenda_f1_corrida_100_min` (95) ou voltas × `agenda_f1_volta_min` (1,6).
- Parâmetros: `modulo_f1` (0 só administrador, 1 todos), `agenda_f1_corrida_100_min`, `agenda_f1_volta_min`. Migration `20261026000000_lobby_f1.sql`, teste `supabase/tests/lobby_f1.sql` ("OK: lobby F1 passou").

### 62.4 Telas
- **Lobbies:** etiqueta vermelha **F1 25** no cartão e filtro **Jogo** (Todos, GT7, F1 25) em Filtrar, que aparece com a F1 liberada ou quando há lobby de F1 na lista.
- **Página do lobby:** chip F1 25 na capa; faixa com "F1 25 · categoria", performance, distância e qualificação; no lugar do código da sala, para o host (e quem tem a permissão "sala" no paddock) a lista dos **EA IDs do grid** com "Copiar EA IDs" e, para o grid, "o host convida você pelo EA ID". Cada piloto do grid mostra "EA …" no lugar do nome no GT7. "Salvar como modelo" some (lobby salvo é só do GT7).
- **Cartão da pista e aba Configuração:** a configuração da F1 (`especificacoesF1`, `src/lib/f1.ts`).
- **Resultado:** o print e a ordem manual reconhecem o piloto pelo EA ID (no lugar do nome no GT7); o print fica liberado.
- **Corrida em dupla:** "Equipe da dupla" no lugar de "Carro da dupla" (na categoria F1, a lista das equipes).
- **Perfil:** chip "🏁 EA …"; **Editar perfil:** item "EA ID (F1)" (com a F1 liberada ou se já informado; `?secao=ea` abre direto nele).
- **Minhas corridas e prévia:** na F1, "o host convida você pelo EA ID" no lugar do código.
- **Ajuda:** tópico "Lobby de F1" (só com a F1 liberada).

### 62.5 O que não muda
- PI, ranking, divisões, insígnias, carta e Comparar só contam competitivas (até 28/10, só do GT7; desde a 62.11, a competitiva de F1 também). A cota do plano conta o lobby de F1 amistoso como amistosa (pública ou privada) e o competitivo como competitiva.
- Confirmação de presença, fila, remoção dos 5 min, adiar, cancelar, passar o host, lobby secundário, regras do host, Discord e trava de horário funcionam igual.

### 62.6 Fora da etapa 1
- ~~Competitiva e PI da F1~~ (feita em 28/10 no mesmo PI, 62.11); lobby exclusivo, lobby salvo, lobby estruturado, multiclasse e campeonato na F1; incidente de corrida na F1 (é só da competitiva).
- A amistosa encerra 2 h depois do início (`encerramento_auto_horas`): numa corrida de 100% com qualificação completa, o host pode ficar sem tempo para publicar o resultado. Rever se acontecer.

### 62.7 Decisões tomadas pelo Claude (revisar)
- **Cadastro:** resolvido na 62.8 para o Xbox (pedido do Vitor). O PC continua sem cadastro próprio.
- Categoria da F1 na coluna `categoria` e "performance igual" na coluna `bop` (sem colunas novas).
- Listas e textos das opções da sala da F1 (62.2) são aproximados dos menus do F1 25: conferir no jogo.
- Até 20 vagas (o grid da F1); o GT7 continua com 16.
- Equipes da F1 de 2025 como "carro" da dupla só na categoria F1; em F2 e F1 World a dupla digita.
- O lobby de F1 conta na cota como uma amistosa.

### 62.8 Cadastro pelo Xbox (pedido do Vitor em 26/10)
- O nome do Xbox é a **Gamertag** (regras da Microsoft: nome de até 12 caracteres, 15 nas clássicas, com letras, números e espaço; quando o nome já existe, o Xbox acrescenta "#" e números, ex.: "Major Nelson#881").
- Decisões do Vitor: o **cadastro escolhe a plataforma** ("Onde você joga": PlayStation ou Xbox) e, no Xbox, o **EA ID continua obrigatório** (é por ele que o host convida na F1).
- **Xbox:** Gamertag no lugar do ID da PSN (vira o nome no app, única, sem diferenciar maiúsculas, na mesma coluna `piloto.psn_id`), EA ID no cadastro, **sem nome no GT7**. Conta do Xbox corre **só lobby de F1** (o banco recusa grid/fila do GT7: "Conta do Xbox corre só lobby de F1."); o Criar lobby abre direto na F1 e a lista de Lobbies já vem filtrada na F1. Perfil com o chip "Xbox"; o Editar perfil não mostra o nome no GT7 e exige o EA ID.
- A opção Xbox só aparece com a F1 liberada (`cadastro_xbox_liberado()`, que o site chama sem login; o banco recusa o cadastro do Xbox com `modulo_f1` = 0).
- **Banco** (migration `20261026010000_cadastro_xbox.sql`): `piloto.plataforma` (`psn` ou `xbox`), `piloto_psn_id_check` com as duas regras (PSN como antes; Gamertag de 1 a 15 caracteres sem começar ou terminar com espaço e sem espaço duplo, mais "#" e até 14 números; vírgula não), `criar_piloto` (metadados `plataforma`, `psn_id` = Gamertag e `ea_id`), `personalizar_perfil` (sem nome no GT7 no Xbox) e `exigir_nome_gt7`. Teste: parte do Xbox em `supabase/tests/lobby_f1.sql`.
- **Fora por enquanto:** "Incluir usuário" do administrador só cria conta da PSN; textos genéricos que falam "ID da PSN" (buscas, convite do paddock, recurso por e-mail) continuam assim; trocar de plataforma depois do cadastro não existe.

### 62.9 Novidade da F1 (pedido do Vitor em 26/10, v2.13.1)
- Com a F1 liberada, cada piloto vê **uma vez**, por cima do app, a tela "Agora tem lobby de F1 25!" com a raposa pilotando um carro de Fórmula (`RaposaF1.tsx`, `NovidadeF1.tsx`): o que é o lobby de F1, o EA ID, o cadastro pelo Xbox (para quem é da PSN) e os botões "Criar lobby de F1" (ou "Informar meu EA ID", sem EA ID) e "Agora não". Fechar grava `piloto.novidade_f1_vista_em` (`marcar_novidade_f1_vista`, vale em todos os aparelhos). Fica depois da pesquisa controle ou volante. Prévia em `/admin/previa-novidade-f1`.
- Junto, o aviso de novidade com push a todos (`enviar_novidade`, link `/lobbies/novo?jogo=f1`).

### 62.10 Mais de uma corrida no lobby de F1 (pedido do Vitor em 27/10, v2.15.0)
Pedido: "inserir mais de uma corrida (existe esse conceito em game); libera até três corridas por lobby".
- **Decisões do Vitor:** um lobby só, de **1 a 3 corridas** em sequência, na mesma sala e com o mesmo grid; cada corrida com o seu **circuito e a sua distância** (qualificação, clima e o resto da sala valem para todas); **todos os planos** (conta na cota como uma amistosa); **resultado opcional de cada corrida**.
- **Criar/Editar lobby de F1:** em "O básico", "+ Adicionar corrida" (até 3); cada corrida a mais com o circuito (mesma lista de sugestões) e a distância (chips, opcional) e "Tirar a corrida N". Com mais de uma, os rótulos viram "Circuito da corrida 1" e "Distância da corrida 1". Editar a lista avisa o grid e a fila ("corridas").
- **Banco:** `configuracoes.f1_corridas` = as corridas 2 e 3, `[{pista, distancia?}]`; a corrida 1 continua em `lobby.pista` e `f1_distancia`. Validada em `validar_configuracoes_f1` (até `f1_corridas_max` − 1 itens, circuito de 2 a 80 caracteres, distância da lista; lista vazia sai); fora da F1 o gatilho `lobby_jogo_conferir` tira a chave. `lobby_f1_corridas(lobby)` conta as corridas.
- **Agenda (seção 59):** `lobby_duracao_min` soma cada corrida a mais: `agenda_f1_entre_corridas_min` (5) + a qualificação (`qualificacao_min`) + a distância (`f1_distancia_min`).
- **Encerramento da amistosa:** `lobby_encerra_em` = 2 h depois do início (`encerramento_auto_horas`) ou, com mais de uma corrida, o fim estimado + `f1_encerrar_depois_min` (60), o que vier depois; vale no `tick()` e no status da visão `lobby_status` (coluna nova `encerra_em`, usada no aviso "encerra sozinho às…").
- **Resultado:** a corrida 1 é o resultado de sempre (`corrida`/`resultado_corrida`, `publicar_resultado`, sem mudança). As corridas 2 e 3 ficam em `corrida_extra` (lobby, número) e `resultado_corrida_extra` (sem DNS, sem PI), publicadas por `publicar_resultado_corrida(lobby, numero, linhas)` com as regras da amistosa (host ou comissário, depois do início, até o lobby encerrar; correção substitui). Prints e leitura pela IA de cada uma com o tipo `corrida2`/`corrida3` (`print_tipo_valido`; `anexar_print`, `reservar_leitura_print`, `remover_print` e a Edge Function `ler-print`).
- **Telas:** etiqueta "3 corridas" no cartão da lista; na página do lobby, o bloco das corridas (traçado, circuito, distância, resultado das corridas 2 e 3 e, para o host, "Enviar resultado"/"Corrigir" de cada uma); na faixa, "Corrida: 3 corridas"; na configuração, "Corridas" e "Distância da 1ª"; a aba Resultado vira "Resultado da corrida 1". O envio do resultado (`/lobby/:id/resultado?corrida=2`) tem os botões Corrida 1, 2 e 3 no topo. Ajuda: pergunta nova no tópico "Lobby de F1".
- Migration `20261027000000_f1_varias_corridas.sql`, teste `supabase/tests/f1_varias_corridas.sql` ("OK: F1 várias corridas passou").
- **Decisões do Claude (revisar):** as corridas a mais repetem a qualificação na estimativa da Agenda; o resultado das corridas 2 e 3 não tem contestação nem aparece no perfil/Minhas corridas (amistosa); o print das corridas 2 e 3 fica guardado como os outros, mas a página do lobby mostra só o da corrida 1.

### 62.11 Competitiva de F1 (pedido do Vitor em 28/10; v2.18.0; cálculo do PI 4.9; liberada para todos em 28/10)
Pedido: "incentivar os demais pilotos para jogar Fórmula 1, criando um evento naquele jogo, então pensei em incluir o competitivo para aquele módulo".
- **Decisões do Vitor (28/10):** a competitiva de F1 vale o **mesmo PI** do GT7 (mesma fórmula, ranking, divisões, insígnias, carta e Comparar; o Claude recomendou um PI separado, por causa do piloto do Xbox e de quem corre os dois jogos, e o Vitor escolheu o mesmo); **mínimo de pilotos igual ao GT7** (`minimo_pilotos_competitiva`, 6; abaixo, vira amistosa na largada, seção 5.10); **uma corrida só** (as corridas 2 e 3 da 62.10 ficam na amistosa).
- **Regras da competitiva de F1:** categoria **F1 ou F2** e performance **Igual** (o "BoP ligado" da F1; o administrador fica de fora, como na seção 43); **qualificação obrigatória** (One-shot, Curta ou Completa), como o tempo de qualificação do GT7 (seção 59). O resto é o da competitiva, sem olhar o jogo: print obrigatório, contestação, DNS, incidente de corrida, evento (seção 42), classificação (seção 46), passar o host, secundário, dupla (com `modulo_competitiva_dupla`) e a cota de competitiva do plano. Sem código da sala, a punição do host sem código (seção 5.11) nunca vale na F1.
- **O piloto do Xbox** (62.8) entra no ranking e nas divisões se correr competitiva de F1, como qualquer piloto.
- **Banco:** migration `20261028000000_f1_competitiva.sql`: parâmetro `modulo_f1_competitiva` (0 só administrador, 1 todos), `pode_competitiva_f1()`, gatilho `lobby_jogo_conferir` (competitiva de F1 conferida ao criar e quando muda o tipo, a categoria, a performance ou a configuração: liberada, uma corrida só, F1/F2 com performance igual) e `versao_calculo_pi` = 4.9. Teste `supabase/tests/f1_competitiva.sql` ("OK: F1 competitiva passou"); `lobby_f1.sql` passou a esperar a mensagem nova.
- **Site:** `usePodeCompetitivaF1` (`src/lib/sessao.tsx`, também com o módulo PI ligado); no Criar lobby de F1 (`CriarLobbyF1.tsx`), as abas Competitiva/Amistosa (como no GT7; na edição, travadas), F1 World e "Realista" fora da competitiva, "+ Adicionar corrida" some, qualificação obrigatória e a cota de competitiva.
- **Liberada para todos em 28/10** (pedido do Vitor, sem teste antes; migration `20261028010000_f1_competitiva_todos.sql`, `modulo_f1_competitiva` = 1): textos da Ajuda, da `NovidadeF1.tsx` e da apresentação trocados; guia do PI 4.9 (HTML e PDF); aviso de novidade com push a todos; e a tela **"A F1 agora vale PI!"** com a raposa no carro de Fórmula (`NovidadeF1Competitiva.tsx`, uma vez por piloto, `piloto.novidade_f1_competitiva_vista_em`, `marcar_novidade_f1_competitiva_vista`; quem ainda não tinha visto a novidade da F1 vê só ela, e fechar marca as duas; botão "Criar competitiva de F1" abre `/lobbies/novo?jogo=f1&tipo=competitiva`; até 04/11 fala da Semana da F1, seção 42.6; prévia em `/admin/previa-novidade-f1-competitiva`).
- **Decisões do Claude (revisar):** F1 World fora da competitiva; performance Igual obrigatória; o tipo começa em Amistosa no formulário da F1 (no GT7 começa em Competitiva); a leitura do print da **classificação** (grid de largada, seção 46) usa o prompt do GT7 (a do resultado usa o da F1): conferir no primeiro uso, e o host pode pôr o grid na mão.

## 63. Mascote: a raposa (ideia do Vitor em 26/10; ainda não implementado)

Esboço feito pelo Vitor no Gemini em 26/10: `docs/logo/mascote/esboco-gemini-2026-10-26.jpg` (raposa facetada, piscando e fazendo joinha). Serve de referência de personagem; **o símbolo e o nome oficiais continuam os de `docs/logo/`** (o logo que aparece no esboço foi redesenhado pelo Gemini e não vale).

### 63.1 Ajustes ao esboço (sugestão de 26/10)
- **Macacão de corrida** laranja e creme, com faixas pretas e a raposinha no peito, no lugar do short azul-marinho (cor fora da paleta) e do peito à mostra.
- Corpo **mais esguio** (agilidade, não força).
- Cauda com as **três faixas do logo** (laranja, creme, laranja), para ligar mascote e símbolo.
- Acessórios para as poses: capacete debaixo do braço, volante, bandeira quadriculada, troféu.
- No app, em **SVG facetado** (leve e em qualquer tamanho), como a raposa de hoje; a imagem do Gemini é só referência.

### 63.2 Onde usar (uma pose por momento)
| Momento | Pose |
|---|---|
| Boas-vindas e teste grátis do Plus | Acenando |
| Lista vazia (sem lobbies, sem corridas) | Olhando o relógio, esperando |
| Erro e página não encontrada | Carro rodado, coçando a cabeça |
| Vitória e conquista (Top 1, campeão, evento) | Segurando o troféu |
| Ajuda | Apontando |
| Convite para os planos | Joinha (já existe a raposa no convite do Plus) |
| Pesquisas e confirmações | Joinha (já existe: `src/componentes/RaposaJoinha.tsx`) |


---

## 64. Página de apresentação antes do login (pedido do Vitor em 27/10; v2.17.0; ligada para todos em 27/10)

Tela para quem chega pelo link (redes sociais, vídeo, Google) e não está logado. Referência visual aprovada pelo Vitor em 27/10: `docs/prototipo/apresentacao-tela.html` (artefato https://claude.ai/artifact/QTAb8JW1rxZR2nnd4oY4wy).

### 64.1 Onde entra
- Quem **não está logado** e abre **"/"** vê a apresentação, com `modulo_apresentacao` = 1 (hoje, desde 27/10, migration `20261027030000_apresentacao_ligada.sql`). Com 0, "/" sem login vai para `/entrar`, como antes.
- Quem está logado continua indo direto para o Início. Links diretos para as outras telas continuam pedindo login.
- "Criar conta grátis" leva a `/entrar?cadastro=1` (abre já no cadastro); "Entrar" e "Já tenho conta" levam a `/entrar`.
- A página não tem o topo, a barra de baixo nem o rodapé do app: tem o próprio topo (marca e "Entrar") e um rodapé com Instagram, Termos e Privacidade.
- Prévia para o administrador, logado: `/admin/previa-apresentacao`.
- O parâmetro é lido sem login pela função pública `apresentacao_publica()` (devolve se está ligada e os dias do teste grátis do Plus; a tabela `parametros` continua fechada para quem não entrou).

### 64.2 O que a página tem
- Fundo escuro e o **capacete 3D** (Three.js) com a pintura da raposa: topo laranja, faixa creme da frente à nuca com filetes pretos, saia preta em flecha com filete creme, a raposa nas duas laterais, viseira fumê espelhada com moldura e botões, entradas de ar, aerofólio, queixeira projetada e **orelhas de raposa**.
- O capacete **não gira sozinho**: a rolagem decide o lado que aparece (um ponto-chave por seção), com um balanço leve e uma inclinação pequena seguindo o mouse ou o dedo. Nas seções 01 a 04 ele fica do lado oposto ao texto, virado para o meio.
- **Efeito de velocidade:** quando o capacete se desloca, riscos de luz (laranja, creme, vermelho) saem de trás dele no sentido oposto ao movimento, mais longos e fortes quanto mais rápido; acima de uma velocidade, raios azuis em zigue-zague piscando; ele inclina para dentro do movimento; parado, o efeito some (o balanço não conta como movimento).
- Seções: abertura "Nos vemos / na pista!" (etiqueta "Lobbies de Gran Turismo 7 e F1 25", "Criar conta grátis" e "Como funciona"); **01 Lobbies** (GT7 e F1 25, com um exemplo de lobby de F1); **02 Ranking** (só a competitiva de GT7 vale PI; a F1 é amistosa; barras das divisões crescendo nas cores de cada uma); **03 Conduta** (vídeo do lance e o carimbo "Procedente"); **04 Sua carta** (carta holográfica que inclina); fechamento "Corrida limpa. Ranking de verdade." com "Criar conta grátis", "Já tenho conta" e "Depois do cadastro, confirme o e-mail. Ele pode cair no spam." O texto do teste grátis ("ganhe 30 dias de Piloto Plus") só aparece com `modulo_teste_plus` ligado.
- **Exemplos fixos, só ilustração:** os lobbies, o tamanho das barras e a carta (nota 86, nome "Você"). As porcentagens das divisões são a regra (10/20/30/40%, seção 30). A página não mostra números de uso do app.

### 64.3 Celular e desempenho
- Abaixo de 720 px: capacete menor e no alto (sem passar por baixo do topo), texto embaixo, sem rolagem lateral (conferido em 390 px).
- Mais leve no celular: menos segmentos na geometria, pintura em 1024 px (2048 no computador), pixelRatio no máximo 1,5, 16 riscos e 2 raios (30 e 4 no computador).
- Redesenha só quando algo muda (rolagem, toque, mouse, efeito); parado, só o balanço, uns 15 quadros por segundo; com a página escondida, para. O movimento não depende da taxa de quadros (num aparelho lento, o capacete chega ao lugar no mesmo tempo).
- Sem WebGL ou com "reduzir movimento" no aparelho: a raposa parada (SVG) no lugar do capacete e as seções sem animação, tudo legível; com "reduzir movimento", o Three.js nem é baixado.
- O Three.js só é carregado nessa página (import dinâmico, arquivo `capacete3d`, uns 140 KB comprimido) e fica fora do cache do app instalado: quem já está logado não baixa.

### 64.4 Textos ajustados às regras de hoje (o protótipo dizia outra coisa)
- 01 Lobbies: "Meia hora antes, confirme presença e pegue o código da sala" → "confirme presença (no GT7, o código da sala aparece para quem está no grid)": a F1 não tem código da sala (seção 62).
- 02 Ranking: acrescentado "A F1 é amistosa: corre sem mexer no PI."
- 03 Conduta: "O comissário julga e o resultado é corrigido" → "Na competitiva, mande o vídeo… O comissário julga e, se for procedente, aplica a punição": o incidente é só da competitiva e a punição pode ser advertência, pontos de PI, posições ou DSQ (seção 26).
- 04 Carta: "Compartilhe e compare" → "Compartilhe com a galera": o Comparar é do Elite e do Líder (seção 40.6).
- Carta de exemplo com o nome "Você" no lugar de "vitorsoodre" (os números são inventados).
- O rodapé "prova de conceito" saiu.

### 64.5 Implementação
- Página `src/paginas/Apresentacao.tsx` (exemplos fixos no começo do arquivo); capacete em `src/lib/capacete3d.ts` (só por import dinâmico); parte pura (pontos-chave da rolagem, força do efeito pela velocidade, qualidade por tela) em `src/lib/apresentacao.ts`, com testes em `tests/apresentacao.test.ts`; leitura do parâmetro em `src/lib/apresentacaoPublica.ts`. Rota "/" em `src/App.tsx` (`Raiz`) e o Layout sem topo nessa tela. CSS com o prefixo `apr-` em `src/estilo.css`.
- Migration `20261027020000_apresentacao.sql` (`modulo_apresentacao` = 0 e `apresentacao_publica()`, com grant para anon); teste `supabase/tests/apresentacao.sql` ("OK: apresentação passou").
- No `npm run dev`, `/?apresentacao=1` mostra a página sem ligar o parâmetro (só para testar; não vale no site publicado).

## 66. Escolher a pista na lista, com o traçado (pedido do Vitor em 02/11; v2.29.0, com a tela de novidade da seção 6.2)

**Problema:** o site guardava um desenho por pista e reconhecia a pista por palavra-chave no nome digitado, então todo traçado derivado mostrava o desenho do principal ("Daytona Tri-Oval" com o misto, "Brands Hatch Indy" com o GP, "Nürburgring 24h" com a Nordschleife), e cada host escrevia o nome de um jeito.

### 66.1 Como fica
- No Criar lobby (GT7, Corrida 2 do estruturado e F1, inclusive as corridas 2 e 3), o campo Pista vira um botão ("Escolher pista", ou a escolhida com o traçado); embaixo, os atalhos das mais usadas continuam.
- O botão abre uma folha (sobe de baixo no celular, janela no meio no computador): **Pistas** (busca sem acento por pista ou traçado, "Mais usadas", a lista com o desenho do traçado principal e "N traçados · reverso") → **Traçados da pista** (o desenho de cada traçado; a **chavinha "Sentido reverso"**, só nos traçados que têm; na F1, "Traçado invertido" nas três invertidas do F1 25). Pista com um traçado só e sem reverso escolhe direto.
- **"Outra pista"** no fim da lista: digitar o nome (até 80), para pista que não está no catálogo; aparece com o desenho neutro.
- Gravado em `lobby.pista`: o nome montado, `Pista · Traçado · reverso` (o traçado só quando a pista tem mais de um; ex.: "Nürburgring · 24h", "Kyoto Driving Park · Miyabi · reverso"). Na F1, os nomes de antes (ex.: "Silverstone invertida"). Os nomes montados continuam reconhecidos por `chaveDaPista`/`pista_chave` (foto, fundo e volta de referência da Agenda): **nada no banco mudou**.
- **Desenho:** cada traçado aponta para o seu; traçado ainda sem desenho mostra o **neutro (tracejado)**, nunca o de outro traçado da mesma pista. O reverso usa o mesmo desenho. Le Mans sem chicanes e a Nordschleife Tourist usam o desenho do principal (o formato é o mesmo nesse tamanho).
- **Lobbies antigos e "Outra pista":** o traçado é deduzido por apelidos no nome ("tri-oval", "indy", "24h", "resistência", "tourist", "sem chicane", "Yamagiwa + Miyabi", a letra A/B/C); deduzido, o nome curto do cartão leva o traçado ("Daytona · Tri-Oval"); sem deduzir, o traçado principal e o nome curto só da pista, como antes.
- O campeonato (seção 38) usa a lista do catálogo (sem o reverso) no seletor de pista das etapas.

### 66.2 Código
Catálogo e regras em `src/lib/catalogoPistas.ts` (`CATALOGO`, `nomeDaEscolha`, `escolhaDoNome`, `escolhaProvavel`, `desenhoDaPista`); folha em `src/componentes/EscolherPista.tsx`; testes em `tests/catalogoPistas.test.ts` (com os nomes digitados de verdade até 02/11).

### 66.3 Em aberto
- **Conferir a lista de pistas e traçados do GT7 no jogo** (montada de memória pelo Claude; terra e neve ficaram de fora) antes de publicar.
- Desenhos que entraram em 02/11 pelo Commons: Brands Hatch Indy, Daytona Tri-Oval, Goodwood, Watkins Glen Short, Autopolis curto, SUGO, Suzuka East e os dois de Willow Springs (Streets e Horse Thief); Spa 24h usa o de Spa.
- Desenhos pelos mapas do jogo (02/11, base de pistas do dg-edge.com, só o formato; créditos em `docs/creditos-pistas.md`): os 33 traçados que estavam com o neutro, inclusive Monza sem chicane, Barcelona GP sem chicane e Nacional, Fuji curto, Red Bull Ring curto, Nürburgring 24h e os originais do GT7; o oval do Blue Moon Bay foi refeito. Ainda neutros: Lago Maggiore East End e West End (sem mapa próprio).
- A lista do GT7 foi corrigida pela base do dg-edge: Lago Maggiore com Full Course, Centre, East, East End, West e West End; Alsace Test Course e Blue Moon Oval com reverso; Nürburgring com Endurance e Sprint. Ficaram de fora (conferir se valem): Eiger Nordwand, Broad Bean Raceway e as de terra e neve (Colorado Springs, Fishermans Ranch, Lake Louise); o Rallycross de Barcelona e as retas 400/1000 da Route X.
- Volta de referência da Agenda por traçado (hoje é por pista: o Tri-Oval conta como o misto, o que só superestima a duração).

---

## 67. Troféus dos campeões e a Sala de Troféus (pedido do Vitor em 03/11; v2.31.0)

Os três primeiros de cada divisão no fechamento do turno e das Corujas (a soma dos eventos da coruja) ganham troféus de ouro, prata e bronze, guardados para sempre na **Sala de Troféus**.

### 67.1 O troféu
- **Só 3 troféus** (ouro, prata e bronze), iguais para todas as conquistas: taça facetada como a raposa, alças, base octogonal escura com friso laranja, a **raposa do símbolo no escudo** e o **nome do campeão na plaquinha da base** (com "Campeão · Corujas · Turno 1" embaixo).
- Feito no Blender 5.2 (pelo MCP for Blender): `docs/trofeus/trofeu.blend`; no app, `public/trofeus/trofeu.glb` (60 KB; o metal troca por código) e as imagens leves `public/trofeus/trofeu-<metal>.webp` (render com fundo transparente, 16 KB).
- O nome entra na plaquinha por uma **textura desenhada na hora** (nada de render por campeão).

### 67.2 O vórtice (o diferencial)
- Ao abrir um troféu, ele aparece em 3D com um **vórtice de energia** em volta, **na cor da divisão de hoje do piloto** (Ignição creme, Combustão vermelho, Chama laranja, Faísca dourado; sem divisão, a da entrega; sem nenhuma, a Chama): faixas em espiral subindo, faíscas e fragmentos facetados, e a **raposa do símbolo feita de energia no topo**.
- Arrastar gira o troféu (com inércia; parado, gira devagar). Um toque libera a energia: o vórtice acelera e a raposa se forma inteira. Ao abrir, a energia já entra uma vez.
- Three.js só nessa hora, por import dinâmico (`src/lib/trofeu3d.ts`, 23 KB comprimido). Com "reduzir movimento" ou sem WebGL, a imagem parada com a aura.
- Referência de clima do Vitor: o chakra da raposa vazando (anime). Só o clima; a raposa é a nossa.
- Protótipo e decisões de luz: `docs/trofeus/vortice-modelo.html` (`?divisao=`, `?metal=`, `?energia=1`).

### 67.3 Onde aparece
- **No perfil de cada piloto, antes das insígnias**: bloco grande "Sala de Troféus" em dourado, com a contagem de ouro, prata e bronze e a prateleira dos três melhores troféus. **Os espaços vazios ficam de propósito** ("Ainda não conquistado"; decisão do Vitor: motiva). Toque abre a sala na vitrine do piloto.
- **Tela `/trofeus`** (a Sala de Troféus): abas **Hall do turno** (escolha do turno; pódio 2º-1º-3º de cada divisão e das Corujas, com a aura girando na cor da divisão e o PI no fechamento ou os pontos do evento) e **Meus troféus** / **Troféus de <piloto>** (`?piloto=`): contagem, prateleira com holofotes e os espaços vazios, e a meta do próximo troféu. Tocar abre o 3D, com "Ver perfil" e "Compartilhar" (link da vitrine).
- Antes do primeiro fechamento, o Hall mostra os pódios vazios das cinco conquistas e quando o turno fecha.
- Esboço aprovado: `docs/prototipo/trofeus-tela.html`.

### 67.4 Banco
- Tabela `trofeu` (piloto, turno, categoria `ignicao`/`combustao`/`chama`/`faisca`/`corujas`/`copa_stock`, posição 1 a 3, divisão na entrega, valor: PI no fechamento ou pontos do evento); todos os logados leem.
- `trofeus_entregar_turno(turno)`: o Top 3 de cada divisão pela ordem do fechamento (`turno_classificacao`, que já tem os desempates); refaz só os troféus das quatro divisões do turno (desde a v2.38.0; antes apagaria a Copa Stock), sem apagar os dados à mão e avisa (sininho e push, link `/trofeus`) só quem ganhou um troféu novo.
- `trofeu_entregar(piloto, turno, categoria, posição, valor)`: troféu dado à mão (Corujas, Copa Stock), com a divisão de hoje do piloto.
- **Copa Stock** (04/11, v2.38.0, pedido do Vitor): categoria de evento `copa_stock` (🏁 no Hall, depois das Corujas, valor em pontos). No Turno 1, o Top 3 da soma das duas Copa Stock ignition (a encerrada em 03/11 e a de 04/11, "Last dance do round"), pela mesma conta do evento (soma do `delta_total` de `historico_pi`): Ro-Pires1 (116,40), Moren1105 (109,25) e QKLM42 (105,85).
- Os dois: pelo site, só o administrador; direto no banco, o dono do projeto. Teste: `supabase/tests/trofeus.sql` ("OK: troféus passou").
- **Ainda à mão:** a entrega do Turno 1 roda depois do fechamento de 04/11 (não mexemos no fechamento na véspera). Depois de conferida, ligar `trofeus_entregar_turno` no `turno_premiar`.
- Regras puras em `src/lib/trofeus.ts` (testes em `tests/trofeus.test.ts`).

### 67.5 (à parte) Aviso do fim do plano de presente (03/11)
- O plano dado de cortesia (sem assinatura paga com a mesma validade e fora do teste grátis), ao acabar, avisa: "🎁 O <plano> de presente acabou[ com o Turno N] e você voltou ao plano Piloto, sem nenhuma cobrança. Quer continuar no <Plus/Elite>? Assine em Configurações → Planos." O turno entra quando o fim do presente é o fim de um turno. Plano pago continua com "venceu… Renove"; o teste grátis, com o texto dele (`vigiar_planos`, migration `20261103010000_aviso_fim_presente.sql`). Registrado aqui por ter sido feito junto; a regra dos planos é a seção 29.

## 68. Cálculo do PI 5.0: fator do grid leve, bônus de superação e fase de avaliação (decidido com o Vitor em 04/11; **ligado em 05/11**, v2.41.0)

> **⚠️ Só vale depois do fim do Turno 1.** Nada desta seção muda o Turno 1 nem o fechamento de 04/11 (23:58). Liga no Turno 2, depois da revisão do fechamento com o Vitor, com aviso a todos, o guia do PI, a Ajuda e o regulamento atualizados. As corridas do Turno 1 não são refeitas.

Pedido do Vitor: "incentivar quem está de baixo" sem "punir pesado quem sustenta a plataforma". Escolhida a **variação V8** entre 9 simuladas sobre as 803 chegadas das competitivas do Turno 1 (com a divisão do dia de cada corrida, `historico_pi.divisao_antes`): Ignição −16 em média no turno, Combustão +68, Chama +51, Faísca +18; 6 trocas de divisão; o top 3 não muda. Substitui os valores da seção 51.1 (15% e piso 0,6), que ficou só como a ideia de origem.

### 68.1 O que não muda
Pontos da posição de 25 a 0 entre quem terminou (seção 31), DNF e DSQ −15, DNS −25, quem termina nunca perde, bônus da classificação (seção 46), multiplicador do evento (seção 42), ranking e divisões por posição (seção 30), reinício suave de 50%.

### 68.2 Fator do grid (leve) — **desligado desde 10/11 (cálculo 5.3)**
> Decisão do Vitor em 10/11: quem vencia com PI alto levava menos de 25 mesmo ganhando posições (FW_Speedkid largou em 5º, venceu e fez 24,07). O fator foi desligado (`fator_grid_por_100` = 0, `fator_grid_piso` = 1) e **todas as competitivas do cálculo 5.x (desde 05/11, ordem 2923) foram recalculadas** com os parâmetros de hoje, inclusive o reinício e a compressão do Turno 2; as de 05/11 e 06/11 ficaram também com o bônus de superação da 5.2. Aviso `pi_recalculado` para quem teve o PI alterado (sem números para quem está em avaliação). O código continua no `pi.ts`; volta só mudando os parâmetros. O texto abaixo é a regra como valeu de 05/11 a 10/11.

- Só para quem **terminou (FIN)**: os pontos da posição são multiplicados pelo fator.
- **Fator = 1 − 0,05 × (PI do piloto − média do PI de quem ficou atrás) ÷ 100**, entre **0,85** e **1,0** (corte máximo de 15%; só reduz).
- **Quem ficou atrás:** os que terminaram atrás e os DNF e DSQ da corrida (DNS e quem chegou na frente não entram).
- PI de antes da corrida. **Novato** (até 5 competitivas) conta na média como o maior entre o PI real e 1.300.
- Parâmetros: `fator_grid_por_100` = 5, `fator_grid_piso` = 0,85, `fator_grid_corridas_novato` = 5, `fator_grid_pi_novato` = 1.300.

### 68.3 Bônus de superação
- Só para quem **terminou (FIN)**: para cada piloto de **divisão acima** que ficou atrás (mesmo critério de 68.2), soma os **degraus** de diferença (Faísca na frente da Ignição = 3).
- Valor por degrau pela divisão de quem ganha: **Faísca +2, Chama +1,5, Combustão +1** (a Ignição não tem de quem ganhar). **Teto de +6 por corrida.** (Pela metade desde 06/11, cálculo 5.2: no começo do Turno 2 a média dada foi +8,66 e 13 de 29 bônus bateram o teto de +12, quase metade da vitória; antes, +4/+3/+2 e teto +12. As corridas já publicadas não foram recalculadas.)
- Divisão do dia da corrida; **sem divisão (e em avaliação) conta como Faísca**.
- **Não é multiplicado pelo evento**, como os bônus da classificação.
- Parâmetros: `bonus_superacao_faisca` = 2, `bonus_superacao_chama` = 1,5, `bonus_superacao_combustao` = 1, `bonus_superacao_teto` = 6.
- A prévia do resultado e o histórico mostram o fator ("× 0,90 pelo grid") e o bônus ("+4 de superação").

### 68.4 Fase de avaliação do novato
- Vale para quem fizer a **primeira competitiva a partir do Turno 2** (os 39 que já estão no ranking com menos de 5 corridas ficam como estão).
- Nas **5 primeiras competitivas** (só FIN, DNF e DSQ contam; DNS não avança), o piloto fica **fora do ranking e sem divisão**, com "Em avaliação · 2 de 5" no perfil e na carta. O **PI não aparece** (nem para ele): é calculado por trás com tudo, inclusive os DNS, que só aparecem no fim. A avaliação não vence.
- Na 5ª, entra no ranking com o PI completo na atualização diária seguinte (4 h) e recebe aviso e a tela **"Resultado da sua avaliação"** (uma vez; depois em "Ver minha avaliação" no perfil): "Foram levados em conta estes resultados e por isso você entrou na Chama (Top 45%)", com as 5 corridas (posição, pontos, superação), os DNS do período (−25 cada) e a conta de 1.200 até o PI final, a posição e a divisão.

### 68.5 Implementação (ligada em 05/11, no começo do Turno 2, antes da primeira competitiva do turno)
**Ligado em 05/11 (pedido do Vitor):** branch juntado ao `main`, migrations `20261105080000_calculo_pi_5.sql` (estrutura) e `20261105090000_calculo_pi_5_ligar.sql` (V8, `modulo_avaliacao` = 1, `versao_calculo_pi` = 5.0; contas que nunca correram entraram em avaliação), `processar-pi` publicada, site 2.41.0, guia do PI (página "Novo · Turno 2" e os trechos que mudaram; PDF no Storage, o anterior em `RacingIgnition-dados/backups/guia-pi/`) e o aviso a todos pelas notificações. Ensaio antes: `calculo_pi_5`, `fluxo_completo`, `turno_decil`, `retrospectiva` e `trofeus` passaram com as duas migrations.

**Feito (no branch, fora do ar):**
- **Cálculo:** `supabase/functions/_shared/pi.ts` (`fatorDoGrid`, `bonusDeSuperacao`, `nivelDivisao`, `PARAMETROS_CALCULO_5`; `VariacaoPI.fatorGrid` e `bonusSuperacao`), a `processar-pi` manda as duas colunas (o `pi_aplicar` antigo ignora). Sem os parâmetros, desligado. Testes em `tests/pi.test.ts` (exemplos da 68).
- **Banco, desligado:** migration `20261105080000_calculo_pi_5.sql` (parâmetros em 0, `historico_pi.fator_grid`/`bonus_superacao`, `piloto.em_avaliacao`/`avaliacao_concluida_em` com grant, gatilho da conta nova, `pi_aplicar` com a avaliação e os avisos sem PI, `avaliacao_resultado`). Em avaliação, `ultima_competitiva_em` não é preenchida: o piloto fica fora de tudo que usa `piloto_no_ranking`, sem mudar essas funções.
- **Ligar:** `supabase/pendentes/calculo_pi_5_ligar.sql` (fora de `migrations`, de propósito): valores da V8, `modulo_avaliacao` = 1, `versao_calculo_pi` = 5.0 e quem nunca correu entra em avaliação.
- **Site:** `src/lib/avaliacao.ts` (regras puras, `tests/avaliacao.test.ts`), `src/componentes/ResultadoAvaliacao.tsx` (tela uma vez, `/avaliacao` e `/avaliacao/:id` para o administrador), PI escondido de quem está em avaliação (perfil, Início, página e prévia do lobby, Minhas corridas, carta "Em avaliação", prévia do resultado "aval."), prévia do resultado com o fator e a superação na dica e a raposa 🦊, Ajuda (PI, ranking e divisões).
- **Testes SQL:** `supabase/tests/calculo_pi_5.sql` ("OK: cálculo 5 passou"); os testes que criam pilotos desligam `modulo_avaliacao` no começo.

**Para ligar (depois do fim do Turno 1 e da revisão):** backup → `db push` da migration de estrutura → publicar a Edge Function `processar-pi` → deploy do site (o site lê `piloto.em_avaliacao`: **só depois** da migration) → mover o arquivo de ligar para `migrations` e `db push` → `calculo_pi_5.sql` na produção → guia do PI (HTML e PDF), `docs/versoes-pi.md` ("Valeu de"), CLAUDE.md, marca `calculo-pi-v5.0`, aviso a todos (texto em `docs/guia-pi/novidades-turno-2.md`) e o regulamento.

**Falta:** o guia do PI (HTML e PDF; o `docs/guia-pi/guia-pi.html` tem mudanças locais do Vitor fora do git) e o Comparar (mostra o PI de quem está em avaliação).

### 68.6 Plano original das 3 partes
1. Regra no `supabase/functions/_shared/pi.ts` e na `processar-pi` (fator e superação; `pi_proxima_corrida` entrega a divisão e as corridas de antes de cada um), parâmetros, `versao_calculo_pi` = 5.0, testes em `tests/pi.test.ts`.
2. Fase de avaliação: banco (ranking, divisão diária, colunas do piloto), perfil e carta.
3. Tela "Resultado da sua avaliação", textos, guia do PI (HTML e PDF), Ajuda, `docs/versoes-pi.md`, marca `calculo-pi-v5.0`, aviso a todos e o regulamento.

## 69. Retrospectiva do turno (pedido do Vitor em 04/11; v2.35.0)

### 69.1 O que é
- A história do turno de cada piloto, em cartões em pé que passam sozinhos, como stories (tela `/retrospectiva`; cartão de entrada no Início). Toque à direita avança, à esquerda volta, com pausa. Protótipo em `docs/prototipo/retrospectiva-tela.html`.
- A raposa 3D do mascote ilustra os cartões (imagens geradas pelo Vitor no Gemini a partir de uma folha do personagem, recortadas com fundo transparente; em `public/retrospectiva/`, originais em `docs/logo/mascote/retrospectiva/`, prompts em `scripts/gerar-raposa.mjs`).

### 69.2 Cartões (só aparecem os que têm dado)
1. Abertura: corridas, voltas e PI do turno numa tela ao lado da raposa.
2. Tempo na pista: minutos de corrida (por tempo, os minutos; por voltas, voltas × a melhor volta do piloto + 4% ou a volta de referência da pista; sem os dois, 30 min) e o percentual de pilotos com menos voltas.
3. A pista do turno: a mais corrida (pela pista, sem o traçado), com o traçado e a raposa dando a volta; melhor chegada; se foi também a mais corrida do site.
4. O horário: o dia da semana e a hora (Brasília) com mais largadas, gráfico por dia e o apelido (madrugada 23h–5h, manhã, tarde, noite).
5. O rival: entre os que mais dividiram o grid com o piloto (ao menos metade do máximo, mínimo 3), o placar mais equilibrado de quem chegou na frente (na mesma classe). O freguês: o placar mais folgado sem nenhuma derrota (5 ou mais), outro piloto.
6. A melhor corrida: a de maior ganho de PI.
7. Ultrapassagens: posições ganhas (largada → chegada, só subidas, só com o grid informado) e a maior escalada.
8. A jornada: a curva do PI corrida a corrida, a divisão no começo (fechamento do turno anterior) e no fim (fechamento deste turno), e a posição no fechamento.
9. Os números: corridas (posição no turno), vitórias (a primeira e se foi da pole), pódios, poles, voltas mais rápidas, chegada média.
10. Dono da sala: lobbies abertos como host e o top 3 do turno.
11. O arquétipo de piloto (seção 70.1; desde 05/11 com os 10 da seção 70.1a), na ordem de antes: Caçador de pole (2+ poles e Top 15% em poles), Escalador (10+ posições ganhas e Top 20%), Anfitrião (8+ lobbies), Coruja (40% das largadas entre 23h e 5h, com 5+ corridas), Maratonista (Top 15% em voltas), Regular (8+ corridas sem DNF/DSQ); senão Piloto de corrida (Estreante abaixo de 5 corridas). Regras em `src/lib/retrospectiva.ts`.
12. A comunidade: corridas, pilotos, voltas e horas do turno; quem mais correu, o rei da volta rápida, a maior escalada e o maior duelo.
13. Final: resumo (corridas, tempo, pista, rival, PI, arquétipo). Compartilhar a imagem fica para depois.
- Conta como corrida a largada com FIN, DNF ou DSQ (competitiva e amistosa, GT7 e F1; as corridas 2 e 3 da F1 entram nos números da base, não nos cartões de pista e rival). Lobby pelo horário de largada dentro do turno.

### 69.3 Quem vê
- **Individual:** cada piloto vê a sua. O administrador vê a de qualquer piloto (`/retrospectiva?piloto=<PSN>`) e vê sempre, para conferir.
- **Só do Piloto Plus para cima**, pelo plano **na hora de abrir** (com `modulo_planos` = 1). No plano Piloto (inclusive quem perdeu o Plus de cortesia no fim do Turno 1) aparece o convite: "A sua retrospectiva está pronta", com o número de corridas e o botão para o Piloto Plus.
- **Turno 1 para todos que correram** (decisão do Vitor em 05/11, presente do primeiro turno): o parâmetro `retrospectiva_todos_turno` (1; 0 = nenhum) é o turno aberto a todos os planos, inclusive o Piloto; nos outros turnos vale a regra do Plus. Migration `20261105050000_retrospectiva_turno1_todos.sql`, que também ligou o `modulo_retrospectiva` em 05/11.
- Abre **depois do fechamento do turno**, com o parâmetro `modulo_retrospectiva` = 1 (0 = só o administrador; **hoje 0, fora do ar desde 11/11 para poupar processamento**, migration `20261111020000_retrospectiva_desligada.sql`; ligada de 05/11 a 11/11; Rivais e arquétipo seguem no ar); o turno mostrado é `retrospectiva_turno` (1).
- **Banco:** `retrospectiva(p_turno, p_piloto)` (calculada na leitura, nada guardado), em `20261105010000_retrospectiva.sql`; usa `estatisticas_turno_base` (`20261105000000_estatisticas_turno.sql`, que também dá a planilha do administrador por `estatisticas_turno`). **Teste:** `supabase/tests/retrospectiva.sql` ("OK: retrospectiva passou").

### 69.5 Compartilhar e a carta no último cartão (05/11, v2.40.0; pedido do Vitor)
- **"Compartilhar este cartão"** embaixo do story, em todos os cartões: pausa e abre a folha (como a da carta) com a prévia, **Compartilhar** (o compartilhar do aparelho) e **Baixar**. A imagem é a foto do cartão da tela, 1080 × 1920, feita no aparelho com `modern-screenshot` (`src/lib/imagemStory.ts`, folha `src/componentes/CompartilharStory.tsx`), sem os botões de toque, a pausa e as barras, e com `racingignition.com.br` embaixo.
- A foto sai sempre com o **estado final** das animações (classe `.rt-final`, as mesmas regras do "reduzir movimento"), a qualquer hora do toque; os confetes ficam onde estão na queda; a raposa que corre no traçado e na curva (SMIL) fica de fora da imagem.
- **Último cartão** ("Até o Turno N+1!"): a **Carta do Piloto** (com as insígnias em destaque, como no perfil) no lugar da raposa dando tchau, em escala; sem carta (módulo fechado), a raposa. Os símbolos da raposa (`DefsRaposa`) ficam dentro do palco, para entrarem na imagem.
- Conferido em 05/11 numa página de teste local com os dados reais do Vitor, no Chrome, e pelo Vitor no iPhone (funcionou).

## 70. Arquétipo de piloto e Rivais (pedido do Vitor em 04/11; v2.36.0)

### 70.1 Arquétipo de piloto
- O "estilo" da retrospectiva virou o **arquétipo de piloto**: Caçador de pole, Escalador, Anfitrião, Coruja, Maratonista, Regular; senão Piloto de corrida (Estreante abaixo de 5 corridas). Mesmas regras da seção 69.2 (item 11), em `src/lib/retrospectiva.ts` (`arquetipoDoPiloto`).
- **No perfil** (de qualquer piloto, para todos): bloco "Arquétipo de piloto · Turno N" com o nome e o porquê, antes da Sala de Troféus. É o do **turno aberto, recalculado na leitura**; com menos de 5 corridas nele, o do último turno fechado. Sem corridas, não aparece. Parâmetro `modulo_arquetipo` (0 só o administrador, 1 todos; hoje 0, o Vitor confere antes).
- **Banco:** `arquetipo(p_piloto)` devolve os números que decidem (corridas, poles, voltas, DNF/DSQ, posições ganhas, lobbies como host, largadas na madrugada e os percentis); a regra fica no site.
- **A fazer:** o arquétipo na Carta do Piloto (e na imagem de compartilhar), conferindo o desenho da carta.

### 70.1a Dez arquétipos (pedido do Vitor em 05/11; v2.43.0)
Quatro novos, com os dados que o banco já tinha. O piloto fica com o **primeiro** em que se encaixa, nesta ordem:

| # | Arquétipo | Critério | Texto |
|---|---|---|---|
| 1 | **Vencedor** (novo) | 4+ vitórias e Top 15% em vitórias | "5 vitórias no turno: mais que 94% dos pilotos." |
| 2 | Caçador de pole | 2+ poles e Top 15% em poles | (igual) |
| 3 | **Relâmpago** (novo) | 3+ voltas mais rápidas e Top 15% nelas | "4 voltas mais rápidas: o cronômetro é seu." |
| 4 | Escalador | 10+ posições ganhas e Top 20% | (igual) |
| 5 | Anfitrião | 8+ lobbies como host | (igual) |
| 6 | **Especialista** (novo) | metade ou mais das corridas na mesma pista (sem o traçado), com 5+ lá | "7 das suas 12 corridas em Interlagos. Você conhece cada zebra." |
| 7 | Coruja | 40%+ das largadas entre 23h e 5h, com 5+ corridas | (igual) |
| 8 | **Piloto de fim de semana** (novo) | 60%+ das corridas no sábado e no domingo, com 5+ corridas | "9 das suas 14 corridas no sábado e no domingo." |
| 9 | Maratonista | Top 15% em voltas | (igual) |
| 10 | Regular | 8+ corridas sem DNF/DSQ | (igual) |
| – | Piloto de corrida / Estreante | sem nenhum (Estreante abaixo de 5 corridas) | (igual) |

- Fica de fora de propósito um arquétipo de muitos DNF/DSQ ("Tudo ou nada"): aparece no perfil e soa como crítica.
- **Simulação no Turno 1** (todos os pilotos): a maioria ficava em Estreante; o Vencedor pegava gente demais com poucas vitórias e tirava espaço da pole e do escalador; o mínimo subiu. O Especialista não pegou ninguém (o máximo foi 5 de 37 corridas na mesma pista): fica como arquétipo raro.
- Vale também para a retrospectiva do Turno 1 já aberta: quem abrir de novo pode ver outro arquétipo.
- **Banco:** `arquetipo_no_turno` devolve também vitórias, voltas mais rápidas, os percentis delas (`pct.vitorias`, `pct.vmr`), a pista mais corrida (`pista`) e as corridas por dia (`semana`); a `retrospectiva` ganhou `pct.vitorias` e `pct.vmr`. Migration `20261105130000_arquetipos_novos.sql`; testes em `tests/retrospectiva.test.ts`.

### 70.2 Rivais
- Tela `/rivais`: o cara a cara do piloto com todos que dividiram o grid com ele (os dois largaram, FIN, DNF ou DSQ, na mesma classe; competitiva e amistosa). **Placar** = quantas vezes cada um chegou na frente do outro (quem terminou na frente, ou terminou quando o outro não).
- Em destaque **o rival** (entre os que mais correram com o piloto, ao menos metade do máximo e no mínimo 3, o placar mais equilibrado) e **o freguês** (o placar mais folgado sem nenhuma derrota, 5 ou mais, outro piloto); as mesmas regras da retrospectiva.
- A lista de todos, por corridas juntos, com o placar (verde ganhando, vermelho perdendo) e o último duelo; tocar abre as corridas dos dois (com link para o lobby) e o perfil do outro. Filtro **turno atual / desde sempre**.
- **Entrada:** item "Rivais" no menu de cima (computador) e o bloco "Meus rivais" no próprio perfil (no celular, o menu de baixo segue com cinco itens).
- **Quem vê:** só do Piloto Plus para cima (com `modulo_planos` = 1), pelo plano na hora de abrir; no plano Piloto, o convite para o Plus. Cada piloto vê os próprios rivais; o administrador vê os de qualquer piloto (`/rivais?piloto=<PSN>`). Parâmetro `modulo_rivais` (0 só o administrador, 1 todos do Plus para cima; **hoje 1, desde 05/11**, junto com o `modulo_arquetipo` = 1, migration `20261105070000_rivais_arquetipo_ligados.sql`).
- **Banco:** `rivais(p_turno, p_piloto)` e `duelos_com(p_outro, p_turno, p_piloto)`, calculados na leitura, em `20261105020000_rivais_arquetipo.sql` (com `largadas_entre`, interna). **Teste:** `supabase/tests/rivais.sql` ("OK: rivais passou").

## 71. Lobby de ACC (Assetto Corsa Competizione), só amistosa (decidido com o Vitor em 05/11; em etapas)

**71.1 Escopo.** Terceiro jogo do Criar lobby (`lobby.jogo` = `acc`, não muda depois de criado), ao lado do GT7 e da F1. **Só amistosa**: não vale PI, ranking nem competitiva; resultado opcional, sem print e sem leitura pela IA; encerra sozinha como a amistosa (seção 5.8).

**71.2 Plataforma e entrada.** Consoles: PS5 e Xbox correm juntos (o ACC tem crossplay entre consoles; o PC fica de fora). O piloto entra pelo nome do cadastro (ID da PSN ou Gamertag, `piloto.psn_id`): não precisa do nome no GT7 nem do EA ID, e a conta do Xbox também corre ACC (antes só F1).

**71.3 Onde vale.** Lobby público, lobby privado do paddock e lobby secundário (que herda o jogo). Ficam de fora: corrida em dupla, multiclasse, lobby estruturado, campeonato e (por enquanto) lobby salvo.

**71.4 Configuração (enxuta).** Classe dos carros em `lobby.categoria`, da lista: GT3, GT4, GT2, Porsche Cup, Super Trofeo, Ferrari Challenge, BMW M2 (TCX) (`acc_classes()` no banco, `src/lib/acc.ts` no site). Pista da lista do ACC. Treino (`acc_treino_min`, 0 a 120, opcional), classificação (`qualificacao_min`, opcional) e corrida (`minutos`, 5 a 240, obrigatória), regras do host, início da corrida, carros permitidos e Discord; as outras chaves saem (`validar_configuracoes_acc`). BoP sempre ligado (é fixo do jogo); carro nulo. Código/senha da sala **opcional**: se o host informar, o grid vê; sem ele, o lobby não é avisado nem cancelado (`lobby_tem_codigo` conta o ACC como informado). Na Agenda (seção 59) o treino também conta (`lobby_duracao_min`).

**71.5 Vagas.** De 2 até `acc_vagas_max` (30; a PlayStation Store diz até 30 online no PS5; baixar se a sala privada aceitar menos). Teto fixo de 30 na tabela.

**71.6 Liberação.** Parâmetro `modulo_acc` (0 só administrador, 1 todos), com o teste do Vitor antes de liberar.

**71.7 Etapas.** 1) banco (migration `20261105140000_lobby_acc.sql`, teste `supabase/tests/lobby_acc.sql`, "OK: lobby ACC passou"); 2) formulário do Criar lobby (escolha do jogo com o ACC, `src/lib/acc.ts` com classes e pistas; `src/paginas/CriarLobbyAcc.tsx`, feito em 05/11; senha da sala até 6 caracteres, o limite de `lobby_codigo`); 3) página do lobby, cartão na lista (etiqueta e filtro "ACC") e Gerenciar/Editar, feita em 05/11 (senha opcional com "Informar senha", grid e resultado pelo nome do cadastro, lobby salvo escondido); falta o teste do Vitor e os ajustes depois dele.

## 72. Trocar o ID da PSN ou a Gamertag (pedido do Vitor em 05/11; v2.45.0)

**72.1 Por quê.** Um piloto preencheu o ID da PSN errado no cadastro. O ID (`piloto.psn_id`) é o nome no app; tudo no banco é ligado pelo `id` do piloto (PI, resultado, inscrição, registro dos lobbies, troféus), então trocar o nome não mexe em nada disso.

**72.2 Onde.** Editar perfil → linha **ID da PSN** (na conta do Xbox, **Gamertag**), acima do Nome no GT7. Mesmo formato do cadastro (PSN: 3 a 16, começa com letra, letras, números, - e _; Gamertag: as regras da seção 62.8).

**72.3 ID em uso.** Antes de trocar, o site confere (`id_psn_livre_para`) e o banco confere de novo (`trocar_id_psn`, sem diferença de maiúscula): se outra conta confirmada usa o ID, recusa com "Esse ID já está em uso por outro piloto do Racing Ignition". O ID preso numa conta que nunca confirmou o e-mail fica livre (a conta velha sai, como no cadastro, seção 47.2a). Mudar só maiúscula/minúscula do próprio ID pode. O ID antigo fica livre para outro cadastro.

**72.4 Limite.** Uma troca a cada `troca_id_psn_dias` (30; 0 = sem limite); a tela mostra a data da próxima. O administrador troca o de qualquer piloto (pelo Editar perfil dele), sem limite.

**72.5 Registro.** Cada troca fica em `piloto_troca_id` (antes, depois, quem fez, quando), nunca apagada, para as contestações; o piloto lê as dele e o administrador lê todas. O metadata do cadastro (`auth.users.raw_user_meta_data.psn_id`) acompanha.

**72.6 Banco.** Migration `20261105160000_trocar_id_psn.sql` (`trocar_id_psn`, `id_psn_livre_para`, `troca_id_psn_situacao`). Teste `supabase/tests/trocar_id_psn.sql` ("OK: trocar ID passou").

**72.7 Decisões tomadas pelo Claude (revisar).** Intervalo de 30 dias entre trocas (para ninguém ficar trocando de nome e confundir o grid); sem aviso aos outros pilotos; o nome antigo não fica reservado.

## 73. Loja da carta: layouts e animações (pedido do Vitor em 09/11; etapa 1, só o administrador)

**73.1 Decidido com o Vitor (09/11).** Uma lojinha de itens para a Carta do Piloto: **layouts** (o visual da carta, no lugar do material do plano) e **animações** (um efeito por cima da carta). **Compra avulsa** pelo Mercado Pago (Pix ou cartão, pagamento único, sem renovação): o item é do piloto **para sempre**, mesmo se mudar de plano. **Todos veem** o layout e a animação na carta do perfil; o layout também vai na imagem de compartilhar (a animação não, porque a imagem é parada). O **visual de cada item fica no código**; o administrador liga, desliga, muda nome e preço e dá ou tira itens. Em **2 etapas**: a 1 (estrutura, 2 layouts e 2 animações, só o administrador) e a 2 (abrir para todos e criar mais itens).

**73.2 Itens da etapa 1** (preço inicial, desligados até o administrador ligar):
- Layout **Neon Noturno** (`neon_noturno`, R$ 4,90): fundo azul da madrugada com linhas finas e moldura neon ciano, roxo e magenta.
- Layout **Fibra de Carbono** (`fibra_carbono`, R$ 4,90): trama de carbono com detalhes vermelhos.
- Animação **Faíscas** (`faiscas`, R$ 6,90): faíscas laranja subindo pela carta.
- Animação **Pulso de Ignição** (`pulso_ignicao`, R$ 6,90): um brilho laranja que corre a moldura.
- Com "reduzir movimento", as animações ficam paradas. O layout troca o visual do material (as Caudas do Plus e o brilho do Elite somem), mas o selo do plano e o tamanho do escudo do Líder ficam.

**73.3 Tela `/loja`.** A carta do piloto no topo; abas Layouts e Animações; cada item com "Provar na carta" (mostra sem salvar), o preço e "Comprar no Pix" ou "No cartão"; o item comprado vira "Usar na carta" / "Tirar da carta" (um layout e uma animação por vez). Pix: QR e copia e cola na tela, "Já paguei: conferir"; cartão: a página do Mercado Pago (Checkout Pro, sem parcelar) e a volta para `/loja?compra=<id>`, que confere na hora. **Um pedido em aberto por piloto** (como nos planos), que vence em 24 h; "Cancelar pedido". Ao pagar, o piloto recebe um aviso. **Estorno ou contestação:** o item sai da conta e da carta.

**73.4 Administrador (`/admin/loja`, em Configurações).** Cada item: nome, descrição, preço (R$ 1 a R$ 999), ordem e "Na loja"; "Dar de presente" e "Tirar da conta" pelo ID da PSN; os últimos pedidos.

**73.5 Liberação.** Parâmetro `modulo_loja` (0 só o administrador; 1 todos). Com 0, só o administrador vê a loja; desde 10/11 (73.12), o que o piloto tem aparece na carta para todos e ele escolhe em "Minhas cartas".

**73.6 Implementação.** Banco: migration `20261109010000_loja.sql` (tabelas `loja_item`, `loja_compra`, `loja_posse`; `piloto.carta_layout` e `piloto.carta_animacao`, sem grant de coluna, lidas por `carta_visual`; `ve_loja`, `usar_item_carta`, `loja_compra_atualizar` (só a chave de serviço), `loja_salvar_item`, `loja_dar_item`, `loja_tirar_item`). Edge Function `loja` (pedido no Pix ou no cartão, conferir, cancelar) e o ramo da loja em `sincronizarPagamento` (`_mercadopago/mercadopago.ts`: o pagamento com `external_reference` = id da compra), que o `mp-webhook` já chama; o registro dos pagamentos (seção 33.7) guarda cada pedido e estado com `loja_compra` e `loja_item` nos dados. Site: `src/lib/loja.ts`, `src/paginas/Loja.tsx`, `src/paginas/AdminLoja.tsx`, `AnimacaoCarta` em `CartaPiloto.tsx`, `CORES_LAYOUT` em `src/lib/imagemCartaLayout.ts`, estilos `.carta.lay-*`, `.carta-anim` e `.lj-*`. Item novo: o visual em `LAYOUTS`/`ANIMACOES` (`src/lib/loja.ts`), no CSS (e `CORES_LAYOUT`, se for layout) e uma migration que põe o item no catálogo. Testes: `supabase/tests/loja.sql` ("OK: loja passou") e `tests/loja.test.ts`.

**73.8 Carta em escudo, em 3D (09/11; v2.52.0).** A partir do print das cartas de um site de cartas de futebol personalizadas (só como referência de estilo, sem copiar a moldura), o Vitor pediu uma carta em **3D de verdade** com esse tipo de layout, começando com 2 fundos. Formato próprio: topo recortado com as **orelhas da raposa** no meio, laterais retas e base em ponta. Frente: o fundo, a foto no alto (ou a raposa), a **nota** grande no canto com a divisão embaixo (sem a nota, as corridas), o nome centralizado num painel mais claro e os **4 pilares** (ou corridas, vitórias, pódios e poles). Verso: a raposa grande e "RACING IGNITION". Em 3D (Three.js, só carregado quando aparece uma carta dessas): o escudo com espessura e bisel na cor do metal, frente e verso como textura com as cores exatas do desenho e uma **faixa de brilho que corre conforme o giro**; **arrastar gira** (dá para ver o verso) e inclina um pouco; solta, ela volta para a face mais perto e balança devagar (parada com "reduzir movimento"). Sem WebGL, a frente parada em imagem. Itens: **Escudo de Ouro** (`escudo_ouro`, ouro escovado em leque com faixas de luz) e **Escudo de Lava** (`escudo_lava`, rocha com rachaduras de lava e brasas), R$ 9,90, desligados. Código: `src/lib/cartaEscudo.ts` (contorno, desenho da frente e do verso), `src/lib/carta3d.ts`, `src/componentes/CartaEscudo.tsx` (no `CartaPiloto`, o layout de escudo troca a carta inteira); migration `20261109020000_loja_escudo.sql`. Em aberto: a imagem de compartilhar ainda usa a carta retangular nas cores do fundo; as animações da loja não aparecem no escudo; os outros fundos (Faísca, Chama, Ignição, Mármore); o escudo do paddock, as insígnias e a faixa de conquista na carta em escudo.

**73.7 Em aberto (etapa 2 e revisão).** Abrir para todos (`modulo_loja` = 1) e o link da loja no menu e no perfil; mais itens; termos de uso com a compra de itens digitais (direito de arrependimento de 7 dias do Código de Defesa do Consumidor, estorno); a animação na micro carta do grid (hoje só o perfil); desconto por plano, se um dia fizer sentido.

### 73.9 Tela reorganizada e o nome Garagem (pedido do Vitor em 09/11)
- Na tela, a loja se chama **Garagem** (cabeçalho "Carta do Piloto · Garagem · Cores, escudos e animações para a sua carta."); no código, no banco e nos parâmetros continua "loja".
- Três abas: **Cores** (layouts de cor), **Escudo** (layouts `escudo_*`) e **Animação**; Cores e Escudo ocupam o mesmo lugar na carta (um troca o outro), a animação vai por cima (`categoriaDoItem` em `src/lib/loja.ts`).
- Itens em grade com a amostra (`AMOSTRA_ITEM`), o nome e o preço (ou "Seu"/"Em uso"); tocar prova na carta; uma barra presa embaixo compra (Pix ou cartão) ou usa/tira o item escolhido. Saíram as descrições e os textos explicativos.

### 73.10 Escudo Gojira (pedido do Vitor em 09/11; v2.54.0)
- Terceiro fundo de escudo, **Escudo Gojira** (`escudo_gojira`), inspirado no GT-R R35 ("Gojira"): carbono, metal escovado e linhas verdes, com a traseira do carro e a **foto do piloto na frente do carro** (até a v2.54.0 o carro ficava na frente; trocado a pedido do Vitor em 09/11, v2.54.1). Pensado como **prêmio de campeonato** (o administrador dá o item ao vencedor em `/admin/loja`); no catálogo, R$ 14,90, desligado. O troféu do campeonato fica para depois.
- Arte feita no Gemini (prompt em `docs/loja/prompt-gemini-fundos.md`) em duas imagens, para a foto ficar entre elas: o fundo sem carro e o carro sozinho, recortado e escurecido (`public/loja/gojira/fundo.webp` e `carro.webp`). Sem emblema, placa ou logo da marca. A carta desenha nesta ordem: fundo (sem foto, a raposa), brilho verde, carro apoiado no painel, foto descendo até o painel (com sombra por trás), nota e divisão na faixa de metal da esquerda, nome e pilares no painel escuro, e a borda de metal com a linha verde por dentro.
- **A foto sai sempre sem fundo** nessa carta, para qualquer plano: se o piloto não tem a recortada (seção 48.1a), o site tira o fundo na hora, no aparelho de quem vê (`tirarFundo.ts`, o mesmo do Editar perfil; o motor de ~12 MB só baixa quando aparece uma carta dessas) e nada é gravado. Se o recorte falhar, fica a foto com fundo, esfumada nos lados e no alto. Sem foto, a raposa verde. A foto é lida no canvas com `?cors=1` no endereço (`comCors`), porque o service worker guarda a do `<img>` sem CORS e o canvas não consegue ler essa cópia (v2.54.2; vale também para a imagem de compartilhar).
- Código: `ARTE_ESCUDO`, `ESCUDO_RECORTA_FOTO` e `frenteGojira` em `src/lib/cartaEscudo.ts`; `AMOSTRA_ITEM` e `LAYOUTS` em `src/lib/loja.ts`; `CORES_LAYOUT` em `src/lib/imagemCartaLayout.ts`; migration `20261109030000_loja_escudo_gojira.sql`.

### 73.11 Escudo Vice City (pedido do Vitor em 10/11; v2.62.0)
- Quarto fundo de escudo, **Escudo Vice City** (`escudo_vice_city`): pôr do sol de Miami com palmeiras, placa prateada no canto para a nota e painel prateado embaixo; arte do Vitor (Gemini). **Prêmio do evento VICE CITY BABY** (seção 42.8), fora da venda (desligado no catálogo).
- **Efeito de tazo antigo**, em duas partes, só no 3D: (1) **lenticular**: a arte vira duas camadas (`public/loja/vice_city/moldura.webp`, a moldura com a janela vazada, e `ceu.webp`, o céu com as palmeiras ampliado 1,1×) e o céu desliza por trás da janela conforme o giro e a inclinação, enquanto moldura, foto e texto ficam no lugar; (2) **holográfico**: arco-íris que muda de cor com o ângulo, trama fina de prisma (anéis e linhas em diagonal) e pontinhos que piscam. Sem 3D, as duas camadas juntas, paradas.
- A borda é a da própria arte (a sobra em volta pintada no metal rosé, que emenda com a borda 3D); sem a linha de metal do código. Foto na janela, com um tom leve de pôr do sol (sem foto, a raposa rosa); nota e divisão na placa; nome, linha em degradê roxo, rosa e laranja e os pilares no painel, em roxo escuro.
- Código: `ARTE_ESCUDO` (com `ceu`), `ESCUDO_HOLOGRAFICO`, `frenteViceCity` e `camadaViceCity` em `src/lib/cartaEscudo.ts` (`desenharEscudo` devolve também `camada` e `plana`); `holografico` e `lenticular` em `src/lib/carta3d.ts` (opções `holo` e `camada`); `CartaEscudo.tsx`; `AMOSTRA_ITEM`, `LAYOUTS` e `CORES_LAYOUT`; migration `20261110080000_loja_escudo_vice_city.sql`. Original da arte em `docs/prototipo/VICE CITY BABY/`.

### 73.12 Minhas cartas (pedido do Vitor em 10/11; v2.62.0)
- No **Editar perfil**, quem tem pelo menos um layout da Garagem (comprado ou ganho) vê **"Minhas cartas"**: "Carta do plano" e cada carta que tem; tocar mostra na prévia e "Salvar" grava (`usar_item_carta`). Só o próprio piloto escolhe. Com uma carta escolhida, o "Material da carta" do Elite some.
- **O que o piloto tem vale com a Loja aberta ou fechada:** aparece na carta para todos (`carta_visual` sem a trava do `modulo_loja`) e pode ser escolhido; o catálogo mostra ao dono os itens dele, mesmo desligados. A Loja fechada só esconde o resto e impede comprar. É como chegam os prêmios (seção 42.8).
- Migration `20261110070000_minhas_cartas.sql`; `minhasCartas` em `src/lib/loja.ts`; `src/paginas/PerfilEditar.tsx`; casos novos em `supabase/tests/loja.sql`.

## 74. Fast lobby (pedido do Vitor em 10/11; v2.60.0)
- Para quando o host já está com a galera jogando numa sala: cria o lobby normalmente e marca **"⚡ Fast lobby"** (bloco "Confirmação" do Criar/Editar lobby, GT7, F1 e ACC). Quem entra no grid **já fica com a presença confirmada** (`configuracoes.fast_lobby`; gatilho `confirmar_host_automaticamente`, que já confirmava o host). Ligar na edição confirma quem já está no grid.
- **Amistosa e competitiva**, **horário livre** (o resto do ciclo não muda: código da sala, adiar, fila, 5 min). Na competitiva, quem entra e não corre leva DNS, como sempre.
- **Do Piloto Plus para cima** com as cotas ligadas (`fast_lobby_<plano>`: Piloto 0, os outros 1; `pode_fast_lobby`, gatilho `lobby_fast_conferir`); o lobby secundário copia a opção do original. Parâmetro `modulo_fast_lobby` (0 só administrador, 1 todos; **hoje 1, liberado para todos em 10/11**, migration `20261110030000_fast_lobby_liberado.sql`).
- Site: `OpcaoFastLobby` em `src/componentes/FormLobbyComum.tsx`, `usePodeFastLobby`, linha "Fast lobby" na configuração do lobby, Ajuda.

## 75. Competitiva com carro livre e limites (pedido do Vitor em 13/11; v2.68.0)
- Na competitiva do **GT7**, a categoria ganha a opção **"Livre (sem categoria)"** para todos (antes só o administrador, seção 43). Escolhida, a etapa Carros mostra **"Limites do carro livre"**, com quatro campos **obrigatórios**:
  - **Peso mínimo** (kg, 300 a 3000);
  - **PP máximo** (100 a 2000);
  - **Potência máxima** (cv, 50 a 2000);
  - **Período dos carros**: ano do modelo, de/até (1900 a 2100; o inicial até o final).
- **BoP sempre ligado** (decisão do Vitor em 13/11). Os "Modelos permitidos" (seção 41.1) continuam opcionais.
- O site não sabe o carro de cada piloto: **o host cobra os limites na sala**, e quem correr fora deles leva **DSQ no resultado**, como no PP máximo da amistosa (seção 41.2). PI, print, mínimo de 6 pilotos e DNS são os de toda competitiva.
- A página do lobby mostra "Carro: até 600 PP · até 400 cv · mín. 1.100 kg · 1990 a 2005 (fora disso, DSQ)" na linha das regras principais; o cartão continua "Carro livre · BoP ligado". Mudar os limites avisa grid e fila ("limites do carro").
- **Destaque na tela** (pedido do Vitor em 13/11, v2.68.2), no padrão das regras do host:
  - **Lobbies:** etiqueta laranja "Carro livre · até 600 PP" ao lado de "Competitiva".
  - **Capa da página do lobby:** chip laranja "🏁 Limites do carro", que abre a aba Configuração no cartão dos limites; a faixa dos carros mostra "até 600 PP · BoP ligado"; a aba Configuração diz "limites do carro".
  - **Aba Configuração:** cartão laranja "Carro livre · limites do carro" (mesmo formato do cartão amarelo das regras do host), com os quatro limites em blocos grandes e a frase do DSQ (`itensCarroLivre`, `.ld-limites`).
- Vale também no **lobby salvo** e no **estruturado** (as duas corridas com os mesmos limites). Pôr uma categoria, ou ser amistosa, F1 ou ACC, tira os limites.
- **O administrador** continua podendo criar a competitiva livre **sem BoP e sem limites** (seção 43); se preencher os limites, valem as mesmas regras.
- Liberado pelo parâmetro **`modulo_carro_livre`** (0 só administrador, 1 todos; nasceu em 0; **hoje 1, liberado para todos em 13/11**, migration `20261113010000_carro_livre_todos.sql`).
- **Implementação:** migration `20261113000000_competitiva_carro_livre.sql` (`carro_livre_conferir`, que confere e guarda só as cinco chaves em `configuracoes.carro_livre`; `criar_lobby`, `editar_lobby` e `lobby_salvo_gravar` recriados); site: `conferirCarroLivre`, `textoCarroLivre` e `CARRO_LIVRE_LIMITES` em `src/lib/carros.ts`, `LimitesCarroLivre` em `CriarLobby.tsx`, `CartaoPista.tsx`. Testes: `supabase/tests/carro_livre.sql` ("OK: carro livre passou") e `tests/carros.test.ts`. Os testes `evento.sql` e `lobby_salvo.sql` deixam o `modulo_carro_livre` em 0.

### 75.1 Carro livre na tela inteira (pedido do Vitor em 13/11, pelo esboço https://claude.ai/artifact/TXdDutC3246bAmvnX8dFDF; v2.69.0)
- Telas limpas, sem frases explicando cada botão (pedido do Vitor).
- **Faixa da página do lobby:** o bloco Carros em laranja, com "4 limites ›" (abre a aba Configuração no cartão dos limites).
- **"Seu carro":** cartão laranja com os quatro limites em etiquetas, logo abaixo da faixa, só para quem está no grid ou na fila.
- **Entrar no grid ou na fila:** antes, uma janela com os limites ("Fora dos limites: DSQ") e o botão de entrar.
- **Confirmar presença:** a caixa "Meu carro está dentro dos limites" acende o botão. É só um lembrete: quem corre fora continua levando DSQ.
- **Sugestões do host:** até 3 carros, opcionais, digitados no Criar lobby, um por linha (`configuracoes.carro_livre.sugestoes`); aparecem no cartão dos limites.
- **Motivo do DSQ no resultado** (qualquer lobby): chips opcionais embaixo da lista, para cada DSQ: no carro livre, "Potência acima do limite", "PP acima do limite", "Peso abaixo do limite" e "Carro fora do período"; em todos, "Regra do host". Gravado em `resultado_corrida.motivo_dsq` (até 80 caracteres, só no DSQ) e mostrado no resultado no lugar de "Desclassificado"; a correção parte do que foi publicado.
- **Implementação:** migration `20261113020000_carro_livre_destaque.sql` (coluna `motivo_dsq`, `publicar_resultado` e `carro_livre_conferir` recriados); site: `etiquetasCarroLivre`, `sugestoesDigitadas` e `motivosDsq` em `src/lib/carros.ts`, `LobbyDetalhe.tsx`, `ConfiguracaoLobby.tsx`, `Resultado.tsx`, `CriarLobby.tsx`. Testes: `carro_livre.sql` (sugestões), `fluxo_completo.sql` (motivo do DSQ) e `tests/carros.test.ts`. Os testes `fluxo_completo`, `carro_dupla` e `editar_lobby` deixam o `modulo_carro_livre` em 0 (a competitiva sem categoria ainda é o caso de erro deles).

## 76. Raposa acelerando nas telas de carregamento (pedido do Vitor em 13/11; v2.70.0)
- O `Carregando` (antes só o texto "Carregando…") passa a mostrar a **raposa pilotando um carro e soltando fumaça**: animação **Lottie** vetorial (`public/carregando/raposa.json`, feita no LottieFiles pelo Vitor), loop de 2 s, em todas as telas que carregam.
- O player do Lottie (versão leve, `lottie-web/build/player/lottie_light`) é carregado **só quando a tela de carregamento aparece** (import dinâmico, pedaço à parte de ~48 KB gzip), para não pesar no pacote inicial. Com "reduzir movimento", mostra o primeiro quadro parado.
- `src/componentes/RaposaCorrendo.tsx` (aceita `tamanho`); estilos `.rc*` em `src/estilo.css`. `Carregando` aceita um `texto` opcional. A arte fica em `public/carregando/`; para trocar a animação, basta pôr outro `raposa.json`.


## 77. Puxar para atualizar (pedido do Vitor em 13/11; v2.71.0, no ar desde 13/11, 22:11)
- **Por quê:** o banco travou no pico de 11/11 e de 13/11 (21:44, duas competitivas largando juntas) com as telas se recarregando sozinhas para todo mundo. Agora quem atualiza é o piloto.
- **Sem recarga automática, com o puxar:** Início, Lobbies, Minhas corridas, campeonato publicado e painel do comissário (antes, a cada 30 ou 60 s). Ganham o puxar também o perfil, o Ranking e o paddock (que já não se recarregavam).
- **Página do lobby:** puxar sempre; recarga automática **só de `confirmacao_min_antes` (30) min antes até 2 min depois da largada**, a cada 60 s (antes, sempre a cada 30 s).
- **Sem o puxar:** formulários (Criar/Editar lobby, Editar perfil, Configurações, Personalizar paddock, rascunho do campeonato), envio do resultado, relatar problema, telas 3D/stories e as do administrador. Não começa num campo de texto, com janela por cima nem em algo com `data-sem-puxar`.
- **Regras do gesto:** só a partir do topo da tela; puxa com resistência e solta acima de 70 px; a raposa (Lottie) aparece enquanto busca. Puxar de novo antes de 5 s só anima (não pede ao banco). Voltar ao app depois de 1 min fora atualiza sozinho, uma vez. O recarregar do navegador ao puxar fica desligado (`overscroll-behavior-y: contain`).
- **Sininho dos avisos:** de 1 min para 3 min.
- **Micro tutorial** (`TutorialPuxar.tsx`, chave `puxar_atualizar` em `piloto.novidades_vistas`): todos veem uma vez, inclusive contas novas; a raposa fazendo joinha e um celular com a página do lobby sendo puxada. Prévia em `/admin/previa-puxar`.
- Código: `src/componentes/PuxarParaAtualizar.tsx` (prop `aoAtualizar`); estilos `.pa` e `.tp*` em `src/estilo.css`. O `useDados` separa a primeira carga da recarga, para ligar e desligar a recarga sem a tela piscar.

## 78. Painel do paddock (pedido do Vitor em 16/11; esboço `docs/prototipo/paddock-painel.html`; etapas 1 e 2 no código em 16/11, ainda não publicadas)

Aba **Painel** na página do paddock, entre Membros e Gestão, para o líder tomar decisões (principalmente nos campeonatos) com os dados dos membros. Não muda regra de corrida nem de PI; tudo é calculado na leitura.

### 78.1 Quem vê
- O **líder** e o **moderador com a permissão nova "Ver painel"** (`painel`, pílula nas permissões do Personalizar). O administrador vê tudo.
- Os outros membros não veem a aba.

### 78.2 O que conta
- Só **quem é membro hoje** (ex-membro não aparece).
- Duas origens: **lobbies do paddock** (os privados, criados por qualquer membro, inclusive as etapas de campeonato) e **lobbies do líder** (os públicos criados pelo líder; `lobby.criado_por`). O lobby privado do líder conta só como do paddock. Corrida em lobby público de outro host não entra.
- Competitivas e amistosas juntas.
- **Período** em pílulas: 30 dias, turno atual, desde que entrou no paddock.
- Os dois cartões das origens filtram a tela (frequência, presença, posição média, barras e ranking); tocar de novo volta a "Tudo". O **PI** é sempre o do piloto na plataforma.
- **Ativo** = correu numa das duas origens nos últimos 14 dias.

### 78.3 Visão Geral
- 4 números: membros ativos, corridas (com a variação contra o período anterior), presença (largou ÷ entrou no grid) e corridas por ativo.
- Corridas por semana (8 semanas), com as duas origens empilhadas.
- Atenção: sumidos há 14+ dias, DNS em alta (2+ no período), quem entrou no período.
- Ranking interno ordenado por Frequência, Presença, Posição média, PI, Campeonatos, Conduta ou Host; filtro Todos / Apoiadores / Pilotos; anel do avatar na cor da divisão.
- **Baixar planilha** (CSV) para todos que veem o painel.

### 78.4 Ficha do membro
Folha ao tocar no membro: divisão, apoiador, controle ou volante; corridas, presença, posição média; frequência em 12 semanas; assiduidade (terminou, DNF/DSQ, saiu antes da largada, DNS); últimas corridas; corridas por origem; etapas de campeonato; vitórias e pódios; PI; melhor volta média na pista mais corrida; quanto tempo antes confirma presença; lobbies como host; conduta (**só o número de procedentes**, sem a faixa da ficha de conduta); desde quando é membro. Botões: Ver perfil e marcar/tirar apoiador.

### 78.5 Visão Campeonatos
- Pílulas com os campeonatos do paddock (o atual e os encerrados), cartão com a próxima etapa e a barra das etapas.
- 4 números: presença nas etapas, DNS, vantagem do 1º sobre o 2º, pontos em jogo (pontos do 1º lugar da tabela do campeonato × etapas que faltam).
- Classificação com uma coluna por etapa (posição, DNS, "—" para quem faltou sem DNS, etapa por vir). Campeonato **por PI**: uma classificação por divisão; **por inscrição**: uma só. Só a tabela (sem gráfico de evolução).
- Atenção: quem faltou a 2+ etapas e membros ativos fora do campeonato.

### 78.6 Ritmo por pista
Entrada da visão Campeonatos: escolhe a pista (as que o paddock correu) e a categoria; mostra a **média das melhores voltas** (`resultado_corrida.melhor_volta_ms`) de cada membro no período, a diferença para o mais rápido e o corte Ouro / Prata pela metade. "Usar no campeonato" (levar a ordem para o rascunho) fica para a etapa 2.

### 78.7 Etapas
1. Banco (leitura do painel e da ficha, permissão `painel`) + aba Painel com a visão Geral e a ficha. Migration `20261116000000_painel_paddock.sql` (`painel_paddock`, `painel_paddock_membro`, internas `painel_paddock_base` e `painel_paddock_inicio`); tela `src/componentes/PainelPaddock.tsx`; regras puras em `src/lib/painelPaddock.ts`; a folha do paddock saiu para `src/componentes/FolhaPaddock.tsx`.
2. Visão Campeonatos e Ritmo por pista. Migration `20261116010000_painel_paddock_ritmo.sql` (`painel_paddock_ritmo`); a visão Campeonatos lê `campeonato_classificacao`, `campeonato_lobby` e `campeonato_inscricao` (sem função nova); tela `src/componentes/PainelCampeonatos.tsx`. No Ritmo, o corte escolhe de 1 a 4 lobbies (Ouro, Prata, Bronze, Cobre), divididos por igual. Titular = inscrito que não é reserva; "faltou" = etapa feita sem aparecer ou com DNS.
3. Depois: "Usar no campeonato" (levar a ordem do ritmo para o rascunho).

Testes: `tests/painelPaddock.test.ts` e `supabase/tests/painel_paddock.sql` ("OK: painel do paddock passou").

## 79. Exposição das pinturas do campeonato (pedido do Vitor em 16/11; para a Copa GOJIRA; v2.78.0)

- **Genérica:** qualquer campeonato pode ter a sua (`exposicao_pintura`, uma por campeonato). Só o administrador abre ou muda os prazos (`abrir_exposicao_pintura(campeonato, envio_ate, votacao_de, votacao_ate)`, pelo banco, sem tela). A da **Copa GOJIRA** é aberta na migration: envio e votação abertos desde a publicação até **05/12, 23:59** (fim do dia da última etapa).
- **Quem expõe:** só quem está inscrito no campeonato (titular ou reserva; `campeonato_inscricao`), até **3 fotos** e um nome opcional (até 40 caracteres); troca as fotos e tira a pintura enquanto o envio está aberto. **Criação autoral** (pedido do Vitor em 16/11, v2.78.2): para expor pela primeira vez ou pôr foto nova, o piloto marca "Declaro que a pintura é criação minha, autoral, e não cópia de outro designer"; sem marcar, o botão fica desligado (só na tela; o banco não guarda o aceite). Saiu do campeonato (a inscrição some), a pintura e os votos nela saem junto. O banco e o Storage conferem (`salvar_pintura`, `pode_enviar_pintura`).
- **Quem vota:** qualquer piloto do app (conta sem exclusão pedida), **um voto por exposição**, que pode trocar ou tirar até a votação fechar; nunca na própria pintura (`votar_pintura`; `pintura_voto`).
- **Placar escondido** durante a votação: o piloto vê só o próprio voto; o administrador vê a contagem. Depois do prazo, todos veem os votos, a posição e o **vencedor** (mais votos; no empate, quem enviou a pintura primeiro). O **prêmio é entregue à mão** pelo administrador.
- **Moderação:** o administrador tira qualquer pintura, a qualquer hora (`apagar_pintura` com o piloto).
- **Tela em stories** (esboço aprovado pelo Vitor em 16/11, `docs/prototipo/pinturas-tela.html`, artefato https://claude.ai/artifact/7Hf9yabAGBByVFWrGhetu7): `/pinturas/<campeonato>` (`src/paginas/ExposicaoPinturas.tsx`, `src/componentes/StoriesPinturas.tsx`, regras em `src/lib/pinturas.ts` e `src/lib/pinturasRegras.ts`) mostra os círculos dos pilotos (anel colorido = ainda não visto neste aparelho), "▶ Ver as pinturas" e, para o inscrito, "Sua pintura" com Editar. Os stories ocupam a tela cheia: uma barrinha por foto, 5 s cada; toque à direita avança, à esquerda volta, segurar pausa, dois toques vota; depois da última foto, o próximo piloto. A foto deitada aparece inteira, com ela mesma desfocada no fundo. Botão "Votar nesta pintura" / "Mudar meu voto para esta" / "✓ Seu voto · tocar tira". **Ordem sorteada e fixa por piloto** durante a votação (para a primeira não levar vantagem, `ordemDoPiloto`); fechada, do 1º ao último, com posição e votos.
- **Cartão no Início** e na página do campeonato, com o círculo de story (foto da pintura mais recente); o toque já abre os stories (`CartaoExposicaoPinturas.tsx`, `exposicoes_pintura_abertas`).
- **Aviso a todos** (seção 6.2): tela por cima do app, uma vez por piloto (também contas novas), enquanto a votação da Copa estiver aberta e o módulo ligado: "Ver as pinturas", "Expor minha pintura" (inscrito) e "Agora não" (`NovidadePinturas.tsx`, chave `pinturas_copa_gojira`; prévia em `/admin/previa-pinturas`). O aviso com push (`enviar_novidade`) só sai quando o Vitor mandar.
- **Fotos:** espaço público `pinturas`, pasta `<campeonato>/<piloto>/`, reduzidas no aparelho para 1600 px no lado maior (WebP), até 1,5 MB.
- **Liberação:** parâmetro `modulo_exposicao_pintura` (0 só o administrador, 1 todos; nasce 0; **1 desde 16/11**, migration `20261116030000_exposicao_pinturas_liberada.sql`). Push de teste ao Vitor em 16/11; o push a todos só quando ele mandar.
- Migration `20261116020000_exposicao_pinturas.sql`; teste `supabase/tests/exposicao_pinturas.sql` ("OK: exposição passou").

## 80. Destaques da corrida e Piloto do dia (pedido do Vitor em 24/11; etapa 1 no código em 24/11, ainda não publicada)

Esboço `docs/prototipo/destaques-desafios-tela.html` (artefato https://claude.ai/artifact/3AHcydAGzwvVGpMi5vXUQw), junto com o módulo Desafios de tempo (seção 81, ainda só ideia).

**80.1 Piloto do dia** (decidido com o Vitor em 24/11; automático, sem votação):
1. quem largou na pole e venceu;
2. se ninguém fez isso, quem mais ganhou posições (posição de largada − chegada); empate: quem terminou na frente.

Quem vence sem largar na pole sempre ganhou posição, então com o grid completo sempre há Piloto do dia. Com o grid incompleto (o vencedor sem posição de largada) e ninguém subindo, fica sem. Um por corrida; no multiclasse, um por classe (posição e largada dentro da classe).

**80.2 Os outros destaques:**
- **Hat-trick:** pole, vitória e volta mais rápida (no lugar do Ponta a ponta e da Volta mais rápida).
- **Ponta a ponta:** largou em 1º e venceu.
- **Rei das ultrapassagens:** mais posições ganhas, no mínimo `destaque_rei_minimo` (3); empate: quem terminou na frente. Não aparece quando é o próprio Piloto do dia. É o saldo de posições, não o número de ultrapassagens (o print não mostra).
- **Do fundo ao pódio:** largou na metade de trás e terminou no top 3, ganhando posição; só com 6 ou mais no grid; se mais de um, o que largou mais atrás.
- **Volta mais rápida:** a menor melhor volta entre quem não foi desclassificado; empate, ninguém leva.

**80.3 Onde vale:** competitiva que valeu PI (`modo_pi` = completo) e corrida de Liga (etapa de campeonato). Amistosa e competitiva que virou amistosa ficam de fora. Só conta quem terminou (FIN). Sem o grid de largada (bloco "Classificação", seção 46), só a Volta mais rápida. Não mexe no PI (os bônus de pole e posição ganha do cálculo 4.3 seguem como estão).

**80.4 Cálculo:** na leitura, no site (`src/lib/destaques.ts`, testes em `tests/destaques.test.ts`); nada guardado, então a correção do comissário (e a penalidade do incidente, que já mexe no resultado) refaz sozinha. Tela: bloco em cima da ordem de chegada, na aba Resultado do lobby (`src/componentes/DestaquesCorrida.tsx`). **Um cartão por piloto** (teste de usabilidade de 24/11 com as 90 competitivas e Ligas dos últimos 30 dias: em 56 o mesmo piloto aparecia em dois ou três cartões): os outros destaques do piloto viram etiquetas no cartão dele (`cartoesDaCorrida`); no Piloto do dia por pole e vitória, o Ponta a ponta não aparece (já está dito). Nos dados reais, a pole venceu em 40 de 78 corridas com grid, e o bloco fica com 1 a 3 cartões.

**80.5 Liberação:** parâmetro `modulo_destaques` (nasce 0, migration `20261124000000_destaques_corrida.sql`). Desde 28/11, três níveis: 0 só o administrador, 1 a corrida de Liga para todos, 2 também a competitiva que valeu PI. A migration `20261128020000_destaques_liga.sql` põe 1 (pedido do Vitor: a Liga primeiro).

**80.7 Revelação do Piloto do dia** (28/11; esboço aprovado pelo Vitor, artefato https://claude.ai/artifact/2aRLbiqaDYX9wrVcQTfa2i): só na corrida de Liga. Na primeira vez que o piloto abre o resultado neste aparelho (guardado no navegador, por corrida e classe), a tela escurece, faíscas giram até virar uma esfera de energia (1,3 s), ela explode (clarão e onda de choque) e a Carta do Piloto do dia salta no centro, com a energia correndo pela borda e faíscas em volta; embaixo, "Piloto do dia", nome, motivo, etiquetas e "Ver resultado". Tocar pula para a carta; Esc fecha; a estrela do cartão (pulsando) toca de novo. Com "reduzir movimento", a carta aparece parada. Piloto do dia sem conta: sem revelação. `src/componentes/RevelacaoPilotoDoDia.tsx` (canvas), CSS `.pdd*`.

**80.6 Próximas etapas:** (2) aba Destaques no perfil, com a contagem de cada destaque e os recordes do piloto (maior subida, posições ganhas no turno), por uma função de leitura no banco com a mesma regra; (3) a estrela do Piloto do dia na micro carta do grid e o aviso ao eleito; depois, níveis de insígnia.

## 81. Desafios de tempo (ideia de 24/11; ainda não começado)

Decidido com o Vitor em 24/11: **livre para todos** (sem cota por plano), **ranking por pista** (por traçado e categoria), e a volta **só vale com o print do tempo no GT7**, que precisa mostrar em algum lugar o **nome no GT7 ou o ID da PSN** do piloto (a leitura pela IA confere contra o cadastro). Em aberto: conferência do comissário no top 10 ou só por contestação; o Desafio da semana junto e o prêmio (Top 3 geral ou por divisão). Telas no esboço da seção 80.

## 82. Pilotos do lobby no menu lateral (pedido do Vitor em 29/11; esboço `docs/prototipo/lobby-lateral-tela.html`, aprovado em 29/11; v2.88.0, no ar desde 29/11)

Ideia do Vitor: na página do lobby, os pilotos ficam num **menu lateral**, como a lista de membros do Discord, e tocar num piloto abre o **cartão** dele. A página fica com as informações do lobby.

**82.1 Página do lobby.** Mesma ordem de hoje (seção 52.1, `LobbyDetalhe.tsx`): capa (etiquetas, compartilhar, nome, horário com "começa em" e "corrida às", host), faixa pista · carros · corrida, avisos (evento, etapa, multiclasse, secundário…), código da sala conforme quem vê, Discord do lobby e do Racing Ignition, Configuração (seção 52.1a, o visual da v2.82.0) e Gerenciar lobby para o host. O que muda:
- **Saem as abas Grid · Configuração.** A Configuração fica direto na página, com o título "Configuração".
- **Botão dos pilotos na capa**, na linha do host: as três primeiras bolinhas do grid na cor da divisão, "11 de 16" e a seta. Arrastar a partir da borda direita da tela também abre o menu.
- **"Presença confirmada · Sair do grid"** (e as outras linhas de "minha situação": fila, removido, trocar de classe) sobe para logo depois do código da sala.
- **Depois da corrida**, o Resultado (com os destaques, os prints e a contestação) entra antes da Configuração. Ainda não desenhado.

**82.2 Menu lateral.** Abre pela direita, por cima da página (80% da largura, véu escuro atrás; toque no véu fecha). Cabeçalho "Pilotos" com o resumo ("11 de 16 no grid · 8 confirmados · 2 na fila"), uma barrinha das vagas (verde confirmado, cinza sem confirmar, vazia livre) e a busca. Lista em grupos: **Host**, **Confirmados**, **Sem confirmar** e **Fila** (com a posição, mais apagada). Cada linha: foto com a borda na cor da divisão e a bolinha de presença (verde se confirmou), ID da PSN, divisão e o carro (carro livre ou carro da dupla, quando houver) e a nota da carta à direita. Multiclasse: um grupo por classe; dupla: o selo do time na linha.

**82.3 Cartão do piloto.** Sobe de baixo, por cima do menu: faixa no topo na cor da divisão com o nome da divisão, mini carta com a nota, ID da PSN e o PI (quem está em avaliação: "Em avaliação", sem PI), etiquetas (confirmado ou sem confirmar, ou a posição na fila; carro; paddock; controle ou volante), corridas, vitórias, pódios e % de pódio, as três insígnias em destaque e os botões **Ver perfil** e **Comparar comigo** (o Comparar segue o plano, seção 40.6). Para o host, embaixo: **Confirmar** (sem confirmar), **Passar o host** (confirmado), **Subir para o grid** (fila) e **Remover** (com a janela de hoje). Fechar: o ✕ ou tocar no véu.

**82.4 Como ficou no código (29/11):** `src/componentes/PilotosLobby.tsx` (`BotaoPilotos`, `PilotosLobby`, o cartão) e `LobbyDetalhe.tsx`. O grid fica só no menu, também no computador. Os números do cartão vêm de `carta_piloto`, lida ao abrir o cartão (corridas, vitórias, pódios e poles; o paddock da carta). A ordem da página: capa, faixa, avisos, código, a situação de quem está no lobby (ou o Resultado, depois da corrida), Relatar um problema, os Discords, a Configuração e o Gerenciar. Os grupos "Confirmados" e "Sem confirmar" só aparecem com a confirmação aberta; antes dela e depois da largada, um grupo "Grid". Esc fecha o cartão e depois o menu. Falta: as três insígnias em destaque no cartão e conferir no celular.
