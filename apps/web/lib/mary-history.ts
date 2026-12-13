export type SavedChat = { thread: string; title: string; updated_at: string };
export type SavedTurn = {
  seq: number;
  question: string;
  answer: string;
  created_at: string;
};
export async function historyRequest<T>(
  action: "list" | "read" | "delete",
  thread?: string,
  before?: number,
): Promise<T> {
  const result = await fetch("/api/mary/history", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    cache: "no-store",
    body: JSON.stringify({ action, thread, before }),
    signal: AbortSignal.timeout(10000),
  });
  if (!result.ok) throw Error("Histórico indisponível.");
  const value = await result.json();
  if (action === "delete" ? value !== true : !Array.isArray(value))
    throw Error("Resposta inválida.");
  return value;
}
export function restoreTurns(turns: SavedTurn[]) {
  return turns.flatMap((turn) =>
    [turn.question, turn.answer].map((text, i) => ({
      id: "turn-" + turn.seq + "-" + i,
      text,
      outgoing: i === 0,
      files: [],
      at: new Date(turn.created_at).toLocaleString("pt-BR", {
        dateStyle: "short",
        timeStyle: "short",
      }),
    })),
  );
}
