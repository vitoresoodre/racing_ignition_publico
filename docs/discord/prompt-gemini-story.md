# Prompt do Gemini: story do Instagram convidando para o Discord

Arte de fundo para o story que chama o pessoal para o servidor do Discord do Racing Ignition. O Gemini erra letra com facilidade, então o prompt pede **só a arte, sem texto**. O título e o link vão por cima, no próprio Instagram:

- texto curto: **ENTRE NO DISCORD** e, embaixo, "Lobbies novos na hora · GT7 e F1";
- **figurinha de Link** com o convite do servidor (o mesmo do menu Mais do site, seção 6.4), no espaço vazio para onde a raposa aponta.

Anexe no Gemini a imagem base da raposa (o mascote de macacão, `docs/logo/mascote/retrospectiva/raposa-base-2.jpg`) junto com o prompt (o prompt diz que ela é a base e pede a raposa igual). O prompt fica em inglês porque o gerador segue melhor; troque só o trecho entre colchetes.

## Prompt base

```
Vertical Instagram story, aspect ratio 9:16 (1080x1920). Stylized 3D animated movie render, cinematic and inspiring, like the hero shot of a racing film poster.

CHARACTER: the attached image is the base of our fox mascot. Keep him exactly the same character: same face, eyes, fur colors, orange and black racing suit with the small fox emblem on the chest, black gloves and boots, big fluffy tail with a cream tip. Do not change his design.

POSE AND MOOD: low camera angle looking slightly up at him, heroic and confident. He stands tall, full body, holding his orange racing helmet under one arm, and with the other hand he points down and forward, toward the viewer, as if saying "come race with us". Determined smile, eyes full of energy. Wind moving his fur and tail.

SCENE: [SCENE — e.g. "a race track starting grid at golden hour, his orange and black GT race car parked behind him, low sun behind the car creating a strong warm rim light around the fox, light dust and heat haze in the air"].

LIGHT: strong orange #EE8A2C rim light outlining the fox, a subtle Discord purple #5865F2 glow coming from below, deep warm black #17110C shadows, volumetric light rays, high contrast, crisp detail.

LAYOUT (keep these areas calm and empty, only soft background):
- top 12%: empty (Instagram profile bar)
- the fox and car fill the middle 50% of the image, centered
- below his pointing hand, about 18% of the height: clean empty dark space for a title and a link sticker
- bottom 12%: empty (Instagram reply bar)

STRICT RULES: no text, no letters, no numbers on the car, no logos, no Discord logo, no Gran Turismo or PlayStation logos, no real car brand badges, no license plates, no other characters, no watermark.
```

## Cenas prontas

| Cena | SCENE |
|---|---|
| Pôr do sol no grid | a race track starting grid at golden hour, his orange and black GT race car parked behind him, low sun behind the car creating a strong warm rim light around the fox, light dust and heat haze in the air |
| Noite na chuva | a wet race track at night, his orange and black GT race car behind him with headlights on, rain drops glowing in the orange light, reflections on the asphalt |
| Largada | the starting grid at dusk with red start lights glowing above him, a line of GT race cars behind with headlights on, heat haze rising from the asphalt |
| Fórmula | an orange and black open-wheel formula car behind him in the pit lane at night, floodlights, sparks in the air |
| Box | his GT race car in a dark garage under a single orange spotlight, tire stacks in shadow |

## Dicas

- Se sair texto ou logo mesmo assim, responda no Gemini: "remove all text and logos, keep everything else".
- Se a raposa mudar de desenho, responda: "keep the attached fox exactly identical to the base image, only place it".
- Gere 2 ou 3 versões da mesma cena e fique com a que deixar os espaços vazios mais limpos.
- Não ponha o link do convite como texto na imagem: no story, só a figurinha de Link é clicável.

## Banner do servidor do Discord

O banner aparece no topo da lista de canais (Configurações do servidor → Perfil do servidor; formato 16:9, mínimo 960 × 540). A lista de canais cobre a parte de baixo e o nome do servidor fica por cima, à esquerda: o prompt deixa a raposa à direita e a metade de baixo calma. Anexe a mesma imagem base do mascote.

```
Wide banner, aspect ratio 16:9 (1920x1080). Stylized 3D animated movie render, cinematic and inspiring, like the hero shot of a racing film poster.

CHARACTER: the attached image is the base of our fox mascot. Keep him exactly the same character: same face, eyes, fur colors, orange and black racing suit with the small fox emblem on the chest, black gloves and boots, big fluffy tail with a cream tip. Do not change his design.

POSE AND MOOD: he leans confidently against the front of his orange and black GT race car, arms crossed, helmet resting on the hood, determined smile looking at the viewer. Low camera angle, heroic.

SCENE: a race track pit lane at night, floodlights, light haze, a long row of garages fading into the distance on the left side.

LIGHT: strong orange #EE8A2C rim light outlining the fox and the car, a subtle Discord purple #5865F2 glow from the garages, deep warm black #17110C shadows, volumetric light, high contrast, crisp detail.

LAYOUT: the fox and the car on the right third of the image, from the middle up. The left half and the bottom 40% stay calm and dark, only soft background (the server name and the channel list cover those areas).

STRICT RULES: no text, no letters, no numbers on the car, no logos, no Discord logo, no Gran Turismo or PlayStation logos, no real car brand badges, no license plates, no other characters, no watermark.
```

## Capa de vídeo do YouTube (thumbnail)

Formato 16:9, 1280 × 720. A capa é vista pequena, então: raposa grande, expressão forte, fundo simples e um lado vazio para o título (posto depois, no editor, com letra grossa). O canto de baixo à direita fica livre porque o YouTube põe a duração do vídeo ali. Anexe a mesma imagem base do mascote e troque o trecho entre colchetes.

```
YouTube thumbnail, aspect ratio 16:9 (1280x720). Stylized 3D animated movie render, bold, high energy, very readable at small size.

CHARACTER: the attached image is the base of our fox mascot. Keep him exactly the same character: same face, eyes, fur colors, orange and black racing suit with the small fox emblem on the chest, black gloves and boots, big fluffy tail with a cream tip. Do not change his design.

POSE AND EXPRESSION: close shot from the chest up, the fox fills the right 45% of the image, big and sharp. [EXPRESSION — e.g. "excited and amazed, mouth open in a big smile, eyebrows raised, pointing to the left side of the image"].

BACKGROUND: [BACKGROUND — e.g. "his orange and black GT race car drifting on a track behind him, motion blur, sparks and tire smoke"], kept simple and slightly blurred so the fox pops out.

LIGHT AND COLOR: strong orange #EE8A2C rim light around the fox, deep warm black #17110C background, punchy saturated colors, high contrast, a subtle glow behind the head to separate it from the background.

LAYOUT: the left 50% of the image stays clean and darker, with no important details, for a big bold title. Keep the bottom-right corner free (video duration badge).

STRICT RULES: no text, no letters, no numbers on the car, no logos, no Gran Turismo or PlayStation logos, no real car brand badges, no license plates, no other characters, no watermark.
```

| Tipo de vídeo | EXPRESSION | BACKGROUND |
|---|---|---|
| Corrida / live | excited and amazed, mouth open in a big smile, eyebrows raised, pointing to the left side of the image | his orange and black GT race car drifting on a track behind him, motion blur, sparks and tire smoke |
| Batida / polêmica | shocked, hands on his head, eyes wide open | two race cars crashing in a cloud of smoke and flying debris |
| Vitória | proud and happy, holding a golden trophy up high | a podium under confetti and stadium lights |
| Tutorial / dica | confident smile, one finger raised as if explaining | a blurred race track at sunset, with a floating holographic screen glowing next to him |

## Banner do canal do YouTube

O YouTube pede 2560 × 1440, mas no computador mostra só uma faixa no meio (cerca de 30% da altura) e, no celular, só o centro dela. Imagem de thumbnail não serve (a raposa sai cortada). O Gemini entrega 16:9 menor: ampliar para 2560 × 1440 antes de subir e, no recorte do YouTube, conferir se a raposa inteira está na área que aparece em todos os aparelhos.

```
YouTube channel banner, aspect ratio 16:9 (2560x1440). Stylized 3D animated movie render, cinematic and inspiring.

CHARACTER: the attached image is the base of our fox mascot. Keep him exactly the same character: same face, eyes, fur colors, orange and black racing suit with the small fox emblem on the chest, black gloves and boots, big fluffy tail with a cream tip. Do not change his design.

SAFE AREA (most important rule): everything important must fit inside a thin horizontal strip in the exact vertical center of the image, only 30% of the image height, and inside the central 60% of the width. The fox, his head, ears, hands and the car must be completely inside this strip, never cut. Nothing important above or below it.

COMPOSITION inside the strip: the fox shown from the waist up, slightly right of center, small enough that his ears and hands have space around them, smiling and pointing to the left. His orange and black GT race car drifting on the left of center, sparks and tire smoke trailing to the left.

OUTSIDE THE STRIP: the top 35% and bottom 35% are only a calm continuation of the background (blurred track, sky, dark asphalt), with no details, no characters and no car parts. The far left and far right 20% also stay calm and dark.

LIGHT AND COLOR: strong orange #EE8A2C rim light, deep warm black #17110C, punchy saturated colors, high contrast.

STRICT RULES: no text, no letters, no numbers on the car, no logos, no Gran Turismo or PlayStation logos, no real car brand badges, no license plates, no other characters, no watermark.
```

## Descrição do canal do YouTube (no ar desde 29/11)

```
🏁 Racing Ignition: corridas online de Gran Turismo 7 e F1 25, organizadas por uma comunidade que leva a pista a sério.

Aqui você encontra as lives dos lobbies, os melhores lances, batidas, vitórias e dicas para andar mais rápido.

Na plataforma você entra nos lobbies, confirma presença, vê o resultado e sobe no ranking com o PI (Pontos Ignition), o nosso rating de pilotos. Tem competitiva, amistosa, campeonato de paddock e eventos.

🌐 Crie sua conta grátis: https://racingignition.com.br
💬 Discord: https://discord.gg/xfrpkpt8c
📸 Instagram: @racingignition

Bora acelerar! 🦊
```
