import { type Asaas, emTestes, ErroAsaas, type Json, resumirCobranca } from "./asaas.ts";
import type { Rpc } from "./banco.ts";

/** Recusa que pode ser mostrada a quem está contratando. */
export class Recusa extends Error {}

export interface Pedido {
  usuario: string;
  email: string;
  plano: string;
  ciclo: string;
  documento: string;
}

/**
 * Quem pode contratar com esta chave (null = todas). Com a chave de testes, só a lista. Com a de produção, ninguém,
 * até ASAAS_PRODUCAO ser "sim": assim uma chave trocada por engano não cobra de verdade.
 */
export function quemContrata(chave: string, lista = "", producao = ""): string[] | null {
  if (emTestes(chave)) return lista.split(",").map((t) => t.trim()).filter(Boolean);
  return producao.trim().toLowerCase() === "sim" ? null : [];
}

/** Cria (ou reaproveita) o cliente e a assinatura no Asaas e devolve o link da cobrança em aberto. */
export async function contratar(
  p: Pedido,
  rpc: Rpc,
  asaas: Asaas,
  /** Vem de quemContrata. */
  oficinasLiberadas: string[] | null,
  esperar = (ms: number) => new Promise<void>((r) => setTimeout(r, ms)),
): Promise<Json> {
  let c: Json;
  try {
    c = await rpc("asaas_preparar", {
      p_usuario: p.usuario, p_plano: p.plano, p_ciclo: p.ciclo, p_documento: p.documento,
    });
  } catch (e) {
    if ((e as Json).code === "P0001") throw new Recusa((e as Json).message);
    throw e;
  }

  try {
    if (oficinasLiberadas && !oficinasLiberadas.includes(c.oficina)) {
      throw new Recusa("A contratação pelo app ainda não está disponível. Fale com a equipe do SysMec");
    }
    const cliente = await salvarCliente(c, p.email, asaas);

    // Procura antes de criar: uma tentativa anterior pode ter criado e perdido a resposta.
    const achadas = await asaas("GET", `/subscriptions?externalReference=${c.contratacao}`);
    const assinatura = achadas.data?.find((a: Json) => !a.deleted && a.externalReference === c.contratacao) ??
      await asaas("POST", "/subscriptions", {
        customer: cliente,
        billingType: "UNDEFINED", // quem paga escolhe entre Pix, boleto e cartão
        value: c.valor_centavos / 100,
        nextDueDate: c.vencimento,
        cycle: c.ciclo === "anual" ? "YEARLY" : "MONTHLY",
        description: `SysMec, plano ${c.plano} (${c.ciclo})`,
        externalReference: c.contratacao,
      });

    const cobranca = await cobrancaEmAberto(assinatura.id, asaas, esperar);
    await rpc("asaas_ativar", {
      p_contratacao: c.contratacao,
      p_assinatura: assinatura.id,
      p_cobranca: cobranca ? resumirCobranca(cobranca) : null,
    });
    return { link: cobranca?.invoiceUrl ?? null };
  } catch (e) {
    await rpc("asaas_liberar", { p_contratacao: c.contratacao }).catch(() => {});
    // 400 é dado recusado (CPF, e-mail...), e o Asaas explica em português. O resto é problema nosso.
    if (e instanceof ErroAsaas && e.status === 400 && e.descricao) throw new Recusa(e.descricao);
    throw e;
  }
}

async function salvarCliente(c: Json, email: string, asaas: Asaas): Promise<string> {
  const dados = { name: c.nome, cpfCnpj: c.documento, email, externalReference: c.oficina };
  const achados = await asaas("GET", `/customers?externalReference=${c.oficina}`);
  const atual = achados.data?.find((x: Json) => !x.deleted && x.externalReference === c.oficina);
  const cliente = atual
    ? await asaas("PUT", `/customers/${atual.id}`, dados)
    : await asaas("POST", "/customers", dados);

  // SMS, WhatsApp e ligação podem ter custo: ficam desligados. O e-mail continua.
  const avisos = await asaas("GET", `/customers/${cliente.id}/notifications`);
  if (avisos.data?.length) {
    await asaas("PUT", "/notifications/batch", {
      customer: cliente.id,
      notifications: avisos.data.map((n: Json) => ({
        id: n.id,
        enabled: n.enabled,
        emailEnabledForProvider: n.emailEnabledForProvider,
        smsEnabledForProvider: false,
        emailEnabledForCustomer: n.emailEnabledForCustomer,
        smsEnabledForCustomer: false,
        phoneCallEnabledForCustomer: false,
        whatsappEnabledForCustomer: false,
      })),
    });
  }
  return cliente.id;
}

/** O Asaas pode levar alguns segundos para gerar a primeira cobrança. */
async function cobrancaEmAberto(assinatura: string, asaas: Asaas, esperar: (ms: number) => Promise<void>) {
  for (let vez = 0; vez < 4; vez++) {
    if (vez > 0) await esperar(1500);
    const r = await asaas("GET", `/subscriptions/${assinatura}/payments`);
    const abertas = ((r.data ?? []) as Json[])
      .filter((x) => !x.deleted && ["PENDING", "OVERDUE"].includes(x.status))
      .sort((a, b) => a.dueDate.localeCompare(b.dueDate));
    if (abertas.length) return abertas[0];
    if (r.data?.length) return null; // já está tudo pago
  }
  return null;
}
