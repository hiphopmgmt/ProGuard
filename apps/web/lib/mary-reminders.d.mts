export type ReminderPlan = { start: number; index: number; messages: string[] };
export function startReminders(
  topic: string,
  now: number,
  detail?: string,
): ReminderPlan | null;
export function nextReminder(plan: ReminderPlan): {
  minute: number;
  at: number;
};
export function dueReminder(
  plan: ReminderPlan | null,
  now: number,
): { text: string; plan: ReminderPlan | null } | null;
