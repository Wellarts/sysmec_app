// Contrata a assinatura da oficina no Asaas e devolve o link de pagamento. Chamada pelo app, com o login do
// administrador. Segredos: ASAAS_CHAVE e ASAAS_OFICINAS_TESTE (testes, ids separados por vírgula) ou
// ASAAS_PRODUCAO=sim (produção).
import { criarAsaas } from "../_shared/asaas.ts";
import { criarBanco, criarRpc } from "../_shared/banco.ts";
import { contratar, quemContrata, Recusa } from "../_shared/contratar.ts";

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response(null, { status: 405 });
  const banco = criarBanco();
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer /i, "");
  const { data: { user } } = await banco.auth.getUser(token);
  if (!user?.email) return Response.json({ erro: "Sua sessão expirou. Saia e entre de novo no app" }, { status: 401 });

  const corpo = await req.json().catch(() => ({}));
  try {
    const chave = Deno.env.get("ASAAS_CHAVE") ?? "";
    const liberadas = quemContrata(chave, Deno.env.get("ASAAS_OFICINAS_TESTE"), Deno.env.get("ASAAS_PRODUCAO"));
    return Response.json(await contratar(
      {
        usuario: user.id,
        email: user.email,
        plano: String(corpo?.plano ?? ""),
        ciclo: String(corpo?.ciclo ?? ""),
        documento: String(corpo?.documento ?? ""),
      },
      criarRpc(banco), criarAsaas(chave), liberadas,
    ));
  } catch (e) {
    if (e instanceof Recusa) return Response.json({ erro: e.message }, { status: 422 });
    console.error("contratar:", (e as Error).message);
    return Response.json({ erro: "Não foi possível falar com o Asaas agora. Tente de novo em instantes" }, { status: 502 });
  }
});
