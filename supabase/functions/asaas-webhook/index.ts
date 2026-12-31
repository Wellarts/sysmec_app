// Recebe os avisos do Asaas. Fica sem JWT: quem confere a origem é o token do cabeçalho `asaas-access-token`,
// igual ao segredo ASAAS_TOKEN_AVISOS (de 32 a 255 caracteres).
import { receberAviso } from "../_shared/aviso.ts";
import { criarBanco, criarRpc } from "../_shared/banco.ts";

const rpc = criarRpc(criarBanco());
Deno.serve((req) => receberAviso(req, Deno.env.get("ASAAS_TOKEN_AVISOS") ?? "", rpc));
