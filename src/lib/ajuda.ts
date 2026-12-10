/**
 * Conteúdo da página Ajuda (seção 56): tópicos com perguntas e respostas e a busca.
 * Parte pura (testes em `tests/ajuda.test.ts`); a tela é `src/paginas/Ajuda.tsx`.
 * Desde 24/10 a cobrança está aberta (seção 29): o tópico Planos explica os planos, e as respostas que dependem do plano dizem isso.
 */

/** O que a pessoa enxerga; tópico com `exige` só aparece com a liberação ligada. */
export type Liberacao = 'pi' | 'paddock' | 'incidente' | 'agenda' | 'estruturado' | 'planos' | 'f1';

export interface Pergunta {
  p: string;
  /** Um parágrafo ou uma lista (cada item vira um ponto da lista). */
  r: string | string[];
}

export interface Topico {
  id: string;
  titulo: string;
  descricao: string;
  exige?: Liberacao;
  perguntas: Pergunta[];
}

export const TOPICOS: Topico[] = [
  {
    id: 'conta',
    titulo: 'Conta e primeiros passos',
    descricao: 'Cadastro, senha, app no celular e avisos',
    perguntas: [
      {
        p: 'Como crio minha conta?',
        r: [
          'Na tela de entrar, toque em "Criar conta".',
          'Digite o seu ID da PSN: ele é o seu nome no app e não pode repetir.',
          'Informe o nome que aparece no resultado do GT7 (pode ser diferente do ID da PSN).',
          'Use um e-mail que você abre e uma senha com 8 ou mais caracteres, com letra e número.',
          'Abra o link de confirmação que chega no e-mail (confira o spam).',
        ],
      },
      {
        p: 'O e-mail de confirmação não chegou. E agora?',
        r: [
          'Confira a caixa de spam e a aba Promoções.',
          'Espere alguns minutos e tente entrar de novo.',
          'Se não chegar, fale com a organização pelo Instagram @racingignition com o seu ID da PSN.',
        ],
      },
      {
        p: 'Esqueci a senha.',
        r: 'Na tela de entrar, toque em "Esqueci a senha" e abra o link que chega no e-mail. Se o e-mail da conta estiver errado, o link não chega: fale com a organização.',
      },
      {
        p: 'Como troco a senha, a foto, o ID da PSN ou o nome no GT7?',
        r: [
          'Senha: Perfil → Configurações → Trocar senha (pede a senha atual).',
          'Foto, ID da PSN (ou Gamertag), nome no GT7 e frase: Perfil → Editar perfil.',
          'O ID da PSN dá para trocar uma vez a cada 30 dias, se o novo não estiver em uso por outro piloto. O PI e as corridas continuam com você.',
        ],
      },
      {
        p: 'Como excluo minha conta?',
        r: [
          'Perfil → Configurações → Excluir minha conta (pede a sua senha).',
          'A conta fica parada por 15 dias: nesse tempo, é só entrar e tocar em "Reativar minha conta".',
          'Depois disso, ela é excluída de vez: ID da PSN, nome no GT7, e-mail, foto, banner e frase são apagados.',
          'Os resultados das corridas continuam, como "Piloto removido", para não mudar o PI dos outros.',
        ],
      },
      {
        p: 'Como instalo o app no celular?',
        r: [
          'iPhone: no Safari, toque em Compartilhar e escolha "Adicionar à Tela de Início". Abra pelo ícone da raposa.',
          'Android: no Chrome, toque nos três pontos e escolha "Instalar app" ou "Adicionar à tela inicial".',
          'Não precisa de loja de aplicativos.',
        ],
      },
      {
        p: 'Como recebo as notificações?',
        r: [
          'Vá em Perfil → Configurações → Avisos e notificações e ligue as notificações.',
          'No iPhone, as notificações só funcionam com o app instalado na Tela de Início.',
          'Os avisos também ficam no sininho, no topo da tela.',
        ],
      },
      {
        p: 'Recebo aviso de todo lobby novo?',
        r: [
          'Sim: cada lobby público criado manda um aviso para todos os pilotos. O lobby do paddock avisa só os membros.',
          'Para não receber, vá em Avisos e desligue "Lobby novo".',
        ],
      },
    ],
  },
  {
    id: 'lobbies',
    titulo: 'Entrar num lobby',
    descricao: 'Grid, fila, confirmação de presença e código da sala',
    perguntas: [
      {
        p: 'Como entro numa corrida?',
        r: 'Em Lobbies, escolha a corrida e toque em "Entrar". Se o grid estiver cheio, você vai para a fila de espera e sobe sozinho quando abrir uma vaga, já com a presença confirmada.',
      },
      {
        p: 'Qual a diferença entre competitiva e amistosa?',
        r: [
          'Competitiva: vale PI e ranking, tem resultado oficial e faltas (DNS) contam.',
          'Amistosa: não mexe no PI, não conta falta e o resultado é opcional.',
          'Uma competitiva que larga com menos de 6 pilotos no grid vira amistosa na largada.',
        ],
      },
      {
        p: 'Quando preciso confirmar a presença?',
        r: [
          'A confirmação abre 30 min antes do início do lobby.',
          'Toque em "Confirmar presença" na página do lobby.',
          '5 min antes, quem não confirmou perde a vaga para a fila (se houver fila).',
          'Quem sobe da fila já entra confirmado: não precisa confirmar.',
          'Se o host adiar, as confirmações continuam valendo.',
          'No fast lobby (⚡), quem entra no grid já fica confirmado.',
        ],
      },
      {
        p: 'O que é o fast lobby?',
        r: [
          'Para quando a galera já está na sala do jogo: o host cria o lobby normalmente e marca "⚡ Fast lobby" em "Confirmação".',
          'Quem entra no grid já fica com a presença confirmada, sem esperar a confirmação abrir.',
          'Vale na amistosa e na competitiva. Na competitiva, quem entra e não corre leva DNS, como sempre.',
          'É do Piloto Plus para cima.',
        ],
      },
      {
        p: 'Onde vejo o código da sala?',
        r: 'Na página do lobby, só para quem está no grid. O host coloca o código até a confirmação abrir. Se ele trocar o código (a sala caiu, por exemplo), você recebe um aviso com o código novo.',
      },
      {
        p: 'Posso sair do lobby?',
        r: [
          'Pode, até a largada: "Sair do grid" ou "Sair da fila", na página do lobby.',
          'Na competitiva, sair do grid nos últimos 15 min antes do início do lobby dá DNS (−25 PI), a não ser que tenha alguém na fila: aí a vaga vai para ele e você sai sem penalidade. Antes dos 15 min, sai sem penalidade.',
          'Quem fica no grid e não corre também leva DNS. Se não for correr, saia cedo.',
          'O host não sai do próprio lobby: para ele, sair é cancelar o lobby.',
        ],
      },
      {
        p: 'O que são as "Regras extras" do host?',
        r: 'São regras que o host escreveu para aquele lobby (até 5). Aparecem no cartão da pista e ao entrar. Quebrar uma regra do host pode dar DSQ.',
      },
      {
        p: 'O que é o lobby secundário?',
        r: 'Quando a fila de espera chega a 6 pilotos ou mais, um piloto da fila pode criar um lobby igual (mesma pista, mesmas regras e mesmo horário) e virar o host. Os outros da fila recebem o convite para ir junto.',
      },
      {
        p: 'Como funciona o lobby multiclasse?',
        r: [
          'Gr.3 e Gr.1 na mesma sala, com metade das vagas para cada classe e uma fila para cada.',
          'Ao entrar, você escolhe a classe; dá para trocar se houver vaga na outra.',
          'Cada classe tem o seu vencedor e a sua pole. Na competitiva, o PI é calculado dentro da classe.',
          'Carros Gr.1 VGT são proibidos.',
          'O host pode informar os modelos válidos de cada classe; a lista aparece na aba Configuração do lobby.',
          'Criar lobby multiclasse é do Piloto Elite em diante; entrar é para todos.',
        ],
      },
    ],
  },
  {
    id: 'agenda',
    titulo: 'Provas em horários perto',
    descricao: 'Provas perto uma da outra e a duração do lobby',
    exige: 'agenda',
    perguntas: [
      {
        p: 'Por que não consigo entrar no grid de um lobby?',
        r: [
          'Se você já está no grid de outro lobby com horário perto, o site não deixa entrar: os dois horários se cruzam.',
          'A mensagem mostra em qual lobby você está e até que horas ele vai.',
          'Para entrar no novo, saia do outro primeiro (lembre das regras de saída e do DNS).',
        ],
      },
      {
        p: 'Como o site sabe até que horas vai um lobby?',
        r: [
          'Soma o tempo de qualificação, a corrida e uma margem.',
          'Na competitiva, o host informa o tempo de qualificação ao criar o lobby (obrigatório).',
          'Corrida em minutos: os minutos mais uma volta. Corrida em voltas: as voltas vezes o tempo de volta da pista, tirado dos resultados já enviados no site. Sem a duração, o site conta 45 minutos.',
          'É uma estimativa: aparece como "até ~22:00".',
        ],
      },
      {
        p: 'Posso entrar na fila de um lobby com horário perto?',
        r: [
          'Pode. Mas, se abrir vaga, você só sobe se não estiver mais no grid do outro lobby.',
          'Se você entrar no grid de um lobby, sai sozinho das filas dos lobbies com horário perto, e chega um aviso.',
        ],
      },
      {
        p: 'O host adiou e agora tenho duas provas no mesmo horário. E agora?',
        r: 'Ninguém é tirado do grid por causa do adiamento: chega um aviso e você escolhe de qual sair.',
      },
    ],
  },
  {
    id: 'host',
    titulo: 'Criar e organizar',
    descricao: 'Criar lobby, código da sala, adiar, editar e passar o host',
    perguntas: [
      {
        p: 'Como crio um lobby?',
        r: 'Em Lobbies, toque em "Criar lobby". Primeiro escolha onde: Público (qualquer piloto entra) ou Privado (num paddock seu, só os membros entram; do Piloto Plus em diante). Depois, pista, categoria, horário, vagas e as regras. Você vira o host e já entra no grid com a presença confirmada.',
      },
      {
        p: 'O que a competitiva exige?',
        r: [
          'Uma categoria Gr. e BoP ligado (na F1: carros da F1 ou da F2 com performance igual, e uma corrida só).',
          'Ou, no GT7, carro livre (sem categoria) com BoP ligado e quatro limites: peso mínimo, PP máximo, potência máxima e período dos carros. Quem correr fora deles é desclassificado (DSQ) pelo host.',
          'Pneus permitidos só de Corrida (Duro, Médio, Macio).',
          'Parada obrigatória informada.',
          'Mínimo de 6 pilotos no grid na largada.',
          'Qualquer piloto cria competitiva, sem limite; entrar é para todos.',
        ],
      },
      {
        p: 'Até quando coloco o código da sala?',
        r: [
          'Até a confirmação de presença abrir, 30 min antes do início do lobby.',
          'Se o lobby chegar ao início sem código, ele é cancelado e ninguém do grid é punido.',
          'Na competitiva com 6 ou mais pilotos no grid, o host perde 25 PI. Na competitiva com menos de 6 e na amistosa, o lobby só é cancelado.',
          'Você recebe lembretes 30 e 5 min antes.',
        ],
      },
      {
        p: 'Posso adiar, editar ou cancelar?',
        r: [
          'Sim, até a largada, em "Gerenciar lobby".',
          'Editar muda tudo menos o tipo e o horário; o grid e a fila recebem aviso do que mudou.',
          'Adiar não apaga as confirmações de presença.',
        ],
      },
      {
        p: 'Como tiro um piloto do grid?',
        r: 'Na lista do grid, toque em "Remover" ao lado do nome, até a largada. Ele não leva DNS, a vaga vai para a fila e ele não pode voltar àquele lobby.',
      },
      {
        p: 'Posso passar o host para outro piloto?',
        r: 'Sim, uma vez por lobby e até a largada: convide um piloto do grid em "Gerenciar lobby". Se ele aceitar, vira o host (com o código da sala dele) e você fica no grid como piloto.',
      },
      {
        p: 'Quero só organizar, sem correr. Dá?',
        r: 'Dá: use o botão "host não pontua". Você continua no grid como organizador, fica fora do resultado e não leva DNS.',
      },
      {
        p: 'Como coloco o link do Discord no lobby?',
        r: [
          'No Criar lobby (ou no Editar lobby), em "Regras, região, código e Discord", cole o convite do servidor.',
          'Só vale convite do Discord: discord.gg/… ou discord.com/invite/….',
          'Quem vê o lobby ganha o botão "Discord do lobby" na página dele.',
        ],
      },
      {
        p: 'Como reaproveito a configuração de um lobby?',
        r: 'No Criar lobby, use "Salvar como modelo" e, da próxima vez, "Usar modelo". Também dá para salvar pelo "Gerenciar lobby" (se você é o host) ou no fim da página de qualquer lobby, mesmo que você não tenha corrido nele. Quantos modelos você guarda depende do seu plano (do Piloto Plus em diante).',
      },
    ],
  },
  {
    id: 'resultado',
    titulo: 'Resultado da corrida',
    descricao: 'Print, leitura automática, prazos e amistosa',
    perguntas: [
      {
        p: 'Quem envia o resultado?',
        r: 'O host, depois da corrida, em "Enviar resultado" na página do lobby. Na competitiva, o print do resultado do jogo é obrigatório: ele é a prova.',
      },
      {
        p: 'Como funciona a leitura do print?',
        r: [
          'Toque em "Ler o print": o app monta um rascunho com a ordem e o status de cada piloto.',
          'Confira e ajuste o rascunho antes de publicar; nada sai sozinho.',
          'Também dá para montar a ordem à mão, com as setas.',
        ],
      },
      {
        p: 'Apareceu no print um piloto que não estava no lobby.',
        r: [
          'Marque "Não estava no lobby: fora do resultado". Ele fica fora do resultado, o PI dele não muda e o nome fica registrado na corrida.',
          'Se ele entrou para quebrar o galho, toque em "incluir como substituto": ele entra nas posições e o PI conta normalmente.',
          'Só entra como substituto quem a leitura do print achou e tem conta no Racing Ignition (o nome do print precisa ser o ID da PSN, o nome no GT7 ou o EA ID dele). Quem não está no print não entra de jeito nenhum.',
        ],
      },
      {
        p: 'E se o host não enviar o resultado?',
        r: [
          'Competitiva: 24 h depois da largada, ela vai para os comissários.',
          '7 dias depois da largada sem resultado, ela é cancelada.',
          'Amistosa: o resultado é opcional; ela encerra sozinha 2 h depois do início ou pelo host.',
        ],
      },
      {
        p: 'O que é a classificação no envio do resultado?',
        r: 'Opcional: o host informa a ordem de largada. Com ela, a pole ganha +2 e quem terminou à frente de onde largou ganha +0,5 por posição, até +3.',
      },
    ],
  },
  {
    id: 'pi',
    titulo: 'PI, ranking e divisões',
    descricao: 'Como o PI sobe e desce, turnos e divisões',
    exige: 'pi',
    perguntas: [
      {
        p: 'O que é o PI?',
        r: 'PI (Pontos Ignition) é o rating dos pilotos. Todo piloto começa com 1200, e só as competitivas mexem nele. O guia completo, em PDF, está em Ranking → "Como funciona".',
      },
      {
        p: 'Quantos pontos vale cada corrida?',
        r: [
          'Entre quem terminou, o 1º leva 25 e o último 0; as posições do meio caem por igual.',
          'Não terminou (DNF) ou foi desclassificado (DSQ): −15.',
          'Estava no lobby e não correu (DNS): −25.',
          'Quem termina nunca perde, mesmo em último.',
          'Terminou na frente de pilotos de divisões acima da sua? Ganha o bônus de superação (veja abaixo).',
        ],
      },
      {
        p: 'O que é o bônus de superação?',
        r: [
          'Para cada piloto de divisão acima da sua que ficar atrás de você (terminou atrás, DNF ou DSQ), você ganha pontos por degrau de diferença: Faísca na frente da Ignição são 3 degraus.',
          'Faísca: +2 por degrau. Chama: +1,5. Combustão: +1. Máximo de +6 por corrida.',
          'Vale para quem terminou a corrida e não é multiplicado nas corridas de evento.',
        ],
      },
      {
        p: 'Como entro no ranking?',
        r: [
          'Nas suas 5 primeiras competitivas você fica "Em avaliação": fora do ranking, sem divisão e com o PI escondido. Só contam as corridas em que você largou (DNS não avança a avaliação).',
          'Na 5ª, você entra no ranking com o PI de todas elas (os DNS do período entram no fim) e vê a tela com os resultados que foram levados em conta e a sua divisão.',
          'Para continuar no ranking, é preciso ter corrido uma competitiva nos últimos 30 dias; depois disso você vai para "Inativos" e volta assim que correr de novo.',
        ],
      },
      {
        p: 'Como funcionam as divisões?',
        r: [
          'Elas são refeitas uma vez por dia, de madrugada, entre quem está no ranking.',
          'Top 10%: Ignição. Próximos 20%: Combustão. Próximos 30%: Chama. Últimos 40%: Faísca.',
          'Fora do ranking, você fica sem divisão.',
        ],
      },
      {
        p: 'Meu PI caiu no começo do turno. É erro?',
        r: 'Não. A cada turno de 30 dias, o PI de quem já correu se aproxima de 1300 pela metade (o reinício suave), e a ordem entre os pilotos se mantém. Você recebe um aviso com o antes e o depois.',
      },
      {
        p: 'Meu PI mudou sem eu correr.',
        r: 'Pode ser a correção de um resultado (a corrida corrigida e as seguintes são recalculadas), o reinício do turno ou uma penalidade de conduta. Em todos os casos você recebe um aviso.',
      },
      {
        p: 'O que é uma corrida de evento?',
        r: 'São competitivas escolhidas pela organização em que os pontos da posição são multiplicados (de 1,5× a 3×). DNF, DSQ e DNS continuam iguais. Quem somar mais no evento ganha uma insígnia no perfil.',
      },
    ],
  },
  {
    id: 'problema',
    titulo: 'Contestar o resultado',
    descricao: 'Resultado errado: ordem ou status',
    perguntas: [
      {
        p: 'O resultado saiu errado. O que faço?',
        r: [
          'Na página do lobby, toque em "Relatar um problema" e escolha "No lançamento do resultado".',
          'Explique o que está errado (posição ou status).',
          'Vale para competitiva, até 48 h depois da publicação.',
          'Um comissário confere com o print e mantém ou corrige o resultado.',
          'Contestar é do Piloto Plus em diante; quantas por semana depende do seu plano. Se o comissário corrigir, a contestação não gasta a cota.',
        ],
      },
      {
        p: 'Enquanto a contestação não é decidida, vale o quê?',
        r: 'Vale o resultado publicado. Se o comissário corrigir, o PI é recalculado e quem teve o PI alterado recebe aviso.',
      },
      {
        p: 'Sou o host e publiquei errado.',
        r: 'O host não contesta: ele corrige direto, pelo botão "Corrigir resultado" embaixo do resultado, na página do lobby.',
      },
    ],
  },
  {
    id: 'conduta',
    titulo: 'Incidente e conduta',
    descricao: 'Lance na pista, punições, ficha de conduta e recurso',
    exige: 'incidente',
    perguntas: [
      {
        p: 'Como aponto um lance de outro piloto?',
        r: [
          'Na página do lobby, toque em "Relatar um problema" e escolha "Com um piloto na pista".',
          'Leia as regras de ultrapassagem e continue.',
          'Escolha o piloto, o que aconteceu e envie o vídeo do lance.',
          'Só em competitiva e etapa de campeonato, para quem estava no grid, até 24 h depois do início do lobby. Até 2 por corrida.',
          'Abrir incidente é do Piloto Plus em diante; quantos por mês depende do seu plano.',
        ],
      },
      {
        p: 'Como deve ser o vídeo?',
        r: [
          'Até 10 segundos e 20 MB (MP4, WebM ou MOV).',
          'Vídeo mais longo? Escolha assim mesmo: o site abre o corte, você arrasta até o lance e toca em "Cortar e usar". O corte é feito no seu aparelho.',
          'Também dá para cortar no PS5, na Galeria (Editar → Cortar), e baixar pelo app PlayStation no celular.',
          'Na conduta antidesportiva (chat, ofensa), vale um print no lugar do vídeo.',
        ],
      },
      {
        p: 'O que o comissário pode decidir?',
        r: [
          'Os comissários votam: cada um diz se procede, com o porquê, e a maioria decide. Depois da decisão você vê o placar e os motivos de cada voto, sem o nome de quem votou.',
          'O comissário não escolhe a punição de cabeça: ele diz o nível do lance na tabela padrão, e a punição sai dela, igual para todos.',
          'Nível 0, sem culpa: improcedente. 1, leve: advertência. 2, ganho indevido: perde 2 posições. 3, médio: −5 PI. 4, grave: −10 PI. 5, intencional: DSQ. Ofensa: advertência; a grave, também 7 dias de suspensão.',
          'Devolveu a posição (em qualquer volta, antes da bandeirada)? Desce um nível. Segundo lance punido na mesma corrida sobe um nível; o terceiro é DSQ.',
          'Na etapa de campeonato (sem PI), o nível 3 perde 2 posições e o 4, 4 posições.',
          'A tabela completa está nas Regras da pista (link no rodapé do app, racingignition.com.br/regras).',
        ],
      },
      {
        p: 'Onde leio as regras de ultrapassagem e as punições?',
        r: [
          'Na página Regras da pista (link no rodapé do app, ou racingignition.com.br/regras): quem ataca, quem defende, lado a lado, contato, largada, retardatários e a tabela padrão de punições.',
          'Ganhou posição no contato ou cortando a pista? Devolva, em qualquer volta, antes da bandeirada: quem devolve tem a punição reduzida um nível.',
        ],
      },
      {
        p: 'O piloto apontado fica sabendo?',
        r: 'Só na decisão. Os dois recebem o aviso com a resposta do comissário; o apontado também vê o vídeo.',
      },
      {
        p: 'O que é a ficha de conduta?',
        r: [
          'Conta os incidentes procedentes contra você nas corridas dos últimos 60 dias (nunca os só apontados).',
          'Faixas: Limpo, Bom, Atenção e Risco. A faixa só você e os comissários veem.',
          'Sem nenhum procedente (com 5 corridas ou mais), os outros veem o selo "Piloto limpo".',
        ],
      },
      {
        p: 'Quando sou suspenso?',
        r: [
          '3 incidentes procedentes em 60 dias: 2 dias sem competitiva.',
          'Em caso grave, o comissário suspende direto, com o motivo.',
          'Suspenso não entra nem cria competitiva; amistosa e paddock continuam liberados.',
        ],
      },
      {
        p: 'Discordo da punição.',
        r: 'Peça recurso em até 7 dias pelo e-mail ignitionracing769@gmail.com, com o seu ID da PSN e a corrida. Quem revisa é o administrador; a punição vale enquanto isso.',
      },
    ],
  },
  {
    id: 'paddock',
    titulo: 'Paddock e campeonato',
    descricao: 'Grupos, lobbies privados e exclusivos, apoiadores e campeonatos',
    exige: 'paddock',
    perguntas: [
      {
        p: 'O que é um paddock?',
        r: 'Um grupo fechado de pilotos, com líder, moderadores e membros. Os lobbies criados no paddock são lobbies privados: aparecem para todos, mas só os membros participam. O lobby criado fora de um paddock é público: todos veem e participam.',
      },
      {
        p: 'Quem cria lobby no paddock?',
        r: 'Qualquer membro cria lobby privado no paddock, sem precisar de aprovação do líder: no Criar lobby, toque em "Privado" e escolha o paddock. O líder e os moderadores com permissão podem cancelar e adiar os lobbies do paddock.',
      },
      {
        p: 'Como entro num paddock?',
        r: 'Depende do paddock. Aberto: toque em "Entrar no paddock" (na página dele ou num lobby privado dele) e você já é membro. Aceita pedidos: em Paddock → Explorar, peça para entrar; o líder ou um moderador aprova. Só convite: entra quem recebe um convite (link ou convite no app). Quem entra por convite já entra como piloto apoiador.',
      },
      {
        p: 'O que é piloto apoiador?',
        r: [
          'É o membro do paddock que apoia o líder (por exemplo, membro do canal dele). Vira apoiador quem aceita o convite do paddock (pelo ID da PSN ou pelo link), ou quando o líder ou um moderador marca na aba Membros.',
          'O apoio é combinado direto com o líder, fora da plataforma: a Racing Ignition não recebe nem responde por esse pagamento.',
          'O apoiador corre nos lobbies exclusivos do paddock.',
        ],
      },
      {
        p: 'O que é lobby exclusivo?',
        r: [
          'Um lobby privado que só o líder do paddock cria: no Criar lobby, "Privado", o paddock dele e, em "Quem pode correr?", "Só apoiadores". Todos veem, mas só os pilotos apoiadores e os moderadores do paddock participam.',
          'Nas listas, o público aparece em verde, o privado em roxo e o exclusivo em dourado.',
          'Se você não pode correr, o lobby mostra o que fazer: entrar no paddock ou, se já é membro, o link para virar apoiador (ou falar com o líder).',
          'Quem deixa de ser apoiador sai dos lobbies exclusivos que ainda não começaram.',
        ],
      },
      {
        p: 'Como saio de um paddock? E como silencio os avisos?',
        r: [
          'Na página do paddock, toque no "⋯" do cabeçalho: lá ficam Silenciar avisos, Compartilhar paddock e Sair do paddock.',
          'Silenciar tira só os avisos de lobby novo e de recado; os avisos dos lobbies em que você entrou continuam.',
          'Quem sai (ou é removido pelo líder ou por um moderador) deixa o grid dos lobbies do paddock que ainda não começaram, com as regras normais de saída, e deixa de ser apoiador. Quem foi removido só volta por convite.',
        ],
      },
      {
        p: 'Como funciona o recado do paddock?',
        r: 'O líder e os moderadores com a permissão publicam um recado, que fica fixo no topo da página. O novo substitui o anterior e avisa os membros. Para trocar ou tirar, toque no lápis do recado.',
      },
      {
        p: 'Como crio um paddock?',
        r: 'Quem cria é o líder do paddock, escolhido pela organização. Fale com a organização pelo Instagram @racingignition.',
      },
      {
        p: 'Como funciona o campeonato do paddock?',
        r: [
          'Só o líder cria: de 2 a 12 etapas, cada uma um lobby do paddock já agendado. Ele pode deixar em rascunho para conferir a prévia antes de publicar.',
          'O líder escolhe quem participa: aberto a todos (aparece em "Campeonatos abertos", na tela Lobbies), só membros do paddock ou só apoiadores, e pode limitar por divisão do ranking.',
          'Você se inscreve uma vez e entra no grid de todas as etapas.',
          'Os pontos são do campeonato e não mexem no PI.',
          'Vale a divisão e o plano do piloto na hora da inscrição: "Sem divisão" é quem está fora do ranking, plano vencido conta como Piloto e "Líder do Paddock" inclui o Líder do Paddock Plus. Passando do número de pilotos, os inscritos ficam na reserva.',
          'No rascunho, só o líder, os moderadores que gerenciam lobbies e a organização veem a prévia, e tudo ainda muda. Depois de publicado, o nome, os pontos, o número de etapas e quem participa não mudam; a pista e as configurações de cada etapa mudam em Editar lobby, e a data em Adiar.',
        ],
      },
      {
        p: 'Como funciona o campeonato em dupla?',
        r: [
          'O líder escolhe ao criar: as duplas montadas por ele, pela classificação do app (o maior PI com o menor, duplas equilibradas) ou pela escolha dos inscritos, que se convidam na aba Duplas do campeonato.',
          'A dupla vale para o campeonato inteiro e corre sempre no mesmo lobby. Cada piloto pontua pela própria posição e a dupla soma os dois: há a classificação das duplas e a dos pilotos.',
          'As duplas fecham quando abre a confirmação de presença da 1ª etapa. Quem estiver sem par nessa hora (ou sobrar num número ímpar) vai para a reserva.',
        ],
      },
    ],
  },
  {
    id: 'perfil',
    titulo: 'Perfil, carta e insígnias',
    descricao: 'Carta do Piloto, nota, insígnias e comparar',
    perguntas: [
      {
        p: 'O que é a Carta do Piloto?',
        r: 'A carta no topo do perfil, com a sua foto em pé, a divisão, as insígnias em destaque e a nota. Você pode compartilhar a imagem dela pelo próprio perfil.',
      },
      {
        p: 'Como é calculada a nota da carta?',
        r: [
          'Vai de 40 a 99 e compara você com os pilotos do ranking.',
          'Posição (40%), Velocidade (30%), Segurança (20%) e Experiência (10%).',
          'Só contam as competitivas que valeram PI. A nota não mexe no PI.',
        ],
      },
      {
        p: 'Como ganho insígnias?',
        r: 'Elas vêm sozinhas, pelos seus marcos nas competitivas, em quatro níveis: Bronze, Prata, Ouro e Lenda. Também há os títulos de líder do turno e de evento.',
      },
      {
        p: 'Como me comparo com outro piloto?',
        r: 'No perfil dele, toque em "Comparar comigo": vocês aparecem lado a lado, com o placar das corridas em comum, o PI e os títulos. O Comparar é do Piloto Elite em diante.',
      },
    ],
  },
  {
    id: 'time',
    titulo: 'Corrida em time',
    descricao: 'Amistosa ou competitiva em duplas',
    perguntas: [
      {
        p: 'Como funciona a corrida em time?',
        r: [
          'É um lobby em duplas, amistoso ou competitivo, formadas no início do lobby entre quem confirmou presença.',
          'As duplas são escolhidas pelos pilotos ou sorteadas, conforme o host definiu.',
          'Com número ímpar, uma dupla vira trio.',
          'Criar corrida em dupla é do Piloto Plus em diante; entrar é para todos.',
          'Os pontos do time saem do resultado. Na amistosa não vale PI.',
          'Na competitiva, o PI é individual: cada um ganha ou perde pela própria posição, como em qualquer competitiva. A dupla só soma os pontos no placar do lobby.',
        ],
      },
    ],
  },
  {
    id: 'planos',
    titulo: 'Planos',
    descricao: 'O que cada plano traz, assinar e cancelar',
    exige: 'planos',
    perguntas: [
      {
        p: 'Preciso pagar para correr?',
        r: 'Não. Entrar em lobbies, correr, ganhar PI, aparecer no ranking e ter a sua carta é sempre grátis, em qualquer plano. O plano muda o que você cria e algumas ferramentas.',
      },
      {
        p: 'Quais são os planos?',
        r: [
          'Piloto: o grátis, de toda conta.',
          'Piloto Plus: para quem corre sempre.',
          'Piloto Elite: para quem vive o jogo.',
          'Líder do Paddock e Líder do Paddock Plus: para quem organiza um grupo ou uma liga.',
          'Os preços e a lista completa de cada um estão em Configurações → Planos.',
        ],
      },
      {
        p: 'O que muda de um plano para outro?',
        r: [
          'Piloto: cria amistosas e competitivas públicas sem limite e vê as últimas 30 corridas em Minhas corridas.',
          'Piloto Plus: lobby privado nos paddocks de que é membro e corrida em dupla; contesta 1 resultado por semana, abre 3 incidentes por mês e guarda 1 lobby salvo; vê as últimas 60 corridas.',
          'Piloto Elite: multiclasse, lobby estruturado (2 corridas em sequência) e Comparar com outros pilotos; contesta 3 resultados por semana, abre 5 incidentes por mês e guarda 5 lobbies salvos; vê todo o histórico, passa na frente na fila do comissário e tem a carta holográfica, com a foto sem fundo.',
          'Líder do Paddock: tudo do Elite, mais o seu paddock (com lobby exclusivo, apoiadores e campeonato), 9 contestações por semana, 10 incidentes por mês e 10 lobbies salvos. O Líder do Paddock Plus tem o dobro de apoiadores e campeonato com até 64 pilotos.',
        ],
      },
      {
        p: 'Corrida em dupla, multiclasse e lobby estruturado contam na minha cota?',
        r: 'Contam. A dupla e o multiclasse contam como amistosa ou competitiva, conforme o lobby. O lobby estruturado conta como 2 lobbies do tipo dele.',
      },
      {
        p: 'Como assino?',
        r: [
          'Em Configurações → Planos, escolha o plano e o período (mensal ou anual; no anual, 1 mês sai grátis).',
          'No cartão, a assinatura renova sozinha, até você cancelar.',
          'No Pix, você paga 1 mês ou 12 meses; não renova sozinho, e avisamos antes de vencer.',
          'O pagamento é feito no Mercado Pago. Assim que ele confirma, o plano é ativado e você recebe um aviso.',
        ],
      },
      {
        p: 'Como cancelo?',
        r: [
          'Em Configurações → Planos, toque em "Cancelar renovação". O plano continua valendo até o fim do período já pago, sem reembolso proporcional.',
          'Desistiu logo depois de assinar? Em até 7 dias após a primeira contratação, peça o reembolso pelo e-mail ignitionracing769@gmail.com, com o seu ID da PSN: devolvemos o valor integral e o plano termina na hora.',
        ],
      },
      {
        p: 'Ganhei um teste grátis. O que acontece no fim?',
        r: 'Toda conta nova ganha 30 dias de Piloto Plus, sem cartão. Perto do fim chega um aviso. No fim, a conta volta ao Piloto, sem nenhuma cobrança; se quiser continuar, assine em Configurações → Planos.',
      },
      {
        p: 'E quando o plano vence?',
        r: [
          'A conta volta ao Piloto, grátis. Corridas, PI, insígnias e histórico continuam com você.',
          'Líder do Paddock: sem o plano, o seu paddock é suspenso. Assinar de novo não o reativa sozinho: fale com a administração.',
        ],
      },
    ],
  },
  {
    id: 'estruturado',
    titulo: 'Lobby estruturado',
    descricao: '2 corridas em sequência',
    exige: 'estruturado',
    perguntas: [
      {
        p: 'O que é o lobby estruturado?',
        r: [
          'São 2 corridas em sequência, na mesma sala: quem entra na Corrida 1 já está garantido na Corrida 2.',
          'A Corrida 2 começa logo depois do fim estimado da Corrida 1, com o intervalo que o host escolheu.',
          'Cada corrida tem o seu resultado e, na competitiva, o seu PI.',
        ],
      },
      {
        p: 'Como entro, confirmo ou saio?',
        r: [
          'Sempre pela Corrida 1, até ela largar: entrar, confirmar a presença e sair valem para as duas corridas.',
          'Depois da largada da Corrida 1 não entra mais ninguém. Quem sai da Corrida 2 leva DNS nela, como em qualquer competitiva.',
        ],
      },
      {
        p: 'E se o horário bater com outro lobby?',
        r: 'Para os outros lobbies, o bloco conta do início da Corrida 1 até o fim estimado da Corrida 2. Se você estiver no grid de outra prova nesse intervalo, não entra.',
      },
    ],
  },
  {
    id: 'f1',
    titulo: 'Lobby de F1',
    descricao: 'F1 25, EA ID e crossplay',
    exige: 'f1',
    perguntas: [
      {
        p: 'Dá para correr de F1 aqui?',
        r: [
          'Dá: no Criar lobby, escolha o jogo F1 25 no topo. O lobby de F1 aparece na lista com a etiqueta F1 25, e o filtro Jogo separa os dois.',
          'O lobby de F1 pode ser amistoso (não vale PI, resultado opcional, até 3 corridas) ou competitivo: a competitiva de F1 vale o mesmo PI do GT7, no mesmo ranking, com uma corrida só, carros da F1 ou da F2 com performance igual e qualificação obrigatória.',
          'Vale lobby privado do paddock, corrida em dupla (a dupla corre na mesma equipe) e lobby secundário. Multiclasse, lobby estruturado, campeonato e lobby salvo são só do GT7.',
        ],
      },
      {
        p: 'O que é o EA ID e por que preciso dele?',
        r: [
          'É o seu nome na EA, o que os outros veem na F1 com o crossplay ligado (PS5, Xbox e PC).',
          'Sem ele você não entra nem cria lobby de F1: é por ele que o host convida você no jogo.',
          'Informe em Perfil → Editar perfil → EA ID.',
        ],
      },
      {
        p: 'Jogo no Xbox. Posso me cadastrar?',
        r: [
          'Pode: no cadastro, em "Onde você joga", escolha Xbox e digite a sua Gamertag (com o número depois do #, se aparecer) e o seu EA ID.',
          'A Gamertag vira o seu nome no app. Conta do Xbox corre só os lobbies de F1 (crossplay); os do GT7 são da PlayStation.',
        ],
      },
      {
        p: 'Cadê o código da sala na F1?',
        r: 'A F1 não usa código: o host abre a sala e convida cada piloto do grid pelo EA ID (a página do lobby mostra a lista para copiar). Por isso o lobby de F1 não é cancelado por falta de código.',
      },
      {
        p: 'Dá para fazer mais de uma corrida no mesmo lobby de F1?',
        r: [
          'Dá: no Criar lobby de F1, em "O básico", toque em "+ Adicionar corrida". São até 3 corridas em sequência, na mesma sala e com o mesmo grid.',
          'Cada corrida tem o seu circuito e a sua distância; a qualificação e a configuração da sala valem para todas.',
          'O host pode enviar o resultado de cada corrida (é opcional e não vale PI). O lobby só encerra sozinho depois da hora prevista para a última corrida.',
        ],
      },
    ],
  },
];

/** Minúsculas e sem acento, para a busca achar "conduta" em "Condúta" e "DNS" em "dns". */
export function normalizar(texto: string): string {
  return texto.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();
}

function textoDaResposta(r: Pergunta['r']): string {
  return typeof r === 'string' ? r : r.join(' ');
}

/** Tópicos que a pessoa enxerga. */
export function topicosVisiveis(liberado: Record<Liberacao, boolean>): Topico[] {
  return TOPICOS.filter((t) => !t.exige || liberado[t.exige]);
}

export interface Achado { topico: Topico; pergunta: Pergunta }

/**
 * Busca: cada palavra digitada (2 letras ou mais) precisa aparecer na pergunta, na resposta
 * ou no título do tópico. As que batem na pergunta vêm primeiro.
 */
export function buscar(topicos: Topico[], consulta: string): Achado[] {
  const palavras = normalizar(consulta).split(/\s+/).filter((p) => p.length >= 2);
  if (palavras.length === 0) return [];
  const achados: { achado: Achado; peso: number }[] = [];
  for (const topico of topicos) {
    for (const pergunta of topico.perguntas) {
      const p = normalizar(pergunta.p);
      const tudo = `${p} ${normalizar(textoDaResposta(pergunta.r))} ${normalizar(topico.titulo)}`;
      if (!palavras.every((w) => tudo.includes(w))) continue;
      achados.push({ achado: { topico, pergunta }, peso: palavras.filter((w) => p.includes(w)).length });
    }
  }
  return achados.sort((a, b) => b.peso - a.peso).map((a) => a.achado);
}
