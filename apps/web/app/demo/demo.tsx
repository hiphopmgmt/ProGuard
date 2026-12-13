"use client";
import { useEffect, useRef, useState, type FormEvent } from "react";
import {
  Anchor,
  LayoutDashboard,
  Users,
  CalendarDays,
  Wallet,
  ListChecks,
  Bell,
  MessageCircle,
  RotateCcw,
  ArrowUpRight,
  ChevronRight,
  Send,
  ShieldCheck,
} from "lucide-react";
import {
  initialDemo,
  demoBalance,
  demoAction,
  money,
  type DemoAction,
} from "./demo-domain.mjs";
import { nextReminder } from "../../lib/mary-reminders.mjs";
const sections = [
  { key: "overview", label: "Visão geral", icon: LayoutDashboard },
  { key: "crm", label: "Clientes", icon: Users },
  { key: "fleet", label: "Embarcações", icon: Anchor },
  { key: "bookings", label: "Reservas", icon: CalendarDays },
  { key: "finance", label: "Financeiro", icon: Wallet },
  { key: "tasks", label: "Tarefas", icon: ListChecks },
  { key: "notices", label: "Notificações", icon: Bell },
  { key: "mary", label: "Mary", icon: MessageCircle },
];
const nextStage: Record<string, string> = {
  Garagem: "Solicitar descida",
  "Descida solicitada": "Iniciar preparação",
  Preparação: "Marcar pronta",
  Pronta: "Registrar saída",
  Navegando: "Solicitar subida",
  "Subida solicitada": "Registrar retorno",
};
export default function Demo() {
  const [state, setState] = useState(initialDemo),
    [tab, selectTab] = useState("overview"),
    [message, setMessage] = useState(""),
    [error, setError] = useState("");
  const [client, setClient] = useState("c1"),
    [date, setDate] = useState(""),
    [slot, setSlot] = useState("09:00"),
    [feedback, setFeedback] = useState("");
  const heading = useRef<HTMLHeadingElement>(null),
    log = useRef<HTMLDivElement>(null);
  const free =
    5 -
    state.bookings.filter(
      (b) => b.date === date && b.slot === slot && b.status !== "Cancelada",
    ).length;
  function setTab(key: string) {
    selectTab(key);
    setError("");
    setFeedback("");
    window.scrollTo(0, 0);
    requestAnimationFrame(() => {
      heading.current?.focus({ preventScroll: true });
      document
        .querySelector(".pd-selected")
        ?.scrollIntoView({ block: "nearest", inline: "center" });
    });
  }
  useEffect(() => {
    if (log.current) log.current.scrollTop = log.current.scrollHeight;
    if (tab === "mary" && state.subject?.startsWith("pix-"))
      document.querySelector(".pd-pix")?.scrollIntoView({ block: "center" });
    if (tab === "mary" && state.subject === "launch-menu")
      document.querySelector(".pd-launch")?.scrollIntoView({ block: "center" });
  }, [state.chat, tab, state.subject]);
  useEffect(() => {
    const plan = state.plan;
    if (!plan) return;
    const timer = window.setTimeout(() => {
      const now = Date.now();
      setState(current => current.plan === plan
        ? demoAction(current, { type: "reminder" }, now)
        : current);
    }, Math.max(0, nextReminder(plan).at - Date.now()) + 10);
    return () => window.clearTimeout(timer);
  }, [state.plan]);
  function run(action: DemoAction) {
    try {
      setCopyStatus("");
      setState(demoAction(state, action));
      setError("");
      const labels = {
        client: "Cliente cadastrado.",
        book: "Solicitação registrada. Aguarda aprovação humana.",
        confirm: "Reserva confirmada sem cobrança antecipada.",
        cancel: "Reserva cancelada. Unidade liberada.",
        advance: "Etapa registrada. Aviso simulado para gerente e operador.",
        task: "Tarefa concluída.",
        read: "Notificação lida.",
        finance: "Saldo atualizado na visão geral.",
        reset: "Dados restaurados.",
        chat: "",
        viewer: "",
        simulatePix: "",
        reminder: "",
      };
      setFeedback(labels[action.type]);
      return true;
    } catch (e) {
      setFeedback("");
      setError(e instanceof Error ? e.message : "Não foi possível executar.");
      return false;
    }
  }
  function form(
    e: FormEvent<HTMLFormElement>,
    make: (f: FormData) => DemoAction,
  ) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    if (run(make(f))) e.currentTarget.reset();
  }
  const value = (f: FormData, k: string) => String(f.get(k) || "");
  const unread = state.notices.filter((n) => !n.read).length;
  const balance = state.records.reduce((a, r) => a + r.amount, 0);
  const due = demoBalance(state);
  const [copyStatus, setCopyStatus] = useState("");
  async function copyPix(code: string) {
    try {
      await navigator.clipboard.writeText(code);
      setCopyStatus("Código demonstrativo copiado.");
    } catch {
      document.querySelector<HTMLInputElement>("#pd-pix-code")?.select();
      setCopyStatus("Código selecionado. Use Copiar no seu dispositivo.");
    }
  }
  const confirmed = state.bookings.filter(
    (b) => b.status === "Confirmada",
  ).length;
  return (
    <div className="pd">
      <aside className="pd-side">
        <div className="pd-brand">
          <span className="pd-mark">
            <Anchor size={23} />
          </span>
          <div>
            <strong>PROGUARD</strong>
            <small>Business Operating System</small>
          </div>
        </div>
        <div className="pd-label">WORKSPACE DEMO</div>
        <nav aria-label="Módulos">
          {sections.map((x) => (
            <button
              key={x.key}
              title={x.label}
              aria-label={x.label}
              aria-current={tab === x.key ? "page" : undefined}
              className={tab === x.key ? "pd-selected" : ""}
              onClick={() => {
                setTab(x.key);
                setError("");
              }}
            >
              <x.icon size={19} />
              <span>{x.label}</span>
              {x.key === "notices" && unread > 0 && <b>{unread}</b>}
            </button>
          ))}
        </nav>
        <div className="pd-side-bottom">
          <ShieldCheck size={18} />
          <span>Ambiente isolado</span>
        </div>
      </aside>
      <main className="pd-main">
        <div className="pd-top">
          <div className="pd-path">
            ProGuard <ChevronRight size={14} />{" "}
            {sections.find((s) => s.key === tab)?.label}
          </div>
          <div className="pd-top-actions">
            <button aria-label="Notificações" onClick={() => setTab("notices")}>
              <Bell size={19} />
              {unread || ""}
            </button>
            <button
              aria-label="Reiniciar dados demonstrativos"
              onClick={() => {
                if (
                  window.confirm("Reiniciar todos os dados desta demonstração?")
                ) {
                  setClient("c1");
                  setDate("");
                  setSlot("09:00");
                  setMessage("");
                  setTab("overview");
                  run({ type: "reset" });
                }
              }}
            >
              <RotateCcw size={17} />
              <span>Reiniciar</span>
            </button>
          </div>
        </div>
        <div className="pd-content">
          <div className="pd-demo-label">
            <span>DEMONSTRAÇÃO</span> Dados fictícios · sem pagamentos ou envios
            reais · recarregar apaga as alterações
          </div>
          <div className="pd-heading">
            <div>
              <h1 tabIndex={-1} ref={heading}>
                {sections.find((s) => s.key === tab)?.label}
              </h1>
              <p>Marina ProGuard · Ambiente de apresentação</p>
            </div>
            {tab !== "mary" && (
              <button className="pd-primary" onClick={() => setTab("mary")}>
                <MessageCircle size={18} /> Falar com Mary
              </button>
            )}
          </div>
          <div role="status">
            {feedback && <p className="pd-success">{feedback}</p>}
          </div>
          {error && (
            <div role="alert" className="pd-error">
              {error}
            </div>
          )}
          {tab === "overview" && (
            <>
              <div className="pd-hero">
                <div>
                  <small>MARINA PROGUARD</small>
                  <h2>Operação náutica</h2>
                  <p>
                    {state.fleet.filter((v) => v.stage === "Garagem").length} de{" "}
                    {state.fleet.length} na garagem · Reservas em análise:{" "}
                    {
                      state.bookings.filter(
                        (b) => b.status === "Aguardando aprovação",
                      ).length
                    }{" "}
                  </p>
                  <button onClick={() => setTab("fleet")}>
                    Explorar operação <ArrowUpRight size={16} />
                  </button>
                </div>
                <svg viewBox="0 0 300 155" width="300" aria-hidden="true">
                  <circle cx="178" cy="78" r="68" fill="#e9c27b" />
                  <path
                    d="M178 13v98h-76z M185 35l47 76h-47z M82 116h168l-22 19H103z"
                    fill="#112d53"
                    stroke="#fff5da"
                    strokeWidth="2"
                  />
                  {[135, 143, 151].map((y) => (
                    <path
                      key={y}
                      d={`M0 ${y} q25 -7 50 0 t50 0 t50 0 t50 0 t50 0 t50 0`}
                      fill="none"
                      stroke="#fff5da"
                    />
                  ))}
                </svg>
              </div>
              <div className="pd-kpis">
                {[
                  ["Saldo demonstrativo", money(balance)],
                  ["Clientes", state.clients.length],
                  ["Reservas confirmadas", confirmed],
                  [
                    "Tarefas abertas",
                    state.tasks.filter((t) => !t.done).length,
                  ],
                ].map(([k, v], i) => (
                  <button
                    onClick={() =>
                      setTab(["finance", "crm", "bookings", "tasks"][i])
                    }
                    className="pd-card"
                    key={k}
                  >
                    <small>{k}</small>
                    <strong>{v}</strong>
                  </button>
                ))}
              </div>
              <section className="pd-panel">
                <h2>Experimente os fluxos integrados</h2>
                <div className="pd-flow">
                  {[
                    [
                      "fleet",
                      "Solicitar descida de embarcação",
                      "Gera tarefa e notificação",
                    ],
                    [
                      "crm",
                      "Cliente → reserva de jet ski",
                      "Verifica capacidade e aprovação",
                    ],
                    [
                      "mary",
                      "Conversar com a Mary",
                      "Memória de assunto e tarifas",
                    ],
                  ].map(([key, title, subtitle]) => (
                    <button key={key} onClick={() => setTab(key)}>
                      <div>
                        <strong>{title}</strong>
                        <small>{subtitle}</small>
                      </div>
                      <ChevronRight size={18} />
                    </button>
                  ))}
                </div>
              </section>
              <section className="pd-panel">
                <h2>Atividade recente</h2>
                {state.notices.length ? (
                  state.notices.slice(0, 4).map((n) => (
                    <div className="pd-row" key={n.id}>
                      <div>
                        <strong>{n.title}</strong>
                        <small>{n.detail}</small>
                      </div>
                      <span className="pd-tag">Demo</span>
                    </div>
                  ))
                ) : (
                  <p>Nenhuma atividade. Experimente um dos fluxos acima.</p>
                )}
              </section>
            </>
          )}
          {tab === "crm" && (
            <section className="pd-panel">
              <h2>Cadastro de clientes</h2>
              <form
                className="pd-form"
                onSubmit={(e) =>
                  form(e, (f) => ({ type: "client", name: value(f, "name") }))
                }
              >
                <label>
                  Nome fictício
                  <input
                    name="name"
                    required
                    maxLength={80}
                    placeholder="Cliente Demo 03"
                  />
                </label>
                <button className="pd-primary">Novo cliente</button>
              </form>
              {state.clients.map((c) => (
                <div className="pd-row" key={c.id}>
                  <div>
                    <strong>{c.name}</strong>
                    <small>{c.contact}</small>
                  </div>
                  <button
                    onClick={() => {
                      setClient(c.id);
                      setTab("bookings");
                    }}
                  >
                    Reservar <ChevronRight size={16} />
                  </button>
                </div>
              ))}
            </section>
          )}
          {tab === "fleet" && (
            <div className="pd-fleet">
              {state.fleet.map((v) => (
                <section className="pd-panel" key={v.id}>
                  <div className="pd-vessel">
                    <Anchor size={30} />
                    <span className="pd-tag">{v.stage}</span>
                  </div>
                  <h2>{v.name}</h2>
                  <p>
                    {v.capacity} pessoas · {money(v.price)} / 6h
                  </p>
                  <button
                    className="pd-primary"
                    disabled={!nextStage[v.stage]}
                    onClick={() => run({ type: "advance", id: v.id })}
                  >
                    {nextStage[v.stage] || "Ciclo encerrado"}
                  </button>
                  {v.stage !== "Garagem" && (
                    <div className="pd-actions">
                      <button onClick={() => setTab("tasks")}>Tarefas</button>
                      <button onClick={() => setTab("notices")}>
                        Ver avisos
                      </button>
                    </div>
                  )}
                </section>
              ))}
            </div>
          )}
          {tab === "bookings" && (
            <section className="pd-panel">
              <h2>Reserva de jet ski · 1 hora</h2>
              <p>
                5 unidades demonstrativas · {money(75000)}/hora · Pix no local.
                Aprovação humana obrigatória, sem cobrança antecipada.
              </p>
              <form
                className="pd-form"
                onSubmit={(e) =>
                  form(e, (f) => ({
                    type: "book",
                    client: value(f, "client"),
                    date: value(f, "date"),
                    slot: value(f, "slot"),
                  }))
                }
              >
                <label>
                  Cliente
                  <select
                    value={client}
                    onChange={(e) => setClient(e.target.value)}
                    name="client"
                    required
                  >
                    {state.clients.map((c) => (
                      <option key={c.id} value={c.id}>
                        {c.name}
                      </option>
                    ))}
                  </select>
                </label>
                <label>
                  Data
                  <input
                    value={date}
                    onChange={(e) => setDate(e.target.value)}
                    name="date"
                    type="date"
                    required
                  />
                </label>
                <label>
                  Horário
                  <select
                    value={slot}
                    onChange={(e) => setSlot(e.target.value)}
                    name="slot"
                  >
                    {Array.from({ length: 8 }, (_, i) => (
                      <option key={i}>
                        {String(i + 9).padStart(2, "0")}:00
                      </option>
                    ))}
                  </select>
                </label>
                <button className="pd-primary">Solicitar reserva</button>
              </form>
              <p role="status">
                {date
                  ? free
                    ? free + " de 5 disponíveis às " + slot
                    : "Horário lotado. Escolha outro horário ou libere uma unidade."
                  : "Selecione a data para consultar a disponibilidade."}
              </p>
              {state.bookings.length === 0 && <p>Nenhuma reserva criada.</p>}
              {state.bookings
                .slice()
                .reverse()
                .map((b) => (
                  <div className="pd-row pd-book" key={b.id}>
                    <div>
                      <strong>
                        {state.clients.find((c) => c.id === b.client)?.name} ·
                        Jet ski {b.resource}
                      </strong>
                      <small>
                        {b.id} · {b.date.split("-").reverse().join("/")} às{" "}
                        {b.slot} · {money(b.amount)} · {b.payment}
                      </small>
                      <span className="pd-tag">{b.status}</span>
                    </div>
                    <div className="pd-actions">
                      {b.status === "Aguardando aprovação" && (
                        <button
                          className="pd-primary"
                          onClick={() => run({ type: "confirm", id: b.id })}
                        >
                          Aprovar
                        </button>
                      )}
                      {b.status !== "Cancelada" && (
                        <button
                          onClick={() => run({ type: "cancel", id: b.id })}
                        >
                          Cancelar
                        </button>
                      )}
                    </div>
                  </div>
                ))}
            </section>
          )}
          {tab === "finance" && (
            <>
              <div className="pd-kpis">
                <div className="pd-card">
                  <small>Saldo fictício</small>
                  <strong>{money(balance)}</strong>
                </div>
                <div className="pd-card">
                  <small>Receitas registradas</small>
                  <strong>
                    {money(
                      state.records
                        .filter((r) => r.amount > 0)
                        .reduce((a, r) => a + r.amount, 0),
                    )}
                  </strong>
                </div>
              </div>
              <section className="pd-panel">
                <h2>Registros demonstrativos</h2>
                <form
                  className="pd-form"
                  onSubmit={(e) =>
                    form(e, (f) => ({
                      type: "finance",
                      label: value(f, "label"),
                      amount:
                        Math.round(Number(value(f, "amount")) * 100) *
                        (value(f, "kind") === "expense" ? -1 : 1),
                    }))
                  }
                >
                  <label>
                    Descrição
                    <input name="label" required maxLength={80} />
                  </label>
                  <label>
                    Tipo
                    <select name="kind">
                      <option value="income">Receita</option>
                      <option value="expense">Despesa</option>
                    </select>
                  </label>
                  <label>
                    Valor (R$)
                    <input
                      name="amount"
                      type="number"
                      step=".01"
                      min=".01"
                      max="1000000"
                      required
                    />
                  </label>
                  <button className="pd-primary">Registrar</button>
                </form>
                {state.records.map((r) => (
                  <div className="pd-row" key={r.id}>
                    <strong>{r.label}</strong>
                    <strong
                      className={r.amount < 0 ? "pd-negative" : "pd-positive"}
                    >
                      {money(r.amount)}
                    </strong>
                  </div>
                ))}
              </section>
            </>
          )}
          {tab === "tasks" && (
            <section className="pd-panel">
              <h2>Tarefas operacionais</h2>
              <button onClick={() => setTab("fleet")}>Ver embarcações →</button>
              {!state.tasks.length && (
                <p>
                  Solicite uma descida no módulo Embarcações para gerar uma
                  tarefa.
                </p>
              )}
              {state.tasks.map((t) => (
                <div className="pd-row" key={t.id}>
                  <strong>{t.title}</strong>
                  {t.done ? (
                    <span className="pd-tag">Concluída</span>
                  ) : (
                    <button
                      className="pd-primary"
                      onClick={() => run({ type: "task", id: t.id })}
                    >
                      Concluir
                    </button>
                  )}
                </div>
              ))}
            </section>
          )}
          {tab === "notices" && (
            <section className="pd-panel">
              <h2>Notificações simuladas</h2>
              <p>Nenhuma mensagem é enviada a contatos reais.</p>
              <button onClick={() => setTab("fleet")}>Ver embarcações →</button>
              {!state.notices.length && <p>Nenhuma notificação.</p>}
              {state.notices.map((n) => (
                <div className="pd-row" key={n.id}>
                  <div>
                    <strong>{n.title}</strong>
                    <small>{n.detail}</small>
                  </div>
                  {n.read ? (
                    <span className="pd-tag">Lida</span>
                  ) : (
                    <button onClick={() => run({ type: "read", id: n.id })}>
                      Marcar como lida
                    </button>
                  )}
                </div>
              ))}
            </section>
          )}
          {tab === "mary" && (
            <section className="pd-panel pd-chat">
              <div className="pd-chat-head">
                <span className="pd-mark">
                  <MessageCircle size={23} />
                </span>
                <div>
                  <strong>Mary</strong>
                  <small>
                    Simulação local · não conectada a um modelo ou WhatsApp
                  </small>
                </div>
              </div>
              <label className="pd-viewer">
                Simular cliente
                <select
                  value={state.viewer}
                  onChange={(e) => {
                    setMessage("");
                    run({ type: "viewer", id: e.target.value });
                  }}
                >
                  {state.clients.map((c) => (
                    <option key={c.id} value={c.id}>
                      {c.name}
                    </option>
                  ))}
                </select>
              </label>
              <div
                ref={log}
                role="log"
                aria-label="Conversa com Mary"
                className="pd-messages"
                aria-live="polite"
              >
                {state.chat.map((m, i) => (
                  <div
                    className={
                      "pd-bubble " + (m.role === "user" ? "pd-user" : "")
                    }
                    key={i}
                  >
                    {m.text}
                  </div>
                ))}
              </div>
              {state.plan && (
                <div className="pd-suggestions">
                  <button onClick={() => run({ type: "reminder", preview: true })}>
                    Simular {nextReminder(state.plan).minute} min sem resposta
                  </button>
                </div>
              )}
              {state.subject === "launch-menu" && (
                <div
                  className="pd-suggestions pd-launch"
                  role="group"
                  aria-label="Escolha sua embarcação"
                >
                  {state.fleet
                    .filter((v) => v.owner === state.viewer)
                    .map((v, i) => (
                      <button
                        key={v.id}
                        onClick={() =>
                          run({ type: "chat", message: String(i + 1) })
                        }
                      >
                        <Anchor size={16} />
                        {v.name}
                      </button>
                    ))}
                  <button
                    onClick={() => run({ type: "chat", message: "Cancelar" })}
                  >
                    Cancelar
                  </button>
                </div>
              )}
              {due.code && state.subject?.startsWith("pix-") && (
                <section className="pd-pix">
                  {state.subject === "pix-code" ? (
                    <>
                      <div className="pd-row">
                        <strong>Pix Copia e Cola</strong>
                        <span className="pd-tag">Simulação</span>
                      </div>
                      {due.items.map((i) => (
                        <div key={i.id} className="pd-row">
                          <span>{i.label}</span>
                          <span>{money(i.remaining)}</span>
                        </div>
                      ))}
                      <div className="pd-row">
                        <strong>Total a pagar</strong>
                        <strong>{money(due.total)}</strong>
                      </div>
                      <label>
                        Código fictício · sem valor bancário
                        <input
                          id="pd-pix-code"
                          value={due.code}
                          readOnly
                          onFocus={(e) => e.currentTarget.select()}
                        />
                      </label>
                      <button
                        className="pd-primary"
                        onClick={() => copyPix(due.code!)}
                      >
                        Copiar código Pix
                      </button>
                      <small role="status">{copyStatus}</small>
                      <button
                        onClick={() =>
                          run({ type: "simulatePix", code: due.code! })
                        }
                      >
                        Simular confirmação do pagamento
                      </button>
                    </>
                  ) : (
                    <>
                      <button
                        className="pd-primary"
                        onClick={() =>
                          run({ type: "chat", message: "Pagar via Pix" })
                        }
                      >
                        Pagar via Pix · {money(due.total)}
                      </button>
                      <button
                        onClick={() =>
                          run({
                            type: "chat",
                            message: "Ver minhas pendências",
                          })
                        }
                      >
                        Ver minhas pendências
                      </button>
                    </>
                  )}
                </section>
              )}
              {state.subject !== "launch-menu" && (
                <div className="pd-suggestions">
                  {[
                    "Quais passeios vocês têm?",
                    "Solicitar descida",
                    ...(due.total && !state.subject?.startsWith("pix-")
                      ? ["Ver minhas pendências"]
                      : []),
                    "Operações",
                    "Notificações",
                    "Valentina",
                    "Valores?",
                    "Jet ski",
                    "Qual o saldo?",
                    "Outro assunto",
                  ].map((m) => (
                    <button
                      key={m}
                      onClick={() => run({ type: "chat", message: m })}
                    >
                      {m}
                    </button>
                  ))}
                </div>
              )}
              <form
                className="pd-chat-form"
                onSubmit={(e) => {
                  e.preventDefault();
                  if (run({ type: "chat", message })) setMessage("");
                }}
              >
                <input
                  aria-label="Mensagem"
                  value={message}
                  onChange={(e) => setMessage(e.target.value)}
                  maxLength={500}
                  placeholder="Digite sua mensagem"
                />
                <button
                  className="pd-primary"
                  disabled={!message.trim()}
                  aria-label="Enviar"
                >
                  <Send size={20} />
                </button>
              </form>
            </section>
          )}
        </div>
      </main>
    </div>
  );
}
