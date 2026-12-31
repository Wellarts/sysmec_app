import { createClient } from "npm:@supabase/supabase-js@2";
import type { Json } from "./asaas.ts";

// deno-lint-ignore no-explicit-any
export type Rpc = (funcao: string, parametros?: Json) => Promise<any>;

export const criarBanco = () =>
  createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });

/** Chama uma função do banco e lança o erro dela, com `code` e `message`. */
export const criarRpc = (banco: ReturnType<typeof criarBanco>): Rpc => async (funcao, parametros) => {
  const { data, error } = await banco.rpc(funcao, parametros);
  if (error) throw error;
  return data;
};
