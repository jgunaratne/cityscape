import type { PilotStatus } from './protocol.ts';
export type { PilotStatus };

export interface TurnClock {
  seconds: number;
  text: string;
  progress: number;
}

// Use the server's remaining duration rather than assuming a synchronized
// wall clock. Recalculate from a deadline so hidden tabs never accumulate drift.
export function deadlineFor(
  status: Pick<PilotStatus, 'paused' | 'planning' | 'nextAt' | 'serverNow'> | null | undefined,
  now: number,
): number | null {
  if (
    !status ||
    status.paused ||
    status.planning ||
    status.nextAt === null ||
    !Number.isFinite(status.nextAt)
  )
    return null;
  return now + Math.max(0, status.nextAt - (status.serverNow ?? now));
}

export function turnClock(
  deadline: number | null,
  now: number,
  duration: number,
): TurnClock | null {
  if (deadline === null) return null;
  const seconds = Math.max(0, Math.ceil((deadline - now) / 1000));
  const digits = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
  return {
    seconds,
    text: seconds ? digits : 'Starting…',
    progress: Math.min(1, Math.max(0, 1 - (deadline - now) / Math.max(1, duration))),
  };
}

export function pauseLabel(reason: string): string {
  if (reason.startsWith('Server restarted')) return 'Server restarted';
  if (/limit/i.test(reason)) return 'Limit reached';
  if (/treasury/i.test(reason)) return 'Budget at risk';
  if (/storage|save your/i.test(reason)) return 'Save failed';
  if (/Gemini/i.test(reason)) return 'Gemini error';
  return 'Planning stopped';
}
