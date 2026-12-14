# Rehearsing Mary changes in a disposable database

Use Node 22+ and a local PostgreSQL 17 server/client installation including
btree_gist. Run as an unprivileged user from the repository root. Set PG_BIN
to the directory containing initdb and pg_dump if they are outside PATH.
No Docker, hosted Supabase project or ERP credentials are required.

```sh
node tests/integration/db-run.mjs tests/integration/db-identity.sql
node tests/integration/db-recovery.mjs
# Optional local security checks with Supabase CLI 3.6.0
SUPABASE_BIN=/path/to/supabase node tests/integration/db-advisors.mjs
```

Each invocation uses initdb in a unique temp directory with TCP disabled.
The harness discards database credentials from the invoking environment and
deletes the temporary cluster after stopping it. SQL files passed as arguments
are trusted local test scripts and run in sequence, each in a separate session.
DB_THROUGH accepts a 14-digit upper bound to test one migration boundary.
Omit it for full replay. The optional CLI check targets only the newly created
Unix socket. No linked project or credentials are used.

db-bootstrap.sql models selected Supabase roles, JWT claims, auth.users and
storage.objects columns used by these migrations. Database grants, RLS,
triggers, constraints and commands come from the original SQL files. Claims
are injected in the test harness. Hosted Auth, JWT signature verification,
PostgREST schema exposure, actual object storage and managed database settings
need separate validation. Check permission changes in a real staging environment
with approval before deployment.

db-recovery.mjs replays all 87 baseline versions through 20261213221235 and
compares logical pg_dump hashes across a rolled-back synthetic DDL/data change.
It applies the candidate files in order, restarts the instance, restores the
previous and candidate snapshots into separate blank databases and checks the
logical dumps, including policies, function definitions and the synthetic
customer. No applied history is edited. In an actual rollout, take an approved
backup first, disable affected workers during recovery and reconcile any
committed events before resuming dispatch. The rehearsal cannot attest to the
integrity or recovery time of a hosted backup.

## M03 access contracts

These are the existing staff roles and independent customer identities.
No staff role is created for a boat owner. An executive owner has no implied
staff authority and must use an explicitly granted ERP membership.

| Profile | CRM | Finance | Vessel actions |
|---|---|---|---|
| Visitor, nonmember, revoked member | Denied | Denied | No owner or delegate lookup |
| Verified customer | No direct staff data | No staff ledger | Own vessel in the linked department |
| Verified delegate | No direct staff data | No staff ledger | Explicit operations for one named vessel |
| Operator | Assigned department | Denied | Existing scoped staff operations |
| Manager with MFA | Assigned department | Denied | Existing scoped review |
| Finance with MFA | No customer CRM access | Assigned department | No new rights |
| Admin with MFA | All departments | All departments | Record an existing owner's evidenced delegation and revoke it |

The private mary_verified_customer(thread) predicate checks customer and active
account scope, independent verification, expiry, human takeover, privacy holds,
opt-out and archived identities. It does not authorize outbound messages.
mary_vessel_access(thread, vessel, operation) allows only view, launch, fuel or
return and never grants billing, physical clearance or permission to settle a
debt. The reviewed record binds the exact owner and delegate links on the same
channel account, and expires no later than either verification. A new verification
needs new enrollment. A change of owner or department invalidates old rights.

The administrator RPCs mary_record_delegation and mary_revoke_delegation use an
opaque authorization evidence reference and an idempotency UUID. No owner grant
is created from a chat assertion. Authorized staff must verify the underlying
evidence before recording any delegation. There are no data seeds or automatic
enrollments in these migrations. Keep customer-facing grants disabled until the
owner approves the evidence process and launch policies.
