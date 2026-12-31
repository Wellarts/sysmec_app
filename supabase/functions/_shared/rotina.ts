import { type Asaas, ErroAsaas, type Json } from "./asaas.ts";
import type { Rpc } from "./banco.ts";

/** Cancela no Asaas o que foi cancelado aqui e tenta de novo os avisos que falharam. Devolve as falhas. */
export async function executarRotina(rpc: Rpc, asaas: Asaas): Promise<number> {
  let falhas = 0;
  for (const t of (await rpc("asaas_tarefas_pendentes") ?? []) as Json[]) {
    let erro: string | null = null;
    try {
      const recurso = t.tipo === "cancelar_assinatura" ? "subscriptions" : "payments";
      await asaas("DELETE", `/${recurso}/${t.asaas_id}`);
    } catch (e) {
      // 404: já não existe lá.
      if (!(e instanceof ErroAsaas && e.status === 404)) erro = (e as Error).message;
    }
    if (erro) falhas++;
    await rpc("asaas_concluir_tarefa", { p_id: t.id, p_erro: erro });
  }
  await rpc("asaas_reprocessar_avisos");
  return falhas;
}
