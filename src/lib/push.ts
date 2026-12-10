import { rpc, supabase } from './supabase';

/** Chave pública VAPID (a privada fica nos secrets das Edge Functions). */
const CHAVE_PUBLICA = 'BG682-9Zp4HdctF99kmK74V5vIOPu2cXn530KhR2DORPQBijVtpBohuZmkIXEqTlsGZFtGzaYZTrhop7JFKX9Mk';

export type EstadoPush = 'sem-suporte' | 'instalar-iphone' | 'bloqueado' | 'desativado' | 'ativado';

function ehIphone(): boolean {
  return /iPhone|iPad|iPod/.test(navigator.userAgent);
}

function instalado(): boolean {
  return window.matchMedia('(display-mode: standalone)').matches
    || (navigator as Navigator & { standalone?: boolean }).standalone === true;
}

function paraBytes(base64url: string): Uint8Array<ArrayBuffer> {
  const base64 = (base64url + '='.repeat((4 - (base64url.length % 4)) % 4)).replace(/-/g, '+').replace(/_/g, '/');
  const texto = atob(base64);
  const bytes = new Uint8Array(new ArrayBuffer(texto.length));
  for (let i = 0; i < texto.length; i++) bytes[i] = texto.charCodeAt(i);
  return bytes;
}

/** Grava (ou confirma) a assinatura deste aparelho no banco, para a conta logada. */
async function cadastrar(assinatura: PushSubscription): Promise<void> {
  const chaves = assinatura.toJSON().keys ?? {};
  await rpc('registrar_assinatura_push', {
    p_endpoint: assinatura.endpoint,
    p_p256dh: chaves.p256dh,
    p_auth: chaves.auth,
  });
}

/** Espera o service worker ficar pronto, sem travar para sempre se ele não registrar. */
async function registroPronto(): Promise<ServiceWorkerRegistration> {
  const limite = new Promise<never>((_, rejeitar) =>
    setTimeout(() => rejeitar(new Error('O app ainda está carregando. Feche, abra de novo e tente outra vez.')), 10000));
  return Promise.race([navigator.serviceWorker.ready, limite]);
}

async function assinaturaAtual(): Promise<PushSubscription | null> {
  const registro = await navigator.serviceWorker.getRegistration();
  return (await registro?.pushManager.getSubscription()) ?? null;
}

export async function estadoPush(): Promise<EstadoPush> {
  // No iPhone o push só existe com o app instalado na tela de início.
  if (ehIphone() && !instalado()) return 'instalar-iphone';
  if (!('serviceWorker' in navigator) || !('PushManager' in window) || !('Notification' in window)) return 'sem-suporte';
  if (Notification.permission === 'denied') return 'bloqueado';
  if (Notification.permission !== 'granted') return 'desativado';
  const assinatura = await assinaturaAtual();
  if (!assinatura) return 'desativado';
  // Reconfirma no banco: cobre um cadastro que falhou antes ou uma troca de conta.
  await cadastrar(assinatura);
  return 'ativado';
}

/** Pede permissão, assina o push neste aparelho e cadastra no banco. */
export async function ativarPush(): Promise<EstadoPush> {
  const permissao = await Notification.requestPermission();
  if (permissao !== 'granted') return permissao === 'denied' ? 'bloqueado' : 'desativado';

  const registro = await registroPronto();
  const assinatura = (await registro.pushManager.getSubscription())
    ?? await registro.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: paraBytes(CHAVE_PUBLICA) });
  await cadastrar(assinatura);
  return 'ativado';
}

/** Para de receber push neste aparelho (também usado ao sair da conta). */
export async function desativarPush(): Promise<void> {
  if (!('serviceWorker' in navigator)) return;
  const assinatura = await assinaturaAtual();
  if (!assinatura) return;
  await supabase.from('assinatura_push').delete().eq('endpoint', assinatura.endpoint);
  await assinatura.unsubscribe();
}
