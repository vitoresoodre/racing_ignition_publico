# Prompts do Gemini: o kaiju da Copa GOJIRA

Estilo de referência: a raposa de `docs/prototipo/raposa/` (3D de filme de animação, pelo macio,
olhos grandes e expressivos, luz de estúdio). Mandar **`acenando.webp` junto** em todos os pedidos,
para o Gemini copiar o estilo.

O monstro é um **kaiju genérico inspirado no Godzilla** (o personagem Godzilla é marca da Toho e não
pode aparecer como prêmio no app). "Gojira" fica sendo o apelido do GT-R, que é o tema do campeonato.

## 1. O kaiju sozinho (fundo branco, para recortar)

> Using the attached fox character as the exact style reference, create a new character in the same
> 3D animated movie style: a giant green kaiju monster, dinosaur-like, standing upright on two legs,
> with a long thick tail, rows of jagged glowing dorsal plates along the back (glowing toxic green),
> rough scaly dark-green skin, a big friendly-but-fierce face with large expressive amber eyes and a
> confident smirk, small arms. Same rendering as the fox: soft cinematic studio lighting, rich
> saturated colors, smooth stylized proportions, family-friendly. Full body, three-quarter view,
> plain white background, no text, no logo.

Depois, para variar: "now make him roar with the dorsal plates glowing brighter" ou "now make him
crouching, staring at the camera with a challenging look".

## 2. A cena: a raposa encarando o kaiju (quadro de início do vídeo)

Mandar `acenando.webp` e a imagem do kaiju escolhida:

> Combine the two attached characters in one cinematic scene, same 3D animated movie style: the orange
> fox racing driver (orange and black racing suit, fox emblem on the chest) stands in the foreground,
> seen from behind at three-quarters, fists clenched, ready for a challenge. In front of him, far
> away, the giant green kaiju towers over a night race track, dorsal plates glowing green, looking down
> at the fox with a smirk. Green neon reflections on the wet asphalt, grandstand lights, light rain,
> dramatic low camera angle, 16:9, no text.

Para o Kling (início e fim), um segundo quadro: "same scene, now the fox and the kaiju face each other
up close, nose to nose, sparks between them, both smiling with challenge".

## 3. A animação (Veo 3 no Gemini, ou Kling)

Mandar a imagem da cena (item 2) e pedir:

> Animate this image, 8 seconds, cinematic: the camera slowly pushes in from behind the fox toward
> the kaiju. The kaiju lowers its head, its dorsal plates light up one by one in green, and it lets
> out a playful roar that ripples the puddles on the track. The fox tightens his gloves, smiles and
> points at the kaiju as if saying "you're on". Rain falling, green neon flickering. Keep the 3D
> animated movie style, no text.

Para o loop no alto da tela da Copa: pedir também uma versão "seamless loop, subtle motion only:
rain, glowing plates pulsing, the kaiju breathing, the fox's tail moving". Eu corto e converto para
um vídeo leve (WebM/MP4, sem som, ~1 MB) com o FFmpeg.
