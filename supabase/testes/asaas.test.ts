// Cobrança pelo Asaas do começo ao fim: as funções de verdade, um Asaas de mentira e o banco descartável do
// painel (tests/banco/preparar.sh, no projeto do painel). Precisa do Node 22.18 ou mais novo:
//   node --test supabase/testes/asaas.test.ts
// No Windows, o psql é chamado pelo WSL. Para outro caminho, defina PSQL, por exemplo "wsl -d Debian psql".
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createServer } from "node:http";
import { after, before, beforeEach, test } from "node:test";
import { criarAsaas, type Json } from "../functions/_shared/asaas.ts";
import { receberAviso } from "../functions/_shared/aviso.ts";
import type { Rpc } from "../functions/_shared/banco.ts";
import { contratar, quemContrata, Recusa } from "../functions/_shared/contratar.ts";
import { executarRotina } from "../functions/_shared/rotina.ts";

const [psql, ...antes] = (process.env.PSQL ?? (process.platform === "win32" ? "wsl psql" : "psql")).split(" ");

function sql(texto: string, papel = "postgres"): string {
  try {
    return execFileSync(psql, [...antes, "-h", "127.0.0.1", "-p", "55432", "-U", "postgres", "-d", process.env.PGDATABASE ?? "sysmec",
      "-qtA", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=verbose"],
      { input: `set role ${papel};\n${texto}`, encoding: "utf8", stdio: ["pipe", "pipe", "pipe"] }).trim();
  } catch (e) {
    const m = /ERROR:\s+(\w{5}): (.+)/.exec((e as Json).stderr) ?? [];
    throw Object.assign(new Error(m[2] ?? (e as Json).stderr), { code: m[1] });
  }
}
const texto = (v: unknown) =>
  v === null ? "null" : `'${String(typeof v === "object" ? JSON.stringify(v) : v).replaceAll("'", "''")}'`;
const chamar = (papel: string, usuario = "") => (f: string, p: Json = {}) => {
  const r = sql(`select set_config('request.jwt.claim.sub', '${usuario}', false) \\g /dev/null
    select coalesce(json_agg(r), '[]') from ${f}(${Object.entries(p).map(([k, v]) => `${k} => ${texto(v)}`)}) r;`, papel);
  return JSON.parse(r);
};
const servico = chamar("service_role");
const rpc: Rpc = async (f, p) => {
  const r = servico(f, p);
  return f === "asaas_tarefas_pendentes" ? r : r[0];
};
const ANA = "00000000-0000-0000-0000-0000000000a1";
const BETO = "00000000-0000-0000-0000-0000000000a2";
const comoAna = chamar("authenticated", ANA);
const alfa = () => sql(`select oficina_id from usuarios where id = '${ANA}'`);
const assinatura = () =>
  JSON.parse(sql(`select row_to_json(a) from (select plano_id, ciclo, teste, valida_ate, valida_ate - _hoje_brasil() as dias
                    from assinaturas where oficina_id = '${alfa()}') a`));

// ------------------------------------------------------------- Asaas de mentira
let lojas: Record<string, Json[]>;
let chamadas: string[];
let falhar: ((metodo: string, caminho: string) => [number, Json] | undefined) | null;
let atrasoDaCobranca = 0;
let n = 0;
const servidor = createServer(async (req, res) => {
  res.setHeader("Connection", "close"); // o psql bloqueia o Node, e uma conexão parada cairia no meio
  let bruto = "";
  for await (const parte of req) bruto += parte;
  const corpo: Json = bruto ? JSON.parse(bruto) : {};
  const url = new URL(req.url!, "http://x");
  const [, tipo, id, filho] = url.pathname.split("/");
  chamadas.push(`${req.method} ${url.pathname}`);
  const responder = (status: number, dados: Json) => res.writeHead(status).end(JSON.stringify(dados));
  const erro = falhar?.(req.method!, url.pathname);
  if (erro) return responder(...erro);
  if (req.headers.access_token !== CHAVE) return responder(401, {});
  if (tipo === "notifications") return responder(200, (lojas.avisos = corpo.notifications) && {});
  if (filho === "notifications") return responder(200, { data: [{ id: "not_1", enabled: true, emailEnabledForCustomer: true, whatsappEnabledForCustomer: true }] });
  if (filho === "payments") {
    return responder(200, { data: atrasoDaCobranca-- > 0 ? [] : lojas.payments.filter((p) => p.subscription === id) });
  }
  const lista = lojas[tipo];
  if (req.method === "GET") {
    const ref = url.searchParams.get("externalReference");
    return responder(200, { data: lista.filter((x) => !x.deleted && x.externalReference === ref) });
  }
  if (req.method === "POST") {
    const novo = { id: `${tipo.slice(0, 3)}_${++n}_${process.pid}`, ...corpo };
    lista.push(novo);
    if (tipo === "subscriptions") cobrar(novo, corpo.nextDueDate);
    return responder(200, novo);
  }
  const item = lista.find((x) => x.id === id && !x.deleted);
  if (!item) return responder(404, {});
  if (req.method === "DELETE") {
    item.deleted = true;
    if (tipo === "subscriptions") {
      for (const p of lojas.payments) if (p.subscription === id && p.status === "PENDING") p.deleted = true;
    }
  } else Object.assign(item, corpo);
  responder(200, item);
});
function cobrar(a: Json, vencimento: string): Json {
  const p = {
    id: `pay_${++n}_${process.pid}`, subscription: a.id, status: "PENDING", value: a.value, dueDate: vencimento,
    billingType: "UNDEFINED", invoiceUrl: `https://asaas.test/i/${n}`, creditCard: { creditCardNumber: "8829" },
  };
  lojas.payments.push(p);
  return p;
}

const CHAVE = "$aact_hmlg_teste";
const TOKEN = "token-de-teste-com-mais-de-32-caracteres";
let asaas: ReturnType<typeof criarAsaas>;
before(async () => {
  await new Promise<void>((r) => servidor.listen(0, "127.0.0.1", r));
  asaas = criarAsaas(CHAVE, `http://127.0.0.1:${(servidor.address() as Json).port}`);
});
const limpar = () => sql(`
  delete from painel.pagamentos_assinatura; delete from painel.asaas_cobrancas; delete from painel.asaas_contratacoes;
  delete from painel.asaas_avisos; delete from painel.asaas_tarefas; delete from painel.registros;
  delete from exclusoes_oficina; update oficinas set documento = null;
  update assinaturas set plano_id = 'profissional', ciclo = 'mensal', teste = true, valida_ate = _hoje_brasil() + 14;`);
beforeEach(() => {
  limpar();
  lojas = { customers: [], subscriptions: [], payments: [], avisos: [] };
  chamadas = [];
  falhar = null;
  atrasoDaCobranca = 0;
});
after(() => {
  limpar();
  servidor.close();
});

const pedir = (mudar: Json = {}, liberadas: string[] | null = null) =>
  contratar({ usuario: ANA, email: "ana@teste.test", plano: "profissional", ciclo: "mensal", documento: "529.982.247-25", ...mudar },
    rpc, asaas, liberadas, async () => {});
let relogio = 0;
const instante = () => new Date(Date.UTC(2026, 0, 1) + ++relogio * 1000).toISOString().slice(0, 19).replace("T", " ");
async function avisar(event: string, payment: Json, mudar: Json = {}, token = TOKEN) {
  const r = await receberAviso(new Request("http://x", {
    method: "POST", headers: { "asaas-access-token": token },
    body: JSON.stringify({ id: `evt_${++n}_${process.pid}`, event, dateCreated: instante(), payment, ...mudar }),
  }), TOKEN, rpc);
  return r.status;
}
const pagar = (p: Json) => avisar("PAYMENT_RECEIVED", Object.assign(p, { status: "RECEIVED", billingType: "PIX" }));
const contar = (tabela: string) => Number(sql(`select count(*) from ${tabela}`));

// ------------------------------------------------------------- casos
test("contratar no teste, pagar e renovar no mês seguinte", async () => {
  const fimDoTeste = assinatura().valida_ate;
  const r = await pedir();
  const [s] = lojas.subscriptions;
  assert.deepEqual([s.value, s.cycle, s.nextDueDate, s.billingType], [119.9, "MONTHLY", fimDoTeste, "UNDEFINED"]);
  assert.equal(r.link, lojas.payments[0].invoiceUrl);
  assert.deepEqual([lojas.customers[0].cpfCnpj, lojas.customers[0].email], ["52998224725", "ana@teste.test"]);
  assert.deepEqual([lojas.avisos[0].whatsappEnabledForCustomer, lojas.avisos[0].emailEnabledForCustomer], [false, true]);
  assert.equal(sql(`select documento from oficinas where id = '${alfa()}'`), "52998224725");
  assert.equal(comoAna("minha_cobranca")[0].cobranca.link, r.link);
  assert.equal(assinatura().teste, true, "só o pagamento renova");

  assert.equal(await pagar(lojas.payments[0]), 200);
  const depois = assinatura();
  assert.equal(depois.teste, false);
  assert.ok(depois.dias >= 14 + 28 && depois.dias <= 14 + 31);
  assert.equal(comoAna("minha_cobranca")[0].cobranca, null);

  const segunda = cobrar(s, depois.valida_ate);
  await avisar("PAYMENT_CREATED", segunda);
  assert.equal(comoAna("minha_cobranca")[0].cobranca.vencimento, depois.valida_ate);
  await pagar(segunda);
  assert.ok(assinatura().dias >= 14 + 59);
  assert.equal(contar("painel.pagamentos_assinatura"), 2);
  assert.ok(!sql("select string_agg(dados::text, '') from painel.asaas_avisos").includes("8829"), "não guarda dados do cartão");
});

test("avisos repetidos, fora de ordem ou de outras cobranças não renovam de novo", async () => {
  await pedir();
  const [p] = lojas.payments;
  const antigo = instante();
  const pago = { ...p, status: "CONFIRMED" };
  await avisar("PAYMENT_CONFIRMED", pago, { id: "evt_fixo" });
  const { valida_ate } = assinatura();
  await avisar("PAYMENT_CONFIRMED", pago, { id: "evt_fixo" });
  await pagar(p);
  await avisar("PAYMENT_CREATED", { ...p, status: "PENDING" }, { dateCreated: antigo });
  await avisar("PAYMENT_RECEIVED", { id: "pay_alheio", status: "RECEIVED", value: 1, dueDate: "2026-01-01" });
  assert.equal(assinatura().valida_ate, valida_ate);
  assert.equal(contar("painel.pagamentos_assinatura"), 1);
  assert.equal(sql("select situacao from painel.asaas_cobrancas"), "paga");
  assert.equal(contar("painel.asaas_avisos where processado_em is null"), 0);
});

test("aviso sem o token certo é recusado", async () => {
  await pedir();
  assert.equal(await avisar("PAYMENT_RECEIVED", { ...lojas.payments[0], status: "RECEIVED" }, {}, "errado"), 401);
  const r = await receberAviso(new Request("http://x", { method: "POST", headers: { "asaas-access-token": "" } }), "", rpc);
  assert.equal(r.status, 401, "segredo não configurado também recusa");
  assert.equal(contar("painel.asaas_avisos"), 0);
});

test("pedir de novo não cria outra assinatura; resposta perdida é reaproveitada", async () => {
  falhar = (m, c) => m === "GET" && c.endsWith("/payments") ? [500, {}] : undefined;
  await assert.rejects(pedir(), /Asaas 500/);
  falhar = null;
  const a = await pedir();
  const b = await pedir();
  assert.equal(a.link, b.link);
  assert.deepEqual([lojas.subscriptions.length, lojas.customers.length], [1, 1]);
});

test("dois toques juntos: o segundo espera", async () => {
  servico("asaas_preparar", { p_usuario: ANA, p_plano: "profissional", p_ciclo: "mensal", p_documento: "52998224725" });
  await assert.rejects(pedir(), (e) => e instanceof Recusa && /em andamento/.test(e.message));
  assert.equal(chamadas.length, 0);
});

test("cobrança que demora a aparecer", async () => {
  atrasoDaCobranca = 2;
  assert.ok((await pedir()).link);
});

test("trocar de plano encerra a assinatura anterior no Asaas", async () => {
  await pedir();
  await pedir({ plano: "essencial", ciclo: "anual" });
  assert.deepEqual([lojas.subscriptions[1].value, lojas.subscriptions[1].cycle], [699, "YEARLY"]);
  assert.equal(await executarRotina(rpc, asaas), 0);
  assert.deepEqual(lojas.subscriptions.map((s) => !!s.deleted), [true, false]);
  await avisar("SUBSCRIPTION_DELETED", undefined as unknown as Json, { subscription: { id: lojas.subscriptions[0].id } });
  assert.equal(comoAna("minha_cobranca")[0].plano_id, "essencial");
  await pagar(lojas.payments[1]);
  const a = assinatura();
  assert.deepEqual([a.plano_id, a.ciclo], ["essencial", "anual"]);
  assert.ok(a.dias >= 14 + 365);
});

test("quem estava suspenso paga hoje e fica em dia até o próximo vencimento", async () => {
  sql("update assinaturas set teste = false, valida_ate = _hoje_brasil() - 20");
  await pedir();
  const hoje = sql("select _hoje_brasil()");
  assert.equal(lojas.payments[0].dueDate, hoje);
  await pagar(lojas.payments[0]);
  assert.equal(assinatura().valida_ate, sql("select (_hoje_brasil() + interval '1 month')::date"));
});

test("fim do mês acompanha o vencimento", async () => {
  sql("update assinaturas set teste = false, valida_ate = '2027-01-31'");
  await pedir();
  await pagar(lojas.payments[0]);
  assert.equal(assinatura().valida_ate, "2027-02-28");
  await pagar(cobrar(lojas.subscriptions[0], "2027-02-28"));
  assert.equal(assinatura().valida_ate, "2027-03-31");
});

test("recusas: quem não é admin, plano pequeno, documento, exclusão e ambiente de testes", async () => {
  const recusa = (p: Promise<unknown>, r: RegExp) => assert.rejects(p, (e) => e instanceof Recusa && r.test(e.message));
  await recusa(pedir({ usuario: BETO }), /administrador/);
  await recusa(pedir({ documento: "123" }), /CPF ou CNPJ/);
  await recusa(pedir({ ciclo: "semanal" }), /mensal ou anual/);
  await recusa(pedir({}, ["outra"]), /ainda não está disponível/);
  falhar = (m, c) => m === "POST" && c === "/customers" ? [400, { errors: [{ description: "O CPF/CNPJ informado é inválido." }] }] : undefined;
  await recusa(pedir(), /informado é inválido/);
  falhar = null;
  sql("update planos set max_usuarios = 1 where id = 'essencial'");
  try {
    await recusa(pedir({ plano: "essencial" }), /permite 1 usuários ativos e a oficina tem 2/);
  } finally {
    sql("update planos set max_usuarios = 2 where id = 'essencial'");
  }
  sql(`insert into exclusoes_oficina (oficina_id, excluir_em) values ('${alfa()}', now() + interval '7 days')`);
  await recusa(pedir(), /marcada para exclusão/);
  assert.equal(lojas.subscriptions.length, 0);
});

test("chave de produção só contrata com a liberação explícita", async () => {
  const prod = "$aact_prod_x";
  assert.deepEqual(quemContrata(CHAVE, " a, b ,", "sim"), ["a", "b"]);
  assert.deepEqual(quemContrata(CHAVE), []);
  for (const p of [undefined, "", "não", "true"]) assert.deepEqual(quemContrata(prod, "a", p), []);
  assert.equal(quemContrata(prod, "", " Sim "), null);
  await assert.rejects(pedir({}, quemContrata(prod, "a")), (e) => e instanceof Recusa && /ainda não está disponível/.test(e.message));
  assert.equal(lojas.subscriptions.length, 0);
});

test("cancelar a renovação mantém o que foi pago; falha no Asaas é tentada de novo", async () => {
  await pedir();
  await pagar(lojas.payments[0]);
  const { valida_ate } = assinatura();
  assert.throws(() => chamar("authenticated", BETO)("cancelar_renovacao"), /administrador/);
  comoAna("cancelar_renovacao");
  assert.equal(comoAna("minha_cobranca")[0], null);
  falhar = () => [503, {}];
  assert.equal(await executarRotina(rpc, asaas), 1);
  assert.equal(contar("painel.v_falhas_asaas"), 1);
  falhar = null;
  assert.equal(await executarRotina(rpc, asaas), 0);
  assert.equal(contar("painel.v_falhas_asaas"), 0);
  assert.ok(lojas.subscriptions[0].deleted);
  assert.equal(assinatura().valida_ate, valida_ate);
});

test("marcar a exclusão da oficina encerra a cobrança", async () => {
  await pedir();
  sql(`insert into exclusoes_oficina (oficina_id, excluir_em) values ('${alfa()}', now() + interval '7 days')`);
  await executarRotina(rpc, asaas);
  assert.ok(lojas.subscriptions[0].deleted);
});

test("estorno só avisa; vencida e cartão recusado aparecem", async () => {
  await pedir();
  const [p] = lojas.payments;
  const situacao = () => sql("select situacao from painel.asaas_cobrancas");
  await avisar("PAYMENT_OVERDUE", { ...p, status: "OVERDUE" });
  assert.equal(situacao(), "vencida");
  await avisar("PAYMENT_CREDIT_CARD_CAPTURE_REFUSED", p);
  assert.equal(situacao(), "recusada");
  await pagar(p);
  const { valida_ate } = assinatura();
  await avisar("PAYMENT_REFUNDED", { ...p, status: "REFUNDED" });
  await avisar("PAYMENT_REFUNDED", { ...p, status: "REFUNDED" });
  assert.equal(situacao(), "estornada");
  assert.equal(assinatura().valida_ate, valida_ate);
  assert.equal(contar("painel.registros where acao = 'estorno_asaas'"), 1);
});

test("aviso que falha fica guardado e é tentado de novo", async () => {
  await pedir();
  const [p] = lojas.payments;
  assert.equal(await avisar("PAYMENT_RECEIVED", { ...p, status: "RECEIVED", dueDate: "data ruim" }), 200);
  assert.equal(contar("painel.v_falhas_asaas"), 1);
  sql(`update painel.asaas_avisos set dados = jsonb_set(dados, '{payment,dueDate}', '"${p.dueDate}"')`);
  await executarRotina(rpc, asaas);
  assert.equal(contar("painel.v_falhas_asaas"), 0);
  assert.equal(assinatura().teste, false);
});

test("app e público não alcançam as funções internas", () => {
  for (const papel of ["anon", "authenticated"]) {
    assert.throws(() => chamar(papel, ANA)("asaas_receber_aviso", { p_id: "x", p_tipo: "x", p_dados: {} }), /permission denied/);
    assert.throws(() => sql("select * from painel.asaas_cobrancas", papel), /permission denied/);
  }
  assert.throws(() => chamar("anon")("minha_cobranca"), /permission denied/);
});
