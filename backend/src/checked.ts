// v1/checked.json: when the Feed last really read its sources (docs/api.md). index.json's updatedAt is the newest data change, so it stands
// still on a quiet night; this file is what the app's "Checked for PS5 updates" line reads.
export interface CheckedSummary {
  polled: string[]
  errors: unknown[]
}

/** A run claims a check only when it read at least one source and no more than half of what it polled failed. */
export const claimsCheck = (s: CheckedSummary): boolean => s.polled.length > 0 && s.errors.length * 2 <= s.polled.length

export const checkedFile = (at: Date) => JSON.stringify({ version: 1, checkedAt: at.toISOString() }) + '\n'
