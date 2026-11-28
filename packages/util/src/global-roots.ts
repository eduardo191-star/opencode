import os from "os"
import path from "path"

const home = os.homedir()
const data = process.env.XDG_DATA_HOME || (home ? path.join(home, ".local", "share") : undefined)
const cache = process.env.XDG_CACHE_HOME || (home ? path.join(home, ".cache") : undefined)
const config = process.env.XDG_CONFIG_HOME || (home ? path.join(home, ".config") : undefined)
const state = process.env.XDG_STATE_HOME || (home ? path.join(home, ".local", "state") : undefined)

// Termux has no writable /tmp: TMPDIR points at $PREFIX/tmp and os.tmpdir()
// only reports it when TMPDIR is set. A stripped environment (sshd, cron,
// spawned shells) loses it, so fall back to $PREFIX/tmp instead of /tmp.
const tmpBase = (() => {
  if (process.env.TMPDIR) return process.env.TMPDIR
  const dir = os.tmpdir()
  if (dir !== "/tmp") return dir
  return process.env.PREFIX ? path.join(process.env.PREFIX, "tmp") : dir
})()

/** The XDG base directories that root opencode's global paths. */
export function roots(app: string) {
  return {
    data: path.join(data!, app),
    cache: path.join(cache!, app),
    config: path.join(config!, app),
    state: path.join(state!, app),
    tmp: path.join(tmpBase, app),
  }
}
