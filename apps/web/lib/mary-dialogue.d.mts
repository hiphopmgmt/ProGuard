export type Slot = {
  service: string;
  date: string;
  slot: string;
  party: number;
  start: string;
  end: string;
};
export function normalize(s: string): string;
export function slotQuery(message: string, previous?: Slot | null): Slot | null;
export function crmRequest(
  message: string,
):
  | null
  | { invalid: true }
  | {
      invalid: false;
      department: string;
      name: string;
      phone: string | null;
      email: string | null;
      reference: string;
    };
