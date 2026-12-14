// PG_BIN must point to a local PostgreSQL installation that includes btree_gist.
// No database URL or PG credentials are inherited from the caller.
import { execFileSync, execFile } from "node:child_process";
import {
  appendFileSync,
  existsSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  rmSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";

const runAsync = promisify(execFile);
const here = fileURLToPath(new URL(".", import.meta.url));
const migrations = resolve(here, "../../supabase/migrations");

export function migrationFiles(through = "99999999999999") {
  if (!/^\d{14}$/.test(through))
    throw Error("DB_THROUGH must contain 14 digits");
  const files = readdirSync(migrations)
    .filter((f) => f.endsWith(".sql") && f.slice(0, 14) <= through)
    .sort();
  if (!files.length || files.some((f) => !/^\d{14}_[\w-]+\.sql$/.test(f)))
    throw Error("No migrations or invalid migration filename");
  if (new Set(files.map((f) => f.slice(0, 14))).size !== files.length)
    throw Error("Duplicate migration ID");
  return files;
}

export async function withDatabase(test, { through } = {}) {
  const bin =
    process.env.PG_BIN ||
    (existsSync("/usr/lib/postgresql/17/bin/initdb")
      ? "/usr/lib/postgresql/17/bin"
      : "");
  const names = migrationFiles(through);
  const socket = mkdtempSync(join(tmpdir(), "mary-db-"));
  const path = join(socket, "data");
  const log = join(socket, "postgres.log");
  const options = {
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
    env: {
      PATH: process.env.PATH,
      HOME: socket,
      LC_ALL: "C.UTF-8",
      PGHOST: socket,
      PGPORT: "5432",
      PGUSER: "postgres",
      PGDATABASE: "postgres",
      PGOPTIONS: "-c client_min_messages=warning -c statement_timeout=30000",
    },
  };
  const run = (name, args, opts) =>
    execFileSync(join(bin, name), args, { ...options, ...opts });
  const psqlArgs = ["-X", "-qAt", "-v", "ON_ERROR_STOP=1"];
  const sql = (input, db = "postgres") => {
    if (!/^[a-z][a-z0-9_]*$/.test(db))
      throw Error("Use a local database name only");
    return run("psql", [...psqlArgs, "-d", db], { input }).trim();
  };
  const sqlAsync = async (input) =>
    (
      await runAsync(join(bin, "psql"), [...psqlArgs, "-c", input], options)
    ).stdout.trim();
  const file = (f) => run("psql", [...psqlArgs, "-f", resolve(f)]).trim();
  const control = (cmd) => run("pg_ctl", ["-D", path, "-l", log, "-w", cmd]);
  const migrate = (name) => {
    const full = join(migrations, name);
    const text = readFileSync(full, "utf8");
    // The first booking migration needs SET LOCAL for btree_gist.
    const single = /^(?:\s*--[^\n]*\n)*\s*begin\s*;/i.test(text) ? [] : ["-1"];
    try {
      run("psql", [...psqlArgs, ...single, "-f", full]);
    } catch (err) {
      throw Error(`Migration ${name} failed\n${err.stderr}`);
    }
  };
  let started = false;
  try {
    run("initdb", [
      "-D",
      path,
      "--auth-local=trust",
      "--auth-host=reject",
      "--encoding=UTF8",
      "--locale=C.UTF-8",
      "--no-sync",
      "-U",
      "postgres",
    ]);
    // Only a socket in our unique mode 0700 temp directory. No TCP listener.
    if (!/^[\/\w. -]+$/.test(socket)) throw Error("Unsupported temporary path");
    appendFileSync(
      join(path, "postgresql.conf"),
      `
listen_addresses=''
unix_socket_directories='${socket}'
jit=off
shared_buffers=16MB
`,
    );
    control("start");
    started = true;
    file(join(here, "db-bootstrap.sql"));
    for (const name of names) migrate(name);
    console.log(
      `PostgreSQL ${sql("show server_version")} · ${names.length} migrations through ${names.at(-1)}`,
    );
    return await test({
      sql,
      sqlAsync,
      run,
      file,
      socket,
      path,
      names,
      migrate,
      restart: () => control("restart"),
    });
  } finally {
    if (started) control("stop");
    rmSync(socket, { force: true, recursive: true });
  }
}
if (
  process.argv[1] &&
  resolve(process.argv[1]) === fileURLToPath(import.meta.url)
) {
  await withDatabase(
    async ({ file }) => {
      for (const f of process.argv.slice(2)) {
        const stdout = file(f);
        if (stdout) console.log(stdout);
        console.log(f, "passed");
      }
    },
    { through: process.env.DB_THROUGH },
  );
}
