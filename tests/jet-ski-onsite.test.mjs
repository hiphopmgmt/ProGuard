import test from 'node:test';
import {readFile,readdir} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';
import {btree_gist} from '@electric-sql/pglite/contrib/btree_gist';

test('Jet Ski on-site Pix review draft preserves booking and finance boundaries', async t=>{
  const db=new PGlite({extensions:{btree_gist}});
  t.after(()=>db.close());
  // Only the managed Supabase objects are stubbed. No connection or API keys.
  await db.exec(`
    create role anon;
    create role authenticated;
    create role service_role;
    create schema auth;
    grant usage on schema auth to authenticated;
    create schema storage;
    create schema extensions;
    create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,
      deleted_at timestamptz,raw_user_meta_data jsonb);
    create function auth.uid() returns uuid language sql as $$
      select (current_setting('request.jwt.claims',true)::jsonb->>'sub')::uuid
    $$;
    create function auth.jwt() returns jsonb language sql as $$
      select current_setting('request.jwt.claims',true)::jsonb
    $$;
    create table storage.objects(name text,bucket_id text,metadata jsonb,
      archived_at timestamptz,is_delete_marker boolean);
  `);
  const migrations=new URL('../supabase/migrations/',import.meta.url);
  for(const name of (await readdir(migrations)).filter(n=>n.endsWith('.sql')).sort()){
    try { await db.exec(await readFile(new URL(name,migrations),'utf8')); }
    catch(cause){throw new Error(name+' failed: '+cause.message,{cause});}
  }
  // Deliberately outside the managed migration directory; test only.
  await db.exec(await readFile(new URL('../supabase/drafts/jet-ski-onsite-pix.sql',import.meta.url),'utf8'));
  await db.exec(await readFile(new URL('integration/jet-ski-onsite-pix.sql',import.meta.url),'utf8'));
});
