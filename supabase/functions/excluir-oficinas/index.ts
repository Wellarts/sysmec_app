// Conclui as exclusões de oficina com o prazo vencido (migração 034): apaga as fotos pelo Storage e depois
// os dados. Quem chama é a rotina da migração 035.
//
// Fica aberta (sem JWT) de propósito: não recebe nada de quem chama, e o banco só libera as oficinas cujo
// prazo de 7 dias já terminou. Chamar mais vezes não muda o resultado.
import { createClient } from "npm:@supabase/supabase-js@2";

Deno.serve(async () => {
  const banco = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );
  const { data: oficinas, error } = await banco.rpc("oficinas_para_excluir");
  if (error) {
    console.error("lista:", error.message);
    return new Response(null, { status: 500 });
  }

  let falhas = 0;
  for (const oficina of (oficinas ?? []) as string[]) {
    try {
      // Uma falha interrompe esta oficina, sem apagar os dados. A próxima rodada continua de onde parou.
      for (let vez = 0; vez < 200; vez++) {
        const fotos = await banco.rpc("fotos_para_excluir", { p_oficina: oficina });
        if (fotos.error) throw fotos.error;
        const nomes = (fotos.data ?? []) as string[];
        if (nomes.length === 0) break;
        const apagadas = await banco.storage.from("fotos").remove(nomes);
        if (apagadas.error) throw apagadas.error;
        if (apagadas.data.length === 0) throw new Error("nenhuma foto apagada");
      }
      const fim = await banco.rpc("concluir_exclusao_oficina", { p_oficina: oficina });
      if (fim.error) throw fim.error;
      console.log("excluída:", oficina);
    } catch (e) {
      falhas++;
      console.error("falhou:", oficina, (e as Error).message);
    }
  }
  return new Response(null, { status: falhas ? 500 : 204 });
});
