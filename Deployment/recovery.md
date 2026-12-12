# Recovery drill for private EU staging

**Keep the service stopped during recovery. Never point a task at a restored backup.** [The store](../Service/store.mjs) deletes accounts, sessions and usage together. It has no separate deletion journal. A backup can contain a valid session for someone who later withdrew consent. The Apple grant check can wait up to 24 hours, and changing the master key does not invalidate session digests.

This procedure is for an approved **disposable, free staging pilot**. It starts everyone over, including active testers. It loses per-account allowances, duplicate-request records and stored grants. It cannot preserve paid access. If that loss is unacceptable or the environment contains paid customers, stop and escalate to the service owner before cutover.

## Rehearse locally

Use PostgreSQL 17 tools on PATH, a supported Node version from [Service/package.json](../Service/package.json), and the installed Service dependencies. Run as an ordinary local user from the repository root.

```sh
bash Deployment/rehearse-recovery.sh
```

The script takes no arguments. It initializes a private temporary cluster with TCP disabled and a Unix socket inside a private directory. It clears inherited connection settings, uses a disposable master key, and runs the actual service storage code against three scratch databases. It generates every identity locally. It uses no AWS, Apple or model endpoints. On exit it stops the cluster and removes the scratch directory and dump. A failed shutdown leaves the directory for inspection.

| Check | Expected result |
| --- | --- |
| Source after the backup | One account deleted in the app, one grant revoked, one session signed out, one session still active. The challenge has been consumed and four requests reserved. |
| Quarantined custom-format dump restored with pg_restore | The runtime role lacks database access. A test owner can still validate all four old tokens and consume the old challenge. Only three reservations appear in the global total. |
| New database initialized from reviewed schema | No accounts, grants, sessions, challenges or per-account usage. All four old tokens and the old challenge fail. Only the verified daily count transfers from the stopped source. |
| Fresh synthetic sign-in | The same active tester gets the expected opaque ID. Their old token still fails. A fifth reservation fails at the global limit of four. |

All four checks must pass. Any failure exits nonzero. The limit of four belongs only to the fixture. The drill tests logical restore and isolation. It does not measure RDS recovery time, Apple revocation, actual provider charges or regional failover.

## Operator checklist

1. **Contain.** Record the incident time in UTC, last reliable write and proposed restore point. Confirm the staging account and Ireland region. Use the [deployment controls](README.md) to set `EnableAfterReview=no`, stop other writers and confirm traffic has drained. Keep sales disabled. Check for pending deletions and Apple events. Do not copy tokens, identities or grants into tickets.
2. **Quarantine.** After approval of cost and retention, restore a trusted backup to a separate encrypted private destination. Restrict its network to the isolated operator host before it starts. Exclude runtime tasks, the load balancer and testers. Treat restored passwords as live. Block runtime login there, inspect effective access and use verified database TLS. Keep the existing source isolated. Never use a real dump with the local script.
3. **Choose the recovery boundary.** If the latest source is intact, prefer repairing the service while retaining that source and its newer deletions. For a disposable reset, obtain explicit authorization for the loss described above. Resolve any pending Apple grant revocations and account deletion obligations with the owner. Discarding database access alone cannot revoke an Apple grant. If a trustworthy decision is impossible, keep the service off.
4. **Build a clean candidate.** Create a separate empty database from [schema.sql](../Service/schema.sql) and [runtime.sql](runtime.sql) using the reviewed release. Set new runtime database credentials through the operator secret flow. Keep the approved master key protected to preserve stable account IDs. Never copy account, grant, session, challenge or usage rows from the restore. Use the count check below before signing anyone in.
5. **Reconcile spend.** Compare UTC request totals against the final stopped source or an independently verified reservation count. Preserve only reviewed `daily_budget` totals inside the current retention window. Provider cost and request reservations differ. A stale snapshot alone cannot establish today's remaining allowance. If the total is unknown, leave requests disabled through the UTC rollover and review the incident's spend before opening a fresh window. Prevent clients from replaying pending requests after the loss of duplicate records.
6. **Test privately.** Use an isolated one-off task connected only to the clean candidate. Restrict its inbound traffic to the recovery operator and leave the normal service stopped. Verify the fresh database identity, TLS, restricted role, alarm state, disabled purchases and daily cap. Use a disposable test identity to check that a pre-incident token fails with 401, a new sign-in succeeds, and deleting the test account invalidates its session. Never send real test credentials to the quarantine or record them in command history. A successful readiness probe alone proves only that the database is reachable.
7. **Cut over or stop.** After review, update the runtime connection secret to the candidate, start the approved image and verify task health through the VPN. Require fresh sign-in and explain the reset to testers before reopening the pilot. On any failure, stop tasks and re-isolate the candidate. A rollback must never re-enable stale sessions. Record elapsed recovery time, lost writes, approvals and aggregate check results. Inventory the source, quarantine, copies and retained snapshots. Assign each an owner and approved disposal date, accounting separately for the template's seven days of automated backups and snapshots on replacement or deletion.

Before any fresh sign-in, all four counts in the candidate must be zero.

```sql
SELECT (SELECT count(*) FROM accounts) AS accounts,
       (SELECT count(*) FROM sessions) AS sessions,
       (SELECT count(*) FROM challenges) AS challenges,
       (SELECT count(*) FROM usage) AS usage;
```

## Remaining release gate

For a non-disposable service, establish a recovery source independent of the backup that can account for every deletion, revocation and later reauthorization through the cutover. Verify completeness and event ordering, including a deletion followed by a fresh sign-in. Test session invalidation, grant handling, entitlement revalidation, usage reconciliation and duplicate prevention before attaching any restored state. Agree on maximum recovery time and acceptable data loss, then measure both in an approved private infrastructure rehearsal.
