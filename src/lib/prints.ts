import { rpc, supabase } from './supabase';
import type { PrintResultado, TipoPrint } from './tipos';

/** Espaço privado dos prints do resultado (seção 20), pasta por lobby. */
const ESPACO = 'prints-resultado';
/** Lado maior do print enviado e limite do Storage (1,5 MB). */
const LADO_MAX = 1920;
const TAMANHO_MAX = 1_572_864;

function carregarImagem(arquivo: Blob): Promise<HTMLImageElement> {
  return new Promise((resolver, rejeitar) => {
    const url = URL.createObjectURL(arquivo);
    const img = new Image();
    img.onload = () => { URL.revokeObjectURL(url); resolver(img); };
    img.onerror = () => { URL.revokeObjectURL(url); rejeitar(new Error('Não deu para abrir essa imagem. Envie uma foto ou captura de tela.')); };
    img.src = url;
  });
}

/** Reduz (lado maior até 1920 px) e comprime em JPEG no aparelho, abaixo de 1,5 MB. */
export async function comprimirPrint(arquivo: File): Promise<Blob> {
  const img = await carregarImagem(arquivo);
  const escala = Math.min(1, LADO_MAX / Math.max(img.naturalWidth, img.naturalHeight));
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(img.naturalWidth * escala);
  canvas.height = Math.round(img.naturalHeight * escala);
  const ctx = canvas.getContext('2d')!;
  ctx.imageSmoothingQuality = 'high';
  ctx.drawImage(img, 0, 0, canvas.width, canvas.height);
  for (const qualidade of [0.85, 0.75, 0.6, 0.45]) {
    const blob = await new Promise<Blob | null>((r) => canvas.toBlob(r, 'image/jpeg', qualidade));
    if (blob && blob.size <= TAMANHO_MAX) return blob;
  }
  throw new Error('O print ficou grande demais mesmo comprimido. Tente uma captura de tela.');
}

/** Envia o print (já comprimido) e registra no lobby. Se o registro falhar, apaga o arquivo. */
export async function enviarPrint(lobbyId: string, foto: Blob, tipo: TipoPrint = 'resultado'): Promise<void> {
  const caminho = `${lobbyId}/${Date.now()}-${Math.random().toString(36).slice(2, 8)}.jpg`;
  const { error } = await supabase.storage.from(ESPACO).upload(caminho, foto, { contentType: 'image/jpeg' });
  if (error) throw new Error(`Não foi possível enviar o print: ${error.message}`);
  try {
    await rpc('anexar_print', { p_lobby: lobbyId, p_caminho: caminho, p_tipo: tipo });
  } catch (e) {
    await supabase.storage.from(ESPACO).remove([caminho]);
    throw e;
  }
}

/** Tira o print (só antes da publicação, ou comissário) e apaga o arquivo. */
export async function removerPrint(id: string): Promise<void> {
  const caminho = await rpc<string>('remover_print', { p_print: id });
  await supabase.storage.from(ESPACO).remove([caminho]);
}

/** Prints do lobby (os apagados pelo prazo de guarda vêm com `apagado_em`). */
export async function carregarPrints(lobbyId: string): Promise<PrintResultado[]> {
  const { data } = await supabase.from('print_resultado').select('*').eq('lobby_id', lobbyId).order('enviado_em');
  return (data ?? []) as PrintResultado[];
}

/** Links assinados (1 h) para ver os prints; o espaço é privado. */
export async function linksDosPrints(prints: PrintResultado[]): Promise<Record<string, string>> {
  const ativos = prints.filter((p) => !p.apagado_em);
  if (ativos.length === 0) return {};
  const { data } = await supabase.storage.from(ESPACO).createSignedUrls(ativos.map((p) => p.caminho), 3600);
  return Object.fromEntries((data ?? []).flatMap((d) => (d.signedUrl && d.path ? [[d.path, d.signedUrl]] : [])));
}

/** Pede a leitura do print à IA (Edge Function ler-print). Devolve o texto da IA ou lança a mensagem para o host. */
export async function lerPrint(lobbyId: string, tipo: TipoPrint = 'resultado'): Promise<string> {
  const { data, error } = await supabase.functions.invoke('ler-print', { body: { lobby: lobbyId, tipo } });
  if (error) {
    throw new Error(tipo === 'classificacao' ? 'Não deu para ler o print. Arraste o grid de largada na mão.' : 'Não deu para ler o print. Preencha o resultado na mão.');
  }
  if (data?.erro) throw new Error(data.erro);
  return String(data?.resposta ?? '');
}
