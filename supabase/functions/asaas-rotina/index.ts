// Executa no Asaas os cancelamentos pendentes e tenta de novo os avisos que falharam. Quem chama é a rotina da
// migração 037.
//
// Fica aberta (sem JWT) de propósito: não recebe nada de quem chama, e só faz o que o banco já decidiu.
import { criarAsaas } from "../_shared/asaas.ts";
import { criarBanco, criarRpc } from "../_shared/banco.ts";
import { executarRotina } from "../_shared/rotina.ts";

Deno.serve(async () => {
  try {
    const falhas = await executarRotina(criarRpc(criarBanco()), criarAsaas(Deno.env.get("ASAAS_CHAVE") ?? ""));
    return new Response(null, { status: falhas ? 500 : 204 });
  } catch (e) {
    console.error("rotina:", (e as Error).message);
    return new Response(null, { status: 500 });
  }
});
