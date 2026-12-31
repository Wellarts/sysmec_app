import { type Json, resumirCobranca } from "./asaas.ts";
import type { Rpc } from "./banco.ts";

async function iguais(a: string, b: string): Promise<boolean> {
  const resumo = async (t: string) =>
    new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(t)));
  const [x, y] = [await resumo(a), await resumo(b)];
  return x.reduce((dif, byte, i) => dif | (byte ^ y[i]), 0) === 0;
}

/** Responde 200 só depois de guardar o aviso: sem isso, o Asaas envia de novo. */
export async function receberAviso(req: Request, token: string, rpc: Rpc): Promise<Response> {
  if (req.method !== "POST") return new Response(null, { status: 405 });
  if (token.length < 32 || !await iguais(req.headers.get("asaas-access-token") ?? "", token)) {
    return new Response(null, { status: 401 });
  }
  const aviso: Json | null = await req.json().catch(() => null);
  if (typeof aviso?.id !== "string" || typeof aviso.event !== "string") return new Response(null, { status: 400 });
  try {
    await rpc("asaas_receber_aviso", {
      p_id: aviso.id,
      p_tipo: aviso.event,
      p_dados: {
        dateCreated: aviso.dateCreated,
        ...(aviso.payment && { payment: resumirCobranca(aviso.payment) }),
        ...(aviso.subscription?.id && { subscription: { id: aviso.subscription.id } }),
      },
    });
    return new Response(null, { status: 200 });
  } catch (e) {
    console.error("aviso", aviso.id, (e as Error).message);
    return new Response(null, { status: 500 });
  }
}
