// Acesso à API do Asaas (https://docs.asaas.com). O endereço vem do prefixo da chave: uma chave de testes
// nunca chama a produção, e uma de produção nunca chama os testes.

// deno-lint-ignore no-explicit-any
export type Json = Record<string, any>;
export type Asaas = (metodo: string, caminho: string, corpo?: Json) => Promise<Json>;

export class ErroAsaas extends Error {
  status: number;
  descricao: string | null;
  constructor(status: number, descricao: string | null) {
    super(`Asaas ${status}: ${descricao ?? "sem detalhes"}`);
    this.status = status;
    this.descricao = descricao;
  }
}

export const emTestes = (chave: string) => chave.startsWith("$aact_hmlg_");

export function criarAsaas(chave: string, endereco?: string): Asaas {
  if (!emTestes(chave) && !chave.startsWith("$aact_prod_")) throw new Error("ASAAS_CHAVE ausente ou inválida");
  const base = endereco ?? (emTestes(chave) ? "https://api-sandbox.asaas.com/v3" : "https://api.asaas.com/v3");
  return async (metodo, caminho, corpo) => {
    const r = await fetch(base + caminho, {
      method: metodo,
      headers: { "access_token": chave, "Content-Type": "application/json", "User-Agent": "SysMec/1.0" },
      body: corpo ? JSON.stringify(corpo) : undefined,
      signal: AbortSignal.timeout(15000),
    });
    const dados = await r.json().catch(() => null);
    if (!r.ok) throw new ErroAsaas(r.status, dados?.errors?.[0]?.description ?? null);
    return dados ?? {};
  };
}

const CAMPOS = [
  "id", "status", "value", "dueDate", "billingType", "invoiceUrl", "deleted", "subscription", "externalReference",
  "paymentDate", "clientPaymentDate", "confirmedDate",
];

/** Só o que o SysMec usa. O resto (como o final do cartão) não é guardado. */
export const resumirCobranca = (c: Json): Json =>
  Object.fromEntries(CAMPOS.filter((k) => c[k] != null).map((k) => [k, c[k]]));
