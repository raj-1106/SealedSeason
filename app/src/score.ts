// The v2 scoring rule, kept free of browser code so it can be checked on its own.

/** Public ranges of the two sealed weights: [low, high). */
export const WEIGHT_RANGES = [[256n, 768n], [384n, 1408n]] as const;
/** Balance-time is shifted to units of 1024 seconds at scoring only. */
export const ACC_SHIFT = 10n;

/** One part's balance-time as it is scored: capped, then in units of 1024. */
export const units = (acc: bigint, maxAcc: bigint) => (acc < maxAcc ? acc : maxAcc) >> ACC_SHIFT;

/** P = wF * (min(accF, maxAcc) >> 10) + wL * (min(accL, maxAcc) >> 10), as the contract computes it. */
export function points(accF: bigint, accL: bigint, wF: bigint, wL: bigint, maxAcc: bigint): bigint {
  return wF * units(accF, maxAcc) + wL * units(accL, maxAcc);
}
