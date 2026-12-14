// Optional supplement to the role-based integration assertions.
// Supabase CLI 3.6 names its custom connection URL flag "--remote". The host
// is a fresh, private Unix socket. Never use a project reference, API token,
// linked workdir, configured stack or environment-supplied connection string.
import { execFileSync } from "node:child_process";
import { withDatabase } from "./db-run.mjs";

await withDatabase(
  ({ socket }) => {
    const uri =
      "postgresql://postgres@localhost/postgres?host=" +
      encodeURIComponent(socket);
    const result = execFileSync(
      process.env.SUPABASE_BIN || "supabase",
      [
        "--agent=yes",
        "--output-format=json",
        "--workdir",
        socket,
        "db",
        "advisors",
        "--type",
        "security",
        "--level",
        "warn",
        "--remote=" + uri,
      ],
      {
        cwd: socket,
        env: {
          PATH: process.env.PATH,
          HOME: socket,
          SUPABASE_TELEMETRY_DISABLED: "1",
          DO_NOT_TRACK: "1",
        },
        encoding: "utf8",
      },
    );
    const report = JSON.parse(result);
    if (report.target?.host !== socket || !Array.isArray(report.results))
      throw Error("Unexpected database or CLI output");
    if (report.results.length) {
      console.error(report.results);
      throw Error("Security advisor findings need review");
    }
    console.log(
      "Supabase security advisors · no warnings on disposable schema",
    );
  },
  { through: process.env.DB_THROUGH },
);
