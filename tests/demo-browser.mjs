import { chromium } from "playwright";
import assert from "node:assert/strict";
const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
try {
  for (const width of [1440, 390, 768, 320]) {
    const page = await browser.newPage({
      viewport: { width, height: 850 },
      locale: "pt-BR",
      serviceWorkers: "block",
    });
    page.setDefaultTimeout(3500);
    const errors = [];
    page.on("pageerror", (e) => errors.push(e.message));
    await page.route("**/*", (route) => {
      const request = route.request();
      const { origin, pathname } = new URL(request.url());
      if (request.method() === "GET" && origin === "http://127.0.0.1:3000" &&
          (pathname === "/demo" || pathname === "/manifest.webmanifest" ||
           pathname.startsWith("/_next/static/"))) return route.continue();
      errors.push("Unexpected request to " + origin + pathname);
      return route.abort();
    });
    await page.routeWebSocket("**/*", socket => {
      errors.push("Unexpected websocket");
      return socket.close();
    });
    const button = (name) =>
      page.getByRole("button", { name, exact: true }).first();
    const click = (name) => button(name).click();
    const fill = (name, v) => page.locator("[name=" + name + "]").fill(v);
    async function check(label) {
      await page.screenshot({
        path: width + "-" + label + ".png",
        fullPage: true,
      });
      assert.ok(
        await page.evaluate(
          () => document.documentElement.scrollWidth <= innerWidth,
        ),
        label,
      );
    }
    await page.goto("http://127.0.0.1:3000/demo", { waitUntil: "networkidle" });
    await check("overview");
    await button("Clientes").press("Enter");
    await fill("name", "Teste local");
    await click("Novo cliente");
    await page
      .getByText("Teste local")
      .locator("../..")
      .getByRole("button")
      .click();
    assert.equal(
      await page.locator("select[name=client] option:checked").textContent(),
      "Teste local",
    );
    await fill("date", "2027-01-10");
    for (let i = 0; i < 6; i++) await click("Solicitar reserva");
    await page
      .getByRole("alert")
      .getByText(/ocupados/)
      .waitFor();
    assert.equal(await page.locator(".pd-book").count(), 5);
    await click("Aprovar");
    await page.getByText("Confirmada", { exact: true }).waitFor();
    await check("booking");
    await click("Cancelar");
    await click("Solicitar reserva");
    await click("Embarcações");
    await click("Solicitar descida");
    await click("Tarefas");
    await click("Concluir");
    await click("Notificações");
    await page
      .getByText(/gerente e operador/)
      .first()
      .waitFor();
    await click("Marcar como lida");
    await click("Ver embarcações →");
    for (const step of [
      "Iniciar preparação",
      "Marcar pronta",
      "Registrar saída",
      "Solicitar subida",
      "Registrar retorno",
    ])
      await click(step);
    await page.getByText("Retornada").waitFor();
    await check("fleet");
    await click("Financeiro");
    await fill("label", "Teste");
    await fill("amount", "50");
    await click("Registrar");
    await click("Visão geral");
    await page.getByText(/2\.000,00/).waitFor();
    await click("Falar com Mary");
    await click("Qual o saldo?");
    await page.getByText(/2\.000,00/).waitFor();
    await click("Valentina");
    await click("Valores?");
    const last = page.locator(".pd-bubble").last();
    assert.match(await last.innerText(), /1\.700/);
    await click("Outro assunto");
    await page.getByLabel("Mensagem", { exact: true }).fill("Valores?");
    await click("Enviar");
    assert.doesNotMatch(await last.innerText(), /1\.700/);
    await check("mary");
    page.once("dialog", (d) => d.accept());
    await click("Reiniciar dados demonstrativos");
    await page.getByText(/1\.950,00/).waitFor();
    await click("Explorar operação");
    await click("Solicitar descida");
    await click("Ver avisos");
    await page.getByText(/gerente e operador/).waitFor();
    await click("Financeiro");
    await fill("label", "Saída local");
    await page.locator("[name=kind]").selectOption("expense");
    await fill("amount", "50.50");
    await click("Registrar");
    await page.getByText(/1\.899,50/).waitFor();
    await click("Mary");
    await click("Quais passeios vocês têm?");
    assert.match(await last.innerText(), /Jean Mermoz/);
    await click("Jet ski");
    assert.match(await last.innerText(), /750,00/);
    await page.reload({ waitUntil: "networkidle" });
    await page.getByText(/1\.950,00/).waitFor();
    await page.getByText(/Nenhuma atividade/).waitFor();
    await click("Falar com Mary");
    await click("Solicitar descida");
    const menu = page.getByRole("group", {name:"Escolha sua embarcação"});
    await menu.waitFor();
    assert.equal(await menu.getByRole("button").count(),3);
    await check("vessel-menu");
    for (const minute of [5,20,60]) {
      await click("Simular " + minute + " min sem resposta");
      assert.match(await last.innerText(), /descida/);
    }
    assert.equal(await page.getByText(/min sem resposta/).count(),0);
    await menu.getByText("Viva a Vida").click();
    await page.getByText(/Descida solicitada. Tarefa/).waitFor();
    await page.getByLabel("Simular cliente").selectOption("c2");
    await click("Solicitar descida");
    await page.getByText(/Descida solicitada.*Pérola/s).waitFor();
    assert.equal(await menu.count(),0);
    await click("Tarefas");
    await page.getByText("Preparar Pérola do Bonfim").waitFor();
    await page.getByText("Preparar Viva a Vida").waitFor();
    await click("Mary");
    await page.getByLabel("Simular cliente").selectOption("lucas");
    await click("Solicitar descida");
    await page.getByRole("button", {name:/Pagar via Pix.*950,00/}).click();
    await page.getByText("Total a pagar").waitFor();
    await check("pix");
    await click("Copiar código Pix");
    await click("Simular confirmação do pagamento");
    await page.getByText(/Pagamento simulado de/).waitFor();
    await click("Financeiro");
    await page.getByText(/2\.900,00/).waitFor();
    page.once("dialog", dialog => dialog.accept());
    await click("Reiniciar dados demonstrativos");
    await page.getByText(/1\.950,00/).waitFor();
    await page.getByText(/Nenhuma atividade/).waitFor();
    await click("Falar com Mary");
    assert.equal(await page.getByLabel("Simular cliente").inputValue(), "c1");
    assert.equal(await page.locator(".pd-bubble").count(), 1);
    assert.deepEqual(errors, []);
    await page.close();
    console.log(width, "OK");
  }
} finally {
  await browser.close();
}
