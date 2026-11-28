import { AsyncLocalStorage } from "node:async_hooks";

/** The resolved client address of the request being handled (set in hooks.server.ts). */
export const clientIpStore = new AsyncLocalStorage<string | undefined>();
