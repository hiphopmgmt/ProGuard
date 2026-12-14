// Synthetic Auth responses only. Real Next, PostgREST and disposable PostgreSQL.
import { withDatabase } from "./db-run.mjs";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { spawn } from "node:child_process";
import { randomBytes, randomUUID, createHmac } from "node:crypto";
import { createServer, request } from "node:http";
import { once } from "node:events";
import { setTimeout as delay } from "node:timers/promises";
import assert from "node:assert/strict";
import { existsSync } from "node:fs";
const { chromium } = createRequire(
  resolve(process.env.TEST_TOOLS || ".", "package.json"),
)("playwright");
const web = resolve(process.env.TEST_WEB || "apps/web");
const host = "127.0.0.1";
async function listen(server) {
  server.listen(0, host);
  await once(server, "listening");
  return server.address().port;
}
async function freePort() {
  const s = createServer();
  const p = await listen(s);
  s.close();
  return p;
}
async function ready(child, url) {
  for (let n = 0; n < 150; n++) {
    if (child.exitCode !== null) throw Error("Server stopped");
    if (await fetch(url, { redirect: "manual" }).catch(() => null)) return;
    await delay(100);
  }
  throw Error("Server did not start");
}
const encode = (value) =>
  Buffer.from(JSON.stringify(value)).toString("base64url");
await withDatabase(
  async ({ sql, socket }) => {
    const id = randomUUID(),
      thread = randomUUID(),
      secret = randomBytes(32).toString("hex");
    const user = {
      id,
      email: "operator@example.invalid",
      role: "authenticated",
      app_metadata: {},
      user_metadata: {},
      aud: "authenticated",
    };
    const exp = Math.floor(Date.now() / 1000) + 3600;
    const data =
      encode({ alg: "HS256", typ: "JWT" }) +
      "." +
      encode({ role: user.role, sub: id, exp, aal: "aal1", aud: user.aud });
    const token =
      data +
      "." +
      createHmac("sha256", secret).update(data).digest("base64url");
    const session = {
      access_token: token,
      expires_at: exp,
      refresh_token: randomUUID(),
      token_type: "bearer",
      user,
    };
    sql(`create role local_gateway login noinherit;
 grant anon, authenticated to local_gateway;
 insert into auth.users(id,email,email_confirmed_at) values ('${id}','operator@example.invalid',now());
 insert into public.memberships(user_id,role,department_id) select '${id}','operator',id from public.departments where name='Marina';
 insert into public.customers(name,department_id) select case when name='Marina' then 'Visible Fixture' else 'Hidden Fixture' end,id from public.departments;`);
    const rest = await freePort(),
      port = await freePort();
    const origin = "http://localhost:" + port;
    const gateway = createServer((req, res) => {
      if (req.headers.authorization !== "Bearer " + token) {
        res.writeHead(401);
        res.end();
        return;
      }
      if (req.url === "/auth/v1/user") {
        res.setHeader("Content-Type", "application/json");
        res.end(JSON.stringify(user));
        return;
      }
      if (!req.url.startsWith("/rest/v1/")) {
        res.writeHead(404);
        res.end();
        return;
      }
      const upstream = request(
        {
          hostname: host,
          port: rest,
          path: req.url.slice(8),
          method: req.method,
          headers: req.headers,
        },
        (r) => {
          res.writeHead(r.statusCode, r.headers);
          r.pipe(res);
        },
      );
      upstream.on("error", () => {
        res.writeHead(502);
        res.end();
      });
      req.pipe(upstream);
    });
    const api = await listen(gateway);
    const children = [];
    function start(bin, args, env) {
      const child = spawn(bin, args, {
        cwd: web,
        stdio: ["ignore", "ignore", "inherit"],
        env: { PATH: process.env.PATH, ...env },
      });
      children.push(child);
      return child;
    }
    let browser;
    try {
      assert.ok(
        existsSync(process.env.POSTGREST_BIN),
        "Provide absolute POSTGREST_BIN",
      );
      const pg = start(process.env.POSTGREST_BIN, [], {
        PGRST_DB_URI: "postgresql://local_gateway@/postgres?host=" + socket,
        PGRST_DB_ANON_ROLE: "anon",
        PGRST_SERVER_HOST: host,
        PGRST_SERVER_PORT: String(rest),
        PGRST_JWT_SECRET: secret,
        PGRST_LOG_LEVEL: "error",
      });
      await ready(pg, "http://" + host + ":" + rest + "/");
      const next = start(
        process.execPath,
        [
          "node_modules/next/dist/bin/next",
          "start",
          "--hostname",
          host,
          "--port",
          String(port),
        ],
        {
          NEXT_TELEMETRY_DISABLED: "1",
          NEXT_PUBLIC_SUPABASE_URL: "http://" + host + ":" + api,
          NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: "synthetic",
        },
      );
      await ready(next, origin + "/login");
      browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
      const page = await browser.newPage({
        serviceWorkers: "block",
        locale: "pt-BR",
      });
      const errors = [];
      page.on("pageerror", (e) => errors.push(e.message));
      await page.route("**/*", (route) => {
        if (new URL(route.request().url()).origin === origin)
          return route.continue();
        errors.push("External request");
        return route.abort();
      });
      await page.goto(origin + "/erp/crm");
      await page.waitForURL("**/login*", { timeout: 5000 });
      await page
        .context()
        .addCookies([
          {
            name: "sb-127-auth-token",
            value: "base64-" + encode(session),
            url: origin,
          },
        ]);
      for (const width of [1440, 390, 768, 320]) {
        await page.setViewportSize({ width, height: 850 });
        await page.goto(origin + "/erp/crm", { waitUntil: "domcontentloaded" });
        await page
          .getByText("Visible Fixture", { exact: true })
          .first()
          .waitFor({ timeout: 6000 });
        const body = await page.locator("body").innerText();
        assert.match(body, /Visible Fixture/);
        assert.doesNotMatch(body, /Hidden Fixture/);
        assert.ok(
          await page.evaluate(
            () => document.documentElement.scrollWidth <= innerWidth,
          ),
          "CRM overflow " + width,
        );
      }
      const post = async (path, payload) =>
        page.evaluate(
          async ([path, payload]) => {
            const r = await fetch(path, {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify(payload),
            });
            return [r.status, await r.json()];
          },
          [path, payload],
        );
  if (process.env.TEST_MARY_CENTER === "1") {
    sql(`insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
      select '${thread}',id,'whatsapp','center-fixture','center-recipient','center-sender'
      from public.departments where name='Marina';`);
    await page.goto(origin + "/erp/mary?thread=" + thread);
    await page.getByRole("heading",{name:"Central Mary"}).waitFor({timeout:6000});
    if(process.env.TEST_SPRINT05==="1"){
      await page.getByText("Simulador de respostas",{exact:true}).click();
      await page.getByLabel("Mensagem fictícia").fill("Quero reservar um jet ski");
      await page.getByRole("button",{name:"Simular",exact:true}).click();
      await page.getByText(/Qual dia e horário você prefere/).waitFor({timeout:6000});
      await page.getByText(/^60 min/).waitFor({timeout:6000});
      for(const width of [320,390,768,1440]){
        await page.setViewportSize({width,height:850});
        assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),"Mary Center overflow "+width);
      }
    }
    await page.getByRole("button",{name:"Assumir conversa"}).click();
    await page.getByRole("button",{name:"Devolver à Mary"}).waitFor({timeout:6000});
    await page.getByRole("button",{name:"Devolver à Mary"}).click();
    await page.getByRole("button",{name:"Assumir conversa"}).waitFor({timeout:6000});
  }
  if (process.env.TEST_SPRINT04 === "1") {
    await page.goto(origin + "/erp/embarcacoes/solicitacoes");
    await page.getByRole("heading",{name:"Revisar descidas"}).waitFor({timeout:6000});
    await page.getByText("Nenhuma solicitação disponível.").waitFor({timeout:6000});
    await page.goto(origin + "/erp/financeiro/pix");
    await page.getByText("Sem acesso ao financeiro.").waitFor({timeout:6000});
    await page.goto(origin + "/erp/reservas/politicas-mary");
    await page.getByText("Sem acesso à gestão de políticas.").waitFor({timeout:6000});
  }
  const [status, note] = await post("/api/mary", {
        message: "Lembre que o teste usa dados fictícios",
        thread,
      });
      assert.equal(status, 200, JSON.stringify(note));
      assert.equal(note.saved, true);
      const [code, history] = await post("/api/mary/history", {
        thread,
        action: "read",
      });
      assert.equal(code, 200);
      assert.match(JSON.stringify(history), /dados fictícios/);
      sql(`update public.memberships set active=false where user_id='${id}'`);
      assert.equal(
        (await post("/api/mary/history", { thread, action: "read" }))[0],
        403,
      );
      await page.goto(origin + "/erp/crm", { waitUntil: "domcontentloaded" });
      await page
        .getByText("Acesso não autorizado")
        .first()
        .waitFor({ timeout: 6000 });
      assert.doesNotMatch(
        await page.locator("body").innerText(),
        /Visible Fixture/,
      );
      assert.deepEqual(errors, []);
      console.log("ERP browser, staff memory and revocation passed");
    } finally {
      await browser?.close();
      gateway.close();
      gateway.closeAllConnections();
      for (const child of children.reverse())
        if (child.exitCode === null) child.kill();
    }
  },
  { through: process.env.DB_THROUGH },
);
