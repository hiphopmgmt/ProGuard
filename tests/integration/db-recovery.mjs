// Compare logical backups before and after an interrupted change, then restore
// both into clean databases on the same isolated PostgreSQL instance.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { join } from "node:path";
import { migrationFiles, withDatabase } from "./db-run.mjs";

const baseline = "20261213221235";
const all = migrationFiles(process.env.DB_THROUGH);
await withDatabase(
  ({ run, sql, names, socket, migrate, restart }) => {
    assert.equal(names.length, 87);
    assert.deepEqual(all.slice(0, names.length), names);
    const filename = (name) => join(socket, name + ".dump");
    const save = (name) =>
      run("pg_dump", ["--format=custom", "--file", filename(name), "postgres"]);
    const restore = (name) => {
      run("createdb", ["--template=template0", name]);
      run("pg_restore", [
        "--exit-on-error",
        "--single-transaction",
        "--dbname",
        name,
        filename(name),
      ]);
    };
    const fingerprint = (name) => {
      // pg_dump adds a random psql key on recent security releases. Exclude
      // only those directives. Compare functions, policies, ACLs and table data.
      const dump = run("pg_dump", ["--no-sync", name]).replace(
        /^\\(?:un)?restrict [a-zA-Z0-9]+$/gm,
        "",
      );
      // PostgreSQL flattens nested AND groups when restoring these two CHECKs.
      const normalized = dump.replace(
        /^(    CONSTRAINT mary_delivery_subscriptions_(?:categories_check|check) CHECK )[^\n]+$/gm,
        (line) => line
          .replace("((((cardinality(categories) >= 1) AND (cardinality(categories) <= 7)) AND ",
                   "(((cardinality(categories) >= 1) AND (cardinality(categories) <= 7) AND ")
          .replace("((((close_minute >= 1) AND (close_minute <= 1440)) AND ",
                   "(((close_minute >= 1) AND (close_minute <= 1440) AND "),
      );
      return createHash("sha256").update(normalized).digest("hex");
    };
    sql(`
   insert into public.customers(name,department_id)
   select 'Synthetic recovery fixture', id from public.departments where name='Marina';
 `);
    save("previous");
    const previous = fingerprint("postgres");
    sql(`
   begin;
   alter table public.customers add column test_only_rollback boolean;
   update public.customers set test_only_rollback=true where name='Synthetic recovery fixture';
   rollback;
 `);
    assert.equal(
      fingerprint("postgres"),
      previous,
      "Rollback must preserve schema and data",
    );
    for (const next of all.slice(names.length)) migrate(next);
    const candidate = fingerprint("postgres");
    save("candidate");
    restart();
    assert.equal(
      fingerprint("postgres"),
      candidate,
      "Restart must preserve schema and data",
    );
    for (const [name, expected] of [
      ["previous", previous],
      ["candidate", candidate],
    ]) {
      restore(name);
      assert.equal(
        fingerprint(name),
        expected,
        "Restored database must match " + name,
      );
      assert.equal(
        sql(
          "select count(*) from public.customers where name='Synthetic recovery fixture'",
          name,
        ),
        "1",
      );
    }
    console.log(
      `Rollback, restart and pg_restore passed · ${names.length} baseline / ${all.length} candidate migrations`,
    );
  },
  { through: baseline },
);
